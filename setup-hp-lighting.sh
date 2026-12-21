#!/bin/bash
# One-time root setup for HP OMEN case/fan lighting. Run it in a real terminal
# (it asks for your sudo password). It:
#  - installs acpi_call-dkms (kernel module that lets omen-light call the BIOS
#    lighting method), loads it now, and adds its own boot-time load file
#    /etc/modules-load.d/teriannet-rgblights.conf
#  - installs helper/omen-light root-owned as /usr/local/bin/omen-light
#  - lets your user run only `omen-light get-color` and
#    `omen-light set-color RRGGBB` with sudo, without a password
#    (/etc/sudoers.d/teriannet-rgblights)
# It never replaces a file it did not install (see hp-lighting-files.sh), so
# running it again updates our files and leaves anyone else's alone.
# Undo it with ./uninstall-hp-lighting.sh.
set -euo pipefail
cd "$(dirname "$0")"
. ./hp-lighting-files.sh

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

# Check every target before changing anything.
conflict=false
if sudo test -e "$HELPER" && ! helper_is_ours; then
  echo "$HELPER exists and was not installed by this plugin; not replacing it." >&2
  conflict=true
fi
for f in "$SUDOERS" "$MODULES"; do
  if sudo test -e "$f" && ! has_mark "$f"; then
    echo "$f exists and was not installed by this plugin; not replacing it." >&2
    conflict=true
  fi
done
if $conflict; then
  echo "Move or remove the file(s) above yourself if they are leftovers, then run this again." >&2
  exit 1
fi

sudo pacman -S --needed acpi_call-dkms
sudo modprobe acpi_call

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

printf '%s\nacpi_call\n' "$MARK" > "$tmp/modules"
sudo install -o root -g root -m 644 "$tmp/modules" "$MODULES"

sudo install -o root -g root -m 755 helper/omen-light "$HELPER"

# Only the two commands the bar widget uses, with a validated colour argument.
{ echo "$MARK"; legacy_rule "$user"; } > "$tmp/sudoers"
sudo visudo -cf "$tmp/sudoers"
sudo install -o root -g root -m 440 "$tmp/sudoers" "$SUDOERS"

# Release 1.1.0 wrote the same rule to /etc/sudoers.d/omen-light; drop that copy
# only if it is still exactly what 1.1.0 wrote.
if legacy_sudoers_is_ours "$user"; then
  sudo rm -f "$LEGACY_SUDOERS"
  echo "Replaced the 1.1.0 sudo rule $LEGACY_SUDOERS with $SUDOERS."
fi
if [ -f /etc/modules-load.d/acpi_call.conf ]; then
  echo "Note: /etc/modules-load.d/acpi_call.conf also loads acpi_call. Release 1.1.0 of this"
  echo "plugin wrote it, but so may other tools; it is left in place. Remove it yourself"
  echo "if nothing else needs it: sudo rm /etc/modules-load.d/acpi_call.conf"
fi
echo "Done. Check with:  sudo -n omen-light get-color"
