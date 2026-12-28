# app-starter

A Copier template for creating app repositories.

Shared [architecture](template/docs/shared/architecture.md) and [decisions](template/docs/shared/decisions.md) describe the intended apps.

Install Copier 9.19.1 with `python -m pip install copier==9.19.1`, then create an app with `copier copy <template-url> <app-directory>`. Run `scripts/try-template.sh` to check the template and its update behaviour.

Choose an accent colour with at least 4.5:1 contrast against white so links and buttons remain readable.

The check also needs the packages in `template/requirements/shared.txt` and a PostgreSQL server. For local checks, start PostgreSQL 17 with database and user `postgres` and the development-only password `postgres` on `127.0.0.1:5432`, or supply `POSTGRES_HOST`, `POSTGRES_PORT`, `POSTGRES_DB`, `POSTGRES_USER`, and `POSTGRES_PASSWORD`. The database user must be able to create test databases and roles.

## Making a release

Before tagging, confirm that `check` is green on `main`, `scripts/try-template.sh`
passes, and an app generated on the Windows laptop opens in the dev container
and runs. Hannah then creates a `vX.Y.Z` tag. Only Hannah can create release tags
under the tag ruleset. Apps then run `bash scripts/update-from-starter.sh`.
