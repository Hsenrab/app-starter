#!/usr/bin/env bash
set -euo pipefail

dir=$(cd "$(dirname "$0")" && pwd)
export FIXTURE="$dir/fixtures/next-task.json"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export CALLS="$tmp/calls"
export GH_TOKEN=placeholder GH_REPO=owner/repo ISSUE_NUMBER=21
export GH_READ_TOKEN=read-token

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
  if [[ ${TEST_KIND:-} == start-check ]]; then
    [[ $GH_TOKEN == placeholder ]] || { echo "Check startup used the wrong token" >&2; return 1; }
    if [[ "$endpoint" == 'repos/owner/repo/pulls/42/files?per_page=100' ]]; then
      if [[ "$SCENARIO" == files_error ]]; then return 1; fi
      case "$SCENARIO" in
        changed_workflow) echo '[[{"filename":".github/workflows/custom.yml"}]]' ;;
        changed_action) echo '[[{"filename":".github/actions/custom/action.yml"}]]' ;;
        renamed_workflow) echo '[[{"filename":"other/custom.yml","previous_filename":".github/workflows/custom.yml"}]]' ;;
        renamed_action) echo '[[{"filename":"other/action.yml","previous_filename":".github/actions/custom/action.yml"}]]' ;;
        renamed_clean) echo '[[{"filename":"other/example.py","previous_filename":"src/example.py"}]]' ;;
        *) echo '[[{"filename":"src/example.py"}]]' ;;
      esac
    elif [[ "$endpoint" == 'repos/owner/repo/pulls/42' ]]; then
      echo "head $*" >>"$CALLS"
      if [[ "$SCENARIO" == head_error ]]; then return 1; fi
      if [[ "$SCENARIO" == head_changed && $(grep -c '^head ' "$CALLS") == 2 ]]; then
        echo '{"head":{"sha":"1123456789012345678901234567890123456789","ref":"copilot/task","repo":{"full_name":"owner/repo"}}}'
      elif [[ " $* " == *' --jq .head.sha '* ]]; then
        echo 0123456789012345678901234567890123456789
      else
        echo '{"head":{"sha":"0123456789012345678901234567890123456789","ref":"copilot/task","repo":{"full_name":"owner/repo"}}}'
      fi
    elif [[ "$endpoint" == 'repos/owner/repo/git/commits/0123456789012345678901234567890123456789' ]]; then
      echo "tree $*" >>"$CALLS"
      if [[ "$SCENARIO" == tree_error ]]; then return 1; fi
      echo aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
    elif [[ "$endpoint" == 'repos/owner/repo/git/commits' ]]; then
      echo "commit $*" >>"$CALLS"
      if [[ "$SCENARIO" == commit_error ]]; then return 1; fi
      echo bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
    elif [[ "$endpoint" == 'repos/owner/repo/git/refs/heads/copilot/task' ]]; then
      echo "ref $*" >>"$CALLS"
      if [[ "$SCENARIO" == ref_error ]]; then return 1; fi
    elif [[ $1 == api && "$endpoint" == 'repos/owner/repo/issues/42/comments' ]]; then
      echo "comment $*" >>"$CALLS"
    else
      echo "Unexpected start-check call: $*" >&2
      return 1
    fi
    return
  fi
  if [[ ${TEST_KIND:-} == finished ]]; then
    if [[ $1 == pr && ( $2 == view || $2 == checks ) ]]; then
      [[ $GH_TOKEN == "$GH_READ_TOKEN" ]] || { echo "PR read used the wrong token" >&2; return 1; }
    else
      [[ $GH_TOKEN == placeholder ]] || { echo "PR write used the wrong token" >&2; return 1; }
    fi
    if [[ $1 == pr && $2 == view ]]; then
      if [[ "$SCENARIO" == existing_auto_merge ]]; then echo true; else echo false; fi
      return
    fi
    if [[ $1 == pr && $2 == checks ]]; then
      echo "checks $*" >>"$CALLS"
      if [[ " $* " == *' --watch '* ]]; then
        touch "$tmp/checks-finished"
        if [[ "$SCENARIO" == failed_checks ]]; then echo "check failed" >&2; return 1; fi
        if [[ "$SCENARIO" == watch_error ]]; then echo "watch permission denied" >&2; return 1; fi
        return
      fi
      if [[ "$SCENARIO" == checks_error ]]; then echo "checks permission denied" >&2; return 1; fi
      if [[ "$SCENARIO" == no_checks ]]; then echo '[]'; else echo '[{"name":"check"}]'; fi
      if [[ "$SCENARIO" == pending_checks ]]; then return 8; fi
      return
    fi
    if [[ $1 == pr && $2 == merge ]]; then
      echo "merge $*" >>"$CALLS"
      [[ "$SCENARIO" != merge_failed && "$SCENARIO" != stale_review ]]
      return
    fi
    if [[ $1 == api && $2 == graphql ]]; then
      if [[ "$SCENARIO" == closing_error ]]; then return 1; fi
      case "$SCENARIO" in
        closing_invalid) echo '[{"data":{"repository":{"pullRequest":null}}}]' ;;
        no_closing_issue) echo '[{"data":{"repository":{"pullRequest":{"closingIssuesReferences":{"nodes":[]}}}}}]' ;;
        second_page_issue) echo '[{"data":{"repository":{"pullRequest":{"closingIssuesReferences":{"nodes":[]}}}}},{"data":{"repository":{"pullRequest":{"closingIssuesReferences":{"nodes":[{"number":21,"repository":{"nameWithOwner":"owner/repo"}}]}}}}}]' ;;
        *) echo '[{"data":{"repository":{"pullRequest":{"closingIssuesReferences":{"nodes":[{"number":21,"repository":{"nameWithOwner":"owner/repo"}}],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}}}]' ;;
      esac
      return
    fi
    case "$endpoint" in
      'repos/owner/repo')
        if [[ "$SCENARIO" == setting_error ]]; then return 1; fi
        if [[ "$SCENARIO" == auto_merge_disabled ]]; then echo false; else echo true; fi ;;
      'repos/owner/repo/labels?per_page=100')
        if [[ "$SCENARIO" == create_label || "$SCENARIO" == create_label_error ]] ||
          [[ "$SCENARIO" == create_label_race && ! -e "$tmp/label-created" ]]; then
          echo '[[]]'
        else
          echo '[[{"name":"check-with-me"}]]'
        fi ;;
      'repos/owner/repo/labels')
        echo "create-label $*" >>"$CALLS"
        if [[ "$SCENARIO" == create_label_race || "$SCENARIO" == create_label_error ]]; then
          touch "$tmp/label-created"
          return 1
        fi ;;
      'repos/owner/repo/pulls/42') echo false ;;
      'repos/owner/repo/pulls/42/files?per_page=100')
        case "$SCENARIO" in
          files_error) return 1 ;;
          files_invalid) echo '{}' ;;
          became_empty) echo '[[],[]]' ;;
          *) echo '[[],[{"filename":"README.md"}]]' ;;
        esac ;;
      'repos/owner/repo/pulls/42/merge')
        echo "merge $*" >>"$CALLS"
        [[ "$SCENARIO" != merge_failed && "$SCENARIO" != stale_review ]] || return 1 ;;
      *'/requested_reviewers') echo request >>"$CALLS" ;;
      *'/reviews?per_page=100')
        if [[ -e "$tmp/review-requested" ]]; then
          jq -n --arg scenario "$SCENARIO" '[[{"id":1,"user":{"login":"copilot-pull-request-reviewer[bot]"}},
            {"id":2,"user":{"login":"copilot-pull-request-reviewer[bot]"},
             "commit_id": (if $scenario == "missing_commit" then null elif $scenario == "startup_success" then "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" else "0123456789012345678901234567890123456789" end),
             "body": (if $scenario == "overview_low" then "<img alt=\"Low severity\"> [finding](https://github.com/o/r/pull/42#discussion_r123)" else "" end)}]]' |
            jq --arg scenario "$SCENARIO" --argjson finished "$(test -e "$tmp/checks-finished" && echo true || echo false)" '
              if $finished and ($scenario | startswith("newer_")) then
                .[0] += [{"id":3,"user":{"login":"copilot-pull-request-reviewer[bot]"},
                  "commit_id":"0123456789012345678901234567890123456789",
                  "body": (if $scenario == "newer_overview_high" then "<img alt=\"High severity\"> [finding](https://github.com/o/r/pull/42#discussion_r456)" else "" end)}]
              else . end'
        else
          touch "$tmp/review-requested"
          echo '[[{"id":1,"user":{"login":"copilot-pull-request-reviewer[bot]"}}]]'
        fi ;;
      'repos/owner/repo/issues/21/labels?per_page=100')
        if [[ "$SCENARIO" == issue_label_error ]]; then return 1; fi
        if [[ "$SCENARIO" == issue_label || "$SCENARIO" == second_page_issue ]] || [[ "$SCENARIO" == late_issue_label && -e "$tmp/checks-finished" ]]; then
          echo '[[{"name":"check-with-me"}]]'
        else
          echo '[[]]'
        fi ;;
      'repos/owner/repo/issues/42/labels?per_page=100')
        case "$SCENARIO" in
          final_hold) echo '[[{"name":"review-fixed"},{"name":"hold"}]]' ;;
          final_*) echo '[[{"name":"review-fixed"}]]' ;;
          hold) echo '[[{"name":"hold"}]]' ;;
          pr_label|label_fix) echo '[[{"name":"check-with-me"}]]' ;;
          late_pr_label)
            if [[ -e "$tmp/checks-finished" ]]; then echo '[[{"name":"check-with-me"}]]'; else echo '[[]]'; fi ;;
          *) echo '[[]]' ;;
        esac ;;
      *'/reviews/2/comments?per_page=100')
        case "$SCENARIO" in
          high|final_high) echo '[[{"severity":"High"}]]' ;;
          medium|final_medium|label_fix) echo '[[{"severity":"Medium"}]]' ;;
          missing) echo '[[{}]]' ;;
          low) echo '[[{"severity":"Low"}]]' ;;
          overview_low) echo '[[{"id":123}]]' ;;
          mixed) echo '[[{"severity":"Low"},{"severity":"High"}]]' ;;
          *) echo '[[]]' ;;
        esac ;;
      *'/reviews/3/comments?per_page=100')
        case "$SCENARIO" in
          newer_high) echo '[[{"severity":"High"}]]' ;;
          newer_overview_high) echo '[[{"id":456}]]' ;;
          newer_clean) echo '[[]]' ;;
          newer_comments_error) return 1 ;;
          *) echo "Unexpected newer review: $SCENARIO" >&2; return 1 ;;
        esac ;;
      *'/labels') echo "label $*" >>"$CALLS" ;;
      *'/comments') echo "comment $*" >>"$CALLS" ;;
      *) echo "Unexpected finished-task call: $*" >&2; return 1 ;;
    esac
    return
  fi
  if [[ ${TEST_KIND:-} == followup ]]; then
    case "$endpoint" in
      'repos/owner/repo/commits/abc123/pulls?per_page=100') cat "$PULLS" ;;
      'repos/owner/repo/issues/42/comments?per_page=100') cat "$COMMENTS" ;;
      'repos/owner/repo/issues?state=open&per_page=100')
        echo '[[{"title":"Review follow-up: Existing"},{"title":"Review follow-up: PR only","pull_request":{}}]]' ;;
      'repos/owner/repo/labels?per_page=100') echo '[[]]' ;;
      'repos/owner/repo/labels'|'repos/owner/repo/issues')
        printf '%s ' "$endpoint" >>"$CALLS"
        cat >>"$CALLS"
        echo >>"$CALLS"
        echo '{}' ;;
      *) echo "Unexpected follow-up call: $*" >&2; return 1 ;;
    esac
    return
  fi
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
      if [[ "$SCENARIO" == epic* && "$number" != 10 ]]; then
        jq -n --arg number "$number" --arg scenario "$SCENARIO" --arg cursor "$cursor" '
          def task($n): {number:$n, state:"OPEN", issueType:{name:"Task"}, repository:{nameWithOwner:"owner/repo"}, assignees:{totalCount:0}};
          {data:{repository:{issue:{subIssues:{
            nodes: (if $number == "12" then (if $scenario == "epic_check_feature" then [task(57)] else [] end)
                    elif $number == "14" then [(task(50) | .state="CLOSED")]
                    elif $number == "16" and $cursor == "" then
                      [task(51), task(52), (task(53) | .assignees.totalCount=1), task(54)]
                    elif $number == "16" then (if $scenario == "epic_next_feature" or $scenario == "epic_fallback" then [] else [task(55)] end)
                    elif $scenario == "epic_fallback" then []
                    else [task(56)] end),
            pageInfo:{hasNextPage:($number == "16" and $cursor == ""), endCursor:"next"}
          }}}}}'
        return
      fi
      jq --arg scenario "$SCENARIO" --arg cursor "$cursor" '{
        data: {repository: {issue: {subIssues: {
          nodes: ((if $scenario == "epic_open_fallback" then .tasks[1:2]
                   elif ($scenario | startswith("epic")) or ($scenario | startswith("cross_feature_")) or $scenario == "no_tasks" or $scenario == "already_commented" or (["cross_no_tasks", "cross_filtered", "cross_limit"] | index($scenario)) then .tasks[:1]
                   elif $scenario == "all_blocked" then .tasks[2:4]
                   elif $scenario == "only_assigned" then .tasks[1:2]
                   elif $scenario == "only_held" then .tasks[2:4]
                   elif $scenario == "only_remote" then .tasks[4:5]
                   elif $cursor == "" then .tasks[:4] else .tasks[4:] end) |
                  if $scenario == "remote_task" or $scenario == "only_remote" then map(if .number == 25 then .repository.nameWithOwner = "other/repo" else . end) else . end),
          pageInfo: {hasNextPage: ($cursor == "" and ($scenario | startswith("epic") | not) and ($scenario | startswith("cross_feature_") | not) and (["no_tasks", "already_commented", "cross_no_tasks", "cross_filtered", "cross_limit", "all_blocked", "only_assigned", "only_held", "only_remote"] | index($scenario) | not)), endCursor: "next"}
        }}}}
      }' "$FIXTURE" ;;
    *FeatureParent*)
      case "$SCENARIO" in
        epic_remote_parent|epic_remote_fallback) echo '{"data":{"repository":{"issue":{"parent":{"number":1,"repository":{"nameWithOwner":"other/repo"},"issueType":{"name":"Epic"}}}}}}' ;;
        epic*) echo '{"data":{"repository":{"issue":{"parent":{"number":1,"repository":{"nameWithOwner":"owner/repo"},"issueType":{"name":"Epic"}}}}}}' ;;
        *) echo '{"data":{"repository":{"issue":{"parent":null}}}}' ;;
      esac ;;
    *EpicFeaturesPage*)
      jq -n --arg cursor "$cursor" --arg scenario "$SCENARIO" '
        def feature($n): {number:$n, state:"OPEN", issueType:{name:"Feature"}, repository:{nameWithOwner:"owner/repo"}};
        {data:{repository:{issue:{subIssues:{
          nodes: (if $cursor == "" then
                    [feature(9), (feature(10) | if $scenario == "epic_missing_current" then .number=99 else . end),
                     feature(11), feature(12), (feature(13) | .state="CLOSED")]
                  else [feature(14), (feature(15) | .repository.nameWithOwner="other/repo"), feature(16), feature(17)] end),
          pageInfo:{hasNextPage:($cursor == ""),endCursor:"next"}
        }}}}}' ;;
    *LabelsPage*)
      if [[ "$SCENARIO" == epic_label_error && "$number" == 11 ]]; then
        echo '{"data":{"repository":{"issue":{"labels":{"nodes":null,"pageInfo":{"hasNextPage":false}}}}}}'
        return
      fi
      jq --arg number "$number" --arg cursor "$cursor" --arg scenario "$SCENARIO" '{
        data: {repository: {issue: {labels: {
          nodes: (if $number == "60" and $scenario == "cross_feature_hold" then [{"name":"hold"}]
                  elif $number == "60" and $scenario == "cross_feature_check" then [{"name":"check-with-me"}]
                  elif $number == "11" and ($scenario | startswith("cross_")) then []
                  elif $number == "33" or $number == "51" or ($scenario | startswith("epic")) and $number == "11" then [{"name":"hold"}]
                  elif $number == "34" or $number == "52" then [{"name":"hold"}]
                  elif ($scenario | startswith("epic")) and $number == "12" then (if $cursor == "" then [] else [{"name":"check-with-me"}] end)
                  elif ($scenario | startswith("epic")) then []
                  elif ($number | tonumber) >= 30 or (["blocked_first", "all_blocked", "closed_blocker", "blocker_error"] | index($scenario)) then []
                  else .labels[$number][if $cursor == "" then 0 else 1 end] end),
          pageInfo: {hasNextPage: ($cursor == "" and ((($scenario | startswith("epic")) and $number == "12") or ((.labels[$number] | length) > 1 and (["blocked_first", "all_blocked", "closed_blocker", "blocker_error"] | index($scenario) | not)))), endCursor: "next"}
        }}}}
      }' "$FIXTURE" ;;
    *CandidateParent*)
      if [[ "$SCENARIO" == epic_fallback || "$SCENARIO" == epic_open_fallback || "$SCENARIO" == epic_priority ]]; then
        jq -n --arg number "$number" '{data:{repository:{issue:{parent:{
          number:(if $number == "30" then 11 else 9 end), state:"OPEN", issueType:{name:"Feature"},
          repository:{nameWithOwner:"owner/repo"},
          parent:{number:(if $number == "31" then 2 else 1 end), issueType:{name:"Epic"}, repository:{nameWithOwner:"owner/repo"}}
        }}}}}'
      elif [[ "$SCENARIO" == cross_feature_* || "$SCENARIO" == epic_remote_fallback ]]; then
        jq -n --arg scenario "$SCENARIO" '{data:{repository:{issue:{parent:{
          number:60, state:(if $scenario == "cross_feature_closed" then "CLOSED" else "OPEN" end),
          issueType:{name:"Feature"}, repository:{nameWithOwner:"owner/repo"},
          parent:(if $scenario == "cross_feature_epic" or $scenario == "cross_feature_remote" then
            {number:1, issueType:{name:"Epic"}, repository:{nameWithOwner:(if $scenario == "cross_feature_remote" then "other/repo" else "owner/repo" end)}}
            else null end)
        }}}}}'
      elif [[ "$number" == 39 ]]; then
        echo '{"data":{"repository":{"issue":{"parent":{"number":10,"repository":{"nameWithOwner":"owner/repo"}}}}}}'
      else
        echo '{"data":{"repository":{"issue":{"parent":{"number":11,"state":"OPEN","issueType":{"name":"Feature"},"repository":{"nameWithOwner":"owner/repo"},"parent":null}}}}}'
      fi ;;
    *)
      case "$endpoint" in
        *'/dependencies/blocked_by?per_page=100')
          if [[ "$SCENARIO" == blocker_error ]]; then return 1; fi
          if [[ "$SCENARIO" == all_blocked || ( "$SCENARIO" == blocked_first && "$endpoint" == *'/issues/23/'* ) || "$endpoint" == *'/issues/32/'* || "$endpoint" == *'/issues/54/'* ]]; then
            echo '[[{"state":"closed"}],[{"state":"open"}]]'
          elif [[ "$SCENARIO" == cross_* && "$endpoint" == *'/issues/30/'* ]]; then
            echo '[[{"state":"closed","number":21}],[{"state":"closed","number":20}]]'
          elif [[ "$SCENARIO" == closed_blocker ]]; then
            echo '[[{"state":"closed"}]]'
          else
            echo '[[]]'
          fi ;;
        *'/dependencies/blocking?per_page=100')
          if [[ "$SCENARIO" == blocking_error ]]; then return 1; fi
          if [[ "$SCENARIO" == epic_fallback || "$SCENARIO" == epic_open_fallback || "$SCENARIO" == epic_priority ]]; then
            jq -n '[[30, 31, 32, 40] | map({number:., state:"open", type:{name:"Task"}, assignees:[], repository_url:"https://api.github.com/repos/owner/repo"})]'
          elif [[ "$SCENARIO" == cross_feature_* ]]; then
            echo '[[{"number":30,"state":"open","type":{"name":"Task"},"assignees":[],"repository_url":"https://api.github.com/repos/owner/repo"}]]'
          elif [[ "$SCENARIO" == cross_* ]]; then
            jq -n --arg scenario "$SCENARIO" 'def task($n): {number:$n, state:"open", type:{name:"Task"}, assignees:[], repository_url:"https://api.github.com/repos/owner/repo"};
              [[task(40), task(32), task(33), task(34), (task(35) | .assignees=[{}]),
                (task(36) | .state="closed"), (task(37) | .type.name="Bug"),
                (task(38) | .repository_url="https://api.github.com/repos/other/repo"), task(39)],
               [(task(30), task(31)) | if $scenario == "cross_filtered" then .assignees=[{}] else . end]]'
          else
            echo '[[]]'
          fi ;;
        *'/assignees')
          printf 'assign %s ' "$endpoint" >>"$CALLS"
          cat >>"$CALLS" ;;
        *'/comments?per_page=100')
          jq --arg scenario "$SCENARIO" '[if $scenario == "already_commented" or $scenario == "epic_already_commented" then [.reviewComment] else [] end]' "$FIXTURE" ;;
        *'/comments')
          printf 'comment %s %s\n' "$endpoint" "${*: -1}" >>"$CALLS" ;;
        *'issues?state=open'*)
          jq --arg scenario "$SCENARIO" '[if (["limit", "cross_limit", "cross_next_limit", "epic_limit"] | index($scenario)) then [.assigned[], {}, {}]
            elif ($scenario | startswith("cross_")) then []
            else [{}, {}, {"pull_request": {}}] end]' "$FIXTURE" ;;
        *) echo "Unexpected gh call: $*" >&2; return 1 ;;
      esac ;;
  esac
}
export -f gh
sleep() {
  if [[ ${TEST_KIND:-} == start-check ]]; then
    echo "sleep $*" >>"$CALLS"
  else
    command sleep "$@"
  fi
}
export -f sleep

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

run blocked_first
contains "$CALLS" 'assign repos/owner/repo/issues/24/assignees'
run closed_blocker
contains "$CALLS" 'assign repos/owner/repo/issues/23/assignees'
run all_blocked
no_changes
contains "$tmp/output" 'Remaining tasks are blocked; waiting.'
for scenario in only_assigned only_held only_remote; do
  run "$scenario"
  no_changes
  contains "$tmp/output" 'Open tasks remain; waiting.'
done
if run blocker_error; then
  echo "Blocker lookup failure was accepted"; exit 1
fi
no_changes

run limit
contains "$CALLS" 'comment repos/owner/repo/issues/25/comments body=Waiting: Copilot already has 5 tasks'
[[ $(wc -l <"$CALLS") == 1 ]] || { echo "Unexpected writes:"; cat "$CALLS"; exit 1; }
run limit true
no_changes
contains "$tmp/output" 'Would comment on #25: Waiting: Copilot already has 5 tasks'

# area: task-chain
run cross_next
contains "$CALLS" 'assign repos/owner/repo/issues/25/assignees'
[[ $(wc -l <"$CALLS") == 2 ]] || { echo "Unexpected writes:"; cat "$CALLS"; exit 1; }

run cross_no_tasks
contains "$CALLS" 'comment repos/owner/repo/issues/10/comments body=All tasks done; feature ready for review'
contains "$CALLS" 'assign repos/owner/repo/issues/30/assignees'
contains "$CALLS" 'comment repos/owner/repo/issues/30/comments body=Started automatically after #21 was completed (it was blocking this task).'
[[ $(grep -c '^assign ' "$CALLS") == 1 ]] || { echo "Wrong assignment count"; exit 1; }
run cross_filtered
contains "$CALLS" 'assign repos/owner/repo/issues/40/assignees'
[[ $(grep -c '^assign ' "$CALLS") == 1 ]] || { echo "Wrong assignment count"; exit 1; }
for number in 30 31 32 33 34 35 36 37 38 39; do
  if grep -Fq "issues/$number/" "$CALLS"; then echo "Ineligible task #$number changed"; exit 1; fi
done
run cross_limit
contains "$CALLS" 'comment repos/owner/repo/issues/30/comments body=Waiting: Copilot already has 5 tasks'
[[ $(wc -l <"$CALLS") == 2 ]] || { echo "Unexpected writes:"; cat "$CALLS"; exit 1; }
run cross_next_limit
contains "$CALLS" 'comment repos/owner/repo/issues/25/comments body=Waiting: Copilot already has 5 tasks'
[[ $(wc -l <"$CALLS") == 1 ]] || { echo "Unexpected writes:"; cat "$CALLS"; exit 1; }
run cross_no_tasks true
no_changes
contains "$tmp/output" 'Would assign #30 to Copilot (base branch: main).'
if grep -Fq 'Would assign #31' "$tmp/output"; then echo "Started more than one task"; exit 1; fi

for scenario in cross_feature_closed cross_feature_hold cross_feature_epic cross_feature_remote epic_remote_fallback; do
  run "$scenario"
  [[ $(wc -l <"$CALLS") == 1 ]] || { echo "Ineligible fallback feature: $scenario"; cat "$CALLS"; exit 1; }
  contains "$CALLS" 'comment repos/owner/repo/issues/10/comments body=All tasks done; feature ready for review'
done
run cross_feature_check
contains "$CALLS" 'assign repos/owner/repo/issues/30/assignees'
run cross_feature_valid
contains "$CALLS" 'assign repos/owner/repo/issues/30/assignees'

# area: task-chain
run epic
contains "$CALLS" 'comment repos/owner/repo/issues/10/comments body=All tasks done; feature ready for review'
contains "$CALLS" 'assign repos/owner/repo/issues/55/assignees'
contains "$CALLS" 'comment repos/owner/repo/issues/55/comments body=Started automatically: next feature after #21 (feature #10) was finished.'
[[ $(wc -l <"$CALLS") == 3 ]] || { echo "Unexpected epic writes:"; cat "$CALLS"; exit 1; }
run epic_next_feature
contains "$CALLS" 'assign repos/owner/repo/issues/56/assignees'
run epic_check_feature
contains "$CALLS" 'assign repos/owner/repo/issues/57/assignees'
run epic_fallback
contains "$CALLS" 'assign repos/owner/repo/issues/40/assignees'
contains "$CALLS" 'comment repos/owner/repo/issues/40/comments body=Started automatically after #21 was completed (it was blocking this task).'
[[ $(wc -l <"$CALLS") == 3 ]] || { echo "Unexpected fallback writes"; cat "$CALLS"; exit 1; }
run epic_priority
contains "$CALLS" 'assign repos/owner/repo/issues/40/assignees'
[[ $(wc -l <"$CALLS") == 3 ]] || { echo "Unexpected priority writes"; cat "$CALLS"; exit 1; }
run epic_open_fallback
contains "$CALLS" 'assign repos/owner/repo/issues/40/assignees'
[[ $(wc -l <"$CALLS") == 2 ]] || { echo "Unexpected open-feature fallback writes"; cat "$CALLS"; exit 1; }
run epic_already_commented
contains "$CALLS" 'assign repos/owner/repo/issues/55/assignees'
[[ $(grep -c '^comment repos/owner/repo/issues/10/' "$CALLS" || true) == 0 ]]
run epic true
no_changes
contains "$tmp/output" 'Would assign #55 to Copilot'
for scenario in epic_missing_current epic_remote_parent; do
  run "$scenario"
  [[ $(wc -l <"$CALLS") == 1 ]] || { echo "Unexpected epic assignment"; cat "$CALLS"; exit 1; }
done
run epic_limit
contains "$CALLS" 'comment repos/owner/repo/issues/55/comments body=Waiting: Copilot already has 5 tasks'
if run epic_label_error 2>"$tmp/error"; then echo "Invalid feature labels were accepted"; exit 1; fi
contains "$tmp/error" 'Invalid labels'
[[ $(wc -l <"$CALLS") == 1 ]] || { echo "Assigned after invalid feature labels"; cat "$CALLS"; exit 1; }

export COPILOT_MAX_TASKS=2
run next
contains "$CALLS" 'comment repos/owner/repo/issues/25/comments body=Waiting: Copilot already has 2 tasks'
export COPILOT_MAX_TASKS=0003
run next
contains "$CALLS" 'assign repos/owner/repo/issues/25/assignees'
export COPILOT_MAX_TASKS=999999999999999999999999999999
run next
contains "$CALLS" 'assign repos/owner/repo/issues/25/assignees'
for value in 0 000 -1 1.5 abc; do
  export COPILOT_MAX_TASKS=$value
  if run next 2>"$tmp/error"; then echo "Invalid task limit accepted: $value"; exit 1; fi
  no_changes
  contains "$tmp/error" 'COPILOT_MAX_TASKS must be a whole number of at least 1'
done
unset COPILOT_MAX_TASKS

for scenario in no_parent not_feature not_completed; do
  run "$scenario"
  no_changes
done
for scenario in other_parent_repo not_task; do
  run "$scenario"
  no_changes
done
run remote_task
no_changes
contains "$tmp/output" 'Open tasks remain; waiting.'

review_workflow="$dir/../workflows/task-chain-1-review.yml"
followup_workflow="$dir/../workflows/task-chain-2-follow-ups.yml"
next_workflow="$dir/../workflows/task-chain-3-next-task.yml"
check_workflows=("$dir/../workflows/check.yml" "$dir/../../template/.github/workflows/check.yml")
for workflow in "${check_workflows[@]}"; do
  grep -q '^  workflow_dispatch:$' "$workflow" || { echo "Missing manual Check trigger in $workflow"; exit 1; }
  grep -q '^  check:$' <(sed -n '/^jobs:/,$p' "$workflow") || { echo "Missing check job in $workflow"; exit 1; }
done
for workflow in "$review_workflow" "$followup_workflow" "$next_workflow"; do
  [[ $(grep -c '^permissions: {}$' "$workflow") == 1 ]] || { echo "Missing empty workflow permissions"; exit 1; }
  if [[ "$workflow" != "$review_workflow" ]] && grep -q '^    permissions:' "$workflow"; then echo "Unexpected job permissions"; exit 1; fi
  if grep -q '^concurrency:' "$workflow"; then echo "Concurrency must not apply to the entire workflow"; exit 1; fi
  [[ $(grep -c '^  [a-z-]*:$' < <(sed -n '/^jobs:/,$p' "$workflow")) == 1 ]] || { echo "Expected one job in $workflow"; exit 1; }
done
diff -u <(printf '    permissions:\n      checks: read\n      pull-requests: read\n') <(sed -n '/^    permissions:/,+2p' "$review_workflow")
grep -Fxq "      GH_READ_TOKEN: \${{ github.token }}" "$review_workflow"
if grep -Fq 'actions/checkout' "$review_workflow"; then echo "Review job must not check out code"; exit 1; fi
[[ ! -e "$dir/../workflows/next-task.yml" ]] || { echo "Old workflow still exists"; exit 1; }
grep -Fxq "name: 'Task chain 1: review finished work'" "$review_workflow"
grep -Fxq "name: 'Task chain 2: create review follow-ups'" "$followup_workflow"
grep -Fxq "name: 'Task chain 3: start next task'" "$next_workflow"
grep -Fq 'github.event.pull_request.number' <(grep '^run-name:' "$review_workflow")
grep -Fq 'github.sha' <(grep '^run-name:' "$followup_workflow")
grep -Fq 'github.event.inputs.issue_number || github.event.issue.number' <(grep '^run-name:' "$next_workflow")
diff -u <(printf '  pull_request_target:\n    types: [edited]\n') <(sed -n '/^on:/,/^permissions:/p' "$review_workflow" | sed '1d;$d;/^$/d')
diff -u <(printf '  push:\n    branches: [main]\n') <(sed -n '/^on:/,/^permissions:/p' "$followup_workflow" | sed '1d;$d;/^$/d')
grep -A1 '^  issues:$' "$next_workflow" | grep -Fxq '    types: [closed]'
grep -q '^  workflow_dispatch:$' "$next_workflow"
grep -q '^      issue_number:$' "$next_workflow"
grep -q '^      dry_run:$' "$next_workflow"
grep -Fxq "      COPILOT_MAX_TASKS: \${{ vars.COPILOT_MAX_TASKS }}" "$next_workflow"
[[ $(grep -c '^  [a-z_]*:$' < <(sed -n '/^on:/,/^permissions:/p' "$next_workflow")) == 2 ]] || { echo "Unexpected next-task trigger"; exit 1; }
sed -n '/^  next-task:/,$p' "$next_workflow" >"$tmp/next-task-job.yml"
for condition in \
  "      (github.event_name == 'workflow_dispatch' && github.ref == 'refs/heads/main') ||" \
  "      (github.event_name == 'issues' && github.event.issue.state_reason == 'completed')" \
  "    concurrency:" \
  "      group: next-task" \
  "      cancel-in-progress: false" \
  "      queue: max"; do
  grep -Fxq "$condition" "$tmp/next-task-job.yml" || { echo "Missing next-task condition: $condition"; exit 1; }
done
for condition in \
  "pull_request_target:" \
  "types: [edited]" \
  "startsWith(github.event.pull_request.head.ref, 'copilot/')" \
  "github.event.pull_request.head.repo.full_name == github.repository" \
  "startsWith(github.event.changes.title.from, '[WIP]')" \
  "!startsWith(github.event.pull_request.title, '[WIP]')"; do
  grep -Fq "$condition" "$review_workflow" || { echo "Missing finished-task condition: $condition"; exit 1; }
done
for condition in \
  '    concurrency:' \
  '      group: finished-task-${{ github.repository }}-${{ github.event.pull_request.number }}' \
  '      cancel-in-progress: true'; do
  grep -Fxq "$condition" "$review_workflow" || { echo "Missing review concurrency: $condition"; exit 1; }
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

extract_step() {
  awk -v step="$2" '
    $0 ~ "- name: " step { found = 1; next }
    found && /^        run: \|$/ { in_run = 1; next }
    in_run && /^          / { print substr($0, 11); next }
    in_run && /^$/ { print ""; next }
    in_run { exit }
  ' "$1" >"$3"
}
extract_step "$review_workflow" "Start Check unless workflows changed" "$tmp/start-check.sh"
extract_step "$review_workflow" "Mark ready, request review, and process review comments" "$tmp/finished.sh"
extract_step "$followup_workflow" "Create review follow-up issues" "$tmp/followup.sh"
export tmp PR_NUMBER=42 TEST_KIND=finished
export TEST_KIND=start-check
# area: checks
for scenario in clean renamed_clean changed_workflow changed_action renamed_workflow renamed_action head_error head_changed files_error tree_error commit_error ref_error; do
  export SCENARIO=$scenario
  : >"$CALLS"
  bash "$tmp/start-check.sh" >"$tmp/output" 2>&1
  if [[ "$scenario" == clean || "$scenario" == renamed_clean ]]; then
    contains "$CALLS" 'tree api repos/owner/repo/git/commits/0123456789012345678901234567890123456789 --jq .tree.sha'
    contains "$CALLS" 'commit api --method POST repos/owner/repo/git/commits -f message=Run Check (task chain) -f tree=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa -f parents[]=0123456789012345678901234567890123456789 --jq .sha'
    contains "$CALLS" 'ref api --method PATCH repos/owner/repo/git/refs/heads/copilot/task -f sha=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb -F force=false'
    if grep -q '^comment ' "$CALLS"; then echo "Commented for a pull request without workflow changes"; exit 1; fi
  elif [[ "$scenario" == changed_* || "$scenario" == renamed_workflow || "$scenario" == renamed_action ]]; then
    contains "$CALLS" 'body=This pull request changes workflows, so Check was not started automatically. Please review the changes and approve the run by hand.'
    if grep -qE '^(tree|commit|ref) ' "$CALLS"; then echo "Started Check despite workflow changes"; exit 1; fi
  else
    contains "$CALLS" "body=Couldn't start Check automatically; please click Approve and run workflows."
    [[ $(grep -c '^comment ' "$CALLS") == 1 ]] || { echo "Expected one fallback comment"; exit 1; }
    if [[ "$scenario" == head_changed ]] && grep -qE '^(tree|commit|ref) ' "$CALLS"; then
      echo "Started Check after the head changed"; exit 1
    elif [[ "$scenario" == ref_error ]]; then
      contains "$CALLS" 'ref api --method PATCH repos/owner/repo/git/refs/heads/copilot/task -f sha=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb -F force=false'
    fi
  fi
  if grep -q '/approve' "$CALLS"; then echo "Unexpected approval call"; exit 1; fi
done
for scenario in clean ref_error; do
  export TEST_KIND=start-check SCENARIO=$scenario
  : >"$CALLS"
  rm -f "$tmp/review-requested" "$tmp/checks-finished"
  bash "$tmp/start-check.sh"
  export TEST_KIND=finished
  if [[ "$scenario" == clean ]]; then export SCENARIO=startup_success; else export SCENARIO=empty; fi
  bash "$tmp/finished.sh" >"$tmp/output" 2>&1
  if [[ "$scenario" == clean ]]; then
    [[ $(grep -n '^ref ' "$CALLS" | cut -d: -f1) -lt $(grep -n '^request$' "$CALLS" | cut -d: -f1) ]]
    contains "$CALLS" 'merge api --method PUT repos/owner/repo/pulls/42/merge -f sha=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb -f merge_method=merge'
  else
    contains "$CALLS" "body=Couldn't start Check automatically; please click Approve and run workflows."
    contains "$CALLS" request
  fi
done
export TEST_KIND=finished
# area: checks
for scenario in high medium missing mixed low overview_low empty final_high final_medium final_empty hold final_hold pending_checks failed_checks checks_error watch_error no_checks merge_failed auto_merge_disabled setting_error missing_commit stale_review existing_auto_merge newer_high newer_overview_high newer_clean newer_comments_error pr_label issue_label second_page_issue late_pr_label late_issue_label label_fix create_label create_label_race create_label_error no_closing_issue closing_error closing_invalid issue_label_error became_empty files_error files_invalid; do
  export SCENARIO=$scenario
  : >"$CALLS"
  rm -f "$tmp/review-requested" "$tmp/checks-finished" "$tmp/label-created"
  if [[ "$scenario" == newer_comments_error || "$scenario" == closing_error || "$scenario" == closing_invalid || "$scenario" == issue_label_error || "$scenario" == create_label_error || "$scenario" == files_error || "$scenario" == files_invalid ]]; then
    if bash "$tmp/finished.sh" >"$tmp/output" 2>&1; then
      echo "Review comments failure was accepted"; exit 1
    fi
    if grep -q '^merge ' "$CALLS"; then echo "Merged without refreshed review comments"; exit 1; fi
    continue
  fi
  bash "$tmp/finished.sh" >"$tmp/output" 2>&1 || { cat "$tmp/output"; exit 1; }
  contains "$CALLS" request
  if [[ "$scenario" == became_empty ]]; then
    contains "$CALLS" 'body=Left for Hannah: this pull request changes no files.'
    if grep -q '^merge ' "$CALLS"; then echo "Merged an empty pull request"; exit 1; fi
  elif [[ "$scenario" == high || "$scenario" == medium || "$scenario" == missing || "$scenario" == mixed || "$scenario" == label_fix ]]; then
    contains "$CALLS" 'labels[]=review-fixed'
    contains "$CALLS" "body=@copilot Please fix the Copilot code review comments using the rules in .github/instructions/shared-review-fixes.instructions.md, and include the 'Review comments not fixed' table in your reply comment."
    [[ $(wc -l <"$CALLS") == 3 ]] || { echo "Unexpected finished-task calls:"; cat "$CALLS"; exit 1; }
  elif [[ "$scenario" == pr_label || "$scenario" == issue_label || "$scenario" == second_page_issue || "$scenario" == late_pr_label || "$scenario" == late_issue_label ]]; then
    contains "$CALLS" 'body=Left for Hannah to try and merge: this task is marked check-with-me.'
    [[ $(grep -c '^comment ' "$CALLS") == 1 ]] || { echo "Expected one comment"; exit 1; }
    if grep -q '^merge ' "$CALLS"; then echo "Merged despite check-with-me"; exit 1; fi
    if [[ "$scenario" == late_* ]]; then
      contains "$CALLS" 'checks pr checks 42 --repo owner/repo --required --watch'
    elif grep -q '^checks ' "$CALLS"; then
      echo "Waited for checks despite check-with-me"; exit 1
    fi
  elif [[ "$scenario" == final_high ]]; then
    contains "$CALLS" 'body=Left for Hannah: a High review comment is still open.'
    [[ $(wc -l <"$CALLS") == 2 ]] || { echo "Unexpected finished-task calls:"; cat "$CALLS"; exit 1; }
  elif [[ "$scenario" == newer_high || "$scenario" == newer_overview_high ]]; then
    contains "$CALLS" 'checks pr checks 42 --repo owner/repo --required --watch'
    contains "$CALLS" 'body=Left for Hannah: a High review comment is still open.'
    if grep -q '^merge ' "$CALLS"; then echo "Merged despite a newer High review"; exit 1; fi
  elif [[ "$scenario" == hold || "$scenario" == final_hold ]]; then
    [[ $(wc -l <"$CALLS") == 1 ]] || { echo "Unexpected finished-task calls:"; cat "$CALLS"; exit 1; }
  elif [[ "$scenario" == failed_checks || "$scenario" == checks_error || "$scenario" == watch_error ]]; then
    case "$scenario" in
      failed_checks) reason='check failed' ;;
      checks_error) reason='checks permission denied' ;;
      watch_error) reason='watch permission denied' ;;
    esac
    contains "$tmp/output" "$reason"
    contains "$CALLS" "body=Could not merge the reviewed commit; gh pr checks failed: $reason"
    if grep -q '^merge ' "$CALLS"; then echo "Merged after checks failed"; exit 1; fi
  elif [[ "$scenario" == no_checks || "$scenario" == merge_failed || "$scenario" == auto_merge_disabled || "$scenario" == setting_error || "$scenario" == missing_commit || "$scenario" == stale_review ]]; then
    contains "$CALLS" 'body=Could not merge the reviewed commit; check the repository setting, required checks, and pull request head.'
    if [[ "$scenario" == no_checks || "$scenario" == failed_checks || "$scenario" == auto_merge_disabled || "$scenario" == setting_error || "$scenario" == missing_commit ]] && grep -q '^merge ' "$CALLS"; then
      echo "Merged without a required safeguard"; exit 1
    fi
    if [[ "$scenario" == stale_review ]]; then
      contains "$CALLS" 'merge api --method PUT repos/owner/repo/pulls/42/merge -f sha=0123456789012345678901234567890123456789 -f merge_method=merge'
    fi
  else
    contains "$CALLS" 'checks pr checks 42 --repo owner/repo --required --json name'
    contains "$CALLS" 'checks pr checks 42 --repo owner/repo --required --watch'
    contains "$CALLS" 'merge api --method PUT repos/owner/repo/pulls/42/merge -f sha=0123456789012345678901234567890123456789 -f merge_method=merge'
    if [[ "$scenario" == create_label || "$scenario" == create_label_race ]]; then
      contains "$CALLS" 'create-label api --method POST repos/owner/repo/labels -f name=check-with-me -f color=ededed'
      [[ $(wc -l <"$CALLS") == 5 ]] || { echo "Unexpected finished-task calls:"; cat "$CALLS"; exit 1; }
    elif [[ "$scenario" == existing_auto_merge ]]; then
      contains "$CALLS" 'merge pr merge 42 --repo owner/repo --disable-auto'
      [[ $(wc -l <"$CALLS") == 5 ]] || { echo "Unexpected finished-task calls:"; cat "$CALLS"; exit 1; }
    else
      [[ $(wc -l <"$CALLS") == 4 ]] || { echo "Unexpected finished-task calls:"; cat "$CALLS"; exit 1; }
    fi
  fi
done

sed -n '/^  review-follow-ups:/,$p' "$followup_workflow" >"$tmp/followup-job.yml"
for condition in \
  "github.event_name == 'push' && github.ref == 'refs/heads/main'"; do
  grep -Fq "$condition" "$tmp/followup-job.yml" || { echo "Missing follow-up condition: $condition"; exit 1; }
done
grep -A1 '^  push:$' "$followup_workflow" | grep -Fxq '    branches: [main]' || { echo "Missing main push trigger"; exit 1; }
if grep -Fq 'actions/checkout' "$tmp/followup-job.yml"; then echo "Follow-up job must not check out code"; exit 1; fi
mkdir "$tmp/bin"
cat >"$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
gh "$@"
EOF
chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH" TEST_KIND=followup GITHUB_SHA=abc123 PULLS="$tmp/pulls.json" COMMENTS="$tmp/comments.json"
echo '[[]]' >"$COMMENTS"
write_pull() {
  jq -n --arg body "$1" '[[{number:42, body:$body, merged_at:"2026-01-01",
    merge_commit_sha:"abc123", base:{ref:"main"}, head:{ref:"copilot/42", repo:{full_name:"owner/repo"}}}]]' >"$PULLS"
}
write_pull "No follow-ups"
for mutation in \
  '[]' \
  'map(map(.merged_at = null))' \
  'map(map(.head.ref = "feature/42"))' \
  'map(map(.head.repo.full_name = "fork/repo"))' \
  'map(map(.head.repo = null))' \
  'map(map(.merge_commit_sha = "other"))' \
  'map(map(.base.ref = "other"))'; do
  jq "$mutation" "$PULLS" >"$tmp/rejected.json"
  mv "$tmp/rejected.json" "$PULLS"
  : >"$CALLS"
  bash "$tmp/followup.sh" >"$tmp/output"
  no_changes
  contains "$tmp/output" 'No matching merged Copilot pull request'
  write_pull "No follow-ups"
done
body='### Review comments not fixed
| Severity | File and line | Comment (one line) | Reason | Follow-up |
|---|---|---|---|---|
| Low | a:1 | Skip | Style | no |
| High | a:2 | Existing | Out of scope | yes |
| High | a:3 | New \| high | Needs a decision | yes |
| Medium | b:4 | PR only | Too big for the benefit | yes |
| Medium | b:5 | Fourth | Out of scope | yes |
### Other
| High | x:1 | Outside | Out of scope | yes |'
write_pull "$body"
jq '[[.[0][0] | .head.ref = "feature/42"], .[0]]' "$PULLS" >"$tmp/pages.json"
mv "$tmp/pages.json" "$PULLS"
: >"$CALLS"
bash "$tmp/followup.sh"
contains "$CALLS" '"name":"from-review"'
contains "$CALLS" '"name":"high"'
contains "$CALLS" '"title":"Review follow-up: New | high"'
contains "$CALLS" '"title":"Review follow-up: PR only"'
contains "$CALLS" 'Severity: High\n\nFile and line: a:3\n\nComment: New | high\n\nReason: Needs a decision\n\nPull request: https://github.com/owner/repo/pull/42'
contains "$CALLS" '"labels":["from-review","high"]'
contains "$CALLS" '"labels":["from-review"]'
[[ $(grep -c '^repos/owner/repo/issues ' "$CALLS") == 2 ]] || { echo "Unexpected follow-up issues:"; cat "$CALLS"; exit 1; }
if grep -Fq 'Review follow-up: Fourth' "$CALLS"; then echo "Exceeded follow-up limit"; exit 1; fi
long_comment=$(printf '%0239d' 0)
body="### Review comments not fixed
| Severity | File and line | Comment (one line) | Reason | Follow-up |
|---|---|---|---|---|
| Medium | a:1 | $long_comment | Deferred | yes |
| Medium | a:2 | Later | Deferred | yes |"
write_pull "$body"
: >"$CALLS"
bash "$tmp/followup.sh"
jq -e --arg comment "$long_comment" '
  .title == (("Review follow-up: " + $comment)[:256]) and
  (.title | length) == 256 and
  (.body | contains("Comment: " + $comment))
' < <(sed -n 's|^repos/owner/repo/issues ||p' "$CALLS" | head -n 1) >/dev/null
contains "$CALLS" '"title":"Review follow-up: Later"'
body='### REVIEW COMMENTS NOT FIXED ###
| Severity | File and line | Comment (one line) | Reason | Follow-up |
|---|---|---|---|---|
| HIGH | a:1 | Duplicate | Out of scope | YES |
| Medium | a:2 | Duplicate | Out of scope | yes |
End of table
| High | a:3 | Outside | Out of scope | yes |'
write_pull "$body"
: >"$CALLS"
bash "$tmp/followup.sh"
[[ $(grep -c '^repos/owner/repo/issues ' "$CALLS") == 1 ]] || { echo "Expected one deduplicated follow-up:"; cat "$CALLS"; exit 1; }
contains "$CALLS" '"labels":["from-review","high"]'
reply='### Review comments not fixed
| Severity | File and line | Comment (one line) | Reason | Follow-up |
|---|---|---|---|---|
| Medium | c:1 | Reply | Out of scope | yes |
| High | c:2 | Duplicate | Out of scope | yes |'
jq -n --arg reply "$reply" '[[{id:1, created_at:"2026-01-01",
  user:{id:198982749, login:"Copilot"}, body:$reply}]]' >"$COMMENTS"
write_pull "No follow-ups"
: >"$CALLS"
bash "$tmp/followup.sh"
contains "$CALLS" '"title":"Review follow-up: Reply"'
contains "$CALLS" '"title":"Review follow-up: Duplicate"'

write_pull "${body//Duplicate/Stale description}"
old_reply=${reply//Reply/Old reply}
untrusted_reply=${reply//Reply/Untrusted reply}
jq -n --arg old "$old_reply" --arg reply "$reply" --arg untrusted "$untrusted_reply" '
  [[{id:1, created_at:"2026-01-01", user:{id:198982749, login:"Copilot"}, body:$old}],
   [{id:2, created_at:"2026-01-02", user:{login:"OWNER"}, body:$reply},
    {id:3, created_at:"2026-01-03", user:{id:999, login:"Copilot"}, body:$untrusted},
    {id:4, created_at:"2026-01-04", user:{id:198982749, login:"Copilot"}, body:"No table"},
    {id:5, created_at:"2026-01-05", user:{id:198982749, login:"Copilot"}, body:"### Review comments not fixed\nNot a table"}]]
' >"$COMMENTS"
: >"$CALLS"
bash "$tmp/followup.sh"
contains "$CALLS" '"title":"Review follow-up: Reply"'
contains "$CALLS" '"title":"Review follow-up: Duplicate"'
[[ $(grep -c '^repos/owner/repo/issues ' "$CALLS") == 2 ]] || { echo "Wrong reply or duplicate follow-ups:"; cat "$CALLS"; exit 1; }
if grep -Eq 'Old reply|Untrusted reply|Stale description' "$CALLS"; then echo "Used the wrong reply"; exit 1; fi

jq -n --arg reply "$reply" '
  [[{id:1, created_at:"2026-01-01", user:{id:198982749, login:"Copilot"}, body:$reply},
    {id:2, created_at:"2026-01-02", user:{login:"copilot-swe-agent[bot]"},
     body:"### Review comments not fixed\n| Severity | File and line | Comment (one line) | Reason | Follow-up |\n|---|---|---|---|---|"}]]
' >"$COMMENTS"
write_pull "$body"
: >"$CALLS"
bash "$tmp/followup.sh"
no_changes
jq -n --arg reply "${reply//| yes |/| no |}" '[[{id:1, created_at:"2026-01-01",
  user:{id:198982749}, body:$reply}]]' >"$COMMENTS"
: >"$CALLS"
bash "$tmp/followup.sh"
no_changes
write_pull "No follow-ups"
jq -n --arg reply "$reply" '[[{id:1, created_at:"2026-01-01",
  user:{login:"stranger"}, body:$reply}]]' >"$COMMENTS"
: >"$CALLS"
bash "$tmp/followup.sh"
no_changes
jq -n --arg reply "$reply" '
  [[range(3) | {id:., created_at:"2026-01-01", user:{login:"stranger"}, body:("x" * 50000)}] +
   [{id:4, created_at:"2026-01-02", user:{id:198982749}, body:$reply}]]
' >"$COMMENTS"
: >"$CALLS"
bash "$tmp/followup.sh"
contains "$CALLS" '"title":"Review follow-up: Reply"'
echo '[[]]' >"$COMMENTS"
body='### Review comments not fixed
| Severity | File and line | Comment (one line) | Reason | Follow-up |
|--|---|---|---|---|
| High | a:1 | Invalid table | Out of scope | yes |'
write_pull "$body"
: >"$CALLS"
bash "$tmp/followup.sh"
no_changes
write_pull "No follow-ups"
: >"$CALLS"
bash "$tmp/followup.sh"
no_changes
echo "next-task fixture tests passed"
