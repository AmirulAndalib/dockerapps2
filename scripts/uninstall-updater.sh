#!/bin/bash
#===============================================================================
# Uninstaller for Traefik Plugin Auto-Updater
#
# This script removes the automatic update system.
#
# Usage: sudo ./uninstall-updater.sh
#===============================================================================

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

SYSTEMD_DIR="/etc/systemd/system"
SERVICE_NAME="traefik-plugin-update.service"
TIMER_NAME="traefik-plugin-update.timer"

if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}Error: This script must be run as root${NC}"
    exit 1
fi

echo "Stopping and disabling timer..."
systemctl stop "$TIMER_NAME" 2>/dev/null || true
systemctl disable "$TIMER_NAME" 2>/dev/null || true

echo "Removing systemd files..."
rm -f "$SYSTEMD_DIR/$SERVICE_NAME"
rm -f "$SYSTEMD_DIR/$TIMER_NAME"

echo "Reloading systemd..."
systemctl daemon-reload

echo ""
echo -e "${GREEN}✓ Traefik Plugin Auto-Updater has been uninstalled${NC}"
echo ""
echo "The following files were NOT removed (manual cleanup if needed):"
echo "  • /home/raspberrypi/dockerapps/scripts/update-traefik-plugins.sh"
echo "  • /var/log/traefik-plugin-updates.log"
echo "  • /home/raspberrypi/dockerapps/configs/pangolin/config/traefik/backups/"
