# Setup

How to stand up this project in your own Azure subscription. Run steps 1–4 once, in order; each script is safe to re-run. Step 5 is the first deploy.

Prerequisites: the Azure CLI (`az`) and GitHub CLI (`gh`), logged in to the subscription and to an account with admin access to this repo:

```sh
az login
gh auth login
```

## 1. Terraform state & app resource group

```sh
SA=tfstate$RANDOM ./scripts/bootstrap-tfstate.sh
```

`SA` is the name of the storage account that holds the Terraform state. It must be globally unique across Azure: 3–24 characters, lowercase letters and digits only. `tfstate$RANDOM` is an easy way to get one.

The script creates, in `eastus`:

| Resource | Name | Holds |
| --- | --- | --- |
| Resource group | `rg-tfstate` | The state storage account |
| Storage account | `$SA` | Remote Terraform state |
| Blob container | `tfstate` | The state file |
| Resource group | `rg-webapp` | The deployed app |

It also:

- registers the `Microsoft.Storage` and `Microsoft.App` resource providers
- grants you **Storage Blob Data Contributor** on the storage account, so Terraform can read and write state with your Azure login
- writes `infra/backend.hcl` with the resource group and storage account names

## 2. CI identity in Azure

```sh
./scripts/bootstrap-ci.sh
```

Creates the identity GitHub Actions uses to run Terraform. It reads the storage account name from `infra/backend.hcl`, so run it after step 1.

| What | Name / scope |
| --- | --- |
| App registration + service principal | `gh-sre-take-home-terraform` |
| Federated credential (OIDC) | `github-production`: trusts tokens from this repo's `production` environment |
| Role: Contributor | `rg-webapp` |
| Role: Storage Blob Data Contributor | the `tfstate` container |

To do it by hand in the Portal instead:

1. **Microsoft Entra ID → App registrations → New registration**: name it `gh-sre-take-home-terraform`.
2. In the app, **Certificates & secrets → Federated credentials → Add credential → GitHub Actions deploying Azure resources**: fill in the organization, repository and their numeric IDs (`gh api repos/NoahHummus/sre-take-home --jq '.owner.id, .id'`), entity type **Environment**, name `production`.
3. **rg-webapp → Access control (IAM) → Add role assignment**: **Contributor** for the app.
4. **Storage account → Containers → tfstate → Access control (IAM) → Add role assignment**: **Storage Blob Data Contributor** for the app.

Check: the app appears in the IAM of `rg-webapp` and the `tfstate` container, and nowhere at subscription level.

## 3. GitHub environment & secrets

```sh
./scripts/bootstrap-github.sh
```

Configures the GitHub side of the Azure login. It looks up the app registration from step 2, so run it after that.

| Setting | Value |
| --- | --- |
| Environment | `production` |
| Deployment branches | `main` only |
| Required reviewers | you (the `gh` user running the script) |
| Environment secrets | `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `AZURE_CLIENT_ID` |

The secret values come from `az account show` and the app registration. They're IDs, not credentials; storing them as secrets keeps them masked in workflow logs.

To do it by hand instead:

1. **Settings → Environments → New environment → `production`**
   - Deployment branches and tags: **Selected branches**, add `main`.
   - **Required reviewers**: add yourself.
2. Add the environment secrets:

   ```sh
   APP_ID=$(az ad app list --display-name gh-sre-take-home-terraform --query "[0].appId" -o tsv)
   az account show --query tenantId -o tsv | gh secret set AZURE_TENANT_ID --env production
   az account show --query id -o tsv       | gh secret set AZURE_SUBSCRIPTION_ID --env production
   echo -n "$APP_ID"                       | gh secret set AZURE_CLIENT_ID --env production
   ```

Check: **Settings → Environments → production** shows you as reviewer, a `main` branch rule and 3 secrets.


## 4. Grafana Prometheus Setup

Sign up at grafana.com and create a stack on the free tier.
grafana.com → My Account → your stack → Prometheus → Details. Note the remote write endpoint (https://prometheus-prod-….grafana.net/api/prom/push), the username / instance ID (a number) and the token/password.

The token only needs the `metrics:write` scope. Create it from an access policy with just that scope instead of using a broader admin token.

Add these as `production` environment secrets (`gh` prompts for each value):
```
gh secret set GRAFANA_CLOUD_TOKEN --env production
gh secret set GRAFANA_CLOUD_PROM_URL --env production
gh secret set GRAFANA_CLOUD_PROM_USER --env production
```

## 5. First deploy

Step 1 wrote `infra/backend.hcl` (the state resource group and storage account names: no secrets in it). CI needs it, so commit it to `main`:

```sh
git add infra/backend.hcl
git commit -m "point terraform backend at my state storage account"
git push origin main
```

The push changes `infra/`, so it starts the `terraform-apply` workflow. If `backend.hcl` didn't change (you re-ran the bootstrap with the same account), start the workflow by hand:

```sh
gh workflow run terraform-apply.yml --ref main
```

The run waits for your approval: **Actions → terraform-apply → the run → Review deployments → production → Approve and deploy**. It then runs `terraform plan` and applies that exact plan.

When it finishes, the URL is in the run summary (**Deployed: https://…**). You can also get it from Azure:

```sh
az containerapp show --name ca-webapp --resource-group rg-webapp \
  --query properties.configuration.ingress.fqdn -o tsv
```