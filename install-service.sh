#!/bin/bash
# Installation script for Desk Display systemd service

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_FILE="desk-display.service"
SYSTEMD_DIR="/etc/systemd/system"

echo "Installing Desk Display service..."

# Check if running as root
if [ "$EUID" -ne 0 ]; then 
    echo "Please run as root (use sudo)"
    exit 1
fi

# Copy service file
cp "$SCRIPT_DIR/$SERVICE_FILE" "$SYSTEMD_DIR/$SERVICE_FILE"

# Reload systemd
systemctl daemon-reload

# Enable the service to start on boot
systemctl enable desk-display.service

echo "Service installed and enabled!"
echo ""
echo "To start the service now: sudo systemctl start desk-display.service"
echo "To check status: sudo systemctl status desk-display.service"
echo "To view logs: sudo journalctl -u desk-display.service -f"
echo "To disable: sudo systemctl disable desk-display.service"


