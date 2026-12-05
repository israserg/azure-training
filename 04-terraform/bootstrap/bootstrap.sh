#!/usr/bin/env bash
# One-time: create the storage that holds Terraform state (≈ S3 bucket + DynamoDB lock table on AWS;
# Azure locks state with a blob lease, so no extra table). Idempotent — safe to re-run.
# Run:  bash ~/work/azure-training/04-terraform/bootstrap/bootstrap.sh
set -euo pipefail
source "$(dirname "$0")/../../env.sh" >/dev/null

echo "1/6 register Microsoft.Storage provider"
az provider register --namespace Microsoft.Storage --wait

echo "2/6 resource group $TFSTATE_RG"
az group create -n "$TFSTATE_RG" -l "$LOCATION" -o none

echo "3/6 storage account $TFSTATE_SA (Entra ID auth only, no public blobs)"
az storage account create -n "$TFSTATE_SA" -g "$TFSTATE_RG" -l "$LOCATION" \
  --sku Standard_LRS --kind StorageV2 \
  --min-tls-version TLS1_2 \
  --allow-blob-public-access false \
  --allow-shared-key-access false \
  -o none

echo "4/6 grant yourself 'Storage Blob Data Contributor' on the account (data-plane access)"
ME=$(az ad signed-in-user show --query id -o tsv)
SA_ID=$(az storage account show -n "$TFSTATE_SA" -g "$TFSTATE_RG" --query id -o tsv)
az role assignment create --assignee-object-id "$ME" --assignee-principal-type User \
  --role "Storage Blob Data Contributor" --scope "$SA_ID" -o none 2>/dev/null || echo "   (already assigned)"

echo "5/6 enable blob versioning (≈ S3 versioning: recover a broken state file)"
az storage account blob-service-properties update --account-name "$TFSTATE_SA" -g "$TFSTATE_RG" \
  --enable-versioning true -o none

echo "6/6 container 'tfstate' (role assignments take 1-5 min to propagate, retrying)"
for i in $(seq 20); do
  if az storage container create -n tfstate --account-name "$TFSTATE_SA" --auth-mode login -o none 2>/dev/null; then
    echo "done: https://$TFSTATE_SA.blob.core.windows.net/tfstate"; exit 0
  fi
  echo "   waiting for RBAC propagation ($i/20)..."; sleep 15
done
echo "ERROR: container not created — check the role assignment in the portal (storage account → Access control (IAM))" >&2
exit 1
