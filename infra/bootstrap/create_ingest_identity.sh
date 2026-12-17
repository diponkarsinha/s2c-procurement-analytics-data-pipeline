#!/usr/bin/env bash
# Identity the SOURCE repo's GitHub Actions uses to deliver files: write to landing/ only.
# OIDC (no secret). Safe to re-run. Usage: create_ingest_identity.sh <lake account> [more lake accounts]
set -euo pipefail

SRC_REPO="diponkarsinha/s2c-source-contract-data-systems"
APP_NAME="gh-s2c-ingest"
OWNER_ID=$(gh api "repos/$SRC_REPO" -q .owner.id)
REPO_ID=$(gh api "repos/$SRC_REPO" -q .id)
SUBJECT="repo:${SRC_REPO%%/*}@${OWNER_ID}/${SRC_REPO##*/}@${REPO_ID}:ref:refs/heads/main"

APP_ID=$(az ad app list --display-name "$APP_NAME" --query "[0].appId" -o tsv)
[ -n "$APP_ID" ] || APP_ID=$(az ad app create --display-name "$APP_NAME" --query appId -o tsv)
SP_ID=$(az ad sp show --id "$APP_ID" --query id -o tsv 2>/dev/null || az ad sp create --id "$APP_ID" --query id -o tsv)

CURRENT=$(az ad app federated-credential list --id "$APP_ID" --query "[?name=='gh-main'].subject | [0]" -o tsv)
if [ "$CURRENT" != "$SUBJECT" ]; then
  [ -z "$CURRENT" ] || az ad app federated-credential delete --id "$APP_ID" --federated-credential-id gh-main -o none
  az ad app federated-credential create --id "$APP_ID" --parameters "{
    \"name\": \"gh-main\",
    \"issuer\": \"https://token.actions.githubusercontent.com\",
    \"subject\": \"$SUBJECT\",
    \"audiences\": [\"api://AzureADTokenExchange\"]
  }" -o none
fi

for LAKE in "$@"; do
  SA_ID=$(az storage account list --query "[?name=='$LAKE'].id | [0]" -o tsv)
  az role assignment create --assignee-object-id "$SP_ID" --assignee-principal-type ServicePrincipal \
    --role "Storage Blob Data Contributor" --scope "$SA_ID/blobServices/default/containers/landing" -o none
  echo "landing write granted on $LAKE"
done
echo "INGEST_CLIENT_ID=$APP_ID"
