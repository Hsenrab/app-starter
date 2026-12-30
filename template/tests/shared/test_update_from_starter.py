import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

pytestmark = pytest.mark.area_checks

SCRIPT = Path(__file__).resolve().parents[2] / "scripts/update-from-starter.sh"


@pytest.fixture
def update_app(tmp_path):
    starter = tmp_path / "starter"
    starter.mkdir()
    app = tmp_path / "app"
    (app / "scripts").mkdir(parents=True)
    shutil.copy2(SCRIPT, app / "scripts/update-from-starter.sh")
    for repo in (starter, app):
        subprocess.run(["git", "init", "-q", str(repo)], check=True)
    subprocess.run(
        ["git", "-C", str(starter), "commit", "-qm", "Initial", "--allow-empty"],
        check=True,
        env={
            **os.environ,
            "GIT_AUTHOR_NAME": "Test",
            "GIT_AUTHOR_EMAIL": "test@example.invalid",
            "GIT_COMMITTER_NAME": "Test",
            "GIT_COMMITTER_EMAIL": "test@example.invalid",
        },
    )
    (app / ".copier-answers.yml").write_text(
        f"_src_path: '{starter}'\n_commit: v1.0.0\n"
    )
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    python = bin_dir / "python"
    python.write_text(
        '#!/bin/sh\nif [ "$1" = "-m" ] && [ "$2" = "copier" ]; then\n'
        '  shift 2\n  exec "$COPIER_STUB" "$@"\nfi\n'
        'if [ "$1" = "-m" ] && [ "$2" = "pip" ]; then\n'
        '  shift 2\n  exec "$PIP_STUB" "$@"\nfi\nexec "$REAL_PYTHON" "$@"\n'
    )
    python.chmod(0o755)
    copier = bin_dir / "copier-stub"
    copier.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$COPIER_ARGS"\n')
    copier.chmod(0o755)
    pip = bin_dir / "pip-stub"
    pip.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$PIP_ARGS"\n')
    pip.chmod(0o755)
    args_file = tmp_path / "copier-args"
    env = {
        **os.environ,
        "PATH": f"{bin_dir}:{os.environ['PATH']}",
        "COPIER_ARGS": str(args_file),
        "COPIER_STUB": str(copier),
        "PIP_ARGS": str(tmp_path / "pip-args"),
        "PIP_STUB": str(pip),
        "REAL_PYTHON": sys.executable,
    }

    def run(*args):
        return subprocess.run(
            ["bash", str(app / "scripts/update-from-starter.sh"), *args],
            env=env,
            capture_output=True,
            text=True,
            check=False,
        )

    return starter, args_file, run


@pytest.mark.parametrize(
    "args",
    [
        ("--vcs-ref", "main"),
        ("--vcs-ref=HEAD",),
        ("-r", "v1.0.0^"),
        ("--vcs-ref=",),
        ("--vcs-ref", "v1.0.0", "-r", "main"),
        ("--prereleases",),
    ],
)
def test_rejects_non_release_refs_and_unsupported_options(update_app, args):
    _, args_file, run = update_app
    result = run(*args)
    assert result.returncode != 0
    assert not args_file.exists()


def test_uses_latest_existing_release_tag(update_app):
    starter, args_file, run = update_app
    for tag in ("v1.9.0", "v1.10.0", "v2.0.0-rc1", "other"):
        subprocess.run(["git", "-C", str(starter), "tag", tag], check=True)
    result = run("--defaults")
    assert result.returncode == 0, result.stderr
    assert "v1.0.0 -> v1.10.0" in result.stdout
    assert args_file.read_text().splitlines() == [
        "update",
        "--defaults",
        "--vcs-ref",
        "refs/tags/v1.10.0",
        ".",
    ]


def test_explicit_tag_must_exist(update_app):
    starter, args_file, run = update_app
    assert run().returncode != 0
    subprocess.run(["git", "-C", str(starter), "tag", "v1.0.0"], check=True)
    assert run("--vcs-ref", "v2.0.0").returncode != 0
    assert not args_file.exists()
    result = run("--vcs-ref=v1.0.0")
    assert result.returncode == 0, result.stderr
    assert "refs/tags/v1.0.0" in args_file.read_text()


def test_metadata_import_is_not_shadowed_by_app_package(update_app):
    starter, _, run = update_app
    subprocess.run(["git", "-C", str(starter), "tag", "v1.0.0"], check=True)
    app = starter.parent / "app"
    package = app / "yaml"
    package.mkdir()
    (package / "__init__.py").write_text("")

    result = run("--vcs-ref", "v1.0.0")
    assert result.returncode == 0, result.stderr
    assert "Starter version: v1.0.0 -> v1.0.0" in result.stdout


@pytest.mark.parametrize("conflict", [False, True])
def test_checks_conflicts_after_updater_is_overwritten(update_app, conflict):
    starter, args_file, run = update_app
    subprocess.run(["git", "-C", str(starter), "tag", "v1.0.0"], check=True)
    app = args_file.parent / "app"
    if conflict:
        blob = subprocess.run(
            ["git", "-C", str(app), "hash-object", "-w", "--stdin"],
            input="conflict",
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
        subprocess.run(
            ["git", "-C", str(app), "update-index", "--index-info"],
            input=f"100644 {blob} 1\tconflict.txt\n",
            text=True,
            check=True,
        )
    copier = args_file.parent / "bin/copier-stub"
    copier.write_text(
        "#!/bin/sh\nprintf '#!/bin/sh\\nexit 0\\n' > scripts/update-from-starter.sh\n"
    )

    result = run()
    assert (result.returncode != 0) == conflict, result.stderr
    if conflict:
        assert "Unresolved conflicts:\nconflict.txt" in result.stderr
        assert not (args_file.parent / "pip-args").exists()


@pytest.mark.parametrize("app_requirements", [False, True])
def test_installs_requirements_after_update(update_app, app_requirements):
    starter, args_file, run = update_app
    subprocess.run(["git", "-C", str(starter), "tag", "v1.0.0"], check=True)
    copier = args_file.parent / "bin/copier-stub"
    copier.write_text(
        "#!/bin/sh\nmkdir -p requirements\ntouch requirements/shared.txt\n"
        + ("touch requirements.txt\n" if app_requirements else "")
    )
    pip = args_file.parent / "bin/pip-stub"
    pip.write_text(
        "#!/bin/sh\ntest -f requirements/shared.txt || exit 1\n"
        'printf "%s\\n" "$@" > "$PIP_ARGS"\n'
    )

    result = run()
    assert result.returncode == 0, result.stderr
    expected = ["install", "--user", "-r", "requirements/shared.txt"]
    if app_requirements:
        expected += ["-r", "requirements.txt"]
    assert (args_file.parent / "pip-args").read_text().splitlines() == expected
    assert "Python packages installed." in result.stdout


def test_first_update_from_old_updater_requires_bootstrap(update_app):
    starter, args_file, run = update_app
    subprocess.run(["git", "-C", str(starter), "tag", "v1.0.0"], check=True)
    app = starter.parent / "app"
    updater = app / "scripts/update-from-starter.sh"
    before_install = updater.read_text().split("  requirements=(-r", 1)[0]
    updater.write_text(before_install + "  exit 0\n}\n")
    copier = args_file.parent / "bin/copier-stub"
    copier.write_text(f"#!/bin/sh\ncp '{SCRIPT}' scripts/update-from-starter.sh\n")

    result = run()
    assert result.returncode == 0, result.stderr
    assert updater.read_text() == SCRIPT.read_text()
    assert not (args_file.parent / "pip-args").exists()
    assert "Python packages installed." not in result.stdout

    (app / "requirements").mkdir()
    (app / "requirements/shared.txt").touch()
    (app / "requirements.txt").touch()
    (args_file.parent / "bin/pip-stub").write_text(
        '#!/bin/sh\ntest -f "$4" || exit 1\nprintf "%s\\n" "$@" > "$PIP_ARGS"\n'
    )
    pip_args = args_file.parent / "pip-args"
    env = {
        **os.environ,
        "PIP_ARGS": str(pip_args),
        "PIP_STUB": str(args_file.parent / "bin/pip-stub"),
    }
    python = str(args_file.parent / "bin/python")
    for requirements in ("requirements/shared.txt", "requirements.txt"):
        subprocess.run(
            [python, "-m", "pip", "install", "--user", "-r", requirements],
            cwd=app,
            env=env,
            check=True,
        )
        assert pip_args.read_text().splitlines() == [
            "install",
            "--user",
            "-r",
            requirements,
        ]


def test_install_failure_stops_update(update_app):
    starter, args_file, run = update_app
    subprocess.run(["git", "-C", str(starter), "tag", "v1.0.0"], check=True)
    (args_file.parent / "bin/pip-stub").write_text("#!/bin/sh\nexit 1\n")

    result = run()
    assert result.returncode != 0
    assert "Package installation failed" in result.stderr
    assert "packages installed" not in result.stdout


def test_failed_update_does_not_install(update_app):
    starter, args_file, run = update_app
    subprocess.run(["git", "-C", str(starter), "tag", "v1.0.0"], check=True)
    (args_file.parent / "bin/copier-stub").write_text("#!/bin/sh\nexit 1\n")

    result = run()
    assert result.returncode != 0
    assert not (args_file.parent / "pip-args").exists()
