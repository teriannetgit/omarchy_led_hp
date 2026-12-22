#!/bin/bash
# Install (or update) the RGB Lights bar plugin from this checkout, for the
# current user. (`omarchy plugin add <repo-url>` works too.)
# No sudo needed: it only writes to ~/.config/omarchy/plugins.
# Optional backends: OpenRGB (pacman -S openrgb) for USB/SMBus RGB devices,
# and the HP OMEN case lighting helper (./setup-hp-lighting.sh).
set -euo pipefail
cd "$(dirname "$0")"

id="teriannet.rgblights"
# The plugin's runtime files; the rest of the repo (helper, docs, tests) stays here.
files=(manifest.json BarWidget.qml Lights.js i18n th80-led setup-th80.sh)
plugin_dir="$HOME/.config/omarchy/plugins/$id"

command -v openrgb >/dev/null || echo "note: openrgb is not installed; OpenRGB devices will be skipped" >&2
if command -v node >/dev/null && command -v python3 >/dev/null; then tests/run.sh >/dev/null; fi
omarchy plugin validate .

updating=false
if [ -d "$plugin_dir" ]; then
  updating=true
  if [ -d "$plugin_dir/.git" ]; then
    echo "$id was added with 'omarchy plugin add'; update it with: omarchy plugin update $id" >&2
    exit 1
  fi
  same=true
  for f in "${files[@]}"; do diff -rq "$f" "$plugin_dir/$f" >/dev/null 2>&1 || same=false; done
  if $same; then echo "$id is already up to date"; updating=false; fi
fi

mkdir -p "$plugin_dir" "${XDG_STATE_HOME:-$HOME/.local/state}/$id"
cp -r "${files[@]}" "$plugin_dir/"

# A running shell can keep old QML cached; restart it so updates apply.
if $updating; then
  omarchy restart shell >/dev/null 2>&1 || true
  sleep 3
fi

# The shell notices a new plugin folder after a moment; until then
# `bar put` refuses it, so retry until it is in the layout.
for _ in $(seq 20); do
  if jq -e --arg id "$id" '[.bar.layout[][]?.id] | index($id)' "$HOME/.config/omarchy/shell.json" >/dev/null 2>&1; then
    break
  fi
  sleep 0.5
  omarchy bar put "$id" --section center >/dev/null 2>&1 || true
done
echo "$id installed"
