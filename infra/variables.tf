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