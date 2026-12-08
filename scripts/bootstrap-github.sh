#!/usr/bin/env bash
# One-time setup, safe to re-run: the GitHub side of CI's Azure login.
#
#   Environment "production"   deployable from main only, every run waits for your approval
#   Environment secrets        AZURE_TENANT_ID, AZURE_SUBSCRIPTION_ID, AZURE_CLIENT_ID
#
# The IDs aren't credentials (OIDC needs no secret), but as secrets GitHub masks them in this
# public repo's logs, including Terraform plan output, which prints the subscription ID in
# every resource ID.
#
# Run after scripts/bootstrap-ci.sh.
#
# Usage:
#   az login && gh auth login
#   ./scripts/bootstrap-github.sh
set -euo pipefail

REPO="NoahHummus/sre-take-home"
ENV="production"
APP_NAME="gh-sre-take-home-terraform"

echo "==> Environment $ENV (required reviewer: you; branches: selected)"
# PUT is create-or-update, so re-running resets these settings to what's below.
ME_ID=$(gh api user --jq .id)
gh api --method PUT "repos/$REPO/environments/$ENV" --silent --input - <<EOF
{
  "reviewers": [{ "type": "User", "id": $ME_ID }],
  "deployment_branch_policy": { "protected_branches": false, "custom_branch_policies": true }
}
EOF

echo "==> Deployment branch policy: main only"
if [[ -z $(gh api "repos/$REPO/environments/$ENV/deployment-branch-policies" \
             --jq '.branch_policies[] | select(.name=="main" and .type=="branch") | .id') ]]; then
  gh api --method POST "repos/$REPO/environments/$ENV/deployment-branch-policies" --silent \
    -f name=main -f type=branch
fi

echo "==> Environment secrets"
APP_ID=$(az ad app list --display-name "$APP_NAME" --query "[0].appId" -o tsv)
[[ -n "$APP_ID" ]] || { echo "App registration $APP_NAME not found: run scripts/bootstrap-ci.sh first" >&2; exit 1; }
TENANT_ID=$(az account show --query tenantId -o tsv)
SUBSCRIPTION_ID=$(az account show --query id -o tsv)

# Values go in on stdin so they never appear in the process list or shell history.
printf '%s' "$TENANT_ID"       | gh secret set AZURE_TENANT_ID       --repo "$REPO" --env "$ENV"
printf '%s' "$SUBSCRIPTION_ID" | gh secret set AZURE_SUBSCRIPTION_ID --repo "$REPO" --env "$ENV"
printf '%s' "$APP_ID"          | gh secret set AZURE_CLIENT_ID       --repo "$REPO" --env "$ENV"

echo "Done. Check: Settings → Environments → $ENV shows the reviewer, the main branch rule and 3 secrets."
