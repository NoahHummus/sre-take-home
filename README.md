# sre-take-home

## Summary

An engineer needs their web application deployed to Azure, and a pipeline to keep it updated. Stuck to using Azure Free Tier.

- **Runtime**: Azure Container Apps
- **Infrastructure**: Terraform
- **Authentication**: OIDC from CI Actions to Azure, so there's no stored secret.
- **CI/CD**: GitHub Actions
- **Observability**: Grafana Dashboards w/ prometheus metrics
- **Single repo**: for the assignment, the app and infra live together. In practice the app would have its own repository.


## Architecture

```mermaid
flowchart LR
  dev[Developer] -->|push to main| appRepo[App repo: webapp/]
  appRepo --> ci[app-ci: test, build, publish]
  ci --> ghcr[(GHCR image :sha)]

  sre[SRE] -->|push to main| infraRepo[Infra repo: infra/]
  infraRepo --> cd[terraform-apply: approve, plan, apply]
  cd -->|OIDC login| ca
  cd -.->|state| state[(Storage account in rg-tfstate)]

  subgraph ca[Azure Container App ca-webapp in rg-webapp]
    web[web :8080 app, :9091 metrics]
    agent[prom-agent sidecar]
  end

  ghcr -->|image pulled| web
  user[Internet user] -->|HTTPS| ingress[Managed ingress] --> web
  agent -->|scrape localhost:9091| web
  agent -->|remote write| grafana[Grafana Cloud]
```

| Path | What it is |
| --- | --- |
| [webapp/](webapp/) | Go web app, unit test (that's right, one test), Dockerfile and a compose file to run it locally |
| [infra/](infra/) | Terraform: Container Apps environment, the container app and its Prometheus sidecar |
| [scripts/](scripts/) | One-time bootstrap: Terraform state, the long-lived resource group, the CI identity in Azure, the GitHub environment |
| [.github/workflows/](.github/workflows/) | `app-ci` (build and publish the image) and `terraform-apply` (deploy) |
| [grafana/](grafana/) | Dashboard to import into Grafana |
| [docs/setup.md](docs/setup.md) | Step-by-step setup |
| [docs/az-commands.md](docs/az-commands.md) | Common `az containerapp` commands: logs, status, restarts |

## CI/CD

[app-ci.yml](.github/workflows/app-ci.yml): any change to the `webapp/` directory starts the job. It runs tests and builds the application. On `main` it also publishes the image to the container registry, tagged with the short commit SHA (and `latest`).

[terraform-apply.yml](.github/workflows/terraform-apply.yml): any change to the `infra/` directory on `main` starts a job that waits for approval, then runs a Terraform plan and applies exactly that plan.

### How a change ships

**App change:** merge to `main` → `app-ci` tests and publishes `ghcr.io/noahhummus/sample-web-app:<short sha>` → set that tag as `image` in [infra/terraform.tfvars](infra/terraform.tfvars) and merge → `terraform-apply` waits for approval → the container app gets a new revision.

**Infra change:** merge to `main` → `terraform-apply` waits for approval → plan → apply.

## Authentication

**OIDC, no Azure secrets.** `terraform-apply` logs in as the service principal `gh-sre-take-home-terraform`, created by [bootstrap-ci.sh](scripts/bootstrap-ci.sh). Github provides an OIDC token, which is used to authenticate against Azure, but only if the token's subject matches the federated credential configured for the service principle. It mathes against the repo's `production` environment (`main` only, approval required). Any other branch, pull request, fork or repo is refused.


**Grants**

| Who | Role | Scope |
| --- | --- | --- |
| CI service principal | Contributor | `rg-webapp` |
| CI service principal | Storage Blob Data Contributor | `tfstate` container (state and lock) |
| Operator (you) | Storage Blob Data Contributor | State storage account, to run Terraform locally |

**Secrets** are GitHub `production` environment secrets, so only approved `terraform-apply` runs on `main` see them:

- `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `AZURE_CLIENT_ID`: IDs, not credentials. They're stored as secrets so they're masked in plan output.
- `GRAFANA_CLOUD_TOKEN`: the only real credential. It's mounted as a file in the Prometheus sidecar, so it's not in the rendered Prometheus config.
- `GRAFANA_CLOUD_PROM_URL`, `GRAFANA_CLOUD_PROM_USER`: the remote write endpoint and instance ID.

**Other stuff**

- **Terraform state:** Entra ID only, with storage account keys disabled.
- **GHCR:** images are pushed with `GITHUB_TOKEN` and pulled anonymously, because the image is public.
- **Grafana Cloud:** the sidecar uses basic auth with the instance ID and token.
- **Web app:** public, no auth. `/metrics` isn't routed by the ingress, only the 8080 port for the application routes.

## Setup

Full steps, with what each script creates and how to do it by hand: [docs/setup.md](docs/setup.md). The short version:

```sh
az login
gh auth login

SA=tfstate$RANDOM ./scripts/bootstrap-tfstate.sh
./scripts/bootstrap-ci.sh
./scripts/bootstrap-github.sh

# Values from grafana.com → your stack → Prometheus → Details
gh secret set GRAFANA_CLOUD_TOKEN --env production
gh secret set GRAFANA_CLOUD_PROM_URL --env production
gh secret set GRAFANA_CLOUD_PROM_USER --env production

# First deploy: commit the generated backend config, then approve the run in Actions
git add infra/backend.hcl && git commit -m "configure terraform backend" && git push origin main
```

## Observability

The app records two metrics of its own:

- `http_requests_total{method, route, status}`: a counter
- `http_request_duration_seconds{method, route}`: a histogram

The route label is the registered route, not the raw URL path, so random URLs can't create unbounded label values.

### Dashboard

Hosted in grafana cloud:
https://chipperlake1941.grafana.net/goto/szsqtl

Dashboard can be imported from
[grafana/webapp-dashboard.json](grafana/webapp-dashboard.json)


### SLI / SLO / SLA

| | Definition | Target |
| --- | --- | --- |
| **SLI** (what we measure) | Share of requests completed within 250 ms | n/a |
| **SLO** (our internal goal) | SLI over a rolling 7 days | ≥ 99% |
| **SLA** (what we promise customers) | SLI over a rolling 7 days | ≥ 95%, or the customer gets a 10% service credit |

The SLO leaves an **error budget** of 1%: out of 10,000 requests in 7 days, 100 can be slower than 250 ms.

The SLI in PromQL:

```promql
sum(increase(http_request_duration_seconds_bucket{job="web", le="0.25"}[7d]))
/
sum(increase(http_request_duration_seconds_count{job="web"}[7d]))
```

The 7-day window fits within the metric retention of Grafana 

#### Alert idea: error budget burning too fast

Page someone when the budget is being spent at more than 14.4 times the sustainable rate, meaning more than 14.4% of requests are slow. At that rate the whole 7-day budget is gone in about 12 hours.

```promql
(
  1 - sum(rate(http_request_duration_seconds_bucket{job="web", le="0.25"}[1h]))
    / sum(rate(http_request_duration_seconds_count{job="web"}[1h]))
) > (14.4 * 0.01)
and
(
  1 - sum(rate(http_request_duration_seconds_bucket{job="web", le="0.25"}[5m]))
    / sum(rate(http_request_duration_seconds_count{job="web"}[5m]))
) > (14.4 * 0.01)
and
sum(increase(http_request_duration_seconds_count{job="web"}[1h])) > 100
```

## Improvements

- Support plan in PR comment before merge to prod
- Implement dev/prod/staging environments
- Implement hardening on web server (timeouts and security headers)
- Implement proper unit test coverage, and integration tests as app expands
- Implement container security scanner in CI
- Implement WAF in front of ingress
- Implement custom domain with certificate
- Implement better Prometheus metrics. Support tenant/customer labels, customer dashboard
- Implement multiple revisions supporting slow rollout upgrades
- Implement Azure health checks
- Implement Log Analytics workspace, or log collection stack
- Implement Prometheus alerts, with on-call paging integration
- Proxy metrics/data
- Refine SLI/SLO/SLA as app develops, ensuring metrics/alerts adapt
- Expose source IP for application logs

## Decisions (in caveman speak)

- Why App containers?
- Why Terraform?
- Why GitHub registry?
- Why OIDC?
- Why Prometheus?
- Why replica min/max?
- Why revisions single?
- Why no lower environments?
- Why cloud Grafana?
- Why no log solution?
- Why RG outside Terraform
- Why bootstrap scripts over Terraform
- What about secrets?
