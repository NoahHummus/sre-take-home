# Common `az containerapp` commands

The app is `ca-webapp` in resource group `rg-webapp`, with two containers: `web` and `prom-agent`. `-n` is short for `--name` and `-g` for `--resource-group`.

## Logs

```sh
# Stream the app's stdout/stderr (drop --follow to print the last lines and exit)
az containerapp logs show -n ca-webapp -g rg-webapp --container web --follow --tail 50

# The Prometheus sidecar: check here first if metrics stop reaching Grafana
az containerapp logs show -n ca-webapp -g rg-webapp --container prom-agent --follow --tail 50

# Platform events: image pulls, container starts, crashes, probe failures, scaling
az containerapp logs show -n ca-webapp -g rg-webapp --type system --follow
```

## Status, URL and revisions

```sh
# Public URL
az containerapp show -n ca-webapp -g rg-webapp --query properties.configuration.ingress.fqdn -o tsv

# Image currently deployed
az containerapp show -n ca-webapp -g rg-webapp --query "properties.template.containers[?name=='web'].image" -o tsv

# Revisions: which one is active, its health and running state
az containerapp revision list -n ca-webapp -g rg-webapp -o table

# Running replicas (none when scaled to zero)
az containerapp replica list -n ca-webapp -g rg-webapp -o table
```

## Restarting

```sh
# Restart the active revision, e.g. after a sidecar gets stuck
REV=$(az containerapp revision list -n ca-webapp -g rg-webapp --query "[?properties.active].name | [0]" -o tsv)
az containerapp revision restart -n ca-webapp -g rg-webapp --revision "$REV"
```

## Shell into a container

```sh
az containerapp exec -n ca-webapp -g rg-webapp --container prom-agent --command sh
```

This works for `prom-agent` only. The `web` image is distroless and has no shell.
