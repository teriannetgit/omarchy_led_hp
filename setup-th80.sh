#!/usr/bin/bash
# Optional, from a terminal. Only the wired TH80's vendor control interface.
set -euo pipefail
name=71-teriannet-rgblights-th80.rules
target=/etc/udev/rules.d/$name
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
rule=$work/$name
# Parent matches on the same rule must refer to the same sysfs device.
# Match the USB device first and the interface in a separate rule.
cat > "$rule" <<'EOF'
# Managed by teriannet.rgblights (setup-th80.sh)
SUBSYSTEM=="hidraw", ATTRS{idVendor}=="320f", ATTRS{idProduct}=="5055", ENV{.RGBLIGHTS_TH80}="1"
SUBSYSTEM=="hidraw", ENV{.RGBLIGHTS_TH80}=="1", ATTRS{bInterfaceNumber}=="03", TAG+="uaccess"
EOF
case ${1:-install} in
  --check) udevadm verify "$rule"; exit ;;
  install|--remove) ;;
  *) echo "Usage: $0 [--check|--remove]" >&2; exit 2 ;;
esac
if [[ -L $target || ( -e $target && ! -f $target ) ]]; then
  echo "Unexpected file at $target. Leaving it alone." >&2
  exit 1
fi
if [[ -f $target ]] && ! cmp -s "$target" "$rule"; then
  echo "$target differs from our rule. Leaving it alone." >&2
  exit 1
fi
if [[ ${1:-} == --remove ]]; then
  if [[ ! -e $target ]]; then echo "RGB Lights rule is absent."; exit 0; fi
  sudo rm -- "$target"
else
  udevadm verify "$rule"
  if [[ ! -e $target ]]; then
    sudo install -o root -g root -m 0644 "$rule" "$target"
  fi
fi
sudo udevadm control --reload-rules
echo "Reconnect the keyboard by USB and click Refresh in RGB Lights."
