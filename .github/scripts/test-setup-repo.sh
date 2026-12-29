#!/usr/bin/env bash
set -euo pipefail

# Area: automation
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export STATE="$tmp/state.json" CALLS="$tmp/calls.jsonl"
mkdir "$tmp/bin"
cat >"$tmp/bin/gh" <<'PY'
#!/usr/bin/env python3
import json
import os
import subprocess
import sys

args = sys.argv[1:]
assert args.pop(0) == "api"
assert not ("--slurp" in args and "--jq" in args)
paginate = "--paginate" in args
slurp = "--slurp" in args
method = "GET"
query = None
endpoint = None
body = None
while args:
    arg = args.pop(0)
    if arg == "--method":
        method = args.pop(0)
    elif arg == "--jq":
        query = args.pop(0)
    elif arg == "--input":
        assert args.pop(0) == "-"
        body = json.load(sys.stdin)
    elif arg not in ("--paginate", "--slurp"):
        assert endpoint is None
        endpoint = arg.split("?")[0].removeprefix("repos/owner/repo")

with open(os.environ["STATE"]) as f:
    state = json.load(f)
with open(os.environ["CALLS"], "a") as f:
    f.write(json.dumps([method, endpoint, body]) + "\n")

if method == "GET":
    if endpoint == "":
        result = state["repo"]
    elif endpoint == "/rulesets":
        result = [{"name": r["name"], "id": r["id"]} for r in state["rulesets"]]
    elif endpoint.startswith("/rulesets/"):
        if os.environ.get("FAIL_RULESET_READ"):
            sys.exit(1)
        result = next(r for r in state["rulesets"] if r["id"] == int(endpoint.rsplit("/", 1)[1]))
    elif endpoint == "/labels":
        result = state["labels"]
    elif endpoint == "/actions/policies":
        if os.environ.get("FAIL_ACTIONS_POLICY_READ"):
            print(json.dumps([{"policies": []}]))
            sys.exit(1)
        result = [{k: v for k, v in p.items() if k not in ("rules", "conditions")}
                  for p in state["actions_policies"]]
    elif endpoint.startswith("/actions/policies/"):
        if os.environ.get("FAIL_ACTIONS_POLICY_DETAIL"):
            sys.exit(1)
        result = next(p for p in state["actions_policies"] if p["id"] == int(endpoint.rsplit("/", 1)[1]))
    elif endpoint == "/environments":
        result = [state["environment"]] if state["environment"] else []
    elif endpoint == "/environments/task-chain":
        result = state["environment"]
    elif endpoint == "/environments/task-chain/deployment-branch-policies":
        if not (state["environment"]["deployment_branch_policy"] or {}).get("custom_branch_policies"):
            sys.exit(1)
        result = state["policies"]
    else:
        raise AssertionError(endpoint)
else:
    if endpoint == "":
        state["repo"].update(body)
    elif endpoint == "/rulesets":
        body["id"] = len(state["rulesets"]) + 1
        state["rulesets"].append(body)
    elif endpoint.startswith("/rulesets/"):
        rule = next(r for r in state["rulesets"] if r["id"] == int(endpoint.rsplit("/", 1)[1]))
        rule.update(body)
    elif endpoint == "/labels":
        state["labels"].append(body)
    elif endpoint.startswith("/labels/"):
        label = next(label for label in state["labels"] if label["name"] == endpoint.rsplit("/", 1)[1])
        label["name"] = body["new_name"]
    elif endpoint == "/environments/task-chain":
        state["environment"] = {
            "name": "task-chain",
            "deployment_branch_policy": body["deployment_branch_policy"],
            "protection_rules": [],
        }
    elif endpoint == "/environments/task-chain/deployment-branch-policies":
        body["id"] = max((p["id"] for p in state["policies"]), default=0) + 1
        state["policies"].append(body)
    elif endpoint.startswith("/environments/task-chain/deployment-branch-policies/"):
        policy_id = int(endpoint.rsplit("/", 1)[1])
        state["policies"] = [p for p in state["policies"] if p["id"] != policy_id]
    else:
        raise AssertionError((method, endpoint))
    with open(os.environ["STATE"], "w") as f:
        json.dump(state, f)
    result = {}

if paginate:
    pages = [[], result[:1], result[1:], []]
    key = {"/environments": "environments", "/actions/policies": "policies",
           "/environments/task-chain/deployment-branch-policies": "branch_policies"}.get(endpoint)
    if key:
        pages = [{key: page} for page in pages]
else:
    pages = [result]
if slurp:
    pages = [pages]
for page in pages:
    if query:
        subprocess.run(["jq", "-r", query], input=json.dumps(page), text=True, check=True)
    else:
        print(json.dumps(page))
PY
chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH"

cat >"$STATE" <<'JSON'
{"repo":{"default_branch":"main","allow_merge_commit":false,"allow_squash_merge":true,"allow_rebase_merge":true,"delete_branch_on_merge":false,"allow_auto_merge":false,"private":false},"rulesets":[],"labels":[{"name":"Hold","color":"123456"}],"environment":null,"policies":[],"actions_policies":[]}
JSON

scripts=("$root/scripts/setup-repo.sh" "$root/template/scripts/setup-repo.sh")
"${scripts[0]}" owner/repo >"$tmp/dry-run"
python - <<'PY'
import json, os
calls = [json.loads(line) for line in open(os.environ["CALLS"])]
assert calls and all(call[0] == "GET" for call in calls)
PY
grep -q 'Create main ruleset' "$tmp/dry-run"
grep -q 'Rename label Hold to hold' "$tmp/dry-run"
grep -q 'gh secret set COPILOT_ASSIGN_TOKEN --env task-chain --repo owner/repo' "$tmp/dry-run"
grep -q 'Public repositories only: Settings > Actions > Policies' "$tmp/dry-run"
grep -q 'pull_request_target is not allowed for task-chain-1-review.yml' "$tmp/dry-run"

: >"$CALLS"
"${scripts[1]}" owner/repo --apply >"$tmp/apply"
python - <<'PY'
import json, os
state = json.load(open(os.environ["STATE"]))
calls = [json.loads(line) for line in open(os.environ["CALLS"]) if not line.startswith('["GET"')]
main, tags = state["rulesets"]
assert main["bypass_actors"] == []
assert main["conditions"]["ref_name"] == {"include": ["~DEFAULT_BRANCH"], "exclude": []}
assert {r["type"] for r in main["rules"]} == {"deletion", "non_fast_forward", "pull_request", "required_status_checks"}
pr = next(r["parameters"] for r in main["rules"] if r["type"] == "pull_request")
checks = next(r["parameters"] for r in main["rules"] if r["type"] == "required_status_checks")
assert pr["required_approving_review_count"] == 0
assert checks == {"required_status_checks": [{"context": "check"}], "strict_required_status_checks_policy": False}
assert tags["bypass_actors"] == [{"actor_type": "RepositoryRole", "actor_id": 5, "bypass_mode": "always"}]
assert tags["conditions"]["ref_name"]["include"] == ["refs/tags/v*"]
assert {r["type"] for r in tags["rules"]} == {"creation", "update", "deletion"}
assert next(r["parameters"] for r in tags["rules"] if r["type"] == "update") == {"update_allows_fetch_and_merge": False}
assert {label["name"] for label in state["labels"]} == {
    "hold", "check-with-me", "review-fixed", "from-review", "high"
}
assert state["labels"][0] == {"name": "hold", "color": "123456"}
assert state["policies"] == [{"id": 1, "name": "main", "type": "branch"}]
assert [c for c in calls if c[1] == "/environments/task-chain"] == [
    ["PUT", "/environments/task-chain", {"deployment_branch_policy": {
        "protected_branches": False, "custom_branch_policies": True}}]]
assert calls[-1] == ["PATCH", "", {"allow_auto_merge": True}]
assert all(any(c[1] == "/rulesets" and c[2]["name"] == name for c in calls[:-1]) for name in ("main", "release-tags"))
state["environment"]["name"] = "Task-Chain"
json.dump(state, open(os.environ["STATE"], "w"))
PY

: >"$CALLS"
"${scripts[0]}" owner/repo --apply >"$tmp/second"
python - <<'PY'
import json, os
assert all(json.loads(line)[0] == "GET" for line in open(os.environ["CALLS"]))
PY
: >"$CALLS"
if FAIL_RULESET_READ=1 "${scripts[0]}" owner/repo --apply >"$tmp/read-error"; then
  echo "Ruleset read failure was ignored" >&2
  exit 1
fi
python - <<'PY'
import json, os
assert all(json.loads(line)[0] == "GET" for line in open(os.environ["CALLS"]))
state = json.load(open(os.environ["STATE"]))
state["rulesets"][0]["bypass_actors"] = [{"actor_type": "RepositoryRole", "actor_id": 5, "bypass_mode": "always"}]
state["policies"].append({"id": 2, "name": "*", "type": "tag"})
state["environment"]["protection_rules"] = [{"type": "wait_timer", "wait_timer": 5}]
json.dump(state, open(os.environ["STATE"], "w"))
PY
: >"$CALLS"
"${scripts[1]}" owner/repo --apply >"$tmp/drift"
python - <<'PY'
import json, os
state = json.load(open(os.environ["STATE"]))
calls = [json.loads(line) for line in open(os.environ["CALLS"])]
assert state["rulesets"][0]["bypass_actors"] == []
assert state["policies"] == [{"id": 1, "name": "main", "type": "branch"}]
assert state["environment"]["protection_rules"] == []
assert [c for c in calls if c[0] == "PUT" and c[1] == "/environments/task-chain"] == [
    ["PUT", "/environments/task-chain", {"deployment_branch_policy": {
        "protected_branches": False, "custom_branch_policies": True}}]]
PY
for branch_policy in null '{"protected_branches":true,"custom_branch_policies":false}' '{"protected_branches":false,"custom_branch_policies":false}'; do
  BRANCH_POLICY="$branch_policy" python - <<'PY'
import json, os
state = json.load(open(os.environ["STATE"]))
state["environment"]["deployment_branch_policy"] = json.loads(os.environ["BRANCH_POLICY"])
state["policies"] = []
json.dump(state, open(os.environ["STATE"], "w"))
PY
  : >"$CALLS"
  "${scripts[0]}" owner/repo >"$tmp/disabled-dry-run"
  grep -q 'Configure task-chain environment' "$tmp/disabled-dry-run"
  grep -q 'Allow main to use task-chain' "$tmp/disabled-dry-run"
  grep -q 'Manual steps:' "$tmp/disabled-dry-run"
  python - <<'PY'
import json, os
calls = [json.loads(line) for line in open(os.environ["CALLS"])]
assert all(c[0] == "GET" and c[1] != "/environments/task-chain/deployment-branch-policies" for c in calls)
PY
  "${scripts[0]}" owner/repo --apply >"$tmp/disabled-apply"
  python - <<'PY'
import json, os
state = json.load(open(os.environ["STATE"]))
assert state["policies"] == [{"id": 1, "name": "main", "type": "branch"}]
PY
done
if "${scripts[0]}" owner/repo --wrong >/dev/null 2>&1; then
  echo "Invalid option accepted" >&2
  exit 1
fi

for script in "${scripts[@]}"; do
  for scenario in allowed all-workflows no-target excluded wrong-workflow disabled blocked inherited glob malformed; do
    SCENARIO="$scenario" python - <<'PY'
import json, os
state = json.load(open(os.environ["STATE"]))
scenario = os.environ["SCENARIO"]
policy = {"id": 1, "source_type": "Repository", "enforcement": "active",
          "conditions": {"workflow_path": {"include": [".github/workflows/task-chain-1-review.yml"], "exclude": []}},
          "rules": [{"type": "restrict_action_events", "parameters": {"allowed_events": ["pull_request_target"]}}]}
if scenario == "wrong-workflow":
    policy["conditions"]["workflow_path"]["include"] = [".github/workflows/task-chain-2-follow-ups.yml"]
elif scenario == "all-workflows":
    policy["conditions"]["workflow_path"]["include"] = ["~ALL"]
elif scenario == "no-target":
    policy["conditions"] = {}
elif scenario == "excluded":
    policy["conditions"]["workflow_path"]["exclude"] = [".github/workflows/task-chain-1-review.yml"]
elif scenario == "disabled":
    policy["enforcement"] = "disabled"
elif scenario == "inherited":
    policy["source_type"] = "Organization"
elif scenario == "glob":
    policy["conditions"]["workflow_path"]["exclude"] = [".github/workflows/*"]
elif scenario == "malformed":
    del policy["enforcement"]
state["actions_policies"] = [policy]
if scenario == "blocked":
    import copy
    blocked = copy.deepcopy(policy)
    blocked["id"] = 2
    blocked["rules"][0]["parameters"]["allowed_events"] = ["push"]
    state["actions_policies"].append(blocked)
json.dump(state, open(os.environ["STATE"], "w"))
PY
    : >"$CALLS"
    "$script" owner/repo >"$tmp/policy-output"
    case $scenario in
      allowed|all-workflows|no-target) grep -q 'Actions policy OK: pull_request_target allowed for task-chain-1-review.yml' "$tmp/policy-output" ;;
      inherited|glob) grep -q 'cannot confirm the Actions policy' "$tmp/policy-output" ;;
      malformed) grep -q 'API could not read the Actions policy' "$tmp/policy-output" ;;
      *) grep -q 'pull_request_target is not allowed for task-chain-1-review.yml' "$tmp/policy-output" ;;
    esac
    grep -q 'Public repositories only: Settings > Actions > Policies' "$tmp/policy-output"
    SCENARIO="$scenario" python - <<'PY'
import json, os
calls = [json.loads(line) for line in open(os.environ["CALLS"])]
assert all(c[0] == "GET" for c in calls)
details = [c[1] for c in calls if c[1].startswith("/actions/policies/")]
scenario = os.environ["SCENARIO"]
assert details == ([] if scenario in ("disabled", "inherited", "malformed") else
                   ["/actions/policies/1", "/actions/policies/2"] if scenario == "blocked" else
                   ["/actions/policies/1"])
PY
  done
  FAIL_ACTIONS_POLICY_READ=1 "$script" owner/repo >"$tmp/policy-error"
  grep -q "API could not read the Actions policy" "$tmp/policy-error"
  grep -q 'Public repositories only: Settings > Actions > Policies' "$tmp/policy-error"
  python - <<'PY'
import json, os
state = json.load(open(os.environ["STATE"]))
state["actions_policies"][0]["enforcement"] = "active"
json.dump(state, open(os.environ["STATE"], "w"))
PY
  FAIL_ACTIONS_POLICY_DETAIL=1 "$script" owner/repo >"$tmp/policy-detail-error"
  grep -q "API could not read the Actions policy" "$tmp/policy-detail-error"
done
python - <<'PY'
import json, os
state = json.load(open(os.environ["STATE"]))
state["repo"]["private"] = True
json.dump(state, open(os.environ["STATE"], "w"))
PY
: >"$CALLS"
"${scripts[0]}" owner/repo >"$tmp/private"
grep -q 'Actions policy check skipped: this repository is private' "$tmp/private"
python - <<'PY'
import json, os
assert all(json.loads(line)[1] != "/actions/policies" for line in open(os.environ["CALLS"]))
PY
echo "Repository setup tests passed (area: automation)"
