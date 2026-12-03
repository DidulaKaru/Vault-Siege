output "public_ip" {
  value = azurerm_public_ip.app.ip_address
}

output "app_domain" {
  value = azurerm_public_ip.app.fqdn
}
