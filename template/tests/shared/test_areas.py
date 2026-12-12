import subprocess
import sys
from pathlib import Path

import pytest

from config.app_settings import APP_NAME

pytestmark = pytest.mark.area_checks


def collect(test_file, *options):
    return subprocess.run(
        [
            sys.executable,
            "-m",
            "pytest",
            "-c",
            str(Path(__file__).resolve().parents[2] / "pytest.ini"),
            "-p",
            "shared.areas",
            "--collect-only",
            "-q",
            *options,
            str(test_file),
        ],
        capture_output=True,
        text=True,
        check=False,
    )


def test_unknown_marker_fails(tmp_path):
    test_file = tmp_path / "test_unknown.py"
    test_file.write_text(
        "import pytest\n@pytest.mark.area_unknown\ndef test_it(): pass\n"
    )
    result = collect(test_file)
    assert result.returncode != 0
    assert "area_unknown" in result.stdout + result.stderr


def test_require_area_lists_unlabelled_tests(tmp_path):
    test_file = tmp_path / "test_unlabelled.py"
    test_file.write_text(
        "import pytest\n"
        "@pytest.mark.django_db\n"
        "def test_first(): pass\n"
        "def test_second(): pass\n"
        "@pytest.mark.area_access\n"
        "def test_labelled(): pass\n"
    )
    assert collect(test_file).returncode == 0
    result = collect(test_file, "--require-area")
    assert result.returncode != 0
    assert "test_first" in result.stderr
    assert "test_second" in result.stderr
    assert "test_labelled" not in result.stderr


def test_app_area_on_module_labels_tests(tmp_path):
    test_file = tmp_path / "test_app_area.py"
    test_file.write_text(
        f"import pytest\npytestmark = pytest.mark.area_{APP_NAME}\n"
        "class TestGroup:\n"
        "    def test_it(self): pass\n"
    )
    assert collect(test_file, "--require-area").returncode == 0
