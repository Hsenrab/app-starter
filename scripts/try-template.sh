#!/usr/bin/env bash
set -euo pipefail

if [[ "$(copier --version)" != "copier 9.19.1" ]]; then
  echo "Install Copier 9.19.1: python -m pip install copier==9.19.1" >&2
  exit 1
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# area: checks
skill=".github/skills/modern-web-guidance"
test -f "$root/template/$skill/SKILL.md"
test -f "$root/template/$skill/LICENSE"
test -d "$root/template/$skill/guides"
diff -qr "$root/$skill" "$root/template/$skill"
grep -Fq 'modern-web-guidance@1.0.4' "$root/template/$skill/SKILL.md"
if grep -Fq 'modern-web-guidance@latest' "$root/template/$skill/SKILL.md"; then
  echo "Modern Web Guidance helper must be pinned" >&2
  exit 1
fi
grep -Fqx '.github/skills/modern-web-guidance/*' "$root/template/shared/starter-owned.txt"
echo "Modern Web Guidance skill is present, pinned and starter-owned"
# area: checks
python - "$root/template/docs" <<'PY'
import re
import sys
from pathlib import Path

docs = Path(sys.argv[1])
for path in docs.rglob("*"):
    if path.is_file():
        for number, line in enumerate(path.read_text().splitlines(), 1):
            if re.search(r"spec[\s-]*kit", line, re.IGNORECASE):
                historical = path == docs / "shared/decisions.md" and (
                    line == "## Former Spec Kit decisions"
                    or line == "**DEC-96 No Spec Kit** *(20 Dec 2026, Hannah)*: Big features are shaped with the committee, HOW entries and detailed task issues."
                    or line == "| **DEC-29 Copier owns `.specify/`** *(replaced 20 Dec 2026 by DEC-96)* | Spec Kit is installed and upgraded only in the starter, at a pinned version | Two tools managing the same files would conflict |"
                    or line == "| **DEC-30 No Spec Kit extensions** *(replaced 20 Dec 2026 by DEC-96)* | Not `taskstoissues` or `agent-context` | Too fine-grained; I manage the instructions myself |"
                )
                if not historical:
                    sys.exit(f"Unexpected Spec Kit reference: {path}:{number}")
print("No active Spec Kit guidance in template docs")
PY
task_chain_files=(
  .github/workflows/task-chain-1-review.yml
  .github/workflows/task-chain-2-follow-ups.yml
  .github/workflows/task-chain-3-next-task.yml
  .github/scripts/next-task.sh
)
for file in "${task_chain_files[@]}"; do
  cmp "$root/$file" "$root/template/$file"
done
echo "Task-chain template files match the starter"
bash "$root/template/scripts/check-bicep" "$root"
# area: checks
python - "$root/shared-infra/main.bicep" <<'PY'
import json
import subprocess
import sys

template = json.loads(subprocess.check_output(
    ["bicep", "build", sys.argv[1], "--no-restore", "--stdout"], text=True
))
server_type = "Microsoft.DBforPostgreSQL/flexibleServers"
[server] = [r for r in template["resources"] if r["type"] == server_type]
[rule] = [r for r in template["resources"] if r["type"] == server_type + "/firewallRules"]
server_name = server["name"][1:-1]
assert rule["name"] == (
    f"[format('{{0}}/{{1}}', {server_name}, "
    "'AllowAllAzureServicesAndResourcesWithinAzureIps')]"
)
assert rule["dependsOn"] == [f"[resourceId('{server_type}', {server_name})]"]
assert rule["properties"] == {"startIpAddress": "0.0.0.0", "endIpAddress": "0.0.0.0"}
[query_store] = [r for r in template["resources"] if r["type"] == server_type + "/configurations"]
assert query_store["name"] == f"[format('{{0}}/{{1}}', {server_name}, 'pg_qs.query_capture_mode')]"
assert query_store["dependsOn"] == [f"[resourceId('{server_type}', {server_name})]"]
assert query_store["properties"] == {"value": "none", "source": "user-override"}
print("Shared PostgreSQL Azure-services firewall rule is configured")
print("Shared PostgreSQL Query Store is disabled")
PY
# area: checks
if command -v pwsh >/dev/null 2>&1; then
  bash "$root/.github/scripts/test-setup-azure-postgres.sh"
  SHARED_INFRA_SCRIPT="$root/shared-infra/deploy.ps1" pwsh -NoProfile -Command '
    function az { throw "Dry run must not call Azure" }
    $output = & $env:SHARED_INFRA_SCRIPT -NamePrefix myapps -AlertEmail me@example.com 6>&1 | Out-String
    if ($output -notmatch "Dry run" -or $output -notmatch "swedencentral") {
      throw "Shared infrastructure dry run did not show the expected preview"
    }
    Write-Host "Shared infrastructure dry run passed"

    $global:calls = @()
    $global:budgets = "[]"
    $global:listExitCode = 0
    function az {
      $global:calls += ,@($args)
      $global:LASTEXITCODE = 0
      switch ("$($args[0]) $($args[1])") {
        "account show" { return "{`"user`":{`"type`":`"user`"}}" }
        "ad signed-in-user" { return "{`"id`":`"123`",`"userPrincipalName`":`"user@example.com`"}" }
        "consumption budget" { $global:LASTEXITCODE = $global:listExitCode; return $global:budgets }
      }
    }
    try {
      & $env:SHARED_INFRA_SCRIPT -NamePrefix MyApps -AlertEmail me@example.com -Apply
      throw "Uppercase prefix was accepted"
    } catch {
      if ($_ -notmatch "Cannot validate argument") { throw }
    }
    if ($global:calls.Count -ne 0) { throw "Invalid prefix called Azure" }

    & $env:SHARED_INFRA_SCRIPT -NamePrefix myapps -AlertEmail me@example.com -Apply
    $deployment = $global:calls | Where-Object { $_[0] -eq "deployment" }
    if ($deployment -match "budgetStartDate=") { throw "New budget unexpectedly supplied a start date" }

    $global:calls = @()
    $global:budgets = "[{`"name`":`"myapps-monthly-budget`",`"timePeriod`":{`"startDate`":`"2025-01-01T00:00:00Z`"}}]"
    & $env:SHARED_INFRA_SCRIPT -NamePrefix myapps -AlertEmail me@example.com -Apply
    $deployment = $global:calls | Where-Object { $_[0] -eq "deployment" }
    if ($deployment -notcontains "budgetStartDate=2025-01-01T00:00:00Z") { throw "Existing budget start date was not retained" }

    $global:calls = @()
    $global:listExitCode = 1
    try {
      & $env:SHARED_INFRA_SCRIPT -NamePrefix myapps -AlertEmail me@example.com -Apply
      throw "Failed budget lookup was accepted"
    } catch {
      if ($_ -notmatch "Could not list existing budgets") { throw }
    }
    if ($global:calls | Where-Object { $_[0] -eq "deployment" }) { throw "Deployment ran after budget lookup failed" }
    Write-Host "Shared infrastructure deployment validation passed"
  '
else
  echo "PowerShell not installed; shared infrastructure dry-run test skipped"
fi
"$root/.github/scripts/test-setup-repo.sh"
"$root/.github/scripts/test-finished-task.sh"
bash "$root/.github/scripts/test-next-task.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/template"
tar -C "$root" --exclude=.git -cf - . | tar -C "$tmp/template" -xf -
git -C "$tmp/template" init -q
git -C "$tmp/template" config user.name "Template test"
git -C "$tmp/template" config user.email "template-test@example.invalid"
git -C "$tmp/template" add .
git -C "$tmp/template" commit -qm "Current template"

answers=(-d app_name=badges -d "app_title=Badges 😀 &" -d "description=Track badges")
copier copy --defaults --vcs-ref HEAD "${answers[@]}" "$tmp/template" "$tmp/fresh-app"
diff -qr "$root/template/$skill" "$tmp/fresh-app/$skill"
for file in "${task_chain_files[@]}"; do
  cmp "$root/template/$file" "$tmp/fresh-app/$file"
  rm "$tmp/template/template/$file"
done
grep -Fqx '.github/scripts/next-task.sh' "$tmp/fresh-app/shared/starter-owned.txt"
grep -Fqx '.github/workflows/*' "$tmp/fresh-app/shared/starter-owned.txt"
echo "Fresh app includes the starter-owned task-chain files"

git -C "$tmp/template" add -u
git -C "$tmp/template" commit -qm "Older template"
git -C "$tmp/template" tag v0.1.0

if copier copy --defaults -d app_name=Bad-Name -d "app_title=Badge tracker" \
  -d "description=Track badges" "$tmp/template" "$tmp/invalid" >"$tmp/invalid.log" 2>&1; then
  echo "Invalid app_name was accepted" >&2
  exit 1
fi
grep -q "Use lowercase letters and underscores only" "$tmp/invalid.log"
echo "Invalid app_name rejected"

for name in json pathlib email psycopg sqlparse access example sessions staticfiles azure gunicorn requests msal cryptography; do
  if copier copy --defaults -d "app_name=$name" -d "app_title=Badge tracker" \
    -d "description=Track badges" "$tmp/template" "$tmp/invalid-$name" >"$tmp/invalid.log" 2>&1; then
    echo "Conflicting app_name $name was accepted" >&2
    exit 1
  fi
  grep -q "Choose a name that does not conflict with the starter" "$tmp/invalid.log"
done
echo "Conflicting app names rejected"

for colour in '#ffffff' '#777777' '#ff0000'; do
  if copier copy --defaults "${answers[@]}" -d "accent_colour=$colour" \
    "$tmp/template" "$tmp/invalid-colour" >"$tmp/invalid.log" 2>&1; then
    echo "Low-contrast accent colour $colour was accepted" >&2
    exit 1
  fi
  grep -q "at least 4.5:1 contrast against white" "$tmp/invalid.log"
done
for colour in '#767676' '#2c7a4b' '#6A4C9C'; do
  copier copy --defaults "${answers[@]}" -d "accent_colour=$colour" \
    "$tmp/template" "$tmp/valid-${colour:1}" >"$tmp/valid.log" 2>&1
done
echo "Accent colour contrast checked"

for font in "Atkinson Hyperlegible" "Lato" "Nunito" "Source Sans 3"; do
  copier copy --defaults "${answers[@]}" -d "heading_font=$font" \
    "$tmp/template" "$tmp/font-app" >"$tmp/font.log" 2>&1
  grep -Fq -- "--font-heading: \"$font\", var(--font);" "$tmp/font-app/badges/static/app.css"
  rm -rf "$tmp/font-app"
done
if copier copy --defaults "${answers[@]}" -d "heading_font=Not a font" \
  "$tmp/template" "$tmp/invalid-font" >"$tmp/invalid.log" 2>&1; then
  echo "Invalid heading font was accepted" >&2
  exit 1
fi
echo "Heading font choices checked"

copier copy --defaults "${answers[@]}" "$tmp/template" "$tmp/app"
find "$tmp/app" -type f -exec chmod a-x {} +
files=(
  .copier-answers.yml
  .gitattributes
  .github/copilot-instructions.md
  .github/pull_request_template.md
  .github/ISSUE_TEMPLATE/config.yml
  .github/ISSUE_TEMPLATE/epic.yml
  .github/ISSUE_TEMPLATE/feature.yml
  .github/ISSUE_TEMPLATE/task.yml
  .github/ISSUE_TEMPLATE/bug.yml
  .github/dependabot.yml
  README.md
  docs/requirements.md
  docs/how-it-works.md
  docs/design.md
  docs/decisions.md
  docs/patterns.md
  docs/shared/architecture.md
  docs/shared/decisions.md
  docs/shared/style-guide.md
  .github/workflows/check.yml
  .github/workflows/copilot-setup-steps.yml
  .python-version
  .node-version
  .gitignore
  requirements/shared.txt
  requirements.txt
  ruff.toml
  scripts/check
  scripts/check-all
  scripts/check-shared-files
  scripts/check-bicep
  scripts/setup-repo.sh
  scripts/update-from-starter.sh
  shared/starter-owned.txt
  conftest.py
  manage.py
  config/settings.py
  config/urls.py
  config/wsgi.py
  infra/main.bicep
  shared/db/base.py
  tests/shared/test_database.py
  config/app_settings.py
  shared/__init__.py
  shared/access/models.py
  shared/access/migrations/0001_initial.py
  shared/access/templates/access/choose_person.html
  tests/shared/test_access.py
  shared/actions/__init__.py
  shared/areas.py
  shared/example/actions.py
  shared/example/migrations/0001_initial.py
  tests/shared/test_actions.py
  tests/shared/test_example.py
  badges/apps.py
  badges/areas.py
  badges/migrations/__init__.py
  badges/urls.py
  badges/views.py
  badges/templates/badges/home.html
  tests/badges/test_home.py
)
for file in "${files[@]}"; do
  test -f "$tmp/app/$file"
done
grep -Fqx 'docs/patterns.md' "$tmp/app/shared/starter-owned.txt"
grep -q 'accent_colour:.*#1f3c74' "$tmp/app/.copier-answers.yml"
grep -q 'heading_font: device' "$tmp/app/.copier-answers.yml"
if grep -q -- '--font-heading:' "$tmp/app/badges/static/app.css"; then
  echo "Default heading font should use the shared device font" >&2
  exit 1
fi
grep -Fq 'Always finish with the finish-a-task skill (`.github/skills/finish-a-task/SKILL.md`). The pull request description must use its task-note headings exactly, including "Review comments not fixed", even when that section is empty.' "$tmp/app/.github/instructions/shared.instructions.md"
echo "Generated app files:"
(cd "$tmp/app" && find . -type f | LC_ALL=C sort)

python - "$tmp/template/copier.yml" "$tmp/app" "$root" <<'PY'
import fnmatch
import re
import sys
from pathlib import Path

import yaml
from jinja2 import Environment

config = yaml.safe_load(Path(sys.argv[1]).read_text())
app = Path(sys.argv[2])
repo = Path(sys.argv[3])
for path in (app / ".devcontainer").rglob("*"):
    if not path.is_file():
        continue
    for line in path.read_text().splitlines():
        match = re.match(
            r"""^\s*(?:["']?image["']?\s*:\s*|FROM\s+(?:--\S+\s+)*)([^\s#]*)""",
            line,
            re.IGNORECASE,
        )
        if match:
            image = match.group(1).strip("\"',")
            registry, separator, _ = image.partition("/")
            if not separator or not ("." in registry or ":" in registry or registry == "localhost"):
                sys.exit(f"Dev container image needs a registry: {path}: {image}")
print("Generated dev container image registries checked (area: checks)")
pr_template = app / ".github/pull_request_template.md"
expected_headings = [
    "## Summary",
    "## Task note",
    "## Check output",
    "## Screenshots",
    "## What's left / Scope exceeded",
]
assert pr_template.read_text() == (repo / ".github/pull_request_template.md").read_text()
assert [
    line for line in pr_template.read_text().splitlines() if line.startswith("#")
] == expected_headings
assert all(
    f"- {label}:" in pr_template.read_text()
    for label in ("What I did", "Tests", "Choices I made", "Look closely at")
)
for name in (
    ".github/instructions/shared-review.instructions.md",
    ".github/instructions/shared-review-fixes.instructions.md",
    ".github/skills/finish-a-task/SKILL.md",
):
    assert (app / name).read_bytes() == (repo / name).read_bytes(), name
print("Generated review and task-note guidance matches the starter")
issue_types = {"epic": "Epic", "feature": "Feature", "task": "Task", "bug": "Bug"}
issue_fields = {
    "epic": {"Goal", "Features in order", "Done when", "Not in this epic"},
    "feature": {"Goal", "Done when"},
    "task": {
        "Goal",
        "Do",
        "Rules this touches",
        "Tests",
        "Done when",
        "Out of scope",
        "Has visual changes? Then add the `check-with-me` label. Include a layout sketch at 390 px and 1280 px, and ask for screenshots at both sizes.",
    },
    "bug": {"What happened", "What should happen", "Steps"},
}
for issue_dir in (repo / ".github/ISSUE_TEMPLATE", app / ".github/ISSUE_TEMPLATE"):
    assert yaml.safe_load((issue_dir / "config.yml").read_text()) == {
        "blank_issues_enabled": False
    }
    for name, issue_type in issue_types.items():
        form = yaml.safe_load((issue_dir / f"{name}.yml").read_text())
        assert form["type"] == issue_type
        fields = {
            field["attributes"]["label"]
            for field in form["body"]
            if "label" in field.get("attributes", {})
        }
        fields.update(
            option["label"]
            for field in form["body"]
            for option in field.get("attributes", {}).get("options", [])
        )
        assert issue_fields[name] <= fields
        markdown = "\n".join(
            field.get("attributes", {}).get("value", "") for field in form["body"]
        )
        if name == "feature":
            assert 'The last task is the "show it" task (menu link and how-it-works entry).' in markdown
        if name == "task":
            assert "Unfinished features only add database tables or columns." in markdown
            rules = next(field for field in form["body"] if field.get("id") == "rules_this_touches")
            assert rules["attributes"]["description"] == "Which existing rules, checks or starter-owned files does this change interact with?"
            assert rules["validations"]["required"] is True
instructions = ".github/copilot-instructions.md"
environment_facts = (repo / instructions).read_text().split("## Environment facts\n", 1)[1]
assert (app / instructions).read_text().split("## Environment facts\n", 1)[1] == environment_facts
skill = ".github/skills/finish-a-task/SKILL.md"
assert (app / skill).read_text() == (repo / skill).read_text()
assert 'Before coding, read the task\'s "Rules this touches" and the Environment facts' in (app / skill).read_text()
for name in issue_types:
    assert (repo / f"template/.github/ISSUE_TEMPLATE/{name}.yml").is_file()
    assert (repo / f".github/ISSUE_TEMPLATE/{name}.yml").read_bytes() == (
        repo / f"template/.github/ISSUE_TEMPLATE/{name}.yml"
    ).read_bytes()
dependabot_configs = [
    (repo / ".github/dependabot.yml", {
        "pip": {"directory": "/template"},
        "github-actions": {"directories": ["/", "/template/.github/workflows"]},
    }),
    (repo / "template/.github/dependabot.yml", {
        "pip": {"directory": "/"}, "github-actions": {"directory": "/"},
        "devcontainers": {"directory": "/"},
    }),
    (app / ".github/dependabot.yml", {
        "pip": {"directory": "/"}, "github-actions": {"directory": "/"},
        "devcontainers": {"directory": "/"},
    }),
]
for path, ecosystems in dependabot_configs:
    dependabot = yaml.safe_load(path.read_text())
    assert set(dependabot) == {"version", "updates"}
    assert dependabot["version"] == 2
    assert {
        update["package-ecosystem"]: {
            key: update[key] for key in ("directory", "directories") if key in update
        }
        for update in dependabot["updates"]
    } == ecosystems
    for update in dependabot["updates"]:
        directories_key = "directories" if "directories" in update else "directory"
        expected_update_keys = {
            "package-ecosystem", directories_key, "schedule",
            "cooldown", "open-pull-requests-limit", "groups",
        }
        assert update["cooldown"]["default-days"] >= 7
        assert set(update) == expected_update_keys
        assert update["schedule"] == {"interval": "monthly"}
        assert update["open-pull-requests-limit"] == 1
        assert update["groups"] == {
            "all-dependencies": {"patterns": ["*"]},
        }
print("Dependabot config checked (area: automation)")
assert (
    repo / "template/.github/pull_request_template.md"
).read_text() == pr_template.read_text()
workflow = yaml.load((app / ".github/workflows/check.yml").read_text(), Loader=yaml.BaseLoader)
assert set(workflow["jobs"]) == {"check"}
assert set(workflow["on"]["pull_request"]["types"]) == {
    "opened", "synchronize", "reopened", "edited", "labeled", "unlabeled",
}
assert workflow["on"]["push"]["branches"] == ["main"]
job = workflow["jobs"]["check"]
assert "template-update" in job["env"]["TEMPLATE_UPDATE"]
assert job["steps"][0]["with"]["fetch-depth"] == "0"
checks = {step["run"]: step["if"] for step in job["steps"] if step.get("run", "").startswith("bash scripts/check")}
assert checks == {
    "bash scripts/check": "github.event_name == 'pull_request' && github.base_ref != 'main'",
    "bash scripts/check-all": "github.event_name == 'push' || github.event_name == 'workflow_dispatch' || github.base_ref == 'main'",
}
print("Generated workflow check routing verified")
starter = [
    line for line in (app / "shared/starter-owned.txt").read_text().splitlines()
    if line and not line.startswith("#")
]
app_owned = [
    Environment().from_string(rule).render(_copier_operation="update", app_name="badges")
    for rule in config["_exclude"] if "_copier_operation == 'update'" in rule
]
for path in app.rglob("*"):
    if not path.is_file():
        continue
    name = path.relative_to(app).as_posix()
    shared = any(fnmatch.fnmatchcase(name, pattern) for pattern in starter)
    owned = any(name == pattern or name.startswith(pattern + "/") for pattern in app_owned)
    if shared == owned:
        sys.exit(f"Generated file must have exactly one owner: {name}")
print("All generated files have exactly one owner")
PY

cp "$tmp/app/config/app_settings.py" "$tmp/app_settings.py"
cat >> "$tmp/app/config/app_settings.py" <<'EOF'
TIME_ZONE = "Europe/London"
INSTALLED_APPS = ["django.contrib.contenttypes", "django.contrib.staticfiles", APP_NAME]
EOF
(
  cd "$tmp/app"
  DJANGO_DEVELOPMENT=1 DJANGO_SETTINGS_MODULE=config.settings python -c \
    'from django.conf import settings; assert settings.TIME_ZONE == "Europe/London"; assert "django.contrib.staticfiles" in settings.INSTALLED_APPS; assert settings.APP_NAME == "badges"'
)
mv "$tmp/app_settings.py" "$tmp/app/config/app_settings.py"

git -C "$tmp/app" init -q
git -C "$tmp/app" config user.name "Template test"
git -C "$tmp/app" config user.email "template-test@example.invalid"
git -C "$tmp/app" add .
git -C "$tmp/app" commit -qm "Initial app"
git -C "$tmp/app" update-ref refs/remotes/origin/main HEAD

# area: checks
(
  cd "$tmp/app"
  export DJANGO_DEVELOPMENT="${DJANGO_DEVELOPMENT:-1}"
  bash scripts/check-all
  pytest --require-area -m starter_only
  cat > tests/shared/test_starter_only_check.py <<'EOF'
import pytest

pytestmark = [pytest.mark.area_checks, pytest.mark.starter_only]


def test_app_checks_skip_starter_only():
    assert False
EOF
  bash scripts/check
  find . -path ./.git -prune -o -type f -exec chmod a+x {} +
  bash scripts/check-all
  find . -path ./.git -prune -o -type f -exec chmod a-x {} +
  rm tests/shared/test_starter_only_check.py
)

printf '#!/usr/bin/env python\n' > "$tmp/shebang.py"
chmod a-x "$tmp/shebang.py"
ruff check --config "$tmp/app/ruff.toml" "$tmp/shebang.py"
printf 'pass\n' > "$tmp/shebang.py"
chmod a+x "$tmp/shebang.py"
ruff check --config "$tmp/app/ruff.toml" "$tmp/shebang.py"
printf '#!/usr/bin/env bash\n' > "$tmp/shebang003.py"
printf ' #!/usr/bin/env python\n' > "$tmp/shebang004.py"
printf '# comment\n#!/usr/bin/env python\n' > "$tmp/shebang005.py"
for rule in 003 004 005; do
  if ruff check --config "$tmp/app/ruff.toml" --extend-select "EXE$rule" "$tmp/shebang$rule.py" > "$tmp/ruff.log" 2>&1; then
    echo "EXE$rule did not catch an invalid shebang" >&2
    exit 1
  fi
  grep -q "EXE$rule" "$tmp/ruff.log"
done

(
  cd "$tmp/app"
  export DJANGO_DEVELOPMENT="${DJANGO_DEVELOPMENT:-1}"
  printf 'this is not valid bicep\n' > broken.bicep
  if bash scripts/check-all >"$tmp/check-all.log" 2>&1; then
    echo "Broken Bicep was accepted" >&2
    exit 1
  fi
  grep -q 'Bicep validation failed' "$tmp/check-all.log"
  rm broken.bicep

  # area: checks
  printf 'this is not valid bicep\n' > infra/broken.bicep
  if bash scripts/check >"$tmp/check.log" 2>&1; then
    echo "Broken app infrastructure was accepted by check" >&2
    exit 1
  fi
  grep -q 'Bicep validation failed' "$tmp/check.log"
  rm infra/broken.bicep

  printf 'def test_unlabelled():\n    assert True\n' > tests/badges/test_unlabelled.py
  if bash scripts/check-all >"$tmp/check-all.log" 2>&1; then
    echo "Unlabelled test was accepted" >&2
    exit 1
  fi
  grep -q 'Tests without an area label:' "$tmp/check-all.log"
  rm tests/badges/test_unlabelled.py

  cat > badges/models.py <<'EOF'
from django.db import models


class PendingModel(models.Model):
    name = models.CharField(max_length=100)
EOF
  if bash scripts/check-all >"$tmp/check-all.log" 2>&1; then
    echo "Model change without a migration was accepted" >&2
    exit 1
  fi
  grep -q 'Create model PendingModel' "$tmp/check-all.log"
  grep -q 'Migration check failed' "$tmp/check-all.log"
  rm badges/models.py

  git switch -qc check-all-test
  printf '\n# Shared change\n' >> .gitattributes
  git add .gitattributes
  git commit -qm "Change starter-owned file"
  if bash scripts/check-all >"$tmp/check-all.log" 2>&1; then
    echo "Starter-owned change was accepted by check-all" >&2
    exit 1
  fi
  grep -q 'Starter-owned file changed: .gitattributes' "$tmp/check-all.log"
  grep -q 'Shared-files check failed' "$tmp/check-all.log"
  git reset -q --hard origin/main

  git switch -qc dependabot-update-test
  printf '\n# Dependabot ownership test\n' >> requirements/shared.txt
  printf '\n# Dependabot ownership test\n' >> .github/workflows/check.yml
  git add requirements/shared.txt .github/workflows/check.yml
  git commit -qm "Update shared requirements and workflow action"
  DEPENDABOT_UPDATE=1 bash scripts/check-all

  printf '\n# Unrelated starter-owned change\n' >> .gitattributes
  git add .gitattributes
  git commit -qm "Change unrelated starter-owned file"
  if DEPENDABOT_UPDATE=1 bash scripts/check-all >"$tmp/check-all.log" 2>&1; then
    echo "Dependabot update bypassed an unrelated starter-owned file" >&2
    exit 1
  fi
  grep -q 'Starter-owned file changed: .gitattributes' "$tmp/check-all.log"
  git reset -q --hard origin/main
)
echo "check-all rejected an unlabelled test, missing migration, and unauthorized shared-file changes"
echo "Dependabot updates were limited to dependency manifests and workflow files"

owned=(
  README.md
  docs/requirements.md
  docs/how-it-works.md
  docs/design.md
  docs/decisions.md
  .github/copilot-instructions.md
)
for file in "${owned[@]}"; do
  printf '\nApp-owned change\n' >> "$tmp/app/$file"
  printf '\nTemplate change\n' >> "$tmp/template/template/$file.jinja"
done
for file in requirements.txt config/app_settings.py badges/views.py badges/areas.py; do
  printf '\n# App-owned change\n' >> "$tmp/app/$file"
  source_file="${file/badges/\{\{ app_name \}\}}"
  printf '\n# Template change\n' >> "$tmp/template/template/$source_file.jinja"
  owned+=("$file")
done
rm "$tmp/app/tests/badges/test_home.py"
owned+=(tests/badges/test_home.py)
rm "$tmp/app/badges/static/app.css"
owned+=(badges/static/app.css)
rm "$tmp/app/docs/design.md"
mkdir "$tmp/expected"
for file in "${owned[@]}"; do
  if [[ -f "$tmp/app/$file" ]]; then
    mkdir -p "$tmp/expected/$(dirname "$file")"
    cp "$tmp/app/$file" "$tmp/expected/$file"
  fi
done
git -C "$tmp/app" add .
git -C "$tmp/app" commit -qm "App changes"

(
  cd "$tmp/app"
  base="$(git rev-parse HEAD)"
  git update-ref refs/remotes/origin/main "$base"
  git switch -qc check-shared-test
  printf '\nApp change\n' >> README.md
  git add README.md
  git commit -qm "Change app-owned file"
  bash scripts/check-shared-files
  printf '\n# Shared change\n' >> .gitattributes
  printf '\n# Shared change\n' >> config/settings.py
  git add .gitattributes config/settings.py
  git commit -qm "Change starter-owned files"
  if bash scripts/check-shared-files "$base" >"$tmp/shared-check.log" 2>&1; then
    echo "Starter-owned changes were accepted" >&2
    exit 1
  fi
  grep -Fq '.gitattributes' "$tmp/shared-check.log"
  grep -Fq 'config/settings.py' "$tmp/shared-check.log"
  git mv config/settings.py config/renamed.py
  git commit -qm "Rename starter-owned file"
  if TEMPLATE_UPDATE=0 bash scripts/check-shared-files "$base" >"$tmp/shared-check.log" 2>&1; then
    echo "Renamed starter-owned file was accepted" >&2
    exit 1
  fi
  grep -Fq 'config/settings.py' "$tmp/shared-check.log"
  printf 'README.md\n' > shared/starter-owned.txt
  git add shared/starter-owned.txt
  git commit -qm "Change ownership list"
  if bash scripts/check-shared-files "$base" >"$tmp/shared-check.log" 2>&1; then
    echo "Changed ownership list bypassed the check" >&2
    exit 1
  fi
  grep -Fq 'shared/starter-owned.txt' "$tmp/shared-check.log"
  grep -Fq 'config/settings.py' "$tmp/shared-check.log"
  if bash scripts/check-shared-files missing-base >"$tmp/shared-check.log" 2>&1; then
    echo "Missing base was accepted" >&2
    exit 1
  fi
  TEMPLATE_UPDATE=1 bash scripts/check-shared-files "$base"
  git switch -qc template-update/test
  bash scripts/check-shared-files "$base"
  git switch -q check-shared-test
  git reset -q --hard "$base"
)
echo "Shared-files check and template-update exceptions passed"

printf '\n# Template update\n' >> "$tmp/template/template/.gitattributes"
for file in "${task_chain_files[@]}"; do
  mkdir -p "$tmp/template/template/$(dirname "$file")"
  cp "$root/$file" "$tmp/template/template/$file"
done
git -C "$tmp/template" add .
git -C "$tmp/template" commit -qm "Update template"
git -C "$tmp/template" tag v0.2.0
mkdir "$tmp/no-bare-copier"
printf '#!/usr/bin/env bash\necho "Bare copier command used" >&2\nexit 1\n' > "$tmp/no-bare-copier/copier"
chmod +x "$tmp/no-bare-copier/copier"
(
  cd "$tmp/app"
  PATH="$tmp/no-bare-copier:$PATH" bash scripts/update-from-starter.sh --defaults 2>&1 | tee "$tmp/update.log"
  grep -Fq 'If the updater exits successfully without a package-installation confirmation' "$tmp/update.log"
  grep -Fq 'python -m pip install --user -r requirements/shared.txt' "$tmp/update.log"
  grep -Fq 'python -m pip install --user -r requirements.txt' "$tmp/update.log"
  git add .
  git commit -qm "Apply starter release"
)
copier update --defaults "$tmp/app"

for file in "${task_chain_files[@]}"; do
  cmp "$root/$file" "$tmp/app/$file"
done
grep -Fqx '.github/scripts/next-task.sh' "$tmp/app/shared/starter-owned.txt"
grep -Fqx '.github/workflows/*' "$tmp/app/shared/starter-owned.txt"
echo "Task-chain files added to the existing app without conflicts"

for file in "${owned[@]}"; do
  if [[ -f "$tmp/expected/$file" ]]; then
    cmp "$tmp/expected/$file" "$tmp/app/$file"
  else
    test ! -e "$tmp/app/$file"
  fi
done
grep -q '^# Template update$' "$tmp/app/.gitattributes"
grep -q '_commit: v0.2.0' "$tmp/app/.copier-answers.yml"
grep -q -- '--accent: #1f3c74;' "$tmp/app/shared/static/shared/tokens.css"
conflicts="$(git -C "$tmp/app" diff --name-only --diff-filter=U)"
if [[ -n "$conflicts" ]]; then
  printf 'Unresolved conflicts:\n%s\n' "$conflicts" >&2
  exit 1
fi
echo "App-owned files preserved; starter files updated; no unresolved conflicts"
