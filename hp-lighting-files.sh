# Sourced by setup-hp-lighting.sh and uninstall-hp-lighting.sh: the system
# files the HP lighting setup owns, and how to tell they are ours.
#
# Every file we install carries MARK on a line of its own. A file at one of
# these paths without the mark belongs to someone else: setup refuses to
# replace it and uninstall leaves it alone. The acpi_call module itself, the
# acpi_call-dkms package and /etc/omen-light (created by hand, see README) are
# shared or administrator-owned and are never removed or unloaded here.

MARK="# Managed by teriannet.rgblights (setup-hp-lighting.sh)"

HELPER=/usr/local/bin/omen-light
SUDOERS=/etc/sudoers.d/teriannet-rgblights   # no dot: sudo skips names with one
MODULES=/etc/modules-load.d/teriannet-rgblights.conf

# What release 1.1.0 (the first public release) installed, before files were
# marked: the helper by hash and the sudo rule by exact content. Recognised so an update can replace them.
LEGACY_HELPER_SHA256=f9958cb44d11337c909f9b2969c2dbc4a5aa5c756bd4a89d5ea50edb474649bc
LEGACY_SUDOERS=/etc/sudoers.d/omen-light

legacy_rule() { # user
  printf '%s ALL=(root) NOPASSWD: /usr/local/bin/omen-light ^(get-color|set-color [0-9A-Fa-f]{6})$\n' "$1"
}

has_mark() { # path; root-only files are read with sudo
  sudo grep -qxF -- "$MARK" "$1" 2>/dev/null
}

# Ours: marked, or (for the helper) byte-identical to release 1.1.0.
helper_is_ours() {
  has_mark "$HELPER" && return 0
  [ "$(sudo sha256sum "$HELPER" 2>/dev/null | cut -d' ' -f1)" = "$LEGACY_HELPER_SHA256" ]
}

legacy_sudoers_is_ours() { # user
  [ "$(sudo cat "$LEGACY_SUDOERS" 2>/dev/null)" = "$(legacy_rule "$1")" ]
}
