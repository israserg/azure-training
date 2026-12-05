# Same storage as infra/, different key → separate state, separate lifecycle.
resource_group_name  = "rg-tfstate"
storage_account_name = "sttfstate42df89"
container_name       = "tfstate"
key                  = "azure-training/foundation.tfstate"
use_azuread_auth     = true
