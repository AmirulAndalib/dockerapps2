#!/bin/bash
#===============================================================================
# Traefik Plugin Auto-Updater for Raspberry Pi
# 
# This script automatically checks for and updates Traefik plugins to their
# latest versions from GitHub releases.
#
# Usage: ./update-traefik-plugins.sh [--dry-run] [--force]
#   --dry-run  Show what would be updated without making changes
#   --force    Update even if versions are the same
#
# Author: Auto-generated for AmirulAndalib
# Date: 2026-01-10
#===============================================================================

set -euo pipefail

#-------------------------------------------------------------------------------
# Configuration
#-------------------------------------------------------------------------------
CONFIG_FILE="/home/raspberrypi/dockerapps/configs/pangolin/config/traefik/traefik_config.yml"
BACKUP_DIR="/home/raspberrypi/dockerapps/configs/pangolin/config/traefik/backups"
LOG_FILE="/var/log/traefik-plugin-updates.log"
LOCK_FILE="/tmp/traefik-plugin-update.lock"

# Container name (adjust if different)
TRAEFIK_CONTAINER="traefik"

# Plugins to update: "plugin_name|github_owner|github_repo"
declare -a PLUGINS=(
    "badger|fosrl|badger"
    "crowdsec-bouncer|maxlerebourg|crowdsec-bouncer-traefik-plugin"
)

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

#-------------------------------------------------------------------------------
# Parse Arguments
#-------------------------------------------------------------------------------
DRY_RUN=false
FORCE_UPDATE=false

while [[ $# -gt 0 ]]; do
    case $1 in
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        --force)
            FORCE_UPDATE=true
            shift
            ;;
        *)
            echo "Unknown option: $1"
            echo "Usage: $0 [--dry-run] [--force]"
            exit 1
            ;;
    esac
done

#-------------------------------------------------------------------------------
# Logging Functions
#-------------------------------------------------------------------------------
log() {
    local level="$1"
    local message="$2"
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    
    # Console output with colors
    case "$level" in
        INFO)  echo -e "${BLUE}[INFO]${NC} $message" ;;
        OK)    echo -e "${GREEN}[OK]${NC} $message" ;;
        WARN)  echo -e "${YELLOW}[WARN]${NC} $message" ;;
        ERROR) echo -e "${RED}[ERROR]${NC} $message" ;;
    esac
    
    # File logging (no colors)
    echo "[$timestamp] [$level] $message" >> "$LOG_FILE"
}

#-------------------------------------------------------------------------------
# Lock Management (prevent concurrent runs)
#-------------------------------------------------------------------------------
acquire_lock() {
    if [ -f "$LOCK_FILE" ]; then
        local pid
        pid=$(cat "$LOCK_FILE")
        if kill -0 "$pid" 2>/dev/null; then
            log "ERROR" "Another instance is running (PID: $pid). Exiting."
            exit 1
        else
            log "WARN" "Stale lock file found. Removing."
            rm -f "$LOCK_FILE"
        fi
    fi
    echo $$ > "$LOCK_FILE"
}

release_lock() {
    rm -f "$LOCK_FILE"
}

trap release_lock EXIT

#-------------------------------------------------------------------------------
# Utility Functions
#-------------------------------------------------------------------------------
check_dependencies() {
    local missing=()
    
    for cmd in curl jq sed docker; do
        if ! command -v "$cmd" &> /dev/null; then
            missing+=("$cmd")
        fi
    done
    
    if [ ${#missing[@]} -gt 0 ]; then
        log "ERROR" "Missing required commands: ${missing[*]}"
        log "INFO" "Install with: sudo apt install ${missing[*]}"
        exit 1
    fi
}

check_config_exists() {
    if [ ! -f "$CONFIG_FILE" ]; then
        log "ERROR" "Config file not found: $CONFIG_FILE"
        exit 1
    fi
}

create_backup() {
    mkdir -p "$BACKUP_DIR"
    local backup_name
    backup_name="traefik_config.yml.bak_$(date +%s)"
    cp "$CONFIG_FILE" "$BACKUP_DIR/$backup_name"
    log "INFO" "Backup created: $BACKUP_DIR/$backup_name"
    
    # Keep only last 10 backups
    ls -t "$BACKUP_DIR"/traefik_config.yml.bak_* 2>/dev/null | tail -n +11 | xargs -r rm -f
}

#-------------------------------------------------------------------------------
# GitHub API Functions
#-------------------------------------------------------------------------------
get_latest_version() {
    local owner="$1"
    local repo="$2"
    local api_url="https://api.github.com/repos/${owner}/${repo}/releases/latest"
    
    local response
    response=$(curl -s --connect-timeout 10 --max-time 30 "$api_url" 2>/dev/null)
    
    if [ -z "$response" ]; then
        log "WARN" "Failed to fetch release info for $owner/$repo"
        echo ""
        return
    fi
    
    # Check for rate limiting
    if echo "$response" | jq -e '.message' 2>/dev/null | grep -qi "rate limit"; then
        log "WARN" "GitHub API rate limit exceeded. Try again later."
        echo ""
        return
    fi
    
    local version
    version=$(echo "$response" | jq -r '.tag_name // empty' 2>/dev/null)
    
    if [ -z "$version" ] || [ "$version" = "null" ]; then
        # Try fetching from tags if no releases
        api_url="https://api.github.com/repos/${owner}/${repo}/tags"
        response=$(curl -s --connect-timeout 10 --max-time 30 "$api_url" 2>/dev/null)
        version=$(echo "$response" | jq -r '.[0].name // empty' 2>/dev/null)
    fi
    
    echo "$version"
}

get_current_version() {
    local plugin_name="$1"
    local version
    
    # Extract version using grep and sed (more reliable than complex regex)
    version=$(grep -A2 "^[[:space:]]*${plugin_name}:" "$CONFIG_FILE" | grep "version:" | sed -E 's/.*version:[[:space:]]*"?([^"#]+)"?.*/\1/' | tr -d ' ')
    
    echo "$version"
}

#-------------------------------------------------------------------------------
# Update Functions
#-------------------------------------------------------------------------------
update_plugin_version() {
    local plugin_name="$1"
    local new_version="$2"
    
    # Use sed to update the version in place
    # This handles both quoted and unquoted versions
    sed -i -E "/^[[:space:]]*${plugin_name}:/,/^[[:space:]]*[a-zA-Z]/ {
        s/(version:[[:space:]]*\"?)v?[0-9]+\.[0-9]+\.[0-9]+[^\"#]*(\"?)/\1${new_version}\2/
    }" "$CONFIG_FILE"
}

restart_traefik() {
    log "INFO" "Restarting Traefik container..."
    
    # Find the container (might be named differently)
    local container_id
    container_id=$(docker ps --filter "name=traefik" --format "{{.ID}}" | head -1)
    
    if [ -z "$container_id" ]; then
        # Try to find by image name
        container_id=$(docker ps --filter "ancestor=traefik" --format "{{.ID}}" | head -1)
    fi
    
    if [ -z "$container_id" ]; then
        log "WARN" "Traefik container not found. You may need to restart manually."
        log "INFO" "Try: cd /home/raspberrypi/dockerapps/pangolin && docker compose restart traefik"
        return 1
    fi
    
    docker restart "$container_id"
    log "OK" "Traefik container restarted successfully"
    
    # Wait for container to be healthy
    sleep 5
    if docker ps --filter "id=$container_id" --filter "status=running" | grep -q .; then
        log "OK" "Traefik is running"
    else
        log "ERROR" "Traefik may not be running properly. Check logs with: docker logs $container_id"
    fi
}

#-------------------------------------------------------------------------------
# Main Logic
#-------------------------------------------------------------------------------
main() {
    log "INFO" "=========================================="
    log "INFO" "Traefik Plugin Update Check Started"
    log "INFO" "=========================================="
    
    if [ "$DRY_RUN" = true ]; then
        log "INFO" "Running in DRY-RUN mode (no changes will be made)"
    fi
    
    # Pre-flight checks
    acquire_lock
    check_dependencies
    check_config_exists
    
    local updates_available=false
    local updates_made=false
    declare -A update_summary
    
    # Check each plugin
    for plugin_entry in "${PLUGINS[@]}"; do
        IFS='|' read -r plugin_name owner repo <<< "$plugin_entry"
        
        log "INFO" "Checking $plugin_name ($owner/$repo)..."
        
        local current_version
        local latest_version
        
        current_version=$(get_current_version "$plugin_name")
        latest_version=$(get_latest_version "$owner" "$repo")
        
        if [ -z "$current_version" ]; then
            log "WARN" "Could not determine current version for $plugin_name"
            continue
        fi
        
        if [ -z "$latest_version" ]; then
            log "WARN" "Could not fetch latest version for $plugin_name"
            continue
        fi
        
        # Normalize versions (remove 'v' prefix for comparison)
        local current_normalized="${current_version#v}"
        local latest_normalized="${latest_version#v}"
        
        log "INFO" "$plugin_name: current=$current_version, latest=$latest_version"
        
        if [ "$current_normalized" = "$latest_normalized" ] && [ "$FORCE_UPDATE" = false ]; then
            log "OK" "$plugin_name is already up to date"
        else
            updates_available=true
            update_summary["$plugin_name"]="$current_version -> $latest_version"
            
            if [ "$DRY_RUN" = false ]; then
                if [ "$updates_made" = false ]; then
                    create_backup
                    updates_made=true
                fi
                
                log "INFO" "Updating $plugin_name: $current_version -> $latest_version"
                update_plugin_version "$plugin_name" "$latest_version"
                log "OK" "$plugin_name updated successfully"
            else
                log "INFO" "[DRY-RUN] Would update $plugin_name: $current_version -> $latest_version"
            fi
        fi
    done
    
    # Summary
    log "INFO" "=========================================="
    log "INFO" "Update Summary"
    log "INFO" "=========================================="
    
    if [ ${#update_summary[@]} -eq 0 ]; then
        log "OK" "All plugins are up to date!"
    else
        for plugin in "${!update_summary[@]}"; do
            log "INFO" "$plugin: ${update_summary[$plugin]}"
        done
        
        if [ "$DRY_RUN" = false ] && [ "$updates_made" = true ]; then
            restart_traefik
        fi
    fi
    
    log "INFO" "=========================================="
    log "INFO" "Traefik Plugin Update Check Completed"
    log "INFO" "=========================================="
}

# Run main function
main "$@"
