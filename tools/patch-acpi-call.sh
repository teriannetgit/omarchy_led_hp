#!/bin/bash
# OPTIONAL, for research only: the bar widget does not need this.
#
# Rebuilds acpi_call with a 1 KiB reply buffer. Stock acpi_call returns only
# ~41 bytes of a reply, which cuts HP's 128-byte lighting tables short, so
# `omen-light get-colors` / `get-anim` show TRUNCATED. This edits the packaged
# source in /usr/src (and grows a kernel stack buffer from 512 B to 2 KiB),
# then rebuilds the module with dkms. A pacman update of acpi_call-dkms
# undoes it. Run in a real terminal.
set -euo pipefail
ver=$(pacman -Q acpi_call-dkms | awk '{print $2}' | cut -d- -f1)
src=/usr/src/acpi_call-$ver/acpi_call.c
grep -q '^#define BUFFER_SIZE 1024$' "$src" || sudo sed -i 's/^#define BUFFER_SIZE 256$/#define BUFFER_SIZE 1024/' "$src"
grep -n '^#define BUFFER_SIZE' "$src"
sudo dkms build -m acpi_call -v "$ver" --force
sudo dkms install -m acpi_call -v "$ver" --force
sudo rmmod acpi_call 2>/dev/null || true
sudo modprobe acpi_call
echo "acpi_call rebuilt with a 1 KiB buffer"
