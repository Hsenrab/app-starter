# How it works

## HOW-01 Trying the app in development

Choose a test person to see the development home page. It shows the selected
person and access level, with links to switch person and try the Notes example.
The shared patterns link opens a development-only gallery at `/dev/patterns/`,
including row and list examples of form choices, progress bars in different
spaces and status labels.
Bars in a card align with each other and adapt to the space left for the track.
The gallery also shows segment labels that open on tap, click or keyboard
activation and close with Escape or a click elsewhere.

## HOW-10 Simple confirmations

The patterns gallery shows normal and destructive confirmations for a single
action. Each has a question, short explanation and action and Cancel buttons.
Cancel returns to the previous page without making the change.

## HOW-09 Heading fonts

Apps can choose a locally hosted heading font for titles, card headings and
the app name. Body text uses the device font. The development patterns gallery
compares the choices; `docs/patterns.md` explains how to change the setting.

## HOW-09 Choosing and finding items

The patterns gallery shows tick lists, tags and a pick list with search,
select filters and toggle chips. The choices update as filters change; without
JavaScript, Apply submits the same filters. Selected choices remain selected
when a filter hides them, and Clear resets filters without clearing choices.
The folded summary updates on the next filter request.

## HOW-06 Header and menu

Every page has a header linking to the home page. When signed in, it shows the
person and their access level and a menu of app links; the Notes example link is
available in development.

## HOW-08 Page patterns

Pages use a responsive menu, page headings and result messages. The Notes
example shows form errors, an empty state and fixed-length dates. The patterns
gallery shows the shared pieces and their use is described in `docs/patterns.md`.

## HOW-02 Checking a feature

`bash scripts/check-all` checks Bicep files offline, formatting, lint, area-labelled tests, migrations, and starter-owned files before a feature pull request to main. It requires the Bicep CLI, included in the dev container and CI, and works even when scripts lack execute permission.

File permissions are not checked because Windows files can appear executable in the dev container.

GitHub runs `scripts/check` on pull requests to other branches and `scripts/check-all` on pull requests and pushes to main. Label a template update pull request `template-update` to allow changes to starter-owned files.

## HOW-03 Updating from the starter

`bash scripts/update-from-starter.sh` shows the current and target versions, updates
from a release tag, and stops if Git reports unresolved conflicts.

## HOW-07 Repository setup

`bash scripts/setup-repo.sh OWNER/REPO` previews repository setup. For public
repositories it checks whether an Actions event policy allows the task-chain
review workflow and identifies the manual policy step. The policy check needs
`jq` installed.

## HOW-04 Azure resources

`infra/main.bicep` describes this app's Linux Python web app in its own resource
group, tagged `app=<app name>`, on the existing shared plan (`planResourceId`).
`location` defaults to `swedencentral` and must match the plan. It takes
`appName` (the web app and database identity name), `postgresHost`, `databaseName`
and the shared `applicationInsightsConnectionString`.

The secure `djangoSecretKey` parameter supplies Django's signing key. Keep it
in Azure, not in source, parameter files or GitHub secrets; supply the same key
on every redeploy because app settings are replaced. Rotating it ends sessions.
Azure's `WEBSITE_SITE_NAME` selects managed-identity PostgreSQL access, using
`POSTGRES_HOST`, `POSTGRES_DB` and `POSTGRES_USER`, TLS, and an Entra token renewed
by Azure Identity before expiry when opening connections. Local development
still uses the existing PostgreSQL settings and password.

Startup runs migrations before Gunicorn inside App Service, not on GitHub's
runner. Database creation, identity grants and firewall access require the
separate app setup; this template does not deploy anything during checks.
`scripts/check` and `scripts/check-all` validate Bicep offline. The development
person-picker and protected pages deny access on Azure until real sign-in is
added. Production static-file serving is not configured yet.

## HOW-05 Deploying

After the one-time Azure and database setup, create a release tag `vX.Y.Z` and
push it to deploy. Only Hannah creates release tags. To roll back, run
`gh workflow run deploy.yml --ref <current-release-tag> -f tag=<earlier-release-tag>`.
The workflow itself runs from a release tag and checks out the requested earlier
tag. It deploys infrastructure and code, runs migrations on startup and checks
that the anonymous `/healthz` endpoint returns HTTP 200. Its summary gives the
tag, app URL and UTC run start time; use that time if restoring an automatic
PostgreSQL backup.
Redeploying code alone does not undo database migrations.

Configure the GitHub `production` environment to allow **only tags `v*`**,
not branches or pull requests, and restrict release-tag creation to Hannah.
The Azure federated credential must trust only this repository's `production`
environment. These protections are essential because the credential trusts the
environment rather than a particular workflow. Limit repository write access
and manual workflow dispatch to trusted operators; a user who can dispatch the
workflow can roll back to any existing release tag. Add these environment
variables (not secrets):

| Variable | Value |
| --- | --- |
| `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` | OIDC identity and subscription IDs |
| `APP_RESOURCE_GROUP`, `APP_NAME` | App resource group and web app name |
| `PLAN_RESOURCE_ID`, `POSTGRES_HOST`, `DATABASE_NAME` | Shared plan ID, PostgreSQL hostname and app database |
| `APPLICATIONINSIGHTS_CONNECTION_STRING` | Application Insights connection string |
| `DJANGO_SECRET_KEY_REFERENCE` | App Service Key Vault reference, `@Microsoft.KeyVault(SecretUri=https://<vault>.vault.azure.net/secrets/<name>/<version>)` |
| `APP_LOCATION` | Optional region; defaults to `swedencentral` and must match the shared plan |

Store the Django signing key in Azure Key Vault, grant the web app's managed
identity permission to read it, and keep the reference stable across redeploys.
Create the web app identity and database login and allow its outbound IPs
through the PostgreSQL firewall before the first release. No deploy runs in
checks or in the starter's CI.

## HOW-06 Setting up the dev container

On first open, the dev container uses the host's `PIP_INDEX_URL`, when set, for
its Python package installs and later pip commands. It installs requirements and
runs migrations; setup failures point to the README's dev container section.
