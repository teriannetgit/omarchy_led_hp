#!/bin/bash
# Undo setup-hp-lighting.sh: remove the helper, its sudo rule and its boot-time
# module load file, but only files this plugin installed (see
# hp-lighting-files.sh); anything else at those paths is left and reported.
# Shared resources are left to the administrator: the acpi_call module stays
# loaded until reboot (unload it with `sudo modprobe -r acpi_call` if nothing
# else uses it), the acpi_call-dkms package stays installed
# (`sudo pacman -Rns acpi_call-dkms`), and /etc/omen-light, which you create
# by hand, is kept. Run in a real terminal.
set -euo pipefail
cd "$(dirname "$0")"
. ./hp-lighting-files.sh

user="${SUDO_USER:-${USER:-}}"

remove_if() { # description, path, ownership test...
  local what=$1 path=$2; shift 2
  if ! sudo test -e "$path"; then return 0; fi
  if "$@"; then
    sudo rm -f -- "$path"
    echo "removed $path"
  else
    echo "kept $path: $what was not installed by this plugin" >&2
  fi
}

remove_if "the sudo rule" "$SUDOERS" has_mark "$SUDOERS"
remove_if "the 1.1.0 sudo rule" "$LEGACY_SUDOERS" legacy_sudoers_is_ours "$user"
remove_if "the helper" "$HELPER" helper_is_ours
remove_if "the module load file" "$MODULES" has_mark "$MODULES"

echo "HP lighting helper removed. acpi_call stays loaded until reboot; unload it"
echo "with 'sudo modprobe -r acpi_call' only if nothing else uses it."
