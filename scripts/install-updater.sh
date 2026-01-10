#!/bin/bash
#===============================================================================
# Installation Script for Traefik Plugin Auto-Updater
#
# This script sets up automatic weekly updates for Traefik plugins on your
# Raspberry Pi. It installs the update script, systemd service, and timer.
#
# Usage: sudo ./install-updater.sh
#
# Author: Auto-generated for AmirulAndalib
# Date: 2026-01-10
#===============================================================================

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
BOLD='\033[1m'
NC='\033[0m'

#-------------------------------------------------------------------------------
# Configuration
#-------------------------------------------------------------------------------
SCRIPT_DIR="/home/raspberrypi/dockerapps/scripts"
SERVICE_DIR="/home/raspberrypi/dockerapps/services"
SYSTEMD_DIR="/etc/systemd/system"

SCRIPT_NAME="update-traefik-plugins.sh"
SERVICE_NAME="traefik-plugin-update.service"
TIMER_NAME="traefik-plugin-update.timer"

#-------------------------------------------------------------------------------
# Functions
#-------------------------------------------------------------------------------
print_header() {
    echo ""
    echo -e "${BOLD}${BLUE}╔══════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${BOLD}${BLUE}║        Traefik Plugin Auto-Updater Installation              ║${NC}"
    echo -e "${BOLD}${BLUE}╚══════════════════════════════════════════════════════════════╝${NC}"
    echo ""
}

print_step() {
    echo -e "${BLUE}▶${NC} $1"
}

print_success() {
    echo -e "${GREEN}✓${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}⚠${NC} $1"
}

print_error() {
    echo -e "${RED}✗${NC} $1"
}

check_root() {
    if [ "$EUID" -ne 0 ]; then
        print_error "This script must be run as root"
        echo "  Usage: sudo $0"
        exit 1
    fi
}

check_dependencies() {
    print_step "Checking dependencies..."
    
    local missing=()
    
    for cmd in curl jq sed docker; do
        if ! command -v "$cmd" &> /dev/null; then
            missing+=("$cmd")
        fi
    done
    
    if [ ${#missing[@]} -gt 0 ]; then
        print_warning "Missing dependencies: ${missing[*]}"
        print_step "Installing missing dependencies..."
        apt-get update -qq
        apt-get install -y -qq "${missing[@]}"
        print_success "Dependencies installed"
    else
        print_success "All dependencies are available"
    fi
}

install_script() {
    print_step "Installing update script..."
    
    if [ ! -f "$SCRIPT_DIR/$SCRIPT_NAME" ]; then
        print_error "Script not found: $SCRIPT_DIR/$SCRIPT_NAME"
        print_error "Please ensure the script exists before running this installer"
        exit 1
    fi
    
    # Make script executable
    chmod +x "$SCRIPT_DIR/$SCRIPT_NAME"
    print_success "Update script is executable"
}

install_systemd_files() {
    print_step "Installing systemd service and timer..."
    
    # Copy service file
    if [ -f "$SERVICE_DIR/$SERVICE_NAME" ]; then
        cp "$SERVICE_DIR/$SERVICE_NAME" "$SYSTEMD_DIR/$SERVICE_NAME"
        print_success "Service file installed"
    else
        print_error "Service file not found: $SERVICE_DIR/$SERVICE_NAME"
        exit 1
    fi
    
    # Copy timer file
    if [ -f "$SERVICE_DIR/$TIMER_NAME" ]; then
        cp "$SERVICE_DIR/$TIMER_NAME" "$SYSTEMD_DIR/$TIMER_NAME"
        print_success "Timer file installed"
    else
        print_error "Timer file not found: $SERVICE_DIR/$TIMER_NAME"
        exit 1
    fi
    
    # Reload systemd
    systemctl daemon-reload
    print_success "Systemd daemon reloaded"
}

create_log_file() {
    print_step "Setting up log file..."
    
    local log_file="/var/log/traefik-plugin-updates.log"
    
    if [ ! -f "$log_file" ]; then
        touch "$log_file"
    fi
    
    chown root:root "$log_file"
    chmod 644 "$log_file"
    print_success "Log file ready: $log_file"
}

create_backup_dir() {
    print_step "Setting up backup directory..."
    
    local backup_dir="/home/raspberrypi/dockerapps/configs/pangolin/config/traefik/backups"
    
    mkdir -p "$backup_dir"
    chown -R raspberrypi:raspberrypi "$backup_dir" 2>/dev/null || true
    print_success "Backup directory ready: $backup_dir"
}

enable_timer() {
    print_step "Enabling automatic updates..."
    
    systemctl enable "$TIMER_NAME"
    systemctl start "$TIMER_NAME"
    print_success "Timer enabled and started"
}

test_script() {
    print_step "Running test (dry-run)..."
    
    if "$SCRIPT_DIR/$SCRIPT_NAME" --dry-run; then
        print_success "Dry-run completed successfully"
    else
        print_warning "Dry-run had issues (check output above)"
    fi
}

print_summary() {
    echo ""
    echo -e "${BOLD}${GREEN}╔══════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${BOLD}${GREEN}║                    Installation Complete!                     ║${NC}"
    echo -e "${BOLD}${GREEN}╚══════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    echo -e "${BOLD}What's Installed:${NC}"
    echo "  • Update script: $SCRIPT_DIR/$SCRIPT_NAME"
    echo "  • Systemd service: $SYSTEMD_DIR/$SERVICE_NAME"
    echo "  • Systemd timer: $SYSTEMD_DIR/$TIMER_NAME"
    echo "  • Log file: /var/log/traefik-plugin-updates.log"
    echo ""
    echo -e "${BOLD}Schedule:${NC}"
    echo "  • Runs automatically every Sunday at 3:00 AM"
    echo ""
    echo -e "${BOLD}Useful Commands:${NC}"
    echo "  • View timer status:       ${BLUE}systemctl status traefik-plugin-update.timer${NC}"
    echo "  • View next scheduled run: ${BLUE}systemctl list-timers | grep traefik${NC}"
    echo "  • Run manually:            ${BLUE}systemctl start traefik-plugin-update.service${NC}"
    echo "  • Run dry-run:             ${BLUE}$SCRIPT_DIR/$SCRIPT_NAME --dry-run${NC}"
    echo "  • View logs:               ${BLUE}tail -f /var/log/traefik-plugin-updates.log${NC}"
    echo "  • View service logs:       ${BLUE}journalctl -u traefik-plugin-update.service${NC}"
    echo ""
    echo -e "${BOLD}Monitored Plugins:${NC}"
    echo "  • badger (github.com/fosrl/badger)"
    echo "  • crowdsec-bouncer (github.com/maxlerebourg/crowdsec-bouncer-traefik-plugin)"
    echo ""
}

#-------------------------------------------------------------------------------
# Main
#-------------------------------------------------------------------------------
main() {
    print_header
    check_root
    check_dependencies
    install_script
    install_systemd_files
    create_log_file
    create_backup_dir
    enable_timer
    echo ""
    test_script
    print_summary
}

main "$@"
