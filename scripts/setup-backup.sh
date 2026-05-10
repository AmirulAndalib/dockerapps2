#!/bin/bash
#===============================================================================
# Setup Script for Config Backup System
#
# Installs the backup-to-releases system on your Raspberry Pi
#
# Usage: sudo ./setup-backup.sh
#===============================================================================

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
BOLD='\033[1m'
NC='\033[0m'

SCRIPT_DIR="/home/amirulandalib/dockerapps/scripts"
SERVICE_DIR="/home/amirulandalib/dockerapps/services"
SYSTEMD_DIR="/etc/systemd/system"

echo -e "${BOLD}${BLUE}╔══════════════════════════════════════════════════════════════╗${NC}"
echo -e "${BOLD}${BLUE}║          Config Backup to GitHub Releases Setup              ║${NC}"
echo -e "${BOLD}${BLUE}╚══════════════════════════════════════════════════════════════╝${NC}"
echo ""

# Check root
if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}Error: Run with sudo${NC}"
    exit 1
fi

# Check gh CLI
echo -e "${BLUE}▶${NC} Checking GitHub CLI..."
if ! command -v gh &> /dev/null; then
    echo -e "${YELLOW}Installing GitHub CLI...${NC}"
    curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | tee /etc/apt/sources.list.d/github-cli.list > /dev/null
    apt update
    apt install gh -y
fi
echo -e "${GREEN}✓${NC} GitHub CLI installed"

# Check gh auth (as raspberrypi user)
echo -e "${BLUE}▶${NC} Checking GitHub authentication..."
if ! sudo -u raspberrypi gh auth status &> /dev/null; then
    echo -e "${YELLOW}Please authenticate with GitHub:${NC}"
    sudo -u raspberrypi gh auth login
fi
echo -e "${GREEN}✓${NC} GitHub CLI authenticated"

# Install zip
echo -e "${BLUE}▶${NC} Checking zip..."
if ! command -v zip &> /dev/null; then
    apt install zip -y
fi
echo -e "${GREEN}✓${NC} zip installed"

# Make script executable
echo -e "${BLUE}▶${NC} Installing backup script..."
chmod +x "$SCRIPT_DIR/backup-configs-to-release.sh"
echo -e "${GREEN}✓${NC} Backup script ready"

# Install systemd files
echo -e "${BLUE}▶${NC} Installing systemd service and timer..."
cp "$SERVICE_DIR/config-backup.service" "$SYSTEMD_DIR/"
cp "$SERVICE_DIR/config-backup.timer" "$SYSTEMD_DIR/"
systemctl daemon-reload
echo -e "${GREEN}✓${NC} Systemd files installed"

# Create log file
echo -e "${BLUE}▶${NC} Setting up log file..."
touch /var/log/config-backup.log
chown raspberrypi:raspberrypi /var/log/config-backup.log
echo -e "${GREEN}✓${NC} Log file ready"

# Enable timer
echo -e "${BLUE}▶${NC} Enabling timer..."
systemctl enable config-backup.timer
systemctl start config-backup.timer
echo -e "${GREEN}✓${NC} Timer enabled"

# Run first backup
echo ""
echo -e "${BLUE}▶${NC} Running first backup..."
sudo -u raspberrypi "$SCRIPT_DIR/backup-configs-to-release.sh" || true

echo ""
echo -e "${BOLD}${GREEN}╔══════════════════════════════════════════════════════════════╗${NC}"
echo -e "${BOLD}${GREEN}║                    Setup Complete!                            ║${NC}"
echo -e "${BOLD}${GREEN}╚══════════════════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${BOLD}Schedule:${NC} Every 4 hours (00:00, 04:00, 08:00, 12:00, 16:00, 20:00)"
echo ""
echo -e "${BOLD}Commands:${NC}"
echo "  • Check timer:     systemctl status config-backup.timer"
echo "  • Run now:         sudo -u raspberrypi $SCRIPT_DIR/backup-configs-to-release.sh"
echo "  • View logs:       tail -f /var/log/config-backup.log"
echo "  • View releases:   gh release list --repo AmirulAndalib/dockerapps"
echo ""
