# webapp

The Go web app: it serves the page on port 8080 and Prometheus metrics on port 9091.

## Run it locally

```sh
docker compose up --build
```

The app is on http://localhost:8080 and its metrics on http://localhost:9091/metrics.
