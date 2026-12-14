# Task-chain automation

When a Task is closed as completed, the workflow looks at its parent Feature's
sub-issues in order and starts the first open, unassigned Task without `hold`
or `waiting-for-me`. It waits if Copilot already has three open issues in this
repository. It only advances local Task and Feature issues. Next-task jobs are
queued without blocking pull request review jobs, so each completed Task
closure is processed. If no eligible task remains, it comments on the Feature
once.
The assignment uses `main` by default; set the repository variable
`TASK_BASE_BRANCH` to use another base branch.

When a Copilot-created pull request is renamed from `[WIP]`, the `finished-task`
job marks a draft ready for review, requests a Copilot review, and waits up to
20 minutes for it. If the review has a High or Medium comment and the pull
request does not already have the `review-fixed` label, the job adds that label
and asks Copilot to apply the shared review-fix rules. A comment without a
severity is treated as Medium; Low-only reviews do not trigger a fix round.
The label prevents a follow-up review from reopening the task; remove it only
when another review cycle should be requested.

Before each review, the job approves held Check runs for the pull request's
current head. If the pull request changes workflows or actions, it instead
asks Hannah to review and approve them by hand. If no held Check run appears
within two minutes or approval fails, it comments: "Couldn't approve the Check
run automatically; please click Approve and run workflows." The review continues.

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

Before deploying this change, disable auto-merge on task pull requests that
already have it enabled. The job also disables any existing auto-merge before
requesting a review.

On a push to `main`, the `review-follow-ups` job finds the pull request merged
by that commit. For a same-repository Copilot pull request, it reads the
`Review comments not fixed` table in its description. It considers
at most the first three rows marked `yes` in the `Follow-up` column and creates
an unassigned issue for each, unless an open issue already has the same title.
Titles are limited to 256 characters; the full comment is included in the issue
body.
Each issue has the `from-review` label, and High-severity issues also have
`high`; missing labels are created automatically. These issues are not added to
the task chain. The expected table columns are `Severity`, `File and line`,
`Comment (one line)`, `Reason`, and `Follow-up`, as specified in
`.github/instructions/shared-review-fixes.instructions.md`.

## One-time setup and renewal

1. Create a GitHub fine-grained personal access token, limited to your four app
   repositories, with a 90-day expiry. Grant repository permissions: Metadata
   read-only; Actions, Contents, Issues, and Pull requests read and write.
   Include this repository in the selected repositories to run its workflow.
   Fine-grained tokens cannot read check results, so the workflow uses its built-in token for checks.
2. Create an environment named `task-chain`, limited to the `main` branch, with
   no required reviewers or wait timer. Add the token as the environment secret
   `COPILOT_ASSIGN_TOKEN`.
3. In Settings → Actions → Policies, allow `pull_request_target` for
   `.github/workflows/task-chain-1-review.yml`; public repositories need this
   policy.
4. In Settings → Copilot → Cloud agent, turn off **Require approval for
   workflow runs**.
5. Before expiry, create a replacement token with the same repository access
   and permissions, update the secret, and revoke the old token.

To keep a task from being started, add the `hold` label to it. Remove the label
when it is ready; another completed task or a manually dispatched run is needed
to trigger the chain again. To leave a finished task for Hannah to try and
merge, add `check-with-me` to its issue or pull request; the chain still
reviews it and requests any fix round.

## Test before enabling

In Actions → Task chain 3: start next task → Run workflow, select the `main` branch (manual
runs on other branches skip the next-task job), enter the number of a task
already closed as completed with a Feature parent, and leave **dry_run**
checked. Inspect the run log for the proposed
assignment or comment. Dry runs make no changes. Uncheck **dry_run** only when
you intend to apply the result.
