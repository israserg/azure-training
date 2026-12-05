variable "location" {
  description = "Azure region. israelcentral has no usable VM sizes for this free subscription."
  type        = string
  default     = "swedencentral"
}

variable "resource_group_name" {
  type    = string
  default = "rg-training-tf"
}

variable "admin_cidr" {
  description = "Your public IP as CIDR, allowed to SSH to the VM. e.g. \"203.0.113.10/32\""
  type        = string

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0)) && var.admin_cidr != "0.0.0.0/0"
    error_message = "admin_cidr must be a valid CIDR and not 0.0.0.0/0."
  }
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/id_rsa.pub"
}

# ---------- VM ----------
variable "vm_enabled" {
  description = "Create the nginx VM. Set false to free 2 vCPUs of quota (needed for NAP or AKS upgrades)."
  type        = bool
  default     = true
}

variable "vm_size" {
  type    = string
  default = "Standard_B2ats_v2"
}

# ---------- ACR / AKS ----------
variable "acr_name" {
  description = "Globally unique, 5-50 alphanumeric characters."
  type        = string
  default     = "acrtraining42df89"
}

variable "aks_name" {
  type    = string
  default = "aks-training"
}

variable "aks_node_size" {
  type    = string
  default = "Standard_B2s_v2"
}

variable "nap_enabled" {
  description = "Node Auto Provisioning (managed Karpenter). See ../nap/README.md. Requires vm_enabled = false (quota)."
  type        = bool
  default     = false
}

variable "tags" {
  type = map(string)
  default = {
    project    = "azure-training"
    managed_by = "terraform"
  }
}
