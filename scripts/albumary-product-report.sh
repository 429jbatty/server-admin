#!/bin/bash
# Run on pve-nuc. Only the derived report crosses the container boundary.
set -euo pipefail
umask 077
work=$(mktemp -d /run/albumary-report.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
app=/opt/spotify_tracker
pct exec 105 -- runuser -u jacob -- python3 -c '
import pathlib, shutil, subprocess, sys, tempfile
root = pathlib.Path(sys.argv[1])
database = root / "data/spotify_tracker.sqlite"
exporter = root / "scripts/product/export.py"
if not exporter.exists():
    import sqlite3
    with sqlite3.connect(database.as_uri() + "?mode=ro", uri=True) as db:
        if db.execute("SELECT version_num FROM alembic_version").fetchone() == ("0006",):
            sys.exit(0)
    sys.exit("Missing product exporter")
with tempfile.TemporaryDirectory() as tmp:
    report = pathlib.Path(tmp) / "product.sqlite"
    subprocess.run([sys.executable, exporter, database, report,
                    "--exclude-account", "1"], check=True)
    with report.open("rb") as source:
        shutil.copyfileobj(source, sys.stdout.buffer)
' "$app" </dev/null > "$work/product.sqlite"
if [[ ! -s "$work/product.sqlite" ]]; then
    echo "Waiting for the Albumary analytics deployment"
    exit 0
fi
digest=$(sha256sum "$work/product.sqlite" | cut -d' ' -f1)
pct exec 108 -- python3 -c '
import hashlib, os, pathlib, shutil, sqlite3, sys, tempfile
directory = pathlib.Path("/opt/monitoring/grafana/albumary-dashboards")
target = directory / "product.sqlite"
with tempfile.TemporaryDirectory(dir=directory) as tmp:
    path = pathlib.Path(tmp) / "report"
    with path.open("wb") as output:
        shutil.copyfileobj(sys.stdin.buffer, output)
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1048576), b""):
            digest.update(block)
    if digest.hexdigest() != sys.argv[1]:
        sys.exit("Incomplete transfer")
    db = sqlite3.connect(path.as_uri() + "?mode=ro", uri=True)
    if db.execute("PRAGMA quick_check").fetchall() != [("ok",)]:
        sys.exit("Invalid report")
    if db.execute("SELECT example FROM report").fetchall() != [(0,)]:
        sys.exit("Invalid report type")
    if {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type=?", ("table",))} != {
            "visits", "acquisition", "cohorts", "sections", "imports", "report"}:
        sys.exit("Unexpected tables")
    db.close()
    os.chown(path, 472, 0)
    path.chmod(0o400)
    path.replace(target)
' "$digest" < "$work/product.sqlite"
