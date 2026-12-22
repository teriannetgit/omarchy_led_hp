#!/bin/bash
# Remove the RGB Lights bar plugin (installed with ./install.sh or with
# `omarchy plugin add`) and its saved state. No sudo needed.
# Run ./setup-th80.sh --remove first if you installed the TH80 rule.
# Run ./uninstall-hp-lighting.sh first if you set up the HP helper.
set -euo pipefail
id="teriannet.rgblights"
plugins="$HOME/.config/omarchy/plugins"
cfg="$HOME/.config/omarchy/shell.json"

if [ -e "$plugins/$id" ]; then
  omarchy plugin remove "$id" --yes
  # A non-git install is moved to a backup; it is only our own files.
  rm -rf "$plugins/.$id.bak."*
fi

# Make sure no bar slot still refers to it; keeps the file's permissions.
if [ -f "$cfg" ] && jq -e --arg id "$id" '[.bar.layout[][]?.id] | index($id)' "$cfg" >/dev/null 2>&1; then
  tmp="$(mktemp "$cfg.XXXXXX")"
  trap 'rm -f "$tmp"' EXIT
  jq --arg id "$id" '.bar.layout |= map_values(map(select(.id != $id)))' "$cfg" > "$tmp"
  chmod --reference="$cfg" "$tmp"
  mv "$tmp" "$cfg"
fi

rm -rf "${XDG_STATE_HOME:-$HOME/.local/state}/$id"
echo "$id removed"
