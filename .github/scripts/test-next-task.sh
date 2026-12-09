#!/usr/bin/env bash
set -euo pipefail

dir=$(cd "$(dirname "$0")" && pwd)
export FIXTURE="$dir/fixtures/next-task.json"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export CALLS="$tmp/calls"
export GH_TOKEN=placeholder GH_REPO=owner/repo ISSUE_NUMBER=21

gh() {
  local arg number='' cursor='' query='' endpoint=''
  for arg in "$@"; do
    case "$arg" in
      query=*) query=$arg ;;
      number=*) number=${arg#number=} ;;
      cursor=*) cursor=${arg#cursor=} ;;
      repos/*) endpoint=$arg ;;
    esac
  done
  case "$query" in
    *IssueParent*)
      jq --arg scenario "$SCENARIO" '{
        data: {repository: {issue: (.issue |
          if $scenario == "no_parent" then .parent = null
          elif $scenario == "not_feature" then .parent.issueType.name = "Bug"
          elif $scenario == "other_parent_repo" then .parent.repository.nameWithOwner = "other/repo"
          elif $scenario == "not_task" then .issueType.name = "Bug"
          elif $scenario == "not_completed" then .stateReason = "NOT_PLANNED"
          else . end)}}
      }' "$FIXTURE" ;;
    *SubIssuesPage*)
      jq --arg scenario "$SCENARIO" --arg cursor "$cursor" '{
        data: {repository: {issue: {subIssues: {
          nodes: ((if $scenario == "no_tasks" or $scenario == "already_commented" then .tasks[:2]
                   elif $cursor == "" then .tasks[:4] else .tasks[4:] end) |
                  if $scenario == "remote_task" then map(if .number == 25 then .repository.nameWithOwner = "other/repo" else . end) else . end),
          pageInfo: {hasNextPage: ($cursor == "" and $scenario != "no_tasks" and $scenario != "already_commented"), endCursor: "next"}
        }}}}
      }' "$FIXTURE" ;;
    *LabelsPage*)
      jq --arg number "$number" --arg cursor "$cursor" '{
        data: {repository: {issue: {labels: {
          nodes: .labels[$number][if $cursor == "" then 0 else 1 end],
          pageInfo: {hasNextPage: ($cursor == "" and (.labels[$number] | length) > 1), endCursor: "next"}
        }}}}
      }' "$FIXTURE" ;;
    *)
      case "$endpoint" in
        *'/assignees')
          printf 'assign %s ' "$endpoint" >>"$CALLS"
          cat >>"$CALLS" ;;
        *'/comments?per_page=100')
          jq --arg scenario "$SCENARIO" '[if $scenario == "already_commented" then [.reviewComment] else [] end]' "$FIXTURE" ;;
        *'/comments')
          printf 'comment %s %s\n' "$endpoint" "${*: -1}" >>"$CALLS" ;;
        *'issues?state=open'*)
          jq --arg scenario "$SCENARIO" '[if $scenario == "limit" then .assigned
            else [{}, {}, {"pull_request": {}}] end]' "$FIXTURE" ;;
        *) echo "Unexpected gh call: $*" >&2; return 1 ;;
      esac ;;
  esac
}
export -f gh

run() {
  export SCENARIO=$1 DRY_RUN=${2:-false} TASK_BASE_BRANCH=${3:-main}
  : >"$CALLS"
  bash "$dir/next-task.sh" >"$tmp/output"
}
contains() { grep -Fq -- "$2" "$1" || { echo "Missing '$2' in $1"; cat "$1"; exit 1; }; }
no_changes() { [[ ! -s "$CALLS" ]] || { echo "Unexpected mutation:"; cat "$CALLS"; exit 1; }; }

run next
contains "$CALLS" 'assign repos/owner/repo/issues/25/assignees'
contains "$CALLS" '"target_repo":"owner/repo"'
contains "$CALLS" '"base_branch":"main"'
contains "$CALLS" 'comment repos/owner/repo/issues/25/comments body=Started automatically after #21 was completed.'
[[ $(wc -l <"$CALLS") == 2 ]] || { echo "Unexpected writes:"; cat "$CALLS"; exit 1; }

run next true feature-branch
no_changes
contains "$tmp/output" 'Would assign #25 to Copilot (base branch: feature-branch).'
contains "$tmp/output" 'Would comment on #25: Started automatically after #21 was completed.'

run next false feature-branch
contains "$CALLS" '"base_branch":"feature-branch"'

run no_tasks
contains "$CALLS" 'comment repos/owner/repo/issues/10/comments body=All tasks done; feature ready for review'
run already_commented
no_changes
contains "$tmp/output" 'already has the review comment'

run no_tasks true
no_changes
contains "$tmp/output" 'Would comment on #10: All tasks done; feature ready for review'

run limit
contains "$CALLS" 'comment repos/owner/repo/issues/25/comments body=Waiting: Copilot already has 3 tasks'
[[ $(wc -l <"$CALLS") == 1 ]] || { echo "Unexpected writes:"; cat "$CALLS"; exit 1; }
run limit true
no_changes
contains "$tmp/output" 'Would comment on #25: Waiting: Copilot already has 3 tasks'

for scenario in no_parent not_feature not_completed; do
  run "$scenario"
  no_changes
done
for scenario in other_parent_repo not_task; do
  run "$scenario"
  no_changes
done
run remote_task
contains "$CALLS" 'comment repos/owner/repo/issues/10/comments body=All tasks done; feature ready for review'

workflow="$dir/../workflows/next-task.yml"
for condition in \
  "pull_request_target:" \
  "types: [edited]" \
  "startsWith(github.event.pull_request.head.ref, 'copilot/')" \
  "github.event.pull_request.head.repo.full_name == github.repository" \
  "startsWith(github.event.changes.title.from, '[WIP]')" \
  "!startsWith(github.event.pull_request.title, '[WIP]')"; do
  grep -Fq "$condition" "$workflow" || { echo "Missing finished-task condition: $condition"; exit 1; }
done
finished_task_matches() {
  jq -e '
    .event == "pull_request_target" and
    .action == "edited" and
    (.head_branch | startswith("copilot/")) and
    .head_repo == .repo and
    (.old_title | startswith("[WIP]")) and
    ((.new_title | startswith("[WIP]")) | not)
  ' <<<"$1" >/dev/null
}
finished_task_event='{"event":"pull_request_target","action":"edited","head_branch":"copilot/42","head_repo":"owner/repo","repo":"owner/repo","old_title":"[WIP] task","new_title":"task"}'
finished_task_matches "$finished_task_event" || { echo "Finished-task conditions rejected a matching event"; exit 1; }
for mutation in \
  '.event = "pull_request"' \
  '.action = "opened"' \
  '.head_branch = "feature/42"' \
  '.head_repo = "fork/repo"' \
  '.old_title = "task"' \
  '.new_title = "[WIP] task"'; do
  rejected_event=$(jq "$mutation" <<<"$finished_task_event")
  if finished_task_matches "$rejected_event"; then
    echo "Finished-task conditions accepted an event that should be rejected: $mutation"
    exit 1
  fi
done
echo "next-task fixture tests passed"
