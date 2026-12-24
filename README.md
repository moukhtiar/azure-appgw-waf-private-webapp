# Private Azure Web App behind Application Gateway WAF

This lab deploys a Linux web app (`httpd:2.4` container) with public access disabled and publishes it through Azure Application Gateway with a Web Application Firewall. It is written for OpenTofu with the AzureRM 5.x provider.

![Architecture diagram](appgw-waf-webapp-topology.png)

## How it works

1. Users connect to the Application Gateway public IP over HTTP.
2. The gateway applies the WAF policy and forwards requests over HTTPS to the web app.
3. The private DNS zone resolves the app's hostname to its private endpoint.
4. The web app sends outbound traffic through VNet integration.

## Resources

| Resource | Name | Purpose |
|---|---|---|
| Resource group | `rg-ApressAzureTerraform-CH02` | Holds the lab, in South India |
| Virtual network | `vnet-Webapp` (`10.0.0.0/16`) | Lab network |
| Subnet | `webappssubnet` (`10.0.1.0/24`) | VNet integration (outbound) |
| Subnet | `privatesubnet` (`10.0.2.0/24`) | Private endpoint (inbound) |
| Subnet | `appgwsubnet` (`10.0.3.0/24`) | Application Gateway |
| App Service plan | `asp-ch02-linux` (B1) | Compute for the web app |
| Web app | `ApressTFWebApp-<suffix>` | Container app |
| Private endpoint and DNS zone | `privatelink.azurewebsites.net` | Private access to the app |
| Application Gateway | `agw-webapp` (WAF_v2) | Public entry point |
| WAF policy | `waf-webapp` | Managed rules and rate limiting |
| Log Analytics | `law-webapp` | Access and firewall logs |

## Files 

| File | Contents |
|---|---|
| `provider.tf` | Provider versions and settings |
| `main.tf` | Network, App Service, private endpoint and DNS |
| `appgw.tf` | Application Gateway, WAF policy and logging |

## Prerequisites

- [OpenTofu](https://opentofu.org/)
- Azure CLI
- An Azure subscription with permission to create these resources and register resource providers
- App Service quota for the B1 SKU in your region

## Deploy

Sign in and select your subscription:

```bash
az login
az account set --subscription "<your-subscription-id>"
export ARM_SUBSCRIPTION_ID="<your-subscription-id>"
```

On PowerShell, use `$env:ARM_SUBSCRIPTION_ID="<your-subscription-id>"`.

Then deploy:

```bash
tofu init
tofu fmt -check
tofu validate
tofu plan -out=tfplan
tofu apply tfplan
```

Review the plan before you apply it. The gateway can take several minutes to create.

## Test

```bash
curl -i "$(tofu output -raw appgw_url)"
```

A working deployment returns the Apache default page. If you get `502 Bad Gateway`, check the backend health:

```bash
az network application-gateway show-backend-health \
  --resource-group rg-ApressAzureTerraform-CH02 \
  --name agw-webapp
```

The `url` output points straight at the web app. It isn't reachable from the internet because public access is disabled.

## Troubleshooting

| Error | Fix |
|---|---|
| `Duplicate required providers configuration` | Keep the `terraform` and `provider` blocks in `provider.tf` only |
| `401 Unauthorized` with `additional quota` | Use a SKU or region where you have quota, or request an increase |

## Security notes

This is a lab setup. Before using it for anything real:

- Add a custom domain, an HTTPS listener and an HTTP to HTTPS redirect.
- Tune the WAF, then switch it from Detection to Prevention. Detection mode only logs.
- Don't commit state files, plan files or secrets.

## Clean up

Application Gateway and the App Service plan cost money while they exist.

```bash
tofu destroy
```
