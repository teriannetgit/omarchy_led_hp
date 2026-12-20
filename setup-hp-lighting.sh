#!/bin/bash
# One-time root setup for HP OMEN case/fan lighting. Run it in a real terminal
# (it asks for your sudo password). It:
#  - installs acpi_call-dkms (kernel module that lets omen-light call the BIOS
#    lighting method) and loads it now and at every boot
#  - installs helper/omen-light root-owned as /usr/local/bin/omen-light
#  - lets your user run only `omen-light get-color` and
#    `omen-light set-color RRGGBB` with sudo, without a password
# Undo it with ./uninstall-hp-lighting.sh.
set -euo pipefail
cd "$(dirname "$0")"

user="${SUDO_USER:-${USER:-}}"
[[ "$user" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || { echo "unexpected user name '$user'" >&2; exit 1; }

vendor=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null || true)
board=$(cat /sys/class/dmi/id/board_name 2>/dev/null || true)
product=$(cat /sys/class/dmi/id/product_name 2>/dev/null || true)
if [ "$vendor" != "HP" ]; then
  echo "This is not an HP machine (vendor '$vendor'); the HP lighting helper is not for it." >&2
  exit 1
fi
if [ "$board" != "8D31" ]; then
  echo "Warning: '$product' (board $board) is untested. The helper installs, but refuses"
  echo "to change colours until you allow it (README, 'Other HP models')."
  read -r -p "Continue? [y/N] " answer
  [[ "$answer" =~ ^[Yy]$ ]] || exit 1
fi

sudo pacman -S --needed acpi_call-dkms
sudo modprobe acpi_call
echo acpi_call | sudo tee /etc/modules-load.d/acpi_call.conf >/dev/null
sudo install -o root -g root -m 755 helper/omen-light /usr/local/bin/omen-light

# Only the two commands the bar widget uses, with a validated colour argument.
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
printf '%s ALL=(root) NOPASSWD: /usr/local/bin/omen-light ^(get-color|set-color [0-9A-Fa-f]{6})$\n' "$user" > "$tmp"
sudo visudo -cf "$tmp"
sudo install -o root -g root -m 440 "$tmp" /etc/sudoers.d/omen-light
echo "Done. Check with:  sudo -n omen-light get-color"
