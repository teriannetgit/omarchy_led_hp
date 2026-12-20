#!/bin/bash
# Undo setup-hp-lighting.sh: remove the helper, its sudo rule and the boot-time
# module load, and unload acpi_call. The acpi_call-dkms package is left
# installed; remove it with `sudo pacman -Rns acpi_call-dkms` if nothing else
# uses it. Run in a real terminal.
set -euo pipefail
sudo rm -f /etc/sudoers.d/omen-light /usr/local/bin/omen-light /etc/modules-load.d/acpi_call.conf
sudo rm -rf /etc/omen-light
sudo rmmod acpi_call 2>/dev/null || true
echo "HP lighting helper removed"
