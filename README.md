# Azure training (for an AWS/EKS engineer)

Goal: learn Azure basics hands-on — a VM (EC2 equivalent), then an AKS cluster running a small
custom web app pulled from ACR. CLI first to learn the resource model, Terraform later.

| Phase | What | Folder |
|---|---|---|
| 1 | Setup: az CLI, login, region, quotas, concepts | [01-setup.md](01-setup.md) |
| 2 | VM with nginx (VNet, NSG, public IP, SSH) | [02-vm/](02-vm/) |
| 3 | ACR + tiny app image + AKS + LoadBalancer Service | [03-aks/](03-aks/) |
| 4 | Redo 2–3 in Terraform (remote state, own VNet); bonus: [NAP / managed Karpenter](04-terraform/nap/) | [04-terraform/](04-terraform/) |
| 5 | GitHub Actions on ARC (EKS) + OIDC to Azure, no secrets | [05-github/](05-github/) |

## AWS → Azure mapping

| AWS | Azure | Notes |
|---|---|---|
| Organization / Account | Tenant / Subscription | Subscription = billing + quota boundary |
| — | Resource Group (RG) | Mandatory container. `az group delete` removes everything inside it |
| IAM users / roles / policies | Entra ID identities + RBAC role assignments | Role assigned at scope: subscription → RG → resource |
| Instance profile / IRSA | Managed Identity / AKS Workload Identity | |
| VPC / Subnet | VNet / Subnet | Subnets span all zones of the region (not per-AZ like AWS) |
| Security Group | NSG | Attach to subnet and/or NIC; rules have priorities (100–4096, lower wins) |
| EC2 | Virtual Machine | NIC, public IP, OS disk, NSG are separate resources |
| AMI | Image (publisher:offer:sku:version) or alias like `Ubuntu2404` | |
| User data | Custom data (cloud-init) | |
| ECR | ACR | |
| EKS | AKS | Free-tier control plane costs $0 |
| ELB / ALB | Azure Load Balancer / Application Gateway | `type: LoadBalancer` → Azure LB is created for you |
| CloudFormation | ARM / Bicep | Terraform `azurerm` works fine |
| CloudWatch | Azure Monitor / Log Analytics | |

## Cost rule
Each phase lives in its own resource group. End of a session → `az group delete -n <rg> --yes --no-wait`.
AKS also creates a second, managed RG (`MC_...`) — it is deleted with the cluster.
