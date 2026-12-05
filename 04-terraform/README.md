# Phase 4 — Phases 2 + 3 as Terraform

Same VM and AKS cluster as before, but as code — and with two upgrades over the CLI version:
AKS runs in **our own VNet** (not an auto-created one), and the control plane has a
**user-assigned identity** with explicit rights on the subnet.

```
rg-tfstate (long-lived, bootstrap/)          rg-training-tf (terraform apply / destroy)
 └── sttfstate42df89                           ├── vnet-training 10.20.0.0/16
      └── tfstate/azure-training/infra.tfstate ├──   snet-vm  10.20.1.0/24  ── nsg-vm (22 from you, 80 from Internet)
                                               │      └── vm-web01 (+ NIC, public IP, disk)   [vm_enabled]
                                               ├──   snet-aks 10.20.16.0/20
                                               │      └── aks-training: 1 × B2s_v2, CNI overlay + Cilium
                                               ├── id-aks-training ── Network Contributor on snet-aks
                                               └── acrtraining42df89 ◄── AcrPull ── kubelet identity
                                             MC_rg-training-tf_aks-training_swedencentral (AKS-owned)
```

| File | What |
|---|---|
| `bootstrap/bootstrap.sh` | one-time state storage (az CLI — Terraform can't create its own backend) |
| `infra/versions.tf`, `backend.hcl` | provider pin `azurerm ~> 5.16`, remote state with Entra ID auth |
| `infra/network.tf` | VNet, 2 subnets (private by default), NSG + association |
| `infra/vm.tf` | nginx VM, reuses `02-vm/cloud-init.yaml` |
| `infra/acr.tf`, `infra/aks.tf` | registry, cluster, identities, role assignments |
| `infra/outputs.tf` | IP, ssh/kubectl commands, identity IDs |

## AWS → Azure Terraform mapping
| AWS (terraform-aws) | Azure (azurerm) |
|---|---|
| S3 backend + DynamoDB lock | `azurerm` backend: blob + **lease** lock (no table) |
| `provider "aws" { region, profile }` | `provider "azurerm" { features {} }` + `ARM_SUBSCRIPTION_ID`; auth from `az login` |
| `aws_vpc` / `aws_subnet` / `aws_security_group` | `azurerm_virtual_network` / `azurerm_subnet` / `azurerm_network_security_group` + `_association` |
| `aws_instance` (one resource) | `azurerm_linux_virtual_machine` + `azurerm_network_interface` + `azurerm_public_ip` |
| `aws_iam_role` + policy attachment | `azurerm_user_assigned_identity` + `azurerm_role_assignment` (role + scope) |
| `aws_eks_cluster` + `aws_eks_node_group` | `azurerm_kubernetes_cluster` (system pool inline) + optional `azurerm_kubernetes_cluster_node_pool` |

## 0. Prerequisites
```bash
source ~/work/azure-training/env.sh      # now also sets TF_RG, TFSTATE_*, ARM_SUBSCRIPTION_ID
echo $ARM_SUBSCRIPTION_ID                # must not be empty
az group list -o table                   # no rg-training-aks / rg-training-vm left over
```
Quota: VM (2 vCPU) + AKS node (2) = 4 of 4. Fine for apply; **AKS upgrades/pool changes need a
surge node** → set `vm_enabled = false` before those.

## 1. Bootstrap the state storage (once)
```bash
bash ~/work/azure-training/04-terraform/bootstrap/bootstrap.sh
```
What it does (read the script first): registers `Microsoft.Storage` (not registered on your
subscription yet), creates `rg-tfstate` + storage account with **shared keys disabled** (Entra ID
only), gives *you* `Storage Blob Data Contributor`, enables versioning, creates container `tfstate`.

Why the role? Being subscription **Owner** lets you manage the storage *account* (control plane),
but reading/writing *blobs* is data plane and needs a data role. Same split as ACR (AcrPull).
Cost: a few cents/month. Keep `rg-tfstate` between sessions; delete it only when the training ends.

## 2. Variables
```bash
cd ~/work/azure-training/04-terraform/infra
cp terraform.tfvars.example terraform.tfvars
sed -i "s#203.0.113.10/32#$(curl -s https://ifconfig.me)/32#" terraform.tfvars
cat terraform.tfvars
```

## 3. Init, plan, apply
```bash
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan               # expect: Plan: 16 to add (14 + 2 CI role assignments; needs ../foundation applied, see 05-github)
terraform apply tfplan                   # ~8-10 min (AKS is the slow part)
terraform output
```
Read the plan before applying. Things worth noticing in it:
- `azurerm_role_assignment.aks_subnet` is created **before** the cluster (`depends_on`).
- `node_provisioning_profile { mode = "Manual" }` — NAP off.
- `network_profile`: `overlay` + `cilium`.

Check the state landed remotely:
```bash
az storage blob list --account-name $TFSTATE_SA -c tfstate --auth-mode login -o table
```

## 4. Test the VM
```bash
curl http://$(terraform output -raw vm_public_ip)     # cloud-init needs ~1-2 min
$(terraform output -raw vm_ssh)
```

## 5. Deploy the app (same as phase 3, new cluster)
```bash
$(terraform output -raw aks_get_credentials)
kubectl get nodes -o wide

cd ~/work/azure-training/03-aks
az acr login -n $ACR
docker build -t $ACR_LOGIN_SERVER/hello-web:v1 --build-arg APP_VERSION=v1 app/
docker push $ACR_LOGIN_SERVER/hello-web:v1
export IMAGE=$ACR_LOGIN_SERVER/hello-web:v1
envsubst < k8s/deployment.yaml | kubectl apply -f -
kubectl apply -f k8s/service.yaml
kubectl get svc hello-web -w
```
If pods show `ErrImagePull … 401/403`: the AcrPull role assignment can take a few minutes to
propagate — wait and `kubectl rollout restart deploy/hello-web`.

## 6. Exercises
1. **Drift**: in the portal add an inbound rule to `nsg-vm` (e.g. port 8080). Run `terraform plan`
   → Terraform wants to remove it. That's why the NSG rules are inline in the resource.
2. **Toggle**: set `vm_enabled = false` in `terraform.tfvars`, `terraform plan` → 3 resources
   to destroy (VM, NIC, public IP), network stays. Apply it to free quota.
3. **Inspect identities**: compare `terraform output aks_kubelet_identity_object_id` with
   portal → `acrtraining42df89` → Access control (IAM) → Role assignments.
4. **Bonus — NAP / managed Karpenter**: [nap/README.md](nap/README.md).

## 7. Destroy (end of session)
```bash
cd ~/work/azure-training/04-terraform/infra
kubectl delete svc hello-web --ignore-not-found     # release the LB IP first
terraform destroy                                   # ~5-10 min
az group list -o table                              # rg-tfstate + NetworkWatcherRG stay
kubectl config delete-context aks-training
```
`terraform destroy` removes `rg-training-tf` contents and the cluster (→ `MC_*` goes too).
The state file stays in `rg-tfstate` (now almost empty) — next session: `terraform apply` again.

## Check yourself
1. Why did we use a user-assigned identity for the AKS control plane instead of system-assigned?
2. You're Owner of the subscription — why did bootstrap still need a role to write blobs?
3. What does `default_outbound_access_enabled = false` change, and why does the VM still reach the internet?
