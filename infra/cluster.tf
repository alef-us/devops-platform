data "azurerm_client_config" "current" {}

variable "api_client_ipv4" {
  description = "Trusted operator IPv4 address (without /32) for the public AKS API."
  type        = string
  validation {
    condition     = can(cidrnetmask("${var.api_client_ipv4}/32")) && var.api_client_ipv4 != "0.0.0.0"
    error_message = "Supply a single trusted IPv4 address, not a network or wildcard."
  }
}

variable "node_vm_size" {
  description = "System pool VM size approved for the subscription, region and budget."
  type        = string
}

resource "azurerm_container_registry" "lab" {
  name                   = var.name
  resource_group_name    = azurerm_resource_group.lab.name
  location               = azurerm_resource_group.lab.location
  sku                    = "Basic"
  admin_enabled          = false
  anonymous_pull_enabled = false
}

resource "azurerm_kubernetes_cluster" "lab" {
  name                      = "aks-${var.name}"
  resource_group_name       = azurerm_resource_group.lab.name
  location                  = azurerm_resource_group.lab.location
  dns_prefix                = var.name
  sku_tier                  = "Free"
  local_account_disabled    = true
  azure_policy_enabled      = true
  automatic_upgrade_channel = "patch"

  api_server_access_profile {
    authorized_ip_ranges = ["${var.api_client_ipv4}/32"]
  }

  node_provisioning_profile {
    mode = "Manual"
  }

  default_node_pool {
    name       = "system"
    vm_size    = var.node_vm_size
    node_count = 1
    max_pods   = 50
  }

  identity {
    type = "SystemAssigned"
  }

  azure_active_directory_role_based_access_control {
    tenant_id          = data.azurerm_client_config.current.tenant_id
    azure_rbac_enabled = true
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_policy      = "cilium"
    network_data_plane  = "cilium"
  }

  oms_agent {
    log_analytics_workspace_id      = azurerm_log_analytics_workspace.lab.id
    msi_auth_for_monitoring_enabled = true
  }
}

resource "azurerm_role_assignment" "image_pull" {
  scope                            = azurerm_container_registry.lab.id
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_kubernetes_cluster.lab.kubelet_identity[0].object_id
  skip_service_principal_aad_check = true
}
