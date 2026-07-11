#!/bin/sh
# Sonarr "On Import" / "On Upgrade" Custom Script.
# Runs inside the Sonarr container; /data is the shared Downloads dir the host
# watcher (kometa-autotrigger) also sees. Just drops a flag; the watcher batches
# and runs Kometa overlays. Deploy path (in Sonarr): /data/.kometa-triggers/kometa-notify-tv.sh
[ "${sonarr_eventtype:-}" = "Test" ] && exit 0
mkdir -p /data/.kometa-triggers 2>/dev/null
: > /data/.kometa-triggers/tv.flag
exit 0
