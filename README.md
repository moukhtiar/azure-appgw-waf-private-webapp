# Private Azure Web App behind Application Gateway WAF

> **Full Walkthrough:** See [project_architecture_operations_guide.md](./project_architecture_operations_guide.md) for the step-by-step design, build, and optimization guide.

This lab deploys a Linux web app (`httpd:2.4` container) with public access disabled and publishes it through Azure Application Gateway with a Web Application Firewall. It is written for OpenTofu with the AzureRM `~> 5.0` provider and supports both local runs and GitHub Actions OIDC deployments.

![Architecture diagram](appgw-waf-webapp-topology.png)

## How it works

1. Users connect to the Application Gateway public IP (`pip-appgw`) over HTTP.
2. The gateway applies the WAF policy (`waf-webapp`) and forwards requests over HTTPS to the web app.
3. The private DNS zone resolves the app's hostname to its private endpoint (`backwebappprivateendpoint`).
4. The web app sends outbound traffic through VNet integration (`webappssubnet`).

## Resources

| Resource | Name | Purpose |
|---|---|---|
| Resource group | `rg-webapp-dev-002` | Holds the lab, in South India |
| Virtual network | `vnet-webapp-dev-001` (`10.0.0.0/16`) | Lab network |
| Subnet | `webappssubnet` (`10.0.1.0/24`) | VNet integration (outbound) |
| Subnet | `privatesubnet` (`10.0.2.0/24`) | Private endpoint (inbound) |
| Subnet | `appgwsubnet` (`10.0.3.0/24`) | Application Gateway |
| App Service plan | `asp-webapp-dev-001-linux` (B1) | Compute for the web app |
| Web app | `webapp-dev-001-<suffix>` | Container app |
| Private endpoint and DNS zone | `backwebappprivateendpoint` / `privatelink.azurewebsites.net` | Private access to the app |
| Public IP | `pip-appgw` | Static Standard IP for Application Gateway |
| Application Gateway | `agw-webapp` (`WAF_v2`) | Public entry point |
| WAF policy | `waf-webapp` | Managed rules (`Microsoft_DefaultRuleSet` 2.1) and rate limiting |
| Log Analytics | `law-webapp` | Workspace for `diag-appgw` access and firewall logs |

## Files

| File | Contents |
|---|---|
| `provider.tf` | Provider versions (`azurerm` `~> 5.0`) and empty backend block for CI/CLI config |
| `main.tf` | Resource group, VNet, subnets, App Service, private endpoint, and DNS |
| `appgw.tf` | Application Gateway, public IP, WAF policy, Log Analytics, and diagnostic settings |
| `.github/workflows/tofu-azure.yml` | GitHub Actions OIDC `plan`/`apply` pipeline (with `azure-lab` approval) and optional `workflow_dispatch` destroy |

## Prerequisites

- [OpenTofu](https://opentofu.org/)
- Azure CLI
- An Azure subscription with permission to create these resources and register resource providers
- App Service quota for the B1 SKU in your region
- Remote state storage account (`sawebappstatedev32190`, container `tfstate` in `rg-webapp-state-dev`) if using the shared backend

## Deploy

### Via GitHub Actions (OIDC)

1. Authenticate with User-Assigned Managed Identity `uami-gh-tofu-appgw-lab` (`ARM_USE_OIDC`).
2. Push changes to `main` to trigger `plan` and `apply` (or run `workflow_dispatch` if enabled).
3. Approve the `azure-lab` environment review gate before `apply` or `destroy` executes.

### Via CLI

Sign in and select your subscription:

```bash
az login
az account set --subscription "<your-subscription-id>"
export ARM_SUBSCRIPTION_ID="<your-subscription-id>"