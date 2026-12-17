#!/usr/bin/env bash
set -euo pipefail

# Area: automation
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"

python - "$root/.github/workflows/task-chain-1-review.yml" "$tmp/guard.sh" <<'PY'
import sys
import yaml

workflow = yaml.load(open(sys.argv[1]), Loader=yaml.BaseLoader)
steps = workflow["jobs"]["finished-task"]["steps"]
assert steps[0]["id"] == "changed-files"
assert steps[1]["if"] == "steps.changed-files.outputs.has_files == 'true'"
assert steps[2]["if"] == "steps.changed-files.outputs.has_files == 'true'"
open(sys.argv[2], "w").write(steps[0]["run"])
PY

cat >"$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "$*" in
  *"/pulls/$PR_NUMBER/files?per_page=100"*) printf '%s\n' "$GH_FILES" ;;
  *"/issues/$PR_NUMBER/comments"*) printf '%s\n' "$*" >>"$GH_CALLS" ;;
  *) echo "Unexpected gh call: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$tmp/bin/gh"

export PATH="$tmp/bin:$PATH" GH_REPO=owner/repo PR_NUMBER=123
GH_FILES='[[]]' GH_CALLS="$tmp/empty-calls" GITHUB_OUTPUT="$tmp/empty-output" \
  bash "$tmp/guard.sh"
grep -qx 'has_files=false' "$tmp/empty-output"
grep -Fq 'Left for Hannah: this pull request changes no files.' "$tmp/empty-calls"

GH_FILES='[[{"filename":"README.md"}]]' GH_CALLS="$tmp/changed-calls" \
  GITHUB_OUTPUT="$tmp/changed-output" bash "$tmp/guard.sh"
grep -qx 'has_files=true' "$tmp/changed-output"
[[ ! -e "$tmp/changed-calls" ]]

echo "Finished-task workflow tests passed (area: automation)"
