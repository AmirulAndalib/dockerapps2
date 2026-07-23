#!/usr/bin/env bash
# Run ImageMaid to remove Kometa overlay leftovers + clean the Plex
# PhotoTranscoder cache, but ONLY when Kometa is not running (concurrent runs
# touching posters corrupt them).
#
# Usage: imagemaid-clean.sh [report|move|remove|restore|clear]   (default: remove)
#   report  - list what would change, delete nothing
#   move    - move leftovers to ImageMaid's restore dir (reversible)
#   remove  - delete leftovers (not reversible)
#   restore - put a previous move's leftovers back into Plex
#   clear   - empty the ImageMaid Restore dir (not reversible)
#
# Self-heal (why this is not trivial): ImageMaid refuses report/move/remove while
# an "ImageMaid Restore" dir exists (its do_metadata guard) and STILL exits 0 in
# that case. So a single stale Restore dir silently no-ops every scheduled run
# forever, while the wrapper logs "finished OK". This happened here Jul 11-23.
# Fixes: (1) before a report/remove run, auto-run `clear` to reconcile any stale
# Restore dir; (2) treat the guard message as a real failure so it surfaces in
# systemd instead of a false "OK". `move`/`restore` are left to surface the guard
# themselves so we never auto-destroy a staging the operator deliberately created.
set -euo pipefail

MODE="${1:-remove}"
DIR=/home/homelab/dockerapps/imagemaid
LOG=/var/log/imagemaid-clean.log
LOCK=/run/imagemaid-clean.lock
# Host path of ImageMaid's restore staging dir (container sees it as //plex/ImageMaid Restore).
RESTORE_DIR="/home/homelab/dockerapps/configs/plex/Library/Application Support/Plex Media Server/ImageMaid Restore"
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

# Run ImageMaid in the given mode, capturing output to the log. ImageMaid exits 0
# even when it refuses due to the Restore-dir guard, so detect that message and
# report it as a failure (return 3) rather than a false success.
run_imagemaid() {
  local mode="$1" out rc
  set +e
  out="$(docker compose --project-directory "$DIR" run --rm -e "MODE=$mode" imagemaid 2>&1)"
  rc=$?
  set -e
  printf '%s\n' "$out" >> "$LOG"
  if printf '%s' "$out" | grep -qiE 'mode invalid while the ImageMaid Restore Directory exists'; then
    return 3
  fi
  return "$rc"
}

# Self-heal a stale Restore dir before the deletion/dry-run paths (report/remove).
case "$MODE" in
  report|remove)
    if [ -e "$RESTORE_DIR" ]; then
      log "stale ImageMaid Restore dir present; running MODE=clear to reconcile before MODE=$MODE"
      if run_imagemaid clear; then
        log "clear reconcile finished OK"
      else
        log "clear reconcile issue rc=$? (continuing to MODE=$MODE)"
      fi
    fi
    ;;
esac

log "starting ImageMaid MODE=$MODE"
if run_imagemaid "$MODE"; then
  log "ImageMaid MODE=$MODE finished OK"
else
  rc=$?
  log "ImageMaid MODE=$MODE FAILED rc=$rc (see output above; e.g. Restore-dir guard or Plex unreachable)"
  exit "$rc"
fi
