#!/usr/bin/env bash
set -euo pipefail

DOWNLOADS="/home/homelab/Downloads"
TORRENTS="$DOWNLOADS/torrents"
TRASH="$DOWNLOADS/.trash"
RADARR_TRASH="$TRASH/radarr"
SONARR_TRASH="$TRASH/sonarr"
LOG="/var/log/qbitmanage-trash-hardlink-clean.log"
MATCH_LIST="/tmp/qbitmanage-trash-hardlinks-current.txt"

mkdir -p "$(dirname "$LOG")"

# Always preserve Arr trash dirs
mkdir -p "$RADARR_TRASH" "$SONARR_TRASH"
chown -R 1000:1000 "$TRASH" 2>/dev/null || true
chmod -R 775 "$TRASH" 2>/dev/null || true

: > "$MATCH_LIST"

echo "============================================================" >> "$LOG"
echo "$(date '+%F %T') start" >> "$LOG"

if [ ! -d "$TORRENTS" ]; then
  echo "No torrents dir: $TORRENTS" >> "$LOG"
  exit 0
fi

while IFS= read -r -d '' f; do
  if find "$TORRENTS" -xdev -samefile "$f" -print -quit 2>/dev/null | grep -q .; then
    printf '%s\n' "$f" >> "$MATCH_LIST"
  fi
done < <(find "$TRASH" -xdev -type f -print0 2>/dev/null)

COUNT="$(wc -l < "$MATCH_LIST" | tr -d ' ')"
echo "Trash hardlinks found: $COUNT" >> "$LOG"

if [ "$COUNT" -gt 0 ]; then
  while IFS= read -r f; do
    if [ -f "$f" ]; then
      echo "Removing trash hardlink: $f" >> "$LOG"
      rm -f -- "$f"
    fi
  done < "$MATCH_LIST"

  # Delete empty movie/show subfolders, but NEVER delete:
  # .trash, .trash/radarr, .trash/sonarr
  find "$TRASH" -mindepth 2 -depth -type d -empty -delete 2>/dev/null || true

  mkdir -p "$RADARR_TRASH" "$SONARR_TRASH"
  chown -R 1000:1000 "$TRASH" 2>/dev/null || true
  chmod -R 775 "$TRASH" 2>/dev/null || true

  echo "Removed $COUNT trash hardlink(s)." >> "$LOG"
  echo "Restarting docker-qbitmanage after trash cleanup." >> "$LOG"
  systemctl restart docker-qbitmanage || true
fi

echo "$(date '+%F %T') end" >> "$LOG"
