variable "subscription_id" {
  description = "Azure subscription ID (az account show --query id -o tsv)."
  type        = string
}

variable "prefix" {
  # Needs to match the long-lived app resource group created by bootstrapper
  description = "Short name used in every resource name."
  type        = string
  default     = "webapp"
}

variable "image" {
  description = "Container image to run."
  type        = string
  default     = "mcr.microsoft.com/k8se/quickstart:latest"
}

variable "target_port" {
  description = "Port the container listens on. sample web app is hard-coded to 8080 for now."
  type        = number
  default     = 8080
}

variable "metrics_port" {
  description = "Port the app serves /metrics on. Not exposed by ingress; only the prom-agent sidecar scrapes it over localhost. Sample web app is hard-coded to 9091."
  type        = number
  default     = 9091
}

# Grafana Cloud: stack → Prometheus → Details ("Sending metrics" section).
variable "grafana_cloud_prom_url" {
  description = "Grafana Cloud Prometheus remote-write URL, ending in /api/prom/push."
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^https://[^/]+\\.grafana\\.net/api/prom/push$", var.grafana_cloud_prom_url))
    error_message = "Set the GRAFANA_CLOUD_PROM_URL environment secret (TF_VAR_grafana_cloud_prom_url) to your stack's remote-write URL (https://….grafana.net/api/prom/push)."
  }
}

variable "grafana_cloud_prom_user" {
  description = "Grafana Cloud Prometheus instance ID (numeric), used as the basic-auth username."
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^[0-9]+$", var.grafana_cloud_prom_user))
    error_message = "Set the GRAFANA_CLOUD_PROM_USER environment secret (TF_VAR_grafana_cloud_prom_user) to your stack's numeric Prometheus instance ID."
  }
}

variable "grafana_cloud_token" {
  # Stored in the GRAFANA_CLOUD_TOKEN environment secret;
  description = "Grafana Cloud access policy token"
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.grafana_cloud_token) > 0
    error_message = "Set the GRAFANA_CLOUD_TOKEN environment secret."
  }
}
