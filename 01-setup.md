# Phase 1 — Setup

## 1. Install the Azure CLI (WSL / Ubuntu)
```bash
curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash
az version
```

## 2. Log in
Use the interactive browser flow (opens Windows browser, redirects to localhost which WSL2 forwards).
Do NOT use `--use-device-code`: with **security defaults** enabled (on by default in new tenants)
it fails with `AADSTS530035 Access has been blocked by security defaults` — device code flow is
treated as risky (common phishing vector). Never disable security defaults to work around it.
```bash
az login
az account list -o table          # all subscriptions you can see
az account show -o table          # the active one
# if you have several:
# az account set --subscription "<name-or-id>"
```

## 3. Concepts to know before creating anything
- **Tenant**: your Entra ID directory (identities live here).
- **Subscription**: billing + quota boundary. All resources live in one.
- **Resource Group**: every resource must be in exactly one RG. An RG has a location, but it can
  hold resources from other regions (avoid that for clarity). Lifecycle unit: delete RG = delete all.
- **Resource providers**: Azure services must be registered on the subscription before use
  (`Microsoft.Compute`, `Microsoft.ContainerService`, ...). The CLI usually auto-registers them,
  but on fresh subscriptions you sometimes need to do it manually (see step 4).

## 4. Register providers we will need (idempotent, 1–3 min) — BEFORE the quota check:
without Microsoft.Compute registered, `az vm list-usage` silently returns `[]`
```bash
for p in Microsoft.Compute Microsoft.Network Microsoft.ContainerService Microsoft.ContainerRegistry Microsoft.OperationalInsights; do
  az provider register --namespace $p
done
az provider list -o table --query "[?contains('Microsoft.Compute Microsoft.Network Microsoft.ContainerService Microsoft.ContainerRegistry', namespace)].{ns:namespace, state:registrationState}"
```

## 5. Pick a region and check quota
Free/trial subscriptions have small vCPU quotas per region (often ~4 total vCPUs). Check:
```bash
az account list-locations -o table --query "[?metadata.regionType=='Physical'].{name:name, display:displayName}"

source ~/work/azure-training/env.sh   # sets LOCATION=swedencentral
az vm list-usage -l $LOCATION -o table \
  --query "[?localName=='Total Regional vCPUs' || contains(localName,'Bsv2') || contains(localName,'Basv2')].{name:localName, used:currentValue, limit:limit}"
```
Look at **Total Regional vCPUs** and the **Bsv2 / Basv2 Family vCPUs** (B-series v2, which we'll use).
Family limits are named like `standardBsv2Family`, so a filter on "cores" misses them.

Check the cheap sizes we plan to use are offered in that region for your subscription:
```bash
az vm list-skus -l $LOCATION --resource-type virtualMachines --size Standard_B -o table \
  --query "[?name=='Standard_B2ats_v2' || name=='Standard_B2s_v2'].{name:name, restrictions:restrictions[0].reasonCode}"
```
Empty `restrictions` = available. `NotAvailableForSubscription` = pick another region.

## 6. Set CLI defaults (optional, saves typing)
```bash
az config set defaults.location=$LOCATION
az config set core.output=table
```
Done when: `az account show` works, you chose a region, and B-series sizes are available there.
