
# Application RG is managed outside of terraform in scripts/bootstrap.sh 
# Why: 
data "azurerm_resource_group" "main" {
  name = "rg-${var.prefix}"
}

resource "azurerm_container_app_environment" "main" {
  name                = "cae-${var.prefix}"
  resource_group_name = data.azurerm_resource_group.main.name
  location            = data.azurerm_resource_group.main.location

}


resource "azurerm_container_app" "web" {
  name                         = "ca-${var.prefix}"
  resource_group_name          = data.azurerm_resource_group.main.name
  container_app_environment_id = azurerm_container_app_environment.main.id
  revision_mode                = "Single" # each deploy replaces the old version


  ingress {
    external_enabled           = true            
    target_port                = var.target_port 
    allow_insecure_connections = false           

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  

  template {
    # Scale to zero when idle
    min_replicas = 0
    max_replicas = 1

    container {
      name   = "web"
      image  = var.image
      cpu    = 0.25
      memory = "0.5Gi"
    }
  }
}
