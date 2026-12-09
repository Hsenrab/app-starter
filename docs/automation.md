# Task-chain automation

When a Task is closed as completed, the workflow looks at its parent Feature's
sub-issues in order and starts the first open, unassigned Task without `hold`
or `waiting-for-me`. It waits if Copilot already has three open issues in this
repository. It only advances local Task and Feature issues. Runs are queued so
each completed Task closure is processed. If no eligible task remains, it
comments on the Feature once.
The assignment uses `main` by default; set the repository variable
`TASK_BASE_BRANCH` to use another base branch.

When a Copilot-created pull request is renamed from `[WIP]`, the `finished-task`
job marks a draft ready for review, requests a Copilot review, and waits up to
20 minutes for it. If the review has comments and the pull request does not
already have the `review-fixed` label, the job adds that label and asks Copilot
to address the comments. The label prevents a follow-up review from reopening
the task; remove it only when another review cycle should be requested.

## One-time setup and renewal

1. Create a GitHub fine-grained personal access token, limited to your four app
   repositories, with a 90-day expiry. Grant repository permissions: Metadata
   read-only; Actions, Contents, Issues, and Pull requests read and write.
   Include this repository in the selected repositories to run its workflow.
2. In this repository's Settings → Secrets and variables → Actions, create the
   repository secret `COPILOT_ASSIGN_TOKEN` containing the token.
3. Before expiry, create a replacement token with the same repository access
   and permissions, update the secret, and revoke the old token.

To keep a task from being started, add the `hold` label to it. Remove the label
when it is ready; another completed task or a manually dispatched run is needed
to trigger the chain again.

## Test before enabling

In Actions → Start next task → Run workflow, select the branch containing the
workflow, enter the number of a task already closed as completed with a Feature
parent, and leave **dry_run** checked. Inspect the run log for the proposed
assignment or comment. Dry runs make no changes. Uncheck **dry_run** only when
you intend to apply the result.
