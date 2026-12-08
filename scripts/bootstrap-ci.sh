#!/usr/bin/env bash
# One-time setup, safe to re-run: the identity GitHub Actions uses to run Terraform.
#
#   Contributor                    on rg-webapp only          create/update the app
#   Storage Blob Data Contributor  on the tfstate container   read/write state, take the lock
#   Login allowed from             this repo's production environment only (OIDC, no secret)
#
# Run after scripts/bootstrap-tfstate.sh. Next: scripts/bootstrap-github.sh.
#
# Usage:
#   az login && gh auth login
#   ./scripts/bootstrap-ci.sh
set -euo pipefail

REPO="NoahHummus/sre-take-home"
APP_NAME="gh-sre-take-home-terraform"
APP_RG="rg-webapp"
STATE_RG="rg-tfstate"
SA=$(awk -F'"' '/storage_account_name/ {print $2}' "$(dirname "$0")/../infra/backend.hcl")

echo "==> App registration and service principal"
APP_ID=$(az ad app list --display-name "$APP_NAME" --query "[0].appId" -o tsv)
[[ -n "$APP_ID" ]] || APP_ID=$(az ad app create --display-name "$APP_NAME" --query appId -o tsv)
SP_OID=$(az ad sp show --id "$APP_ID" --query id -o tsv 2>/dev/null \
  || az ad sp create --id "$APP_ID" --query id -o tsv)

echo "==> Federated credential (trust GitHub tokens from the production environment)"
# Numeric owner/repo IDs in the subject stop the trust passing to whoever later takes the name.
OWNER_ID=$(gh api "repos/$REPO" --jq .owner.id)
REPO_ID=$(gh api "repos/$REPO" --jq .id)
SUBJECT="repo:${REPO%%/*}@${OWNER_ID}/${REPO##*/}@${REPO_ID}:environment:production"
if [[ -z $(az ad app federated-credential list --id "$APP_ID" --query "[?name=='github-production'].name" -o tsv) ]]; then
  az ad app federated-credential create --id "$APP_ID" --output none --parameters "{
    \"name\": \"github-production\",
    \"issuer\": \"https://token.actions.githubusercontent.com\",
    \"subject\": \"$SUBJECT\",
    \"audiences\": [\"api://AzureADTokenExchange\"]
  }"
fi

echo "==> Role assignments"
RG_ID=$(az group show --name "$APP_RG" --query id -o tsv)
SA_ID=$(az storage account show --name "$SA" --resource-group "$STATE_RG" --query id -o tsv)

# Assign a role unless the service principal already has it at exactly this scope.
assign() {
  [[ -n $(az role assignment list --scope "$2" --role "$1" --query "[?principalId=='$SP_OID'].id" -o tsv) ]] \
    || az role assignment create --assignee-object-id "$SP_OID" --assignee-principal-type ServicePrincipal \
         --role "$1" --scope "$2" --output none
}
assign "Contributor"                   "$RG_ID"
assign "Storage Blob Data Contributor" "$SA_ID/blobServices/default/containers/tfstate"

echo "Done. Next: ./scripts/bootstrap-github.sh (environment + secrets)."
