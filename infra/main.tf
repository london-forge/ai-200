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
resource "azurerm_user_assigned_identity" "ai200_api_user" {
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location

  name = "ai200_api_user"

  depends_on = [azurerm_container_registry.ai200_acr]
}

# Role assignments
resource "azurerm_role_assignment" "ai200_container_role" {
  scope                = azurerm_container_registry.ai200_acr.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.ai200_api_user.principal_id
}

# Container registry
resource "azurerm_container_registry" "ai200_acr" {
  name                = "ai200_acr"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "Basic"
  admin_enabled       = false
}