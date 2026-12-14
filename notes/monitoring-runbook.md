# Monitoring Runbook

This runbook covers the dedicated Grafana-based technical monitoring stack for the Proxmox homelab.

The active host is NUC node `pve-nuc`. From the retired Lenovo workspace, run Proxmox commands through `ssh pve-nuc`.

## Architecture

- CT `108`: `monitoring`, an unprivileged Ubuntu 24.04 LXC on `local-lvm`, LAN `192.168.1.200`.
- Runtime path inside CT `108`: `/opt/monitoring`.
- Repo source path: `monitoring/`.
- Services:
  - Grafana: `http://192.168.1.200:3000`
  - Prometheus: `http://192.168.1.200:9090`
  - Uptime Kuma: `http://192.168.1.200:3001`
  - Proxmox PVE exporter: internal Docker service `pve-exporter:9221`
- Proxmox host exporter:
  - `node_exporter` runs on active NUC node `pve-nuc` at `http://192.168.1.184:9100/metrics`.
  - The existing Home Assistant JSON exporter remains at `http://192.168.1.184:9108/metrics/homelab`.
- Home Assistant exporter:
  - Home Assistant's built-in Prometheus exporter is enabled by the repo-backed package `home-assistant/prometheus_package.yaml`.
  - Prometheus scrapes `http://192.168.1.187:8123/api/prometheus` as job `home-assistant`.
  - The scrape uses a long-lived Home Assistant token stored only in CT `108` at `/opt/monitoring/secrets/home-assistant-prometheus-token`.
- Albumary website monitoring:
  - `albumary-cloudflare-exporter` exposes Cloudflare HTTP traffic and Web Analytics/RUM metrics for `app.albumary.net`.
  - `blackbox-exporter` probes `https://app.albumary.net` for reachability, latency, HTTP status, and TLS expiry.
  - The Albumary dashboard source is `monitoring/grafana/dashboards/albumary-website.json`.
  - Runtime Cloudflare credentials live only in CT `108` at `/opt/monitoring/secrets/albumary-cloudflare.env`.
- Albumary log monitoring:
  - Grafana provisions `Albumary Loki` (UID `albumary-loki`) through CT `109`'s nginx-protected Loki endpoint.
  - The Albumary repository owns `albumary-operations.json` and deploys it atomically to CT `108`'s `/opt/monitoring/grafana/albumary-dashboards/` directory.
  - CT `109` accepts Loki queries from CT `108` (`192.168.1.200`); Alloy on CT `105` continues to write the Albumary journals.

Grafana is for technical monitoring, trends, VM/LXC visibility, and alert-oriented views. Home Assistant remains the control dashboard for smart-home devices and high-level service health.

The Grafana `Homelab` folder keeps home metrics and server infrastructure on
separate dashboards:

- `Home Overview`: Home Assistant comfort, battery, presence, security, chore,
  and entity-availability metrics.
- `Server Infrastructure`: Proxmox host, storage, VM/LXC, and monitoring
  pipeline metrics.

Each dashboard includes a link to the other and keeps the current time range
when switching.

CT `108` has `onboot: 1` with Proxmox startup order `90` and a `20s` post-start
delay so monitoring starts after core services. Its Compose services use
`restart: unless-stopped` for app-level process recovery.

## Paths

Inside CT `108`:

```text
/opt/monitoring/
  docker-compose.yml
  prometheus/prometheus.yml
  grafana/provisioning/
  grafana/dashboards/
  grafana/albumary-dashboards/
  secrets/
```

Secret-bearing files live only inside CT `108`:

```text
/opt/monitoring/secrets/grafana.env
/opt/monitoring/secrets/grafana_admin_password
/opt/monitoring/secrets/pve.yml
/opt/monitoring/secrets/uptime-kuma.env
/opt/monitoring/secrets/home-assistant-prometheus-token
/opt/monitoring/secrets/albumary-cloudflare.env
```

The repo tracks only `.example` files for secrets. Do not commit token values or generated passwords.

## Daily Operations

Open Grafana and use `Homelab / Server Infrastructure` to answer:

- Is the Proxmox host overloaded?
- Is RAM, root disk, or backup HDD usage trending up?
- Are important VMs/LXCs running?
- Is the metrics pipeline healthy?

Use `Homelab / Home Overview` to answer:

- Are Home Assistant comfort and humidity sensors behaving normally?
- Which batteries are low or entities unavailable?
- Are presence, security, and chore/status sensors behaving normally?

Use Uptime Kuma for simple HTTP uptime checks for:

- Home Assistant
- Jellyfin
- AdGuard Home
- Albumary public website
- Grafana
- Prometheus
- Proxmox UI

Open Grafana and use the `Homelab / Albumary Website` dashboard to answer:

- Is `https://app.albumary.net` reachable?
- What is the current Cloudflare HTTP status mix?
- Are page views, visitors, requests, or transfer changing?
- Which paths are receiving the most HTTP requests or Web Analytics page views?
- How long remains before the public TLS certificate expires?

The dashboard includes a visible reading guide and a description on every
panel. Cloudflare traffic values are rolling 24-hour totals refreshed about
every five minutes, not traffic generated in each Grafana chart interval.
Page views and visitors come from browser Web Analytics; HTTP requests and
transfer also include assets, APIs, bots, and error responses. Informational
traffic stats use neutral blue. The 4xx and 5xx summary panels show percentages
of total rolling requests so error volume has useful context.

The blackbox probe accepts `HTTP/1.1` and the exporter's response label
`HTTP/2.0`. `Site Up` means the latest one-minute HTTPS probe returned HTTP 200;
Prometheus target health and Cloudflare exporter health describe the monitoring
pipeline instead of website availability.

Open Grafana and use `Albumary / Albumary Operations` to explore the Albumary
API and worker journals. The dashboard JSON is owned by the Albumary repository;
do not edit its CT-local copy or copy it into this repository.

## Management Commands

Validate every repo-backed Grafana dashboard before deployment:

```bash
python3 skills/homelab-grafana/scripts/check-dashboards.py
```

For dashboard-JSON-only changes, use the repo helper to validate, back up the
runtime file, deploy through `pve-nuc`, restart Grafana, inspect provisioning,
and verify the dashboard UID through the Grafana API:

```bash
skills/homelab-grafana/scripts/deploy-dashboards.sh \
  monitoring/grafana/dashboards/home-overview.json
```

The helper reads Grafana credentials only inside CT `108` from
`/opt/monitoring/secrets/grafana.env` and does not print them. Use the full
manual workflow below when Compose, provisioning, Prometheus, datasources, or
secrets also change.

```bash
pct exec 108 -- bash -lc 'cd /opt/monitoring && docker compose ps'
pct exec 108 -- bash -lc 'cd /opt/monitoring && docker compose logs --tail=100'
pct exec 108 -- bash -lc 'cd /opt/monitoring && docker compose pull'
pct exec 108 -- bash -lc 'cd /opt/monitoring && docker compose up -d'
```

Check Prometheus configuration:

```bash
pct exec 108 -- bash -lc 'cd /opt/monitoring && docker compose exec -T prometheus promtool check config /etc/prometheus/prometheus.yml'
```

Avoid running `docker compose config` after secret env files exist because Compose expands `env_file` values in its output.

After changing the Home Assistant Prometheus token, restart Prometheus:

```bash
pct exec 108 -- bash -lc 'cd /opt/monitoring && docker compose restart prometheus'
```

Re-run the Uptime Kuma monitor bootstrap:

```bash
pct exec 108 -- bash -lc 'set -a && . /opt/monitoring/secrets/uptime-kuma.env && set +a && /opt/monitoring/venv/bin/python /opt/monitoring/scripts/bootstrap-uptime-kuma.py'
```

## Proxmox API Token

The PVE exporter uses a limited read-only API token:

- User: `prometheus@pve`
- Token: `monitoring`
- Role: `PVEAuditor`
- ACL path: `/`
- Runtime config: `/opt/monitoring/secrets/pve.yml`

If the token must be rotated, recreate the token in Proxmox and replace only the CT-local `token_value` in `/opt/monitoring/secrets/pve.yml`, then restart the exporter:

```bash
pct exec 108 -- bash -lc 'cd /opt/monitoring && docker compose restart pve-exporter prometheus'
```

## Verification

```bash
curl -fsS http://192.168.1.184:9100/metrics >/dev/null
curl -fsS http://192.168.1.200:9090/-/ready
curl -fsS http://192.168.1.200:3000/api/health
curl -fsS http://192.168.1.200:3001
```

The Home Assistant Prometheus endpoint should return `401` without a token and metrics with the CT-local token:

```bash
curl -o /dev/null -sS -w '%{http_code}\n' http://192.168.1.187:8123/api/prometheus
pct exec 108 -- bash -lc 'TOKEN=$(cat /opt/monitoring/secrets/home-assistant-prometheus-token) && curl -fsS -H "Authorization: Bearer ${TOKEN}" http://192.168.1.187:8123/api/prometheus >/dev/null'
```

Prometheus targets should show `prometheus`, `node-exporter`, `pve`, and `home-assistant` as up. Useful PromQL smoke tests:

```text
up
node_load5
node_filesystem_size_bytes{mountpoint="/mnt/proxmox-usb-backup"}
pve_up
pve_guest_info
hass_entity_available
hass_temperature_c
hass_humidity_percent
hass_battery_percent
```

Albumary website targets should show `albumary-cloudflare-exporter` and `blackbox-albumary` as up. Useful PromQL smoke tests:

```text
albumary_cloudflare_requests_24h
albumary_cloudflare_page_views_24h
albumary_cloudflare_visitors_24h
albumary_cloudflare_status_responses_24h
albumary_cloudflare_top_path_requests_24h
probe_success{instance="https://app.albumary.net"}
probe_ssl_earliest_cert_expiry
```

## Expansion Notes

Keep the MVP simple until the basic metrics pipeline is stable. Later additions can include logs, Home Assistant long-term history, custom app exporters, astronomy/satellite dashboards, and richer alert routing. Do not add Loki, Promtail/Alloy, InfluxDB, or Alertmanager unless there is a specific expansion plan.

## Frameo Sync

The Homelab folder now includes [Frameo Sync](http://192.168.1.200:3000/d/frameo-sync/frameo-sync),
UID `frameo-sync`, sourced from `monitoring/grafana/dashboards/frameo-sync.json`.
Prometheus job `frameo-sync` scrapes `192.168.1.220:9100` every 30 seconds, restricted
by CT 110's nftables ACL to CT 108. The exporter reads only numeric private-safe
textfiles; the existing Loki service stores sanitized completed-run summaries.
No photo IDs, filenames, URLs, identity material, browser data, or raw journals
are sent. See [the Frameo runbook](frameo-sync-runbook.md#run-metrics-and-history)
for metric semantics, permissions, alert rules, run-history retention and failures.

Compose mounts `prometheus/frameo-alerts.yml`; `prometheus.yml` loads it via
`rule_files`. Validate with promtool before recreating only Prometheus after mount
changes. Dashboard provisioning keeps the Homelab provider and existing datasource
UIDs; Grafana was restarted and the new UID/folder verified through its API.
Existing dashboard checksums matched repo/runtime before deployment. Eight alert
rules evaluate locally; no external notification destination is configured.

## Albumary product analytics

Open the Albumary folder in CT 108 Grafana. Product analytics uses the
`albumary-product` datasource and dashboard UID. Operations continues to use Loki.
The app repository owns the dashboard JSON, export.py and report.sql.
The existing Albumary bind mount exposes product.sqlite read-only to Grafana.
Only trusted Grafana users should have query access. The report contains
timestamps, browser numbers and acquisition labels. Keep it out of Git.

On pve-nuc install from /root/server-admin:

```bash
install -m755 scripts/albumary-product-report.sh /usr/local/sbin/albumary-product-report
install -m644 systemd/albumary-product-report.{service,timer} /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now albumary-product-report.timer
systemctl start albumary-product-report.service
systemctl list-timers albumary-product-report.timer
journalctl -u albumary-product-report.service -n 10
```

At minutes 04, 19, 34 and 49 the host runs the deployed exporter as jacob
in CT 105, excluding operator account 1. It streams the derived report through
a private temporary directory in /run using pct. CT 108 validates the checksum,
SQLite integrity, table names and example flag before replacing the file.
No additional SSH keys or ports are needed. A failed run keeps the last report.
Before the first deployment, revision 0006 with no exporter logs a waiting
message. Grafana was initialized with an empty report. After deployment check
that the UTC timestamp advances and that an owner view from an included
account is recorded in the application database.

For a rebuild, run the service after deploying the app. In CT 108 install
`docker exec grafana grafana cli plugins install frser-sqlite-datasource 4.1.3`
if missing. Copy monitoring/grafana/provisioning/datasources/albumary-product.yml
to /opt/monitoring/grafana/provisioning/datasources/ and the app repository's
deploy/observability/grafana/dashboards/albumary-product.json to
/opt/monitoring/grafana/albumary-dashboards/. Restart Grafana for datasource
changes. Verify datasource health and the dashboard in the Albumary folder.
For rollback disable the timer with `systemctl disable --now albumary-product-report.timer`
on pve-nuc. The last snapshot remains readable. The dashboard provider retains
database copies if files are removed.
