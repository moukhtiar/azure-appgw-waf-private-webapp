# Private Azure Web App Behind Application Gateway WAF

## A Field Guide to Designing, Building, and Optimizing with OpenTofu & GitHub Actions OIDC

**Author:** [Muktar Mohamed](https://www.linkedin.com/in/muktar-mo/)

**Stack:** Microsoft Azure · OpenTofu (`azurerm` \~> 5.0) · GitHub Actions OIDC · Linux Container (`httpd:2.4`)

**Repository:** [moukhtiar/azure-appgw-waf-private-webapp](https://github.com/moukhtiar/azure-appgw-waf-private-webapp)

## Section 1: Architecture & Design Philosophy

Most web app demos expose an Azure App Service directly to the public internet. In production—and in any environment following Zero Trust principles—the application tier should never be directly reachable from outside your network perimeter.

This project implements a **private-by-default ingress architecture**:

```
Internet Users
      │
      ▼
Application Gateway WAF_v2 (Public IP)
  ├── WAF Policy (DRS 2.1 + Rate Limiting)
  ├── Diagnostic Logs ──► Log Analytics Workspace
  └── Backend Setting (HTTPS 443 + Health Probe)
            │
            ▼ (Private DNS resolves App Service FQDN to private IP)
      Private Endpoint (privatesubnet)
            │
            ▼
      Azure App Service (Linux httpd:2.4, Public Access: OFF)

```

### Why These Design Choices?

* **Zero Public Surface on Compute:** Disabling public network access on the App Service ensures that even if someone discovers the default `*.azurewebsites.net` URL, they cannot bypass the Web Application Firewall (WAF). All traffic is forced through Application Gateway.

* **Private Endpoint + Private DNS Zone:** Rather than relying on IP allow-listing (which is brittle and keeps the public endpoint open), a Private Endpoint drops the App Service onto an internal VNet subnet (`privatesubnet`). A linked Private DNS Zone ensures the Application Gateway resolves the app's FQDN directly to that private IP over the Azure backbone.

* **OpenTofu Over Click-Ops:** Building the stack as Infrastructure as Code (IaC) makes teardowns and clean redeployments repeatable. Pinning the `azurerm` provider (`~> 5.0`) avoids unexpected breaking changes between runs.

* **Passwordless CI/CD (OIDC):** Storing long-lived Azure client secrets or service principal keys in GitHub is a common breach vector. Using OpenID Connect (OIDC) federation with a User-Assigned Managed Identity (`uami-gh-tofu-appgw-lab`) eliminates stored secrets altogether—GitHub exchanges a short-lived token for Azure access on every run.

## Section 2: Prerequisites & Foundation Setup

Before deploying the application stack, you need two foundational pieces that live *outside* the main application state lifecycle: **remote state storage** and **identity/CI-CD trust**.

### 1. Remote State Storage

Local `terraform.tfstate` files break down as soon as you run automation in CI/CD. Create a dedicated, isolated resource group and storage account so tearing down your app never deletes your state:

* **Resource Group:** `rg-webapp-state-dev`

* **Storage Account:** `sawebappstatedev32190`

* **Container:** `tfstate`

* **State Blob:** `appgw-waf-webapp.tfstate`

**Why separate the state RG?** If you run `tofu destroy` against the application stack (`rg-webapp-dev-002`), the state container remains intact and cleanly tracks the empty state instead of destroying itself mid-run.

### 2. User-Assigned Managed Identity & OIDC Federation

Create a User-Assigned Managed Identity in Azure:

* **Name:** `uami-gh-tofu-appgw-lab`

* **Client ID:** `1fd8eeaa-ca19-4bfd-b2e6-848c1ef12385`

* **Role Assignment:** Scope RBAC permissions narrowly to the target subscription/resource group and storage container (`ARM_USE_OIDC=true`).

Configure a **Federated Identity Credential** trusting your GitHub repository with the environment subject claim:

```
repo:moukhtiar/azure-appgw-waf-private-webapp:environment:azure-lab

```

### 3. Hardening the GitHub Environment (`azure-lab`)

Because GitHub OIDC subject claims are mutually exclusive between *environment* and *branch*, the Azure federated credential alone only verifies that a job ran inside `azure-lab`—it doesn't know which branch triggered it. You enforce branch scoping on the GitHub side:

1. Navigate to **Settings → Environments → `azure-lab`**.

2. Enable **Required reviewers** (manual approval gate before `apply` or `destroy`).

3. Under **Deployment branches and tags**, select **Selected branches and tags** and add **`main`** only.

4. Keep **Environment secrets** empty—pure OIDC requires zero stored secrets.

## Section 3: Building the Infrastructure Stack

The active deployment lives in **`rg-webapp-dev-002`** (South India region) and contains four core layers:

### 1. Networking & DNS

* **Virtual Network:** Segmented into dedicated subnets—one for Application Gateway (`WAF_v2` requires its own dedicated subnet) and one for Private Endpoints (`privatesubnet`).

* **Private DNS Zone:** Linked to the VNet so the gateway resolves the App Service FQDN internally rather than over public DNS.

### 2. Compute (Private App Service)

* **Runtime:** Linux container running Apache HTTP Server (`httpd:2.4`).

* **Exposure:** Public network access disabled.

* **Connectivity:** Exposed to the VNet via a Private Endpoint in `privatesubnet`.

### 3. Edge Security (Application Gateway WAF_v2)

* **Frontend:** Public IP with HTTP listener (port 80) for the lab baseline (production setups should terminate TLS on HTTPS 443).

* **Backend Settings:** HTTPS 443 with an active health probe verifying backend reachability over the Private Endpoint.

* **WAF Policy:** Configured with `Microsoft_DefaultRuleSet` 2.1 and a custom **rate-limiting rule** (300 requests/minute per client IP). In this lab, WAF runs in **`Detection`** mode to log matches without dropping legitimate traffic while baselining.

### 4. Observability

* **Log Analytics Workspace (`law-webapp`):** Receives Application Gateway access logs and `ApplicationGatewayFirewallLog` entries via diagnostic settings. Keeping diagnostics wired from day one gives you immediate visibility into blocked requests, backend response times, and health probe failures.

## Section 4: CI/CD Lifecycle & State Hygiene

With GitHub Actions OIDC and the `azure-lab` environment gate in place, every change follows a controlled lifecycle:

1. **Plan & Review:** OpenTofu initializes against `appgw-waf-webapp.tfstate` in `sawebappstatedev32190` using `ARM_USE_OIDC`.

2. **Environment Approval:** The workflow pauses at the `azure-lab` gate until an authorized reviewer approves.

3. **Apply / Redeploy:** Once approved, OpenTofu applies changes to `rg-webapp-dev-002` with zero long-lived credentials exposed in logs or repo settings.

### Verification Checklist

After every deployment, confirm three signals:

* **End-to-End Traffic:** Hitting the Application Gateway frontend public IP returns `200 OK` with the Apache (`httpd:2.4`) default page.

* **Backend Pool Health:** Application Gateway reports the App Service backend pool as **`Healthy`** over the Private Endpoint.

* **State Alignment:** Verify no orphaned resource groups or stale `.tfstate` blobs exist outside `appgw-waf-webapp.tfstate`.

## Section 5: Production Hardening & Optimization

Moving from a verified lab to a production-grade deployment requires tightening four areas—security enforcement, identity boundaries, latency, and cost.

### 1. Moving WAF from `Detection` to `Prevention` Without Breaking Traffic

Never flip a brand-new app straight into `Prevention` mode without baselining:

* **Query Logs First:** Inspect `ApplicationGatewayFirewallLog` in Log Analytics (`law-webapp`) to spot noisy `Microsoft_DefaultRuleSet` 2.1 rules triggering false positives.

* **Targeted Exclusions:** Create narrow rule exclusions for specific parameters or paths rather than disabling entire rule groups.

* **Bounded Inspection:** Keep request-body inspection capped for simple read-heavy apps to reduce CPU overhead on the gateway.

### 2. Controlling WAF_v2 Latency on Small Apps

Application Gateway `WAF_v2` can add noticeable delay on lightweight containers if left on defaults:

* **Avoid Scale-from-Zero Spikes:** Set **`min_capacity >= 2`** on autoscale (if budget allows) so bursts don't wait on cold instance spin-up.

* **Keep Containers Warm:** Enable **Always On** in App Service so `httpd` (or your runtime) doesn't go idle between health probes or traffic lulls.

* **HTTP/2 & Keep-Alives:** Terminate TLS on the gateway with HTTP/2 enabled and keep backend HTTPS connections warm over the Private Endpoint.

* **Measure the Right Metric:** Compare *gateway total time* against *backend response time* in Log Analytics access logs so you know whether latency is coming from WAF inspection or the container itself.

* **Consider Azure Front Door + WAF:** If you don't strictly need regional App Gateway features (private VNet-integrated backend pools, cookie affinity, or complex L7 path routing), Front Door terminates TLS and runs WAF at the global edge—often lowering round-trip latency for small apps.

### 3. Production CI/CD & Identity Upgrades

* **Split `plan` and `apply`:** Use separate User-Assigned Managed Identities and GitHub environments—a read-only identity for pull request `plan` runs, and a write-scoped identity strictly for post-merge `apply` runs on `main`.

* **Disable Admin Bypass:** In the `azure-lab` (or `prod`) environment settings, uncheck *Allow administrators to bypass configured protection rules* so even repo owners cannot skip approvals.

* **Enforce HTTPS on the Frontend:** Replace the lab HTTP 80 listener with an HTTPS 443 listener backed by certificates in Azure Key Vault.

## Quick Reference Card

| Component | Lab Value / Setting | 
| ----- | ----- | 
| **Region** | South India | 
| **App Resource Group** | `rg-webapp-dev-002` | 
| **State Storage** | `rg-webapp-state-dev` / `sawebappstatedev32190` / `tfstate` / `appgw-waf-webapp.tfstate` | 
| **IaC Tool & Provider** | OpenTofu (`azurerm` \~> 5.0) | 
| **OIDC Identity** | `uami-gh-tofu-appgw-lab` (`1fd8eeaa-ca19-4bfd-b2e6-848c1ef12385`) | 
| **GitHub Gate** | `azure-lab` (Required reviewers + `main` branch only + 0 stored secrets) | 
| **WAF Policy** | `Microsoft_DefaultRuleSet` 2.1 + 300 req/min rate limit (`Detection` mode in lab) | 
| **App Runtime** | Linux App Service container (`httpd:2.4`), Public Access **OFF** | 
