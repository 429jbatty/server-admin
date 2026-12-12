# Albumary production deployment access

CT `105` contains the existing Albumary checkout at `/opt/spotify_tracker`.
The manual bootstrap on 2026-12-12 deployed commit
`55eb684b72aa0a827739d0237935ecfe77f6e6ae` on `main` and upgraded SQLite to
revision `0006`. API health, frontend response, SQLite integrity and foreign
keys passed after deployment. The worker is scheduled by the existing timer.
The `albumary-deploy` account has a root-managed SSH authorized key with
OpenSSH `restrict`; it permits non-PTY commands and blocks forwarding. The
dedicated, unencrypted private key is root-only on `pve-nuc` at
`/root/.ssh/albumary-deploy-prod`; its public key is available at
`/usr/local/share/albumary-deploy-prod.pub` on the host. Keep private keys
outside this repository. The automated production workflow
has not been enabled or run as part of the server preparation.

The reviewed sources are `deploy/privileged-deploy-entrypoint.sh` and
`deploy/privileged-service-control.sh` in Albumary merge commit
`55eb684b72aa0a827739d0237935ecfe77f6e6ae`. They are installed as
root-owned mode `0755` files at `/usr/local/sbin/albumary-deploy` and
`/usr/local/sbin/albumary-service-control`. The entry point accepts a single
full lowercase commit hash and runs checkout code as the app user `jacob`.
The service helper permits fixed operations on the API, worker, timer and
application maintenance commands. The root-owned sudoers file
`/etc/sudoers.d/albumary-deployment` allows `albumary-deploy` the entry point
with a full hash and allows `jacob` only the fixed helper operations. This
allows the app account to control those services and maintenance operations;
it is not general sudo access.

To inspect without deploying:

```sh
ssh pve-nuc pct exec 105 -- visudo -cf /etc/sudoers
ssh pve-nuc pct exec 105 -- stat -c '%a %U:%G %n' /usr/local/sbin/albumary-deploy /usr/local/sbin/albumary-service-control /etc/sudoers.d/albumary-deployment
ssh pve-nuc pct exec 105 -- sudo -l -U albumary-deploy
```

For schema upgrades follow Albumary's `docs/deployment.md`: rehearse a private
SQLite backup with provider access blocked, stop writers, take and verify a
fresh backup, and retain matching code and frontend for recovery. Revision
`0006` removes source-attribution fields, so rollback requires restoring the
matching database and code, not just a Git checkout. Backups contain sensitive
data and belong in private storage, never Git. Review GitHub environment and
Tailscale access restrictions before any automated deployment.

The private pre-bootstrap recovery bundle is on `pve-nuc` at
`/mnt/proxmox-usb-backup/albumary-deploy-20261212.ENPt5xMv/`. It contains the
verified `0005` SQLite backup, the prior commit and code archive, matching
environment, Python environment, frontend, artwork and listening checkpoint.
The artwork restore check compared all 7,724 files with the source checksums.
This is not an off-host backup. During the manual deployment, artwork
maintenance reported seven unreadable images; investigate separately. The
frontend install reported dependency audit findings; review separately.
