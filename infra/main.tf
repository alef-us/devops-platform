variable "location" {
  description = "Approved Azure region for the disposable environment."
  type        = string
}

variable "name" {
  description = "Lowercase alphanumeric environment name; also used for the globally unique ACR name."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9]{4,19}$", var.name))
    error_message = "Use 5 to 20 lowercase alphanumeric characters starting with a letter."
  }
}

resource "azurerm_resource_group" "lab" {
  name     = "rg-${var.name}"
  location = var.location
}

resource "azurerm_log_analytics_workspace" "lab" {
  name                = "logs-${var.name}"
  resource_group_name = azurerm_resource_group.lab.name
  location            = azurerm_resource_group.lab.location
  sku                 = "PerGB2018"
  retention_in_days   = 30
}
