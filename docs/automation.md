# Task-chain automation

When a Task is closed as completed, the workflow looks at its parent Feature's
sub-issues in order and starts the first open, unassigned Task without `hold`
or `waiting-for-me`. It waits if Copilot already has five open tasks in this
repository by default. Set the repository variable `COPILOT_MAX_TASKS` to a
whole number of at least 1 to change that limit; an invalid value stops the
chain. It only advances local Task and Feature issues. Next-task jobs are
queued without blocking pull request review jobs, so each completed Task
closure is processed. Once no open Task sub-issues remain, it comments on
the Feature once. If no directly unblocked task can start, it then looks at
later Features in the same Epic's sub-issue order, skipping closed Features and
those labelled `hold` or `check-with-me`. It starts the first eligible Task in
the first Feature where one can start.
The assignment uses `main` by default; set the repository variable
`TASK_BASE_BRANCH` to use another base branch.

Tasks can use GitHub's **Blocked by** relationships to name prerequisites. The
chain skips a task while any blocker is open; closed blockers do not prevent
assignment. If no task in the same Feature can start, the chain starts the
first eligible local Task directly unblocked by the completed Task, in issue
number order. Its Feature must be open and have neither `hold` nor
`check-with-me`. The blocker fallback stays within the current Epic, or between
Features with no parent when the current Feature has no parent.
It starts at most one task per completion, subject to the configured limit.
If open tasks remain but none can start, it waits without
posting the completion comment. Closing a blocker in another repository does
not itself trigger this repository's chain.

When a Copilot-created pull request is renamed from `[WIP]`, the `finished-task`
job marks a draft ready for review, requests a Copilot review, and waits up to
20 minutes for it. If the review has a High or Medium comment and the pull
request does not already have the `review-fixed` label, the job adds that label
and asks Copilot to apply the shared review-fix rules. A comment without a
severity is treated as Medium; Low-only reviews do not trigger a fix round.
The label prevents a follow-up review from reopening the task; remove it only
when another review cycle should be requested.

Before starting Check or requesting a review, the job checks the pull request's
changed files and comments "Left for Hannah: this pull request changes no
files." before stopping when none are found, disabling any existing auto-merge.
It checks again before merging; the pull request diff excludes the task chain's
same-tree Check commit.

Before each review, the job starts Check by pushing an empty commit with the
same tree as the current head using Hannah's token. GitHub holds runs for
Copilot's commits and refuses API approval for them. If the pull request changes
workflows or actions, the job pushes nothing and asks Hannah to review and
approve them by hand. If starting Check fails, it comments: "Couldn't start
Check automatically; please click Approve and run workflows." The review continues.

After a review requiring no fix round, or the review after a fix round, the job
waits for required checks and merges with a merge commit if the latest review
has no High comments and the pull request has no `hold` label. The merge only
succeeds if the head still matches the reviewed commit; a later push cannot
inherit permission to merge. A remaining High comment is left for Hannah in a
pull request comment. If merging fails or no required checks are reported, the
job comments instead of failing. Require the `check` job on `main` for this to
work. The job does not use GitHub's auto-merge; **Allow auto-merge** is only the
on/off switch for the job's own merge. After a failed check or a new push, start
a new review run by adding `[WIP] ` to the start of the pull request title and
saving, then removing it and saving again.
After checks finish, the job refreshes the latest completed Copilot review and
its comments and reapplies the High gate. A new review job for the same pull
request cancels the older job, so overlapping runs cannot use an earlier review
to bypass the newer run.

Dependabot pull requests are not Copilot tasks, so the task chain does not
review or merge them. Hannah merges them once `check` passes; Dependabot keeps
pinned action SHAs current. Generated apps allow Dependabot changes to
`requirements/shared.txt` and `.github/workflows/*` through the starter-owned
file check; other starter-owned changes remain blocked.

Before deploying this change, disable auto-merge on task pull requests that
already have it enabled. The job also disables any existing auto-merge before
requesting a review.

On a push to `main`, the `review-follow-ups` job finds the pull request merged
by that commit. After fixing review comments, Copilot puts the
`Review comments not fixed` table in its reply comment, even if it is empty.
For a same-repository Copilot pull request, the job reads the latest comment
with a valid table from Copilot or the repository owner, falling back to the
pull request description if there is none. Other commenters are ignored. It considers
at most the first three distinct rows marked `yes` in the `Follow-up` column
and creates an unassigned issue for each, unless an open issue
already has the same title.
Titles are limited to 256 characters; the full comment is included in the issue
body.
Each issue has the `from-review` label, and High-severity issues also have
`high`; missing labels are created automatically. These issues are not added to
the task chain. The expected table columns are `Severity`, `File and line`,
`Comment (one line)`, `Reason`, and `Follow-up`, as specified in
`.github/instructions/shared-review-fixes.instructions.md`.

## One-time setup and renewal

Run `bash scripts/setup-repo.sh OWNER/REPO` to preview the changes, then run
`bash scripts/setup-repo.sh OWNER/REPO --apply` and follow the printed manual steps.
The authenticated `gh` account needs permission to administer the repository.
The public-repository policy check also needs `jq` installed.

The fine-grained token "copilot task chain" has a 90-day expiry and repository
permissions: Metadata read-only; Actions, Contents, Issues, and Pull requests
read and write. Fine-grained tokens cannot read check results, so the workflow
uses its built-in token for checks. Before expiry, create a replacement token
with the same repository access and permissions, update the environment secret,
and revoke the old token.

To keep a task from being started, add the `hold` label to it. Add `hold` or
`check-with-me` to a Feature to prevent the chain starting its tasks when
advancing through its Epic. Remove the label
when it is ready; another completed task or a manually dispatched run is needed
to trigger the chain again. To leave a finished task for Hannah to try and
merge, add `check-with-me` to its issue or pull request; the chain still
reviews it and requests any fix round.

## Task chain doesn't react

Look in Actions for a **Startup failure** on **Task chain 1: review**. For a
public repository, check **Settings > Actions > Policies** and allow
`pull_request_target` for `.github/workflows/task-chain-1-review.yml`. Check
inherited policies too; setup cannot confirm every workflow pattern or parent policy.

## Test before enabling

In Actions → Task chain 3: start next task → Run workflow, select the `main` branch (manual
runs on other branches skip the next-task job), enter the number of a task
already closed as completed with a Feature parent, and leave **dry_run**
checked. Inspect the run log for the proposed
assignment or comment. Dry runs make no changes. Uncheck **dry_run** only when
you intend to apply the result.
