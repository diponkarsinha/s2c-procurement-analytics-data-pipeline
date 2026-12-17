#!/usr/bin/env bash
# Creates the Terraform state storage once. Run after `az login`.
# Writes infra/azure/envs/backend.hcl (no secrets: names only).
set -euo pipefail

LOCATION="switzerlandnorth"
RG="rg-s2c-tfstate"
CONTAINER="tfstate"
OWNER="${OWNER:-diponkar}"

az group create -n "$RG" -l "$LOCATION" --tags project=s2c owner="$OWNER" env=shared -o none

SA=$(az storage account list -g "$RG" --query "[?starts_with(name,'sts2ctfstate')].name | [0]" -o tsv)
if [ -z "$SA" ]; then
  SA="sts2ctfstate$(python3 -c 'import secrets,string;print("".join(secrets.choice(string.ascii_lowercase+string.digits) for _ in range(6)))')"
  az storage account create -n "$SA" -g "$RG" -l "$LOCATION" \
    --sku Standard_LRS --kind StorageV2 --min-tls-version TLS1_2 \
    --allow-blob-public-access false --allow-shared-key-access false \
    --tags project=s2c owner="$OWNER" env=shared -o none
fi

SA_ID=$(az storage account show -n "$SA" -g "$RG" --query id -o tsv)
az storage account blob-service-properties update --account-name "$SA" -g "$RG" \
  --enable-versioning true --enable-delete-retention true --delete-retention-days 14 -o none

# Entra ID access instead of account keys: the signed-in user may read/write state.
ME=$(az ad signed-in-user show --query id -o tsv)
az role assignment create --assignee-object-id "$ME" --assignee-principal-type User \
  --role "Storage Blob Data Contributor" --scope "$SA_ID" -o none 2>/dev/null || true

az storage container create -n "$CONTAINER" --account-name "$SA" --auth-mode login -o none

# Lock against deletion (the state is the source of truth).
az lock create -n lock-tfstate -g "$RG" --lock-type CanNotDelete -o none

cat > "$(dirname "$0")/../azure/envs/backend.hcl" <<HCL
resource_group_name  = "$RG"
storage_account_name = "$SA"
container_name       = "$CONTAINER"
use_azuread_auth     = true
HCL
echo "state storage ready: $SA (backend.hcl written)"
