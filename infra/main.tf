
locals {

  # Render the prom yml, to then be stored as a secret. Config gets hashed alongside the grafana token/secret into the sidecar's env
  # so that a config/token change also creates a new revision (see CONFIG_SHA256 below).
  prom_agent_config = templatefile("${path.module}/prometheus-agent.yml.tftpl", {
    remote_write_url = var.grafana_cloud_prom_url
    username         = var.grafana_cloud_prom_user
    metrics_port     = var.metrics_port
  })
}

# Application RG is managed outside of terraform in scripts/bootstrap-tfstate.sh 
# Why: The app identity/principal is assigned its roles on the RG. This keeps the RG as a long-lived resource
# that can persist the bootstrapping steps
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

  # Mounted into the prom-agent sidecar by the "prom-config" Secret volume below.
  # each secret becomes a file named after it under /etc/prometheus.
  secret {
    name  = "prometheus-agent-config"
    value = local.prom_agent_config
  }

  secret {
    name  = "grafana-cloud-token"
    value = var.grafana_cloud_token
  }


  ingress {
    external_enabled           = true # Open to the internet
    target_port                = var.target_port
    allow_insecure_connections = false # http redirects to https

    # required even with revision_mode set to single: always route traffic to (the only) latest revision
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
    container {
      name   = "prom-agent"
      image  = "prom/prometheus:v3.16.0@sha256:e04987641b57704f408e31f6373ba4138ecf27cb4a165d24aabb6c38fddd0f06"
      cpu    = 0.25
      memory = "0.5Gi"
      # Run in agent mode so metrics do not persist/collect on a local tsdb, only forwarded to grafana instance
      args = ["--agent", "--config.file=/etc/prometheus/prometheus-agent-config"]

      # See prom_agent_config above. This ensures changes to the secret/config results in a revision. 
      env {
        name  = "CONFIG_SHA256"
        value = sha256("${local.prom_agent_config}\n${var.grafana_cloud_token}")
      }

      # attaching the volume to the actual prom-agent container
      volume_mounts {
        name = "prom-config"
        path = "/etc/prometheus"
      }
    }

    ## Volume made up of the secrets declared above
    volume {
      name         = "prom-config"
      storage_type = "Secret"
    }
  }
}
