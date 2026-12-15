# Frameo Sync Runbook

Last verified: 2026-12-02 CDT

## Scope

CT `110` (`frameo-sync`) reconciles one configured private Google Photos album
with one explicitly paired Frameo frame. It is a background worker, not a
LAN-facing web application. Its restricted metrics endpoint is listed in
`homelab-services.yml` with `dashboard: false`; Home Assistant is unchanged.

The container is an unprivileged Debian LXC with nesting enabled, 2 cores, 4
GiB RAM, 1 GiB swap, and a 16 GiB `local-lvm` root disk. Its DHCP address was
`192.168.1.220` when last verified. It has `onboot: 1` and no explicit Proxmox
startup order.

## Runtime And Scheduling

- Application path: `/opt/frameo-sync`
- Private application state: `/var/lib/frameo-sync`
- Command wrapper: `/usr/local/bin/frameo-sync`
- Service account: `frameosync`
- Browser/display support: `frameo-display.service`,
  `frameo-window-manager.service`, and `frameo-browser.service`
- Synchronization: `frameo-sync.service`
- Failure latch: `frameo-sync-attention.service`
- Schedule: `frameo-sync.timer`, enabled and active; first run five minutes
  after boot, then 15 minutes after the prior run completes, with up to 30
  seconds of randomized delay.

Proven-safe transient failures retry on the normal schedule; unsafe, unknown,
or authentication failures set `/var/lib/frameo-sync/needs-attention`. The sync
service skips all external work while that marker exists. Do not delete that marker to resume automation; inspect the failure and
validate state first.

The non-secret systemd sources are tracked under `frameo-sync/systemd/`. The
application code, virtual environment, browser profile, configuration, logs,
cache, SQLite ownership database, and Frameo identity material remain private
to CT `110` and are deliberately not tracked here.

## Verification

Run from the active Proxmox host:

```bash
pct status 110
pct config 110
pct exec 110 -- systemctl status frameo-sync.timer frameo-browser.service
pct exec 110 -- systemctl list-timers frameo-sync.timer
pct exec 110 -- /usr/local/bin/frameo-sync status
```

`frameo-sync doctor` is a read-only diagnostic for frame media, but it contacts
the configured external services. Run it only when troubleshooting:

```bash
pct exec 110 -- /usr/local/bin/frameo-sync doctor
```

Do not manually start a second sync while the scheduled service may be running.
Use the application's documented dry-run workflow before any manual applied
sync.

## Backup And Recovery

The daily Proxmox job uses `--all 1`, so CT `110` is included in the regular
guest backups on `usb-backup`. A usable recovery must preserve the private
configuration, Frameo identity material, ownership database, and its
initialization marker together. Restoring only an empty or replacement database
can cause unsafe ownership ambiguity or duplicate uploads.

Before a restore, stop the timer and service. Restore the complete guest (or
the coordinated private state from a known-good guest backup), then verify with
`frameo-sync doctor` and a dry run before allowing an applied sync. Never use
`init` to replace lost state for an already paired frame.

## Install Or Update Units

These commands install only the tracked non-secret unit definitions. They do
not create private state or enable a timer automatically:

```bash
pct push 110 frameo-sync/systemd/frameo-display.service /etc/systemd/system/frameo-display.service
pct push 110 frameo-sync/systemd/frameo-window-manager.service /etc/systemd/system/frameo-window-manager.service
pct push 110 frameo-sync/systemd/frameo-browser.service /etc/systemd/system/frameo-browser.service
pct push 110 frameo-sync/systemd/frameo-sync-attention.service /etc/systemd/system/frameo-sync-attention.service
pct push 110 frameo-sync/systemd/frameo-sync.service /etc/systemd/system/frameo-sync.service
pct push 110 frameo-sync/systemd/frameo-sync.timer /etc/systemd/system/frameo-sync.timer
pct exec 110 -- systemctl daemon-reload
```

Enabling, disabling, or manually starting the timer changes synchronization
behavior. Make that decision deliberately after validating the private state.

## Secret Boundary

Never commit Google credentials, private album URLs, browser profiles, cookies,
Frameo pairing/identity files, the ownership database, cached media, or runtime
logs. Document only paths, unit names, and placeholder configuration in this
repository.

## Run metrics and history

Grafana: [Homelab / Frameo Sync](http://192.168.1.200:3000/d/frameo-sync/frameo-sync).
The 19-panel dashboard uses Prometheus for health/count/resource trends and the
existing `albumary-loki` datasource for sanitized exact run summaries. History
starts with instrumentation activation; prior verified success/counts are seeded
read-only from the existing DB without inventing historical attempts or rows.

- CT 110 `prometheus-node-exporter` 1.9.0 binds `192.168.1.220:9100`.
- `frameo-metrics-firewall.service` installs only its own nftables table; port
  9100 is dropped for every source except CT 108 (`192.168.1.200`). No existing
  firewall rules are flushed; the exporter requires this service before start.
- App-owned scheduled entrypoint: `/opt/frameo-sync/app/scripts/server_observability.py`.
  It runs the same CLI/safety checks and atomically records only allowlisted
  numeric observations under private `/var/lib/frameo-sync/telemetry.json`.
- Separate sanitized textfile: `/var/lib/frameo-sync-metrics/frameo.prom`, mode
  640, directory 2750, group `frameo-metrics`. Exporter has access to this group,
  but cannot read private app state, identity, profile, or config.
- `frameo-metrics.timer` refreshes the attention latch and local browser transport
  every minute, independently of paused/failed syncs. It never contacts Google
  or the frame. Browser transport is not proof of Google authorization.
- Sanitized run summaries use a bounded persistent outbox (256 events), with
  three-second POST timeouts and independent retries to existing Loki. CT 109's
  exact `/loki/api/v1/push` POST location permits CT 110; all query paths remain
  forbidden to CT 110. Other clients' access is unchanged. Source snippet:
  `frameo-sync/loki-push-location.conf`; installed inside the existing nginx server.
- There are no photo IDs, filenames, album URLs, identity material, cookies,
  exception messages, or raw journals in either exported format. No run ID label
  is added. At least once delivery may duplicate a summary after an acknowledgment
  crash. Loki retains production logs 30 days; Prometheus retains 30 days.
- `monitoring/prometheus/frameo-alerts.yml` defines eight local alert rules:
  attention, no success in 45 minutes, latest failure, unavailable scrape, root
  disk below 2 GiB, stale/missing textfile, browser unavailable, history backlog.
  `frameo-alerts.test.yml` covers firing/healthy cases with promtool. Alert state
  appears in the dashboard/Prometheus; no email/push receiver or Alertmanager
  was added. Choose a destination before configuring notifications.
- CT CPU/RAM panels use Proxmox guest metrics for `lxc/110`, avoiding host-wide
  LXC `/proc` ambiguity. Root free space comes from the exporter.

Verification:

```sh
pct exec 108 -- curl -fsS http://192.168.1.220:9100/metrics
pct exec 110 -- systemctl status frameo-metrics.timer prometheus-node-exporter
pct exec 110 -- nft list table inet frameo_metrics
pct exec 108 -- sh -c 'cd /opt/monitoring && docker compose exec -T prometheus promtool check config /etc/prometheus/prometheus.yml'
```

PromQL: `up{job="frameo-sync"}`, `frameo_sync_attention_required`,
`frameo_sync_last_success_timestamp_seconds`, and
`ALERTS{service="frameo-sync",alertstate="firing"}`.
Loki: `{app="frameo-sync",environment="production"}`. Do not ship the regular
Frameo journal: it contains private source IDs. Update exporter binding, scrape
configuration, catalog, and ACLs together if the DHCP address changes.

Initial monitoring validation: 64 isolated tests passed on Mac and Linux. The real failed
scheduled run produced a sanitized Loki row, attention metric and firing alerts;
CT 108 can scrape while another CT's request times out. CT 110 gets HTTP 403 on
Loki queries. At monitoring activation, sync had 63 verified visible photos and zero unresolved
operations. The operator expanded the source to 73; nine new downloads were rejected
as unsupported formats. The attention latch was set and the timer skipped latched
work until the Live Photo resolution below. Do not remove the latch
just to make the dashboard green. One new file is cached, but no new upload was
performed during monitoring setup. The initial incomplete-traversal case also
revealed the collector stopping before two stable terminal observations when IDs
were preloaded; the adapter now waits for both observations, with a regression test.

Operational unit copies here mirror the private application repo
`429jbatty/frameo-sync`; application metrics/reporting code and its installer are
owned by that repo. Runtime files were backed up under CT 108
`/opt/monitoring/backups/frameo-20261202`. No credentials were copied to either repo.

## Live Photo recovery: December 3, 2026

The source now reconciles successfully: **73 managed visible / 73 desired**, zero
unresolved operations. A separate service run verified 73 unchanged and zero
uploads/shows/hides/errors. The attention marker was archived privately and the
15-minute timer re-enabled. Original frame photos and Google Photos are preserved.

Cause: Google downloads the affected Live Photos as single-item ZIPs with one
HEIC still plus one MOV companion; pinned gp-sync rejects ZIPs. The application
adapter now performs a bounded fresh exact-item download and accepts only a
safe bundle with one validated still and at most one video. It retains the ZIP,
converts the still to upright JPEG with capture metadata and sends only the still.
Path traversal, symlinks, unexpected/ambiguous members, encryption and oversized
or extreme-compression bundles remain blocked. No dependency source was patched.

One upload's remote acknowledgment was durably recorded before an inventory
verification read failed. That exact acknowledged ID was later verified visible
and recovered without resending; no ID was inferred/adopted from an inventory
delta. Frame list/info failures now get one read-only retry, and acknowledged
changes get a bounded 20-second inventory verification window. Send/hide/show
are never automatically replayed. The remaining five additions then completed.

73 isolated tests passed on Mac and Linux, including archive security and EXIF,
cache identity, delayed visibility, timeout preservation, read-only retries, and
no duplicate sends. Private diagnostics remain outside both repos. Previous
failed run rows stay in Grafana history; current metrics reflect healthy success.
Application changes are owned by `429jbatty/frameo-sync`; no systemd or monitoring
configuration changes were needed for this remedy.

## Scheduled retry policy: December 3, 2026

The previous blanket pause-on-any-failure policy is superseded. At the operator's
request, a failed frame read connection, incomplete stable-bottom traversal, or
per-photo download/decode error may retry on the next normal 15-minute schedule
when state/target are trusted and there are no unresolved operations. Each failed
attempt stays in metrics and Loki; last-failed/no-recent-success alerts still apply.
There is no immediate outer retry loop, automatic login, or replay of mutations.
Hides remain deferred after failed additions, and incomplete source scans never
change frame media.

Google authentication, missing verified manage permission, identity/state errors,
malformed/unknown results, removal guards, unresolved operations, timeout/kill and
unclassified failures still pause for intervention. The app defaults to requiring
attention and explicitly marks only eligible completed attempts `requires_attention=0`.
The OnFailure handler matches systemd's `MONITOR_INVOCATION_ID` to that completed
private telemetry record. Missing, stale/unmatched or corrupt records default to
pause; an existing latch is never automatically removed. The unit now uses the
application venv Python to load this policy. No raw error text is exported.

The native Debian systemd 257 monitor environment was verified using isolated
synthetic failing units and a private disposable fixture, without contacting
Google or the frame: retryable failure did not latch; unsafe failure did latch.
The 80-test suite covers an actual next-attempt recovery without manual reset,
unknown send protection, typed traversal/connection failures and stale metadata.

After the operator restored Google login, doctor and dry-run verified the same
configured album, now containing 76 photos. The three new additions were uploaded
and the managed visible set matched all 76. A separate no-op verified no duplicate
uploads and zero unresolved operations; the schedule was restored. The temporary
sign-in desktop/tunnel were closed while keeping the authorized browser running.
Application policy source/tests and full status matrix are in the private
`429jbatty/frameo-sync` repository, `docs/observability.md#scheduled-retry-policy`.

## December 7 authentication recurrence and frame response outage

The worker successfully verified 75 desired/visible photos at December 4 00:10
CST, then Google required sign-in at 00:26 CST. The authentication latch correctly
skipped subsequent scheduled work. Browser service restart count remained zero;
the browser had stayed running since December 2. The exact reason for loss of
Google authentication is not established. Do not claim the session lifetime issue
was fixed by the previous short no-op checks. The operator reaffirmed that the
existing Google Photos album is the required source; a maintained server folder
is not an equivalent substitute. No sharing settings were changed.

After the operator signed in on December 7, an authenticated source-only scan
verified 75 items. Auth-cookie metadata showed persistent 365–400 day expiries
and cookies present on disk. This does not support asserting a proven 12-hour
configured expiry. The app now stores bounded private metadata at
`/var/lib/frameo-sync/cache/.auth-health.json` (600, latest 256 observations):
time, ready/account/album flags, cookie counts and expiry bounds only. There are
no cookie values/names/domains, account identifiers or URLs. This file is never
exported to Prometheus or Loki. Diagnostics cannot change login or sync behavior.
Source implementation/tests are in the Frameo application repo; 82 isolated
tests pass on Mac/Linux. This is evidence collection, not a proven auth remedy.

Separately, local and automatic frame-info requests timed out waiting for the
frame's information response, including a single isolated probe after the older
read-only doctor probe ended. No frame mutation was issued during that diagnosis.
The operator was asked to restart the frame normally and confirm Wi-Fi, never to
factory-reset, remove pairing or replace ownership. There are 76 historical media
records and zero unresolved operations; 75 visible was the last verified state.

The specific December 4 authentication latch was archived only after fresh
positive album evidence, dependency/target/state validation and confirmation of
zero unresolved operations. Safe scheduled frame retries were re-enabled; until
the frame responds, do not mark delivery healthy or advance last-success metrics.
The temporary login desktop/tunnel were closed while the native browser remains
running. Preserve failed history and existing no-recent-success alerts. Full
incident/architecture constraints: app repo `docs/reliability.md`.

## December 15: confirmed protocol compatibility and discovery fixes

Restarting the frame did not resolve the old client's information timeout.
Upstream PR 5 (merged December 8) accepts incoming Frameo reply prefix 20 while
retaining legacy prefix 18 on send. The previous pin rejected those replies and
waited for information until timeout. Thus the earlier "frame unresponsive"
diagnosis was incomplete: this was a client/firmware compatibility problem.
Reference: https://github.com/borje/unframeo/pull/5.

A clean unchanged prefix-fix candidate restored view/manage information and
listing using the existing pairing. Subsequent tests exposed a separate repeated
mDNS issue (`no matching service answered`) and a closed relay connection.
The final tested pin is `e4c5f73311a9573c39495d47114bcf559c433c3b`, also containing
upstream's direct-address option. The app now learns a local endpoint only from
strictly parsed information with verified manage/view permission, retains it
only for that run and uses direct local connections thereafter. Every connection
still authenticates the configured paired peer key; IP is never identity.

An expired routing hint is discarded only on failed reads; rediscovery gets one
bounded retry and an initial five-second discovery window. No send/hide/show is
replayed. Relay-only configuration does not use the hint. No IP is persisted or
published, pairing/ownership is unchanged, and no image deletion/reset occurred.
The candidate produced three identical full inventories; the installed app
then passed dependency/target checks and two consecutive stable inventories:
76 stored, 75 visible, zero unresolved operations.

Upstream's complete default Go suite passed as the non-root service account on
Linux and on Mac. The first root-run candidate suite failed its mode-000 file
permission test because root can read that file; it was rerun under the actual
non-root identity without weakening any test. All 88 application tests passed,
including pin enforcement, per-instance hint scope, failed-read rediscovery and
no mutation retries. Mac remains a guarded standby. Source/default installers
and runtime pin are aligned in the private Frameo application repository.

Google separately requested interactive authentication on December 15. The
private sign-in view was prepared with the current CT init PID (which changed
after a container restart); do not reuse the old /proc PID in SSH tunnel examples.
The sync timer is stopped during interactive login/controlled validation so it
cannot navigate the same browser while the operator authenticates. Do not claim
full source reconciliation or mark the pipeline healthy before that completes.
After login, test a normal browser-service restart as part of investigating the
separate session-persistence problem, then doctor/dry-run/applied no-op and restore
the timer. Full detail: app repo `docs/reliability.md`.

## December 15 catch-up and authentication-test qualification

After interactive login, doctor verified frame management/inventory and the
intended authenticated album. The catch-up dry run downloaded new photos until
98 exact-ID cache mappings existed. Browser memory approached the 3 GiB limit;
only the read-only dry-run process was interrupted with SIGINT, retaining cached
files. No frame send/hide/show or delivery mapping occurred in that dry run.

A normal CDP browser close persisted 21 SID-family cookie rows, but Google required
sign-in after restart. This does not isolate restart as the cause, because the
last positive auth evidence was before a long download batch. Do not describe it
as a conclusive browser-restart regression until authenticated state is compared
immediately before shutdown and restored cookies are inspected on a blank page
before Google navigation. Cookie values/digests must not be printed or saved.

Uncached downloads now use worker-created temporary tabs and close them on both
success and failure, restoring the original album tab and preserving all existing
user tabs. Cache hits do not open tabs. 90 isolated tests pass on Mac and Linux,
including ownership/cleanup and unchanged archive/cache behaviors. This bounds
photo-page lifetime; sustained browser memory and auth behavior still need live
validation. Application source and incident detail are in the Frameo repo.

The operator reported previously selecting the existing account without password.
A diagnostic found one remembered account and no initial credential input;
selecting that single account reached a visible Google password challenge, so no
further authentication was automated. The private login view was reopened and
the operator was asked to complete Google's prompt. Timer remains stopped while
interactive auth/controlled validation is pending. Frame state is unchanged;
Google album remains the required source, with no sharing/security setting changes.

## December 15 isolated restart logout and browser policy

A fresh controlled check verified nine auth cookies and an authenticated album
immediately before normal shutdown. Detaching/reattaching automation retained
them; restarting to about:blank restored none, and Google then required sign-in.
No downloads intervened. Only cookie counts/equality were recorded; values and
digests remained in RAM and were never logged or saved. Chromium recorded account-
reconciliation logout activity, without a cookie-load/decryption error histogram.
This narrows the next test to browser account handling; it does not prove all
historical outages had this cause.

CT 110 now has root-owned mode-644 policy
`/etc/chromium/policies/managed/frameo-web-signin.json` with `BrowserSignin: 0`.
The private application repo includes the template and dedicated app installer.
After normal browser restart, chrome://policy confirms mandatory machine value 0,
status OK; the effective browser sign-in preference is false. The supported
policy disables browser-profile sign-in while retaining Google website sign-in.
It affects this dedicated CT only; no account security or sandbox settings
changed. No cookie replay or automated credential entry was used.

The operator was asked to sign in once more using the existing SSH-only viewer.
A controlled restart test with this policy is pending. The sync timer remains
stopped; no photo mutations occurred during this investigation. Do not call the
pipeline healthy, clear attention, or resume schedules until authenticated source
checks and reconciliation pass. Keep the browser running after closing only the
temporary viewer. Long-term session survival remains unproven.
