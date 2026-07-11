#!/usr/bin/env bash
# Near-instant Kometa overlays on newly imported media.
#
# Sonarr/Radarr write a flag file to $TRIG_DIR on "On Import"/"On Upgrade".
# A systemd timer runs this watcher every ~2 min; when a flag exists it runs
# Kometa overlays-only, debounced (batches a burst of imports) and flock'd
# (runs never overlap or hammer the TMDb/MDBList APIs).
#
# Kometa is a bulk processor, so a run still takes several minutes; this makes
# it automatic and hands-off, not literally instant. The nightly scheduled run
# (KOMETA_TIMES) remains the full collections+overlays refresh.
set -euo pipefail

TRIG_DIR="/home/homelab/Downloads/.kometa-triggers"
LOCK="/run/kometa-autotrigger.lock"
LOG="/var/log/kometa-autotrigger.log"
DEBOUNCE="${KOMETA_TRIGGER_DEBOUNCE:-75}"   # seconds to batch a burst of imports

mkdir -p "$TRIG_DIR"
log(){ printf '[%s] %s\n' "$(date '+%F %T')" "$*" >> "$LOG"; }

# Serialize: if a previous trigger run holds the lock, skip this tick.
exec 9>"$LOCK"
flock -n 9 || exit 0

shopt -s nullglob
flags=("$TRIG_DIR"/*.flag)
(( ${#flags[@]} == 0 )) && exit 0

# Defer during the nightly scheduled-run window (02:00-02:59); that run applies
# overlays to the new media anyway. Flags are kept and handled after the window.
if [ "$(date +%H)" = "02" ]; then
  log "in nightly scheduled-run window; deferring (flags kept)"
  exit 0
fi

log "trigger detected (${#flags[@]} flag(s)); debouncing ${DEBOUNCE}s"
sleep "$DEBOUNCE"

# Consume all flags now. Imports that land during the run re-create them and are
# handled on the next tick.
rm -f "$TRIG_DIR"/*.flag

# Avoid double-running if a manual/scheduled Kometa run is already active.
# The kometa image has no pgrep, and a naive /proc grep self-matches (the search
# string is in the searcher's own cmdline), so use python and exclude our own PID.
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
'; then
  log "a Kometa run is already active; re-queueing for next tick"
  : > "$TRIG_DIR/requeue.flag"
  exit 0
fi

log "starting: kometa --run --overlays-only"
if docker exec kometa python3 kometa.py --run --overlays-only >> "$LOG" 2>&1; then
  log "overlays run finished OK"
else
  rc=$?
  log "overlays run exited rc=$rc"
fi
