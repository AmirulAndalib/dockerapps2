#!/usr/bin/env bash
# Run ImageMaid to remove Kometa overlay leftovers + clean the Plex
# PhotoTranscoder cache, but ONLY when Kometa is not running (concurrent runs
# touching posters corrupt them).
#
# Usage: imagemaid-clean.sh [report|move|remove]   (default: remove)
#   report - list what would change, delete nothing
#   move   - move leftovers to ImageMaid's restore dir (reversible)
#   remove - delete leftovers (not reversible)
set -euo pipefail

MODE="${1:-remove}"
DIR=/home/homelab/dockerapps/imagemaid
LOG=/var/log/imagemaid-clean.log
LOCK=/run/imagemaid-clean.lock
log(){ printf '[%s] %s\n' "$(date '+%F %T')" "$*" >> "$LOG"; }

exec 9>"$LOCK"; flock -n 9 || { log "already running; skip"; exit 0; }

# Gate on Kometa: skip if a Kometa run is active. python /proc scan excludes its
# own PID (a plain grep would self-match the search string in its own cmdline).
if docker exec kometa python3 -c '
import os, sys
me = os.getpid()
for p in os.listdir("/proc"):
    if not p.isdigit() or int(p) == me:
        continue
    try:
        cmd = open("/proc/%s/cmdline" % p, "rb").read().replace(b"\x00", b" ").decode("utf8", "ignore")
    except Exception:
        continue
    if "kometa.py --run" in cmd:
        sys.exit(0)
sys.exit(1)
' 2>/dev/null; then
  log "Kometa is running; deferring ImageMaid ($MODE)"
  exit 0
fi

log "starting ImageMaid MODE=$MODE"
if docker compose --project-directory "$DIR" run --rm -e "MODE=$MODE" imagemaid >> "$LOG" 2>&1; then
  log "ImageMaid MODE=$MODE finished OK"
else
  rc=$?
  log "ImageMaid MODE=$MODE exited rc=$rc"
fi
