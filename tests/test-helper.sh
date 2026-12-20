#!/bin/bash
# Checks helper/omen-light's argument validation and request encoding using
# --dry-run, which never touches ACPI and needs no root.
set -uo pipefail
cd "$(dirname "$0")/.."
h=helper/omen-light
fails=0
ok()   { echo "ok - $1"; }
bad()  { echo "not ok - $1"; fails=$((fails + 1)); }
expect_reject() { # name, args...
  local name=$1; shift
  if out=$("$h" --dry-run "$@" 2>&1); then bad "$name (accepted: ${out:0:60})"; else ok "$name"; fi
}
expect_line() { # name, expected prefix, args...
  local name=$1 want=$2; shift 2
  local out; out=$("$h" --dry-run "$@" 2>&1)
  [[ "$out" == "$want"* ]] && ok "$name" || bad "$name (got ${out:0:80})"
}

hdr='\_SB.WMID.WMAA'
expect_line "support: SECU, 0x20009, type 1, 4-byte reply" "$hdr 0 2 b5345435509000200010000000000000000" support
expect_line "set-color: static table with one colour" "$hdr 0 1 b534543550900020007000000800000000001000a01ff8000" set-color ff8000
expect_line "set-color lowercases" "$hdr 0 1 b534543550900020007000000800000000001000a01abcdef" set-color ABCDEF
expect_line "get-anim index with leading zero" "$hdr 0 3 b53454355090002000600000001000000080000" get-anim 08
line=$("$h" --dry-run set-color 00ff00)
[ ${#line} -eq $(( ${#hdr} + 6 + 288 )) ] && ok "requests are always 144 bytes" || bad "request length ${#line}"

expect_reject "set-color rejects shell metacharacters" set-color 'ff;rm'
expect_reject "set-color rejects short colour" set-color fff
expect_reject "set-color rejects long colour" set-color ff00ff00
expect_reject "set-color rejects missing colour" set-color
expect_reject "set-color rejects markup" set-color '<b>x'
expect_reject "set-state rejects wrong length" set-state 0100
expect_reject "set-anim rejects non-hex" set-anim "$(printf 'zz%.0s' $(seq 128))"
expect_reject "get-anim rejects 256" get-anim 256
expect_reject "get-anim rejects negative" get-anim -1
expect_reject "unknown command" bogus
expect_reject "no command"

if [ "$(id -u)" -ne 0 ]; then
  if out=$("$h" support 2>&1); then bad "non-root run refused"; else [[ "$out" == *"must run as root"* ]] && ok "non-root run refused" || bad "non-root run refused ($out)"; fi
fi

[ $fails -eq 0 ] && echo "helper: all tests passed" || { echo "helper: $fails failed"; exit 1; }
