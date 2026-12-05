# Shared variables for the Azure training runbooks.
# Load once per terminal (do NOT execute it):  source ~/work/azure-training/env.sh

# ---- common ----
export LOCATION=swedencentral   # israelcentral: no usable VM sizes for free subscription (checked 2026-12-05)

# ---- phase 2: VM ----
export VM_RG=rg-training-vm
export VNET=vnet-training
export SUBNET=snet-web
export NSG=nsg-web
export VM=vm-web01

# ---- phase 3: AKS ----
export AKS_RG=rg-training-aks
export AKS=aks-training
export ACR=acrtraining42df89                 # globally unique, alphanumeric only
export ACR_LOGIN_SERVER=$ACR.azurecr.io
export AKS_NODE_SIZE=Standard_B2s_v2         # 2 vCPU / 8 GiB

# ---- phase 4: Terraform ----
export TF_RG=rg-training-tf                  # everything Terraform creates
export TFSTATE_RG=rg-tfstate                 # long-lived, NOT deleted between sessions
export TFSTATE_SA=sttfstate42df89            # globally unique, 3-24 lowercase alphanumeric
# azurerm provider v4+ requires the subscription explicitly (≈ AWS_PROFILE/region for the aws provider)
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv 2>/dev/null)

# Sanity check: show who/where you are, warn if not logged in
if az account show >/dev/null 2>&1; then
  echo "Azure: $(az account show --query '[user.name, name]' -o tsv | tr '\n' ' ')| region: $LOCATION"
else
  echo "WARNING: not logged in — run 'az login'"
fi
