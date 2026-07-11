#!/bin/sh
# Radarr "On Import" / "On Upgrade" Custom Script.
# Runs inside the Radarr container; /data is the shared Downloads dir the host
# watcher (kometa-autotrigger) also sees. Just drops a flag; the watcher batches
# and runs Kometa overlays. Deploy path (in Radarr): /data/.kometa-triggers/kometa-notify-movies.sh
[ "${radarr_eventtype:-}" = "Test" ] && exit 0
mkdir -p /data/.kometa-triggers 2>/dev/null
: > /data/.kometa-triggers/movies.flag
exit 0
