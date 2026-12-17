#!/usr/bin/env bash
# Identity that GitHub Actions uses for Terraform, with OIDC (no secret).
# Safe to re-run: it reuses the app, credentials and roles that already exist.
set -euo pipefail

REPO="diponkarsinha/s2c-procurement-analytics-data-pipeline"
# GitHub sends the subject with immutable IDs: repo:<owner>@<owner_id>/<name>@<repo_id>:<context>
OWNER_ID=$(gh api "repos/$REPO" -q .owner.id)
REPO_ID=$(gh api "repos/$REPO" -q .id)
SUBJECT_PREFIX="repo:${REPO%%/*}@${OWNER_ID}/${REPO##*/}@${REPO_ID}"
APP_NAME="gh-s2c-terraform"
SUB_ID=$(az account show --query id -o tsv)
SCOPE="/subscriptions/$SUB_ID"
STATE_SA_ID=$(az storage account list -g rg-s2c-tfstate --query "[?starts_with(name,'sts2ctfstate')].id | [0]" -o tsv)

APP_ID=$(az ad app list --display-name "$APP_NAME" --query "[0].appId" -o tsv)
if [ -z "$APP_ID" ]; then
  APP_ID=$(az ad app create --display-name "$APP_NAME" --query appId -o tsv)
fi
SP_ID=$(az ad sp show --id "$APP_ID" --query id -o tsv 2>/dev/null || az ad sp create --id "$APP_ID" --query id -o tsv)

# One federated credential per GitHub context that may log in.
# prod-plan: the prod plan job (no reviewer), so the reviewer sees the plan before approving the apply.
for SUBJECT in "pull_request" "environment:dev" "environment:test" "environment:prod-plan" "environment:prod"; do
  NAME="gh-${SUBJECT//[:]/-}"
  CURRENT=$(az ad app federated-credential list --id "$APP_ID" --query "[?name=='$NAME'].subject | [0]" -o tsv)
  if [ -n "$CURRENT" ] && [ "$CURRENT" != "$SUBJECT_PREFIX:$SUBJECT" ]; then
    az ad app federated-credential delete --id "$APP_ID" --federated-credential-id "$NAME" -o none
    CURRENT=""
  fi
  if [ -z "$CURRENT" ]; then
    az ad app federated-credential create --id "$APP_ID" --parameters "{
      \"name\": \"$NAME\",
      \"issuer\": \"https://token.actions.githubusercontent.com\",
      \"subject\": \"$SUBJECT_PREFIX:$SUBJECT\",
      \"audiences\": [\"api://AzureADTokenExchange\"]
    }" -o none
  fi
done

# Least privilege that still lets Terraform build everything in this project.
for ROLE in "Contributor" "Resource Policy Contributor" "Role Based Access Control Administrator"; do
  az role assignment create --assignee-object-id "$SP_ID" --assignee-principal-type ServicePrincipal \
    --role "$ROLE" --scope "$SCOPE" -o none
done
az role assignment create --assignee-object-id "$SP_ID" --assignee-principal-type ServicePrincipal \
  --role "Storage Blob Data Contributor" --scope "$STATE_SA_ID" -o none

echo "AZURE_CLIENT_ID=$APP_ID"
echo "identity ready: $APP_NAME"
