# Same VM as phase 2, as code. count = 0/1 toggled by var.vm_enabled.
resource "azurerm_public_ip" "vm" {
  count               = var.vm_enabled ? 1 : 0
  name                = "pip-vm-web01"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = var.tags
}

resource "azurerm_network_interface" "vm" {
  count               = var.vm_enabled ? 1 : 0
  name                = "nic-vm-web01"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = var.tags

  ip_configuration {
    name                          = "ipconfig1"
    subnet_id                     = azurerm_subnet.vm.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.vm[0].id
  }
}

resource "azurerm_linux_virtual_machine" "web" {
  count                 = var.vm_enabled ? 1 : 0
  name                  = "vm-web01"
  location              = azurerm_resource_group.main.location
  resource_group_name   = azurerm_resource_group.main.name
  size                  = var.vm_size
  admin_username        = "azureuser"
  network_interface_ids = [azurerm_network_interface.vm[0].id]
  tags                  = var.tags

  disable_password_authentication = true
  admin_ssh_key {
    username   = "azureuser"
    public_key = file(pathexpand(var.ssh_public_key_path))
  }

  # Reuse the phase-2 cloud-init (nginx). Changing it forces VM re-creation (custom data is first-boot only).
  custom_data = base64encode(file("${path.module}/../../02-vm/cloud-init.yaml"))

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  # = the "Ubuntu2404" alias used with az vm create
  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  boot_diagnostics {} # managed storage: serial log / screenshot in the portal

  # make sure port 80/22 rules are attached before the VM boots and you start testing
  depends_on = [azurerm_subnet_network_security_group_association.vm]
}
