# Albumary CD test guest

CT `111` (`albumary-test`) is an unprivileged Debian 12 LXC on `pve-nuc`,
created for Albumary deployment rehearsals. It has two cores, 2 GiB memory,
1 GiB swap, a 16 GiB `local-lvm` disk, nesting enabled for systemd, and
`onboot: 0`. Its DHCP address was `192.168.1.221` at creation; check the live
address before use because DHCP can change it. The pre-nesting guest config is
at `/root/albumary-test-backups/111-before-nesting.conf` on `pve-nuc`.

Python 3.11, Python venv and pip, Git, SSH, SQLite, and Node 22.22.2 are
installed. Node was installed under `/usr/local` from the official Node.js
binary archive with its published SHA-256 checksum verified. The empty SQLite
database is `/opt/spotify_tracker/data/spotify_tracker.sqlite`; it has no
schema or application data. No production credentials or database were copied.

Root SSH access is enabled for the user's authorized public key in
`/root/.ssh/authorized_keys`. Keep private keys outside this repository. The
guest is a base environment only: the Albumary checkout, application
dependencies, API and worker units, deployment account, and GitHub
Actions/Tailscale deployment access are not yet configured. Install and
configure these with test-only settings and credentials before running the CD
pipeline. Do not point this guest at production databases or integrations.

Verify the guest with:

```sh
ssh pve-nuc pct status 111
ssh pve-nuc pct exec 111 -- systemctl is-system-running
ssh pve-nuc pct exec 111 -- ip -4 -o addr show scope global
ssh pve-nuc pct exec 111 -- python3 --version
ssh pve-nuc pct exec 111 -- /usr/local/bin/node --version
```
