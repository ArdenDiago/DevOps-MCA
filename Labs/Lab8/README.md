# Lab 8 – Prometheus, Alertmanager and Grafana for Application Observability

## Aim
Configure Prometheus monitoring, Alertmanager alerts and Grafana dashboards for application observability.

## Architecture
```
 app (:8000/metrics) ──scrape──> Prometheus (:9090) ──alerts──> Alertmanager (:9093)
                                     │                               │
                                     └── datasource ── Grafana (:3000)│
 app (:8000/alerts) <──────────── webhook ───────────────────────────┘
```

| File | Purpose |
|------|---------|
| `app/app.py` | Python demo app. Exposes `app_requests_total` (counter) and `app_request_duration_seconds` (histogram) at `/metrics`. Receives Alertmanager webhooks at `/alerts`. |
| `prometheus/prometheus.yml` | Scrape config (prometheus, app) and Alertmanager target. |
| `prometheus/alert_rules.yml` | Alert rules: `AppDown`, `HighErrorRate` (>20% 5xx), `HighLatency` (p95 > 500ms). |
| `alertmanager/alertmanager.yml` | Routing, grouping, webhook receiver and inhibit rule. |
| `grafana/provisioning/` | Auto-provisions the Prometheus datasource and the dashboard. |
| `grafana/dashboards/app-observability.json` | Dashboard: App Up, Error Rate, p95 Latency, Firing Alerts, request rate, latency percentiles. |
| `load.sh` | Traffic generator (`normal`, `error`, `slow`). |

## Steps

1. Start the stack:
   ```bash
   docker compose up -d --build
   docker compose ps
   ```
2. Check Prometheus targets at http://localhost:9090/targets. Both `app` and `prometheus` must show **UP**.
3. Validate the configs:
   ```bash
   docker run --rm -v $PWD/prometheus:/p --entrypoint promtool prom/prometheus check config /p/prometheus.yml
   docker run --rm -v $PWD/alertmanager:/a --entrypoint amtool prom/alertmanager check-config /a/alertmanager.yml
   ```
4. Generate normal traffic and run some PromQL in Prometheus (Graph tab):
   ```bash
   ./load.sh normal 60
   ```
   ```promql
   sum by (path, status) (rate(app_requests_total[1m]))
   histogram_quantile(0.95, sum by (le) (rate(app_request_duration_seconds_bucket[1m])))
   ```
5. Open Grafana at http://localhost:3000 (login `admin` / `admin`).
   Go to **Dashboards → Lab 8 - App Observability**.
6. Trigger alerts:
   ```bash
   ./load.sh error 90        # HighErrorRate fires after ~30s
   ./load.sh slow 90         # HighLatency fires after ~30s
   docker compose stop app   # AppDown fires after ~15s (critical)
   docker compose start app
   ```
   - Rule state (inactive → pending → firing): http://localhost:9090/alerts
   - Grouped alerts and silences: http://localhost:9093
   - Notifications received by the webhook:
     ```bash
     docker compose logs -f app
     # [ALERT FIRING] HighErrorRate: Error rate above 20% (70.87%)
     # [ALERT RESOLVED] HighErrorRate: ...
     ```
7. (Optional) Create a silence in the Alertmanager UI for `alertname=HighErrorRate` and repeat step 6. No webhook arrives while the silence is active.
8. Clean up:
   ```bash
   docker compose down
   ```

## Result
Prometheus scraped the application metrics. The alert rules fired and Alertmanager routed them to the webhook receiver. Grafana showed the live metrics on a provisioned dashboard.
