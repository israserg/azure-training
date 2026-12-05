# Phase 4 bonus — Node Auto Provisioning (NAP) = managed Karpenter on AKS

Do this **after** the Terraform AKS cluster from phase 4 works. You change the cluster to NAP,
then watch Karpenter add a node when pods are pending and remove it when they're gone.

Sources (read 2026-12-05): learn.microsoft.com/azure/aks/node-autoprovision,
…/node-autoprovision-node-pools, …/node-autoprovision-aksnodeclass,
…/node-auto-provisioning-networking, …/use-node-auto-provisioning.

## EKS Karpenter vs AKS NAP

| | EKS (self-installed Karpenter) | AKS NAP |
|---|---|---|
| Install | Helm chart, IAM role, SQS interruption queue | `node_provisioning_profile { mode = "Auto" }` — AKS runs it |
| Where the controller runs | Pods in your cluster | AKS-managed control plane (you don't see the pods) |
| NodePool | `karpenter.sh/v1` | same `karpenter.sh/v1` |
| Node class | `EC2NodeClass` | `AKSNodeClass` (`karpenter.azure.com/v1beta1`) |
| Size selection keys | `karpenter.k8s.aws/instance-family` … | `karpenter.azure.com/sku-family`, `sku-name`, `sku-cpu` … |
| Logs | `kubectl logs -n kube-system deploy/karpenter` | events: `kubectl get events -A --field-selector source=karpenter` (+ `karpenter-events` control-plane log category) |

## Constraints (read before you start)
- **Networking:** Azure CNI **Overlay** (or Node Subnet). Kubenet and Calico network policy are
  **not** supported. Cilium dataplane is supported and recommended — we use it.
- **A NAP cluster can't be stopped** (`az aks stop` not allowed) → **delete it at end of session**.
- Managed identity only (no service principal). az CLI ≥ 2.76.0 (you have 2.94).
- **Quota:** 4 regional vCPUs. System node (2) + one NAP node (2) = 4. That's why the NodePool has
  `limits.cpu: "2"` — Karpenter itself stops before Azure quota errors.
- Default NAP pools (`default`, `system-surge`) allow D-family sizes we can't rely on → we set
  default pools to **None** and create our own `training` NodePool.

## 1. Turn NAP on in the phase-4 Terraform
[../infra/aks.tf](../infra/aks.tf) already has everything wired to one switch. The cluster uses
Overlay + Cilium from day one, so enabling NAP *should* not force cluster re-creation (not yet verified as an in-place update — check the plan).
In `../infra/terraform.tfvars`:
```hcl
vm_enabled  = false   # free 2 vCPUs: system node (2) + NAP node (2) = 4 = quota
nap_enabled = true
```
What changes (`terraform plan` shows it — checked against your subscription on 2026-12-05):
- `node_provisioning_profile { mode = "Manual" → "Auto", default_node_pools = "None" }`
- `default_node_pool.only_critical_addons_enabled = true` → taints the system pool
  `CriticalAddonsOnly`, so app pods must go to NAP nodes. This may rotate the system pool via
  `temporary_name_for_rotation` (needs 2 spare vCPUs — another reason the VM must be off).
- VM, NIC, public IP destroyed.
- Original `az aks create` CLI variant below is for trying NAP without Terraform.

```bash
cd ~/work/azure-training/04-terraform/infra
terraform plan -out=tfplan      # read it: look for "must be replaced" on the cluster — there should be none
terraform apply tfplan
```

CLI equivalent, if you want to try NAP before the Terraform part:
```bash
az aks create -g $AKS_RG -n $AKS --tier free \
  --node-count 1 --node-vm-size $AKS_NODE_SIZE \
  --nodepool-taints CriticalAddonsOnly=true:NoSchedule \
  --network-plugin azure --network-plugin-mode overlay --network-dataplane cilium \
  --node-provisioning-mode Auto --node-provisioning-default-pools None \
  --ssh-access disabled
```

## 2. Inspect what NAP installed
```bash
az aks get-credentials -g $AKS_RG -n $AKS --overwrite-existing
kubectl api-resources | grep -i karpenter          # nodepools, nodeclaims, aksnodeclasses
kubectl get nodepools,aksnodeclasses               # expect empty (default pools = None)
kubectl explain aksnodeclass.spec.imageFamily      # confirm allowed values before applying
kubectl get nodes -L kubernetes.azure.com/mode     # only the VMSS system node
```

## 3. Apply the NodePool and node class
```bash
cd ~/work/azure-training/04-terraform/nap
kubectl apply -f k8s/aksnodeclass.yaml -f k8s/nodepool.yaml
kubectl get nodepool training -o yaml | grep -A10 'status:'   # should become Ready
```

## 4. Scale up — watch Karpenter create a node
Open a second terminal: `kubectl get nodeclaims,nodes -w`
```bash
kubectl apply -f k8s/inflate.yaml
kubectl scale deploy/inflate --replicas 3          # 3 × 500m → pending (system node is tainted)
kubectl get pods -l app=inflate -o wide
kubectl get events -A --field-selector source=karpenter --sort-by=.lastTimestamp | tail
kubectl describe nodeclaim                         # which SKU was chosen and why
```
Expected: one NodeClaim → a new node (~1–3 min) → pods Running. In the portal it appears in the
`MC_*` RG as a **standalone VM** (not in a VM Scale Set — that's how NAP differs from node pools).

## 5. Hit the limit
```bash
kubectl scale deploy/inflate --replicas 6          # needs ~3 vCPU > limits.cpu 2
kubectl get pods -l app=inflate | grep Pending
kubectl get events -A --field-selector source=karpenter | tail   # look for limit-exceeded messages
```
This is the safety net: without `limits.cpu` Karpenter would try another VM and fail on Azure quota.

## 6. Scale down — watch consolidation
```bash
kubectl scale deploy/inflate --replicas 0
kubectl get nodeclaims,nodes -w                    # node removed ~1 min after it's empty
```

## 7. Cleanup
```bash
kubectl delete -f k8s/inflate.yaml -f k8s/nodepool.yaml -f k8s/aksnodeclass.yaml   # NAP nodes go away
az group delete -n $AKS_RG --yes --no-wait        # remember: a NAP cluster can't be stopped
```

## If a NodeClaim fails
`kubectl describe nodeclaim <name>` → look at conditions:
- `SKUNotAvailable` / restricted → the size isn't offered to this subscription; adjust `sku-name`.
- quota / `OperationNotAllowed` → vCPU quota hit; check `az vm list-usage -l $LOCATION -o table`.
- B-series excluded by NAP → remove `Standard_B2s_v2` and keep `Standard_D2s_v5` (I haven't
  verified NAP accepts burstable B-series; the docs examples use D-family).

## Check yourself
1. Why does the system pool need the `CriticalAddonsOnly` taint for this exercise?
2. What does `limits.cpu` protect you from on a free subscription?
3. NAP nodes vs `default_node_pool` nodes: which Azure resource backs each one?
