#!/usr/bin/env bash
set -euo pipefail

if [[ "$(copier --version)" != "copier 9.19.1" ]]; then
  echo "Install Copier 9.19.1: python -m pip install copier==9.19.1" >&2
  exit 1
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/template"
tar -C "$root" --exclude=.git -cf - . | tar -C "$tmp/template" -xf -

git -C "$tmp/template" init -q
git -C "$tmp/template" config user.name "Template test"
git -C "$tmp/template" config user.email "template-test@example.invalid"
git -C "$tmp/template" add .
git -C "$tmp/template" commit -qm "Initial template"
git -C "$tmp/template" tag v0.1.0

answers=(-d app_name=badges -d "app_title=Badges 😀 &" -d "description=Track badges")
if copier copy --defaults -d app_name=Bad-Name -d "app_title=Badge tracker" \
  -d "description=Track badges" "$tmp/template" "$tmp/invalid" >"$tmp/invalid.log" 2>&1; then
  echo "Invalid app_name was accepted" >&2
  exit 1
fi
grep -q "Use lowercase letters and underscores only" "$tmp/invalid.log"
echo "Invalid app_name rejected"

for name in json pathlib email psycopg sqlparse access example sessions staticfiles; do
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

copier copy --defaults "${answers[@]}" "$tmp/template" "$tmp/app"
files=(
  .copier-answers.yml
  .gitattributes
  .github/copilot-instructions.md
  README.md
  docs/requirements.md
  docs/how-it-works.md
  docs/design.md
  docs/decisions.md
  docs/shared/architecture.md
  docs/shared/decisions.md
  .github/workflows/copilot-setup-steps.yml
  .python-version
  .node-version
  .gitignore
  requirements/shared.txt
  requirements.txt
  ruff.toml
  scripts/check
  conftest.py
  manage.py
  config/settings.py
  config/urls.py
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
  badges/urls.py
  badges/views.py
  badges/templates/badges/home.html
  tests/badges/test_home.py
)
for file in "${files[@]}"; do
  test -f "$tmp/app/$file"
done
grep -q 'accent_colour:.*#1f3c74' "$tmp/app/.copier-answers.yml"
echo "Generated app files:"
(cd "$tmp/app" && find . -type f | LC_ALL=C sort)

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

(
  cd "$tmp/app"
  export DJANGO_DEVELOPMENT="${DJANGO_DEVELOPMENT:-1}"
  scripts/check
  pytest --collect-only --require-area -q
)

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
git -C "$tmp/app" init -q
git -C "$tmp/app" config user.name "Template test"
git -C "$tmp/app" config user.email "template-test@example.invalid"
git -C "$tmp/app" add .
git -C "$tmp/app" commit -qm "App changes"

printf '\n# Template update\n' >> "$tmp/template/template/.gitattributes"
git -C "$tmp/template" add .
git -C "$tmp/template" commit -qm "Update template"
git -C "$tmp/template" tag v0.2.0
copier update --defaults "$tmp/app"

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
