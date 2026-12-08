output "url" {
  description = "Public HTTPS URL of the app."
  value       = "https://${azurerm_container_app.web.ingress[0].fqdn}"
}
