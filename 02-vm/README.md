# Phase 2 — Virtual Machine with nginx (EC2 equivalent)

We build the network explicitly (instead of letting `az vm create` invent defaults) so you see
every piece. Run from this folder.

```bash
cd ~/work/azure-training/02-vm
source ../env.sh             # LOCATION, VNET, SUBNET, NSG, VM, VM_RG
RG=$VM_RG                    # short alias used in the commands below
```

## 1. Resource group
```bash
az group create -n $RG -l $LOCATION
```
Why: everything for this phase goes here, so cleanup is one command.

## 2. Network: VNet + subnet
```bash
az network vnet create -g $RG -n $VNET --address-prefixes 10.10.0.0/16 \
  --subnet-name $SUBNET --subnet-prefixes 10.10.1.0/24
```
AWS difference: an Azure subnet is regional (spans all availability zones). No per-AZ subnets.
No Internet Gateway or route table needed for outbound/inbound via public IP — Azure handles it.

## 3. NSG (security group) and rules
```bash
az network nsg create -g $RG -n $NSG

MYIP=$(curl -s https://ifconfig.me)
az network nsg rule create -g $RG --nsg-name $NSG -n allow-ssh-myip --priority 100 \
  --direction Inbound --access Allow --protocol Tcp \
  --source-address-prefixes "$MYIP/32" --destination-port-ranges 22

az network nsg rule create -g $RG --nsg-name $NSG -n allow-http --priority 110 \
  --direction Inbound --access Allow --protocol Tcp \
  --source-address-prefixes Internet --destination-port-ranges 80

# attach to the subnet (could also attach to the NIC — or both, then BOTH must allow)
az network vnet subnet update -g $RG --vnet-name $VNET -n $SUBNET --network-security-group $NSG
```
AWS differences:
- Rules have **priorities**; lowest number wins. There are also **Deny** rules (SGs are allow-only).
- Default rules exist at priority 65000+ (allow VNet traffic, allow outbound internet, deny all inbound).
  See them: `az network nsg rule list -g $RG --nsg-name $NSG --include-default -o table`
- Best practice: SSH only from your IP (done above). Even better in real life: Azure Bastion
  or no public IP at all — skipped here because Bastion costs money.

## 4. Create the VM
```bash
az vm create -g $RG -n $VM \
  --image Ubuntu2404 \
  --size Standard_B2ats_v2 \
  --vnet-name $VNET --subnet $SUBNET \
  --nsg "" \
  --public-ip-sku Standard \
  --admin-username azureuser \
  --generate-ssh-keys \
  --custom-data cloud-init.yaml
```
- `--nsg ""` = don't create a NIC-level NSG; we already protect the subnet.
- `--generate-ssh-keys` creates `~/.ssh/id_rsa{,.pub}` if missing (you have no key yet) and
  injects the public key. Password login is disabled.
- `Standard_B2ats_v2` (2 vCPU / 1 GiB, AMD) — current-gen burstable; believed free-tier eligible (750 h/month, 12 months) — verify on the portal's Free services page. Older B1s is not offered to this subscription.
- The command output shows `publicIpAddress`.

See the separate resources it created (vs. EC2 which hides most of these):
```bash
az resource list -g $RG -o table
```
You'll see: VM, NIC, OS disk, public IP — plus our VNet and NSG.

## 5. Test
```bash
IP=$(az vm show -d -g $RG -n $VM --query publicIps -o tsv)
curl http://$IP            # cloud-init may need ~1–2 min after the VM is "running"
ssh azureuser@$IP
#   on the VM:  cloud-init status --wait ; systemctl status nginx ; exit
```
Useful ops commands:
```bash
az vm get-instance-view -g $RG -n $VM --query "instanceView.statuses[].displayStatus"
az vm deallocate -g $RG -n $VM    # stop + release compute → no compute billing (≈ EC2 stop)
az vm start      -g $RG -n $VM
```
Gotcha: `az vm stop` only powers off the OS — **you still pay for compute**. Use `deallocate`.

## 6. Cleanup (do it before phase 3 — saves vCPU quota and money)
```bash
az group delete -n $RG --yes --no-wait
az group list -o table     # verify it is gone / Deleting
```

## Check yourself
1. Why did we need no Internet Gateway?
2. What happens if the NIC also has an NSG that doesn't allow port 80?
3. Difference between `az vm stop` and `az vm deallocate` for billing?
