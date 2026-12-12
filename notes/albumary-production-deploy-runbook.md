# Albumary production deployment access

CT `105` contains the existing Albumary checkout at `/opt/spotify_tracker`.
The `albumary-deploy` account has a root-managed SSH authorized key with
OpenSSH `restrict`; it permits non-PTY commands and blocks forwarding. Its
private key stays outside this repository. The automated production workflow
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
