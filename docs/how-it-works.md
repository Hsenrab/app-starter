# How it works

## HOW-01 Task chain

1. When a same-repository Copilot pull request's title is edited to remove
   `[WIP]`, the task chain reviews the finished work. After the review and any
   fix round, after checks pass, it merges the exact commit that was reviewed,
   unless the latest review still has a High comment or the pull request has
   the `hold` label. Before each review request, it starts Check by pushing an
   empty commit unless the pull request changes `.github/workflows/` or
   `.github/actions/`; in that case, it comments and leaves Check for manual
   approval. If starting Check fails, it asks Hannah to approve the workflows
   manually and continues the review.
   If the pull request or a closing issue has `check-with-me`, Hannah tries and
   merges it instead.
2. On a push to `main`, it creates review follow-up issues from the description
   of the same-repository Copilot pull request merged by that commit. Other
   pushes do not create follow-up issues.
3. When an issue is closed as completed, or the workflow is manually dispatched
   on `main`, it selects at most one task: the next in the same feature, or
   an    eligible task that the completed task was blocking, or the next eligible
   feature in the same epic when the feature is finished. The `hold` label
   prevents starting a Task or Feature; `check-with-me` only stops auto-merge
   for visual changes. The per-repository task limit defaults to five and can
   be set with `COPILOT_MAX_TASKS`.

See [task-chain automation](automation.md).

## HOW-02 Task issue form

The Task form asks which existing rules, checks or starter-owned files the change interacts with.

## HOW-03 Generated Azure infrastructure

Generated apps include starter-owned `infra/main.bicep` for a web app on the
shared plan, with managed-identity PostgreSQL settings. Both checks validate
Bicep offline; no Azure sign-in or resource creation runs in CI. App setup is a
separate step. Generated apps deploy release tags through their production
environment; checks never deploy to Azure.
The starter-owned Windows PowerShell setup script previews by default and
prepares the app identity, deploy sign-in, permissions and production
environment when run with `-Apply`. The deploy sign-in trusts the subject GitHub
reports for the repository, which the preview prints; setup stops if it cannot
tell, and replaces an out-of-date subject on a credential it created. A failed
Azure sign-in during deploy prints a hint and the subject. It creates the app's database and Entra
login using a temporary laptop firewall rule, which it removes afterwards.
It restricts public customer database connections and rejects existing app
roles with access to the target database. It rejects app identities that can
connect to Azure-managed `azure_sys`; `azure_maintenance` is excluded from the
connection audits.

## HOW-04 Repository setup

Repository setup previews changes unless `--apply` is given. It configures the
task-chain environment using a deployment branch policy without requesting
reviewers or a wait timer. For public repositories it checks whether an Actions
event policy allows the review workflow and identifies the manual policy step.

## HOW-05 Updating generated apps

The dev container installs Copier with the shared requirements. The update
script runs it as a Python module, without requiring its executable on PATH.

## HOW-06 Flagged progress targets

The shared progress bar can count completed parts against a separate target
while showing one labelled segment per part.

## HOW-07 Azure CLI in the dev container

Generated dev containers include a pinned Azure CLI. Optional sign-in data lives
in a named volume so it persists across container rebuilds.
