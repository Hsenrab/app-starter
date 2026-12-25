# Shared Azure infrastructure

Install the [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli) on
Windows and run `az login`. Select the intended subscription with
`az account set --subscription <subscription-id>`. The signed-in account must
be a user with permission to create resources in that subscription and read
its own Entra profile. Azure CLI installs Bicep when needed.

In Windows PowerShell 5.1, from this folder, preview and then deploy:

```powershell
.\deploy.ps1 -NamePrefix myapps -AlertEmail me@example.com
.\deploy.ps1 -NamePrefix myapps -AlertEmail me@example.com -Apply
```

The preview makes no Azure calls or changes. Use a short lowercase prefix of
2–30 letters, numbers and hyphens, beginning with a letter and ending with a
letter or number. Keep the same prefix and subscription for repeat runs.
Repeat deployments retain the existing budget start date; the signed-in user
also needs permission to list budgets in the shared resource group.
Use `-Location` to override `swedencentral`, and `-BudgetAmount` to change the
monthly alert from 100 in the subscription's billing currency.

This creates a shared resource group, Linux Basic B1 App Service plan, PostgreSQL
17 Burstable B1ms server (32 GB, Entra-only sign-in, no HA, 30-day automatic
backups), capped Log Analytics workspace (0.1 GB/day), linked Application
Insights and a monthly budget alert at 80%. The current signed-in user becomes
the PostgreSQL Entra administrator. The server has public network access. Its
firewall rule allows connections from Azure services and resources, including
those in other customers' subscriptions. This is acceptable because sign-in is
Entra-only and each app's login is restricted to its own database.
The budget covers only the shared group and **alerts, it does not stop spend**.
The monitoring cap may cause telemetry to be missed.

Allow roughly $50–$100 per month for the always-on plan and server, plus
storage and monitoring; actual prices, tax and currency vary by region and
usage. Check the Azure pricing calculator and billing account. A restore creates
a new server and may fail with `RegionalAllocationFailed`; retry later.
