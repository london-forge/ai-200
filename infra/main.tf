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

data "azurerm_client_config" "current" {}

resource "azurerm_resource_group" "main" {
  name     = "rg-${var.project_name}-${var.environment}"
  location = var.location
  tags     = local.common_tags
}

# This group uses a separate location as westus2 doesn't have
#  available slots in the quota for an openai account.
resource "azurerm_resource_group" "openai" {
  name     = "rg-${var.project_name}-openai-${var.environment}"
  location = var.openai_location
  tags     = local.common_tags
}

# Managed identity
resource "azurerm_user_assigned_identity" "api_user" {
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  name                = "api_user"
}

resource "azurerm_user_assigned_identity" "ado_acr_push" {
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  name                = "id-ado-registry-deploy-dev"
}

# Role assignments
resource "azurerm_role_assignment" "container_app_contributor" {
  scope                = azurerm_container_app.chatty_api_app.id
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.ado_acr_push.principal_id
}

resource "azurerm_role_assignment" "container_role" {
  scope                = azurerm_container_registry.api_registry.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.api_user.principal_id
}

resource "azurerm_role_assignment" "registry_push" {
  scope                = azurerm_container_registry.api_registry.id
  role_definition_name = "AcrPush"
  principal_id         = azurerm_user_assigned_identity.ado_acr_push.principal_id
}

resource "azurerm_role_assignment" "deploy_sub_reader" {
  scope                = "/subscriptions/${data.azurerm_client_config.current.subscription_id}"
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.ado_acr_push.principal_id
}

resource "azurerm_role_assignment" "api_user_blob_contributor" {
  scope                = azurerm_storage_container.documents.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.api_user.principal_id
}

resource "azurerm_role_assignment" "api_user_ingest_queue_sender" {
  scope                = azurerm_servicebus_queue.ingest_jobs.id
  role_definition_name = "Azure Service Bus Data Sender"
  principal_id         = azurerm_user_assigned_identity.api_user.principal_id
}

# Logging
resource "azurerm_log_analytics_workspace" "api_log_workspace" {
  name                = "chattylogs"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  daily_quota_gb      = 1
  tags                = local.common_tags
}

# Container resources
resource "azurerm_container_registry" "api_registry" {
  name                = "chattyapiregistry"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "Basic"
  admin_enabled       = false
  tags                = local.common_tags
}

resource "azurerm_container_app_environment" "api_app_environment" {
  name                       = "chattyenvironment"
  location                   = azurerm_resource_group.main.location
  resource_group_name        = azurerm_resource_group.main.name
  log_analytics_workspace_id = azurerm_log_analytics_workspace.api_log_workspace.id
  tags                       = local.common_tags
}

resource "azurerm_container_app" "chatty_api_app" {
  name                         = "chattyapi"
  container_app_environment_id = azurerm_container_app_environment.api_app_environment.id
  resource_group_name          = azurerm_resource_group.main.name
  revision_mode                = "Single"

  template {
    # Temp container image for resource creation
    # The real image we need is pushed by another pipeline.
    container {
      name   = "tempcontainerapp"
      image  = "mcr.microsoft.com/k8se/quickstart:latest"
      cpu    = 0.25
      memory = "0.5Gi"

      env {
        name  = "STORAGE_URL"
        value = azurerm_storage_account.main.primary_blob_endpoint
      }

      env {
        name  = "SERVICE_BUS_URL"
        value = azurerm_servicebus_namespace.main.endpoint
      }

      env {
        name  = "AZURE_CLIENT_ID"
        value = azurerm_user_assigned_identity.api_user.client_id
      }
    }
  }

  ingress {
    target_port      = 8000
    external_enabled = true
    traffic_weight {
      percentage      = 100
      latest_revision = true
    }
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.api_user.id]
  }
  registry {
    server   = azurerm_container_registry.api_registry.login_server
    identity = azurerm_user_assigned_identity.api_user.id
  }
  depends_on = [azurerm_role_assignment.container_role]


  # Prevent terraform apply from stomping on images
  #  we're pushing via another pipeline.
  lifecycle {
    ignore_changes = [
      template[0].container[0].image
    ]
  }

  tags = local.common_tags
}

# Storage
resource "azurerm_storage_account" "main" {
  name                     = "chattymainstorage"
  resource_group_name      = azurerm_resource_group.main.name
  location                 = azurerm_resource_group.main.location
  account_tier             = "Standard"
  account_replication_type = "LRS"

  tags = local.common_tags
}

resource "azurerm_storage_container" "documents" {
  name                  = "documents"
  storage_account_id    = azurerm_storage_account.main.id
  container_access_type = "private"
}

# Service bus
resource "azurerm_servicebus_namespace" "main" {
  name                = "chattymainbus"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "Basic"

  tags = local.common_tags
}

resource "azurerm_servicebus_queue" "ingest_jobs" {
  name                 = "ingest_jobs"
  namespace_id         = azurerm_servicebus_namespace.main.id
  partitioning_enabled = false
}

# Cognitive services
resource "azurerm_cognitive_account" "openai" {
  name                  = "oai-chatty"
  resource_group_name   = azurerm_resource_group.openai.name
  location              = azurerm_resource_group.openai.location
  kind                  = "OpenAI"
  sku_name              = "S0"
  custom_subdomain_name = "oai-chatty"
}

resource "azurerm_cognitive_deployment" "embedding" {
  name                 = "text-embedding-3-small"
  cognitive_account_id = azurerm_cognitive_account.openai.id

  model {
    format  = "OpenAI"
    name    = "text-embedding-3-small"
    version = "1"
  }

  sku {
    name     = "GlobalStandard"
    capacity = 10
  }
}

resource "azurerm_cognitive_deployment" "chat" {
  name                 = "gpt-4o-mini"
  cognitive_account_id = azurerm_cognitive_account.openai.id

  model {
    format  = "OpenAI"
    name    = "gpt-4o-mini"
    version = "2024-07-18"
  }

  sku {
    name     = "GlobalStandard"
    capacity = 10
  }
}