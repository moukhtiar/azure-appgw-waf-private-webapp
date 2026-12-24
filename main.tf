
resource "azurerm_resource_group" "rg" {
  name     = "rg-webapp-dev-002"
  location = "South India"
}

# Random suffix to keep the web app name unique
resource "random_string" "random" {
  length  = 4
  upper   = false
  special = false
}

resource "azurerm_virtual_network" "azvnet" {
  name                = "vnet-webapp-dev-001"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  address_space       = ["10.0.0.0/16"]
}

# Outbound VNet integration
resource "azurerm_subnet" "webappssubnet" {
  name                 = "webappssubnet"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.azvnet.name
  address_prefixes     = ["10.0.1.0/24"]

  delegation {
    name = "delegation"
    service_delegation {
      name    = "Microsoft.Web/serverFarms"
      actions = ["Microsoft.Network/virtualNetworks/subnets/action"]
    }
  }
}

# Inbound private endpoint
resource "azurerm_subnet" "privatesubnet" {
  name                              = "privatesubnet"
  resource_group_name               = azurerm_resource_group.rg.name
  virtual_network_name              = azurerm_virtual_network.azvnet.name
  address_prefixes                  = ["10.0.2.0/24"]
  private_endpoint_network_policies = "Enabled"
}

# Linux App Service plan (P1v2)
resource "azurerm_service_plan" "appservice" {
  name                = "asp-webapp-dev-001-linux"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  os_type             = "Linux"
  sku_name            = "B1"
}

# Web App for Containers
resource "azurerm_linux_web_app" "webapp" {
  name                = "webapp-dev-001-${random_string.random.result}"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  service_plan_id     = azurerm_service_plan.appservice.id

  https_only                    = true
  public_network_access_enabled = false
  virtual_network_subnet_id     = azurerm_subnet.webappssubnet.id

  ftp_publish_basic_authentication_enabled       = false
  webdeploy_publish_basic_authentication_enabled = false

  site_config {
    always_on              = true
    ftps_state             = "Disabled"
    minimum_tls_version    = "1.2"
    vnet_route_all_enabled = true

    application_stack {
      docker_image_name   = "httpd:2.4"
      docker_registry_url = "https://index.docker.io"
    }
  }
}

resource "azurerm_private_dns_zone" "dnsprivatezone" {
  name                = "privatelink.azurewebsites.net"
  resource_group_name = azurerm_resource_group.rg.name
}

resource "azurerm_private_dns_zone_virtual_network_link" "dnszonelink" {
  name                = "link-vnet-webapp"
  private_dns_zone_id = azurerm_private_dns_zone.dnsprivatezone.id
  virtual_network_id  = azurerm_virtual_network.azvnet.id
}

resource "azurerm_private_endpoint" "privateendpoint" {
  name                = "backwebappprivateendpoint"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  subnet_id           = azurerm_subnet.privatesubnet.id

  private_dns_zone_group {
    name                 = "privatednszonegroup"
    private_dns_zone_ids = [azurerm_private_dns_zone.dnsprivatezone.id]
  }

  private_service_connection {
    name                           = "privateendpointconnection"
    private_connection_resource_id = azurerm_linux_web_app.webapp.id
    is_manual_connection           = false
    subresource_names              = ["sites"]
  }
}

output "url" {
  value = "https://${azurerm_linux_web_app.webapp.default_hostname}"
}