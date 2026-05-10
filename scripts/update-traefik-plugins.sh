#!/bin/bash
#===============================================================================
#  Traefik Plugin Updater — One-Click for Raspberry Pi
#
#  Checks GitHub for the latest releases of your Traefik plugins,
#  updates traefik_config.yml in-place, and restarts Traefik.
#  No git required. Runs standalone.
#
#  Usage:
#    ./update-traefik-plugins.sh              # check & update
#    ./update-traefik-plugins.sh --dry-run    # preview only
#    ./update-traefik-plugins.sh --force      # update even if same
#    ./update-traefik-plugins.sh --install    # install systemd timer
#    ./update-traefik-plugins.sh --uninstall  # remove systemd timer
#
#  Requirements: curl, jq (auto-installed if missing)
#===============================================================================

set -euo pipefail

# ── Config ────────────────────────────────────────────────────────────────────
CONFIG_FILE="/home/amirulandalib/dockerapps/configs/pangolin/config/traefik/traefik_config.yml"
COMPOSE_DIR="/home/amirulandalib/dockerapps/pangolin"
LOG_FILE="/var/log/traefik-plugin-updates.log"
LOCK_FILE="/tmp/traefik-plugin-update.lock"
BACKUP_KEEP=10

# Plugins: "yaml_key|github_owner/repo"
PLUGINS=(
    "badger|fosrl/badger"
    "crowdsec-bouncer|maxlerebourg/crowdsec-bouncer-traefik-plugin"
)

# ── Colors ────────────────────────────────────────────────────────────────────
R='\033[0;31m' G='\033[0;32m' Y='\033[1;33m' B='\033[0;34m' C='\033[0;36m' N='\033[0m' BO='\033[1m'

# ── Parse args ────────────────────────────────────────────────────────────────
DRY_RUN=false
FORCE=false
ACTION="update"

for arg in "$@"; do
    case $arg in
        --dry-run)   DRY_RUN=true ;;
        --force)     FORCE=true ;;
        --install)   ACTION="install" ;;
        --uninstall) ACTION="uninstall" ;;
        -h|--help)   ACTION="help" ;;
        *) echo "Unknown: $arg"; exit 1 ;;
    esac
done

# ── Logging ───────────────────────────────────────────────────────────────────
log()  { local ts; ts=$(date '+%Y-%m-%d %H:%M:%S'); echo -e "$2"; echo "[$ts] [$1] ${2//$'\033'[*([0-9;])m/}" >> "$LOG_FILE" 2>/dev/null || true; }
info() { log "INFO" "${B}│${N} $1"; }
ok()   { log "OK"   "${G}│ ✓${N} $1"; }
warn() { log "WARN" "${Y}│ ⚠${N} $1"; }
err()  { log "ERR"  "${R}│ ✗${N} $1"; }

banner() {
    echo -e "${C}${BO}"
    echo "╔═══════════════════════════════════════════════════════════╗"
    echo "║           Traefik Plugin Updater                        ║"
    echo "╚═══════════════════════════════════════════════════════════╝"
    echo -e "${N}"
}

# ── Deps ──────────────────────────────────────────────────────────────────────
ensure_deps() {
    local missing=()
    command -v curl &>/dev/null || missing+=(curl)
    command -v jq   &>/dev/null || missing+=(jq)

    if [ ${#missing[@]} -gt 0 ]; then
        info "Installing missing deps: ${missing[*]}"
        sudo apt-get update -qq && sudo apt-get install -y -qq "${missing[@]}"
        ok "Dependencies installed"
    fi
}

# ── Lock ──────────────────────────────────────────────────────────────────────
acquire_lock() {
    if [ -f "$LOCK_FILE" ]; then
        local pid; pid=$(cat "$LOCK_FILE")
        if kill -0 "$pid" 2>/dev/null; then
            err "Already running (PID $pid)"; exit 1
        fi
        rm -f "$LOCK_FILE"
    fi
    echo $$ > "$LOCK_FILE"
}
release_lock() { rm -f "$LOCK_FILE"; }
trap release_lock EXIT

# ── GitHub ────────────────────────────────────────────────────────────────────
get_latest() {
    local repo="$1"

    # Try /releases/latest first (stable)
    local ver
    ver=$(curl -sf --connect-timeout 10 --max-time 20 \
        "https://api.github.com/repos/${repo}/releases/latest" \
        | jq -r '.tag_name // empty' 2>/dev/null)

    # Fall back to first release (catches pre-release-only repos)
    if [ -z "$ver" ]; then
        ver=$(curl -sf --connect-timeout 10 --max-time 20 \
            "https://api.github.com/repos/${repo}/releases?per_page=1" \
            | jq -r '.[0].tag_name // empty' 2>/dev/null)
    fi

    # Fall back to tags
    if [ -z "$ver" ]; then
        ver=$(curl -sf --connect-timeout 10 --max-time 20 \
            "https://api.github.com/repos/${repo}/tags?per_page=1" \
            | jq -r '.[0].name // empty' 2>/dev/null)
    fi

    echo "$ver"
}

get_current() {
    local key="$1"
    # Grab the plugin key line + next 4 lines, then pull the version
    grep -A4 "^[[:space:]]*${key}:" "$CONFIG_FILE" \
        | grep "version:" \
        | head -1 \
        | sed "s/.*version:[[:space:]]*[\"']*\([^\"'#]*\)[\"']*.*/\1/" \
        | tr -d ' '
}

# ── Update ────────────────────────────────────────────────────────────────────
backup_config() {
    local dir; dir="$(dirname "$CONFIG_FILE")/backups"
    mkdir -p "$dir"
    cp "$CONFIG_FILE" "$dir/traefik_config.yml.bak.$(date +%s)"
    # Prune old backups
    ls -t "$dir"/traefik_config.yml.bak.* 2>/dev/null | tail -n +$((BACKUP_KEEP + 1)) | xargs -r rm -f
    ok "Backup created"
}

update_version() {
    local key="$1" new_ver="$2"
    # Find the line number of the plugin key, then update version within next 4 lines
    local key_line
    key_line=$(grep -n "^[[:space:]]*${key}:" "$CONFIG_FILE" | head -1 | cut -d: -f1)
    [ -z "$key_line" ] && return
    local end=$((key_line + 4))
    sed -i "${key_line},${end}s|\(version:[[:space:]]*\"*\)[^\"#]*\(\"*\)|\1${new_ver}\2|" "$CONFIG_FILE"
}

restart_traefik() {
    info "Restarting Traefik..."
    if [ -f "$COMPOSE_DIR/docker-compose.yml" ]; then
        (cd "$COMPOSE_DIR" && docker compose restart traefik 2>/dev/null) && { ok "Traefik restarted via compose"; return; }
    fi
    # Fallback: find container by name/image
    local cid
    cid=$(docker ps --filter "name=traefik" -q | head -1)
    [ -z "$cid" ] && cid=$(docker ps --filter "ancestor=traefik" -q | head -1)
    if [ -n "$cid" ]; then
        docker restart "$cid" && ok "Traefik container restarted"
    else
        warn "Traefik container not found — restart manually"
    fi
}

# ── Systemd Install ──────────────────────────────────────────────────────────
do_install() {
    banner
    local script_path; script_path=$(readlink -f "$0")

    info "Installing systemd timer (daily at 03:00)..."

    sudo tee /etc/systemd/system/traefik-plugin-update.service >/dev/null <<EOF
[Unit]
Description=Traefik Plugin Auto-Updater
After=network-online.target docker.service
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=${script_path}
Environment="PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
StandardOutput=journal
StandardError=journal
SyslogIdentifier=traefik-plugin-update
TimeoutStartSec=300
EOF

    sudo tee /etc/systemd/system/traefik-plugin-update.timer >/dev/null <<EOF
[Unit]
Description=Daily Traefik Plugin Update Check

[Timer]
OnCalendar=*-*-* 03:00:00
RandomizedDelaySec=1800
Persistent=true

[Install]
WantedBy=timers.target
EOF

    sudo systemctl daemon-reload
    sudo systemctl enable --now traefik-plugin-update.timer

    ok "Installed and enabled!"
    echo ""
    echo -e "  ${BO}Commands:${N}"
    echo -e "    Check timer:  ${C}systemctl list-timers | grep traefik${N}"
    echo -e "    Run now:      ${C}sudo systemctl start traefik-plugin-update${N}"
    echo -e "    Logs:         ${C}journalctl -u traefik-plugin-update -f${N}"
    echo ""
    exit 0
}

do_uninstall() {
    banner
    info "Removing systemd timer..."
    sudo systemctl stop traefik-plugin-update.timer 2>/dev/null || true
    sudo systemctl disable traefik-plugin-update.timer 2>/dev/null || true
    sudo rm -f /etc/systemd/system/traefik-plugin-update.{service,timer}
    sudo systemctl daemon-reload
    ok "Uninstalled"
    exit 0
}

do_help() {
    banner
    echo -e "  ${BO}Usage:${N}  $(basename "$0") [OPTIONS]"
    echo ""
    echo -e "  ${BO}Options:${N}"
    echo "    (none)       Check for updates and apply them"
    echo "    --dry-run    Show what would change without touching files"
    echo "    --force      Re-apply versions even if already current"
    echo "    --install    Set up a daily systemd timer"
    echo "    --uninstall  Remove the systemd timer"
    echo "    -h, --help   This message"
    echo ""
    echo -e "  ${BO}Plugins monitored:${N}"
    for p in "${PLUGINS[@]}"; do
        IFS='|' read -r key repo <<< "$p"
        echo "    • $key  →  github.com/$repo"
    done
    echo ""
    echo -e "  ${BO}Config:${N}  $CONFIG_FILE"
    echo -e "  ${BO}Log:${N}     $LOG_FILE"
    echo ""
    exit 0
}

# ── Main ──────────────────────────────────────────────────────────────────────
main() {
    case "$ACTION" in
        install)   do_install ;;
        uninstall) do_uninstall ;;
        help)      do_help ;;
    esac

    banner
    acquire_lock
    ensure_deps

    if [ ! -f "$CONFIG_FILE" ]; then
        err "Config not found: $CONFIG_FILE"; exit 1
    fi

    $DRY_RUN && info "${Y}DRY-RUN mode — no changes will be made${N}"

    local backed_up=false
    local any_updated=false
    local -A summary=()

    for entry in "${PLUGINS[@]}"; do
        IFS='|' read -r key repo <<< "$entry"
        info "Checking ${BO}$key${N}  (${repo})..."

        local cur lat
        cur=$(get_current "$key")
        lat=$(get_latest "$repo")

        if [ -z "$cur" ]; then
            warn "Could not read current version for $key — skipping"
            continue
        fi
        if [ -z "$lat" ]; then
            warn "GitHub API returned nothing for $repo — rate-limited?"
            continue
        fi

        # Normalize for comparison (strip leading v)
        local cur_n="${cur#v}" lat_n="${lat#v}"

        info "  current: ${Y}${cur}${N}   latest: ${G}${lat}${N}"

        if [ "$cur_n" = "$lat_n" ] && ! $FORCE; then
            ok "$key is up to date"
        else
            summary["$key"]="$cur → $lat"
            if $DRY_RUN; then
                info "  ${Y}Would update${N} $key: $cur → $lat"
            else
                if ! $backed_up; then backup_config; backed_up=true; fi
                update_version "$key" "$lat"
                ok "$key updated: $cur → $lat"
                any_updated=true
            fi
        fi
    done

    echo -e "${C}───────────────────────────────────────────────────────────${N}"

    if [ ${#summary[@]} -eq 0 ]; then
        ok "${G}All plugins are up to date!${N}"
    else
        for k in "${!summary[@]}"; do
            info "${BO}$k${N}: ${summary[$k]}"
        done

        if $any_updated; then
            restart_traefik
        fi
    fi

    echo -e "${C}───────────────────────────────────────────────────────────${N}"
}

main
