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

answers=(-d app_name=badges -d "app_title=Badge tracker" -d "description=Track badges")
if copier copy --defaults -d app_name=Bad-Name -d "app_title=Badge tracker" \
  -d "description=Track badges" "$tmp/template" "$tmp/invalid" >"$tmp/invalid.log" 2>&1; then
  echo "Invalid app_name was accepted" >&2
  exit 1
fi
grep -q "Use lowercase letters and underscores only" "$tmp/invalid.log"
echo "Invalid app_name rejected"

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
)
for file in "${files[@]}"; do
  test -f "$tmp/app/$file"
done
grep -q 'accent_colour:.*#1f3c74' "$tmp/app/.copier-answers.yml"
echo "Generated app files:"
(cd "$tmp/app" && find . -type f | LC_ALL=C sort)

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
conflicts="$(git -C "$tmp/app" diff --name-only --diff-filter=U)"
if [[ -n "$conflicts" ]]; then
  printf 'Unresolved conflicts:\n%s\n' "$conflicts" >&2
  exit 1
fi
echo "App-owned files preserved; starter files updated; no unresolved conflicts"
