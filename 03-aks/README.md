# Phase 3 — AKS + ACR + tiny web app

```
app/ (Flask) → docker build (WSL) → docker push → ACR
                                                   │  AcrPull via kubelet managed identity (--attach-acr)
AKS (1 node) ◄─────────────────────────────────────┘
  Deployment hello-web (2 pods) ← Service type LoadBalancer ← Azure LB + public IP ← curl
```

```bash
source ~/work/azure-training/env.sh
cd ~/work/azure-training/03-aks
```

## 0. Quota + cost check (decide about the VM first)
Free subscription quota = 4 vCPUs in the region. VM (2) + 1 AKS node (2) = 4 → fits, but
**AKS upgrades add a surge node** which would then fail on quota. Recommended: delete phase 2.
```bash
az group delete -n $VM_RG --yes --no-wait
```
What phase 3 costs while running (rough, check Cost analysis next day):
AKS control plane (Free tier) **$0** · 1 × B2s_v2 node + its OS disk · Standard LB + public IP ·
ACR Basic (~$5/month, billed per day). Delete the RG at the end of each session (step 9).

## 1. Resource group
```bash
az group create -n $AKS_RG -l $LOCATION
```

## 2. Container registry (ACR ≈ ECR)
```bash
az acr create -g $AKS_RG -n $ACR --sku Basic
```
- One registry holds many repositories (`hello-web`, `api`, ...). In ECR every repo is created
  separately; in ACR a repo appears on first push.
- `--admin-enabled` is false by default — keep it. Admin user = shared username/password (bad).

## 3. Build and push the image
```bash
az acr login -n $ACR          # writes a short-lived token into docker's credential store (≈ aws ecr get-login-password | docker login)
docker build -t $ACR_LOGIN_SERVER/hello-web:v1 --build-arg APP_VERSION=v1 app/
docker push $ACR_LOGIN_SERVER/hello-web:v1
az acr repository list -n $ACR -o table
az acr repository show-tags -n $ACR --repository hello-web -o table
```
Alternative without local Docker (e.g. Cloud Shell or CI):
`az acr build -r $ACR -t hello-web:v1 --build-arg APP_VERSION=v1 app/` — builds inside ACR.

## 4. Create the AKS cluster (~5–8 min)
```bash
az aks create -g $AKS_RG -n $AKS \
  --tier free \
  --node-count 1 \
  --node-vm-size $AKS_NODE_SIZE \
  --network-plugin azure --network-plugin-mode overlay \
  --attach-acr $ACR \
  --ssh-access disabled
```
What each flag means:
- `--tier free` — control plane free, no SLA. `standard` = SLA + more API server capacity (paid). EKS has no free tier.
- `--node-count 1` — the **system node pool** (≈ EKS managed node group). Prod: ≥3 nodes across zones.
- `--network-plugin azure --network-plugin-mode overlay` — Azure CNI Overlay: pods get IPs from a
  private overlay range (10.244.0.0/16), not from the VNet. Saves VNet IPs. (EKS VPC CNI by default
  gives pods real VPC IPs — the *non-overlay* Azure CNI behaves like that.)
- `--attach-acr` — creates a role assignment: kubelet managed identity → `AcrPull` on the registry.
  No imagePullSecrets needed.
- `--ssh-access disabled` — no SSH to nodes. Debug with `kubectl debug node/...` instead.
- No `--vnet-subnet-id` → AKS creates its own VNet in the managed RG. Fine for training.

Look at what got created:
```bash
az aks show -g $AKS_RG -n $AKS --query "{k8s:kubernetesVersion, state:provisioningState, nodeRG:nodeResourceGroup, fqdn:fqdn}" -o table
az resource list -g MC_${AKS_RG}_${AKS}_${LOCATION} -o table
```
The `MC_...` **node resource group** holds the VM Scale Set (nodes), VNet, NSG, LB, public IPs,
managed identities. AKS owns it — **don't edit resources there by hand**; delete the cluster and it goes away.

## 5. Connect kubectl (≈ aws eks update-kubeconfig)
```bash
az aks get-credentials -g $AKS_RG -n $AKS
kubectl config current-context
kubectl get nodes -o wide
kubectl get pods -A          # system pods: coredns, konnectivity, azure-cns, csi drivers, metrics-server ...
```

## 6. Deploy the app
```bash
export IMAGE=$ACR_LOGIN_SERVER/hello-web:v1
envsubst < k8s/deployment.yaml | kubectl apply -f -
kubectl apply -f k8s/service.yaml
kubectl rollout status deploy/hello-web
kubectl get pods -o wide
kubectl get svc hello-web -w      # wait for EXTERNAL-IP (~1 min), Ctrl+C
```

## 7. Test
```bash
LB_IP=$(kubectl get svc hello-web -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
for i in $(seq 6); do curl -s http://$LB_IP/ | grep -o 'pod: [^<]*'; done   # both pods answer
curl -s http://$LB_IP/healthz
```
In the portal: MC_* RG → `kubernetes` Load Balancer → **Load balancing rules** / **Frontend IP**.
On AKS → **Kubernetes resources → Workloads / Services and ingresses** you can see pods without kubectl.

## 8. Practice a rolling update (v2)
```bash
docker build -t $ACR_LOGIN_SERVER/hello-web:v2 --build-arg APP_VERSION=v2 app/
docker push $ACR_LOGIN_SERVER/hello-web:v2
kubectl set image deploy/hello-web web=$ACR_LOGIN_SERVER/hello-web:v2
kubectl rollout status deploy/hello-web
curl -s http://$LB_IP/healthz
kubectl rollout undo deploy/hello-web        # rollback to v1
```

## 9. Cost control
Pause (keeps everything, stops node VM billing; LB/IP/disks/ACR still billed):
```bash
az aks stop  -g $AKS_RG -n $AKS
az aks start -g $AKS_RG -n $AKS
```
Full cleanup (deletes cluster, MC_* RG, ACR):
```bash
kubectl delete svc hello-web            # removes LB rule/IP cleanly first
az group delete -n $AKS_RG --yes --no-wait
az group list -o table                  # MC_* disappears a few min later
```

## Check yourself
1. Which identity pulls images from ACR, and where is its role assignment visible?
2. Why must you not edit the NSG in the `MC_*` resource group by hand?
3. What is the difference between `az aks stop` and deleting the resource group, cost-wise?
