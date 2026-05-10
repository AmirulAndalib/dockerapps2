#!/bin/bash
#===============================================================================
# Config Backup to GitHub Releases
#
# Creates a zip backup of config files and uploads to GitHub Releases.
# Designed to run every 4 hours via cron/systemd timer.
#
# Requirements: gh (GitHub CLI), zip
# Usage: ./backup-configs-to-release.sh
#
# Author: AmirulAndalib
# Date: 2026-01-10
#===============================================================================

set -euo pipefail

#-------------------------------------------------------------------------------
# Configuration
#-------------------------------------------------------------------------------
REPO_OWNER="AmirulAndalib"
REPO_NAME="dockerapps"
DOCKERAPPS_DIR="/home/amirulandalib/dockerapps"
CONFIGS_DIR="$DOCKERAPPS_DIR/configs"
BACKUP_TMP_DIR="/tmp/dockerapps-backup"
LOG_FILE="/var/log/config-backup.log"
MAX_RELEASES=30  # Keep last 30 backups (5 days at 4-hour intervals)

# Directories to backup (relative to configs/)
BACKUP_DIRS=(
    "adguardhome/conf"
    "autobrr"
    "bazarr"
    "calibre-web"
    "crowdsec/config"
    "filebrowser"
    "homarr"
    "homehub"
    "jackett"
    "pangolin"
)

# Files/patterns to exclude from backup (sensitive data)
EXCLUDE_PATTERNS=(
    "*.key"
    "*.pem"
    "acme.json"
    "*.db"
    "*.db-shm"
    "*.db-wal"
    "*.sqlite"
    "cache/*"
    "logs/*"
    "log/*"
    "*.log"
    "backups/*"
)

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

#-------------------------------------------------------------------------------
# Logging
#-------------------------------------------------------------------------------
log() {
    local level="$1"
    local message="$2"
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    
    case "$level" in
        INFO)  echo -e "${BLUE}[INFO]${NC} $message" ;;
        OK)    echo -e "${GREEN}[OK]${NC} $message" ;;
        WARN)  echo -e "${YELLOW}[WARN]${NC} $message" ;;
        ERROR) echo -e "${RED}[ERROR]${NC} $message" ;;
    esac
    
    echo "[$timestamp] [$level] $message" >> "$LOG_FILE"
}

#-------------------------------------------------------------------------------
# Pre-flight Checks
#-------------------------------------------------------------------------------
check_requirements() {
    local missing=()
    
    for cmd in gh zip; do
        if ! command -v "$cmd" &> /dev/null; then
            missing+=("$cmd")
        fi
    done
    
    if [ ${#missing[@]} -gt 0 ]; then
        log "ERROR" "Missing required commands: ${missing[*]}"
        exit 1
    fi
    
    # Check gh authentication
    if ! gh auth status &> /dev/null; then
        log "ERROR" "GitHub CLI not authenticated. Run: gh auth login"
        exit 1
    fi
}

#-------------------------------------------------------------------------------
# Backup Functions
#-------------------------------------------------------------------------------
create_backup() {
    local timestamp
    timestamp=$(date '+%Y-%m-%d_%H-%M-%S')
    local backup_name="configs-backup-${timestamp}"
    local zip_file="$BACKUP_TMP_DIR/${backup_name}.zip"
    
    log "INFO" "Creating backup: $backup_name"
    
    # Clean and create temp directory
    rm -rf "$BACKUP_TMP_DIR"
    mkdir -p "$BACKUP_TMP_DIR/configs"
    
    # Copy directories to backup
    for dir in "${BACKUP_DIRS[@]}"; do
        local src="$CONFIGS_DIR/$dir"
        local dest="$BACKUP_TMP_DIR/configs/$dir"
        
        if [ -d "$src" ]; then
            mkdir -p "$(dirname "$dest")"
            cp -r "$src" "$dest"
            log "INFO" "Added: $dir"
        elif [ -f "$src" ]; then
            mkdir -p "$(dirname "$dest")"
            cp "$src" "$dest"
            log "INFO" "Added: $dir"
        else
            log "WARN" "Not found: $dir"
        fi
    done
    
    # Build exclude arguments for zip
    local exclude_args=()
    for pattern in "${EXCLUDE_PATTERNS[@]}"; do
        exclude_args+=(-x "*/$pattern" -x "$pattern")
    done
    
    # Create zip file
    cd "$BACKUP_TMP_DIR"
    zip -r "$zip_file" configs "${exclude_args[@]}" -q
    
    local size
    size=$(du -h "$zip_file" | cut -f1)
    log "OK" "Backup created: $zip_file ($size)"
    
    echo "$zip_file"
}

create_release() {
    local zip_file="$1"
    local timestamp
    timestamp=$(date '+%Y-%m-%d_%H-%M-%S')
    local tag="backup-${timestamp}"
    local title="Config Backup - $(date '+%Y-%m-%d %H:%M')"
    
    log "INFO" "Creating GitHub release: $tag"
    
    # Create release with asset
    if gh release create "$tag" \
        --repo "$REPO_OWNER/$REPO_NAME" \
        --title "$title" \
        --notes "Automated config backup created at $(date '+%Y-%m-%d %H:%M:%S %Z')" \
        --prerelease \
        "$zip_file"; then
        log "OK" "Release created: $tag"
    else
        log "ERROR" "Failed to create release"
        return 1
    fi
}

cleanup_old_releases() {
    log "INFO" "Cleaning up old backup releases (keeping last $MAX_RELEASES)..."
    
    # Get all backup releases sorted by date (oldest first)
    local releases
    releases=$(gh release list \
        --repo "$REPO_OWNER/$REPO_NAME" \
        --limit 100 \
        --json tagName,createdAt \
        --jq '.[] | select(.tagName | startswith("backup-")) | .tagName' 2>/dev/null || true)
    
    if [ -z "$releases" ]; then
        log "INFO" "No backup releases found"
        return
    fi
    
    local count
    count=$(echo "$releases" | wc -l)
    
    if [ "$count" -le "$MAX_RELEASES" ]; then
        log "INFO" "Only $count backup releases exist, no cleanup needed"
        return
    fi
    
    # Calculate how many to delete
    local to_delete=$((count - MAX_RELEASES))
    log "INFO" "Deleting $to_delete old backup releases..."
    
    # Get oldest releases to delete
    local old_releases
    old_releases=$(echo "$releases" | head -n "$to_delete")
    
    while IFS= read -r tag; do
        if [ -n "$tag" ]; then
            log "INFO" "Deleting release: $tag"
            gh release delete "$tag" \
                --repo "$REPO_OWNER/$REPO_NAME" \
                --yes \
                --cleanup-tag 2>/dev/null || log "WARN" "Failed to delete: $tag"
        fi
    done <<< "$old_releases"
    
    log "OK" "Cleanup completed"
}

cleanup_temp() {
    rm -rf "$BACKUP_TMP_DIR"
}

#-------------------------------------------------------------------------------
# Main
#-------------------------------------------------------------------------------
main() {
    log "INFO" "=========================================="
    log "INFO" "Config Backup Started"
    log "INFO" "=========================================="
    
    trap cleanup_temp EXIT
    
    check_requirements
    
    local zip_file
    zip_file=$(create_backup)
    
    create_release "$zip_file"
    
    cleanup_old_releases
    
    log "INFO" "=========================================="
    log "INFO" "Config Backup Completed"
    log "INFO" "=========================================="
}

main "$@"
