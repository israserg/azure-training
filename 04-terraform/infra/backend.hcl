# State lives in the storage account created by ../bootstrap/bootstrap.sh
resource_group_name  = "rg-tfstate"
storage_account_name = "sttfstate42df89"
container_name       = "tfstate"
key                  = "azure-training/infra.tfstate"
use_azuread_auth     = true # Entra ID login (your az login), not storage account keys
