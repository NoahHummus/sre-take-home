#!/usr/bin/env bash
# One-time setup: create the Azure Storage account that holds Terraform state,
# and the long-lived resource group the app is deployed into.
#
# Why a script and not Terraform? Terraform needs somewhere to store state
# before it can create anything, including the place its state lives.
# Create it once outside of terraform
#
# Usage:
#   az login
#   SA=<globally-unique-name> ./scripts/bootstrap-tfstate.sh
#   SA=tfstate$RANDOM ./scripts/bootstrap-tfstate.sh
set -euo pipefail

SA="${SA:?Set SA to a globally unique storage account name (3-24 lowercase letters/digits)}"
RG="rg-tfstate"
LOCATION="eastus"
CONTAINER="tfstate"
APP_RG="rg-webapp" 

echo "==> Registering resource providers (one-time per subscription)"
az provider register --namespace Microsoft.Storage --wait
az provider register --namespace Microsoft.App --wait

echo "==> Resource group $RG"
az group create --name "$RG" --location "$LOCATION" --output none

echo "==> Storage account $SA"
# --allow-shared-key-access false: no account keys; access only via Entra ID identities that have been granted a role
az storage account create \
  --name "$SA" --resource-group "$RG" --location "$LOCATION" \
  --sku Standard_LRS --kind StorageV2 \
  --min-tls-version TLS1_2 --https-only true \
  --allow-blob-public-access false \
  --allow-shared-key-access false \
  --output none

# Versioning: if a state file gets corrupted, roll back to an earlier version.
az storage account blob-service-properties update \
  --account-name "$SA" --resource-group "$RG" \
  --enable-versioning true --output none


echo "==> Container $CONTAINER"
az storage container-rm create \
  --storage-account "$SA" --resource-group "$RG" --name "$CONTAINER" --output none

echo "==> Granting logged in user read/write on state blobs"
SA_ID=$(az storage account show --name "$SA" --resource-group "$RG" --query id -o tsv)
ME=$(az ad signed-in-user show --query id -o tsv)
az role assignment create \
  --assignee-object-id "$ME" --assignee-principal-type User \
  --role "Storage Blob Data Contributor" --scope "$SA_ID" --output none

echo "==> App resource group $APP_RG"
az group create --name "$APP_RG" --location "$LOCATION" \
  --tags project=webapp managed_by=bootstrap --output none

echo "==> Writing infra/backend.hcl"
cat > "$(dirname "$0")/../infra/backend.hcl" <<EOF
resource_group_name  = "$RG"
storage_account_name = "$SA"
EOF

echo
echo "Done. Role assignments can take 1-2 minutes to take effect."
echo "Next: cd infra && terraform init -backend-config=backend.hcl"
