# Phase 5 — GitHub Actions → AKS with OIDC (no secrets), runners on EKS

```
git push (03-aks/app/**)
  └─► GitHub queues job "runs-on: arc-azure"
        └─► ARC on EKS (arc-training) starts a runner pod (dind, no AWS rights)
              ├─ docker build + test
              ├─ azure/login: GitHub OIDC token ──► Entra ID
              │     federated credential on id-github-ci (rg-training-ci, 04-terraform/foundation)
              │     trusts ONLY  repo:israserg@<owner-id>/azure-training@<repo-id>:ref:refs/heads/main
              │     ◄── Azure access token (~1 h)
              ├─ az acr login + docker push        (AcrPush on acrtraining42df89)
              ├─ az aks get-credentials + kubectl  (AKS Cluster User Role on aks-training)
              └─ smoke test via LB IP
```
No Azure secret is stored anywhere: not in GitHub, not in EKS. The three IDs in GitHub are
*variables* (identifiers, not credentials).

| AWS (what you know) | Azure (this phase) |
|---|---|
| IAM OIDC provider `token.actions.githubusercontent.com` | not needed — trust is per identity |
| IAM role trust policy, condition on `sub` | **federated identity credential** on a managed identity, exact `subject` match |
| `aws-actions/configure-aws-credentials` with `role-to-assume` | `azure/login` with `client-id` / `tenant-id` / `subscription-id` |
| Policy attached to the role | `azurerm_role_assignment` (AcrPush, AKS Cluster User) |

Files: [../04-terraform/foundation/main.tf](../04-terraform/foundation/main.tf) (identity + trust),
[../04-terraform/infra/github-ci.tf](../04-terraform/infra/github-ci.tf) (roles),
[../.github/workflows/deploy-aks.yml](../.github/workflows/deploy-aks.yml) (pipeline),
`~/work/eks-arc/arc-azure.tf` (runner scale set).

**Order matters**: identity → roles → GitHub repo + variables → runner scale set (ARC registers
to an existing repo) → run.

## 1. Foundation: CI identity (once, keep it)
GitHub's OIDC subject contains numeric IDs, so `foundation/terraform.tfvars` needs two values (not secret):
`gh api repos/israserg/azure-training --jq '.id, .owner.id'` → repo ID, owner ID. The first `azure/login` failure also prints them in its subject.
```bash
source ~/work/azure-training/env.sh
cd ~/work/azure-training/04-terraform/foundation
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan        # expect 3 to add; check federated_subject
terraform apply tfplan
terraform output
```

## 2. Infra: grant the roles
```bash
cd ../infra
terraform plan -out=tfplan        # expect 2 to add: github_ci_acr_push, github_ci_aks_user
terraform apply tfplan
```
From now on `infra` needs the foundation to exist (data source). To build infra without it:
`github_ci_enabled = false` in terraform.tfvars.

## 3. GitHub repo (you push)
Keep it **private**: self-hosted runners on a public repo can run code from forks' pull requests.
```bash
cd ~/work/azure-training
git init -b main
git add .
git status                         # check: no terraform.tfvars, no .terraform/, no tfplan
git commit -m "Azure training: VM, AKS, Terraform, GitHub OIDC pipeline"
gh repo create israserg/azure-training --private --source . --push
```

## 4. GitHub variables (not secrets)
```bash
cd ~/work/azure-training/04-terraform/foundation
for v in AZURE_CLIENT_ID AZURE_TENANT_ID AZURE_SUBSCRIPTION_ID; do gh variable set $v -R israserg/azure-training --body "$(terraform output -raw $v)"; done
gh variable list -R israserg/azure-training
```

## 5. Runner scale set on EKS
```bash
cd ~/work/eks-arc
terraform plan -out=tfplan         # expect: helm_release.arc_azure[0] will be created (only that)
terraform apply tfplan
kubectl --context arn:aws:eks:eu-north-1:643220021564:cluster/arc-training get autoscalingrunnersets -n arc-runners
```
`arc-azure` should show `Running`, and a listener pod `arc-azure-…-listener` appears in `arc-systems`.
In GitHub: repo → Settings → Actions → Runners → scale set `arc-azure`.

## 6. Run it
```bash
cd ~/work/azure-training
gh workflow run deploy-aks.yml
gh run watch
```
Watch the runner pod on EKS while it runs:
`kubectl --context arn:aws:eks:eu-north-1:643220021564:cluster/arc-training get pods -n arc-runners -w`

Then change something in `03-aks/app/app.py`, commit, push → it deploys automatically.

## Troubleshooting
| Symptom | Cause / fix |
|---|---|
| Job stays "Queued" | Scale set not registered: check listener pod logs in `arc-systems`; label must be exactly `arc-azure` |
| `AADSTS700213: No matching federated identity record found` | Subject mismatch. The error and the `azure/login` log print the presented subject — compare with `terraform output federated_subject`. **GitHub now issues subjects with immutable IDs** (`repo:owner@OWNER_ID/repo@REPO_ID:ref:…`); put the IDs in `foundation/terraform.tfvars` (`github_owner_id`, `github_repo_id`) and `terraform apply`. Hit on 2026-12-06 |
| `AADSTS70021` / audience error | audience must be `api://AzureADTokenExchange` |
| `Unable to get ACTIONS_ID_TOKEN_REQUEST_URL` | Missing `permissions: id-token: write` |
| `sudo: command not found` in "Install Azure CLI" | Runner image lacks sudo — I haven't verified the ARC image on this; switch to a custom runner image or `pip install azure-cli` |
| `namespaces "arc-runners" not found` from `kubectl apply` | kubectl inside a pod uses the pod's namespace when the kubeconfig sets none. The workflow now sets `K8S_NAMESPACE=hello` explicitly. Hit on 2026-12-06 |
| `AuthorizationFailed` on push / get-credentials | Role assignment not yet propagated (wait 2–5 min, re-run) or infra applied with `github_ci_enabled = false` |
| `ErrImagePull 401` in AKS | kubelet AcrPull, not CI — see phase 4 step 5 |

## Cost & lifecycle
- `foundation/` (identity, free) and `arc-azure` (scales to zero) stay.
- `terraform destroy` in `infra/` each session removes the role assignments with ACR/AKS. Next
  session `terraform apply` recreates them — the client ID in GitHub stays valid.
- The workflow fails if AKS isn't up. That's expected; run it only when infra is applied.

## Hardening exercises (later)
1. **Least privilege on AKS**: Entra ID integration + Azure RBAC for Kubernetes,
   `local_account_disabled = true`; give `id-github-ci` *AKS RBAC Writer* on namespace `hello`
   only (needs `kubelogin` in the workflow).
2. **GitHub environments**: job `environment: aks-dev` with required reviewers; subject becomes
   `repo:israserg/azure-training:environment:aks-dev` → add a second federated credential.
3. **Custom runner image** with az + kubectl preinstalled (faster, no sudo/apt at run time).

## Check yourself
1. Where would an attacker need to be to get an Azure token for `id-github-ci`?
2. Why are AZURE_CLIENT_ID etc. variables, not secrets?
3. Why can the runner pod on EKS not touch AWS resources, even though it runs in your AWS account?
