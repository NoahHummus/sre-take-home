# sre-take-home


## Setup

### 1. Bootstrap 

```sh
az login
SA=tfstate$RANDOM ./scripts/bootstrap.sh
```

`SA` is the name of the storage account that holds the Terraform state. It must be globally unique across Azure: 3–24 characters, lowercase letters and digits only. `tfstate$RANDOM` is an easy way to get one.

The script creates:

| Resource | Name | Purpose |
| --- | --- | --- |
| Resource group | `rg-tfstate` | Holds the Terraform state storage |
| Storage account | `$SA` | Remote Terraform state |
| Blob container | `tfstate` | The container the state file lives in |
| Resource group | `rg-webapp` | Long-lived group the app is deployed into |

It also:

- registers the `Microsoft.Storage` and `Microsoft.App` resource providers
- grants you the **Storage Blob Data Contributor** role on the storage account, so Terraform can read and write state with your Azure login
- writes `infra/backend.hcl` with the resource group and storage account names

All resources are created in `eastus`. The script is safe to re-run.
