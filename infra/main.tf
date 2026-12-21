locals {
  common_tags = merge(
    {
      project     = var.project_name
      environment = var.environment
      managed_by  = "terraform"
    },
    var.tags
  )
}

resource "azurerm_resource_group" "main" {
  name     = "rg-${var.project_name}-${var.environment}"
  location = var.location
  tags     = local.common_tags
}

# Managed identity
resource "azurerm_user_assigned_identity" "api_user" {
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location

  name = "api_user"

  depends_on = [azurerm_container_registry.api_registry]
}

# Role assignments
resource "azurerm_role_assignment" "container_role" {
  scope                = azurerm_container_registry.api_registry.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.api_user.principal_id
}

# Container registry
resource "azurerm_container_registry" "api_registry" {
  name                = "chattyapiregistry"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "Basic"
  admin_enabled       = false
}