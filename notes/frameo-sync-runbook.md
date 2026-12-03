# Frameo Sync Runbook

Last verified: 2026-12-02 CDT

## Scope

CT `110` (`frameo-sync`) reconciles one configured private Google Photos album
with one explicitly paired Frameo frame. It is a background worker, not a
LAN-facing web service, so it is intentionally absent from
`homelab-services.yml` and the Home Assistant Homelab dashboard.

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

The sync service fails closed when `/var/lib/frameo-sync/needs-attention`
exists. Do not delete that marker to resume automation; inspect the failure and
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
