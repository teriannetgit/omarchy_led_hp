.pragma library

// Pure helpers for the RGB Lights widget: parsing `openrgb -ld` output,
// validating saved state, and building argv lists for openrgb. Kept free of
// QML so tests/run.sh can exercise them under node.
//
// Everything parsed here comes from command output or a state file, so it is
// bounded and validated, and only allowlisted values ever reach an argv.

var MAX_OUTPUT = 65536
var MAX_DEVICES = 16
var MAX_NAME = 64

// Modes the widget offers, in display order, with the exact name openrgb
// expects. "usesColor" modes take the colour (scaled for brightness);
// the others take openrgb's own brightness and speed.
var MODES = [
  { id: "static", cli: "Static", usesColor: true, usesSpeed: false },
  { id: "breathing", cli: "Breathing", usesColor: true, usesSpeed: true },
  { id: "spectrum", cli: "Spectrum Cycle", usesColor: false, usesSpeed: true },
  { id: "wave", cli: "Wave", usesColor: false, usesSpeed: true }
]

var PRESETS = ["FF0000", "FF6A00", "FFD000", "00FF40", "00E5FF", "0050FF", "9B30FF", "FF2BD6", "FFFFFF"]

function modeById(id) {
  for (var i = 0; i < MODES.length; i++) if (MODES[i].id === id) return MODES[i]
  return null
}

function modeIdForCli(name) {
  var lower = String(name || "").toLowerCase()
  if (lower === "off") return "off"
  for (var i = 0; i < MODES.length; i++) if (MODES[i].cli.toLowerCase() === lower) return MODES[i].id
  return ""
}

function cleanName(name) {
  // Printable characters only, trimmed and capped.
  return String(name || "").replace(/[\u0000-\u001f\u007f]/g, "").trim().slice(0, MAX_NAME)
}

// "Modes: [Direct] Off Static 'Spectrum Cycle' Wave" -> names and the active one.
function parseModes(line) {
  var out = { names: [], active: "" }
  var re = /\[?'([^']{1,48})'\]?|\[?([A-Za-z0-9_-]{1,48})\]?/g
  var m
  var guard = 0
  while ((m = re.exec(line)) !== null && guard++ < 64) {
    var token = m[0]
    var name = m[1] !== undefined ? m[1] : m[2]
    if (!name) continue
    out.names.push(name)
    if (token.charAt(0) === "[") out.active = name
  }
  return out
}

// Parses `openrgb --noautoconnect -ld`. Returns [{ index, name, type, modes:[ids], hasOff, activeMode }].
function parseDevices(text) {
  var lines = String(text || "").slice(0, MAX_OUTPUT).split("\n")
  var devices = []
  var current = null
  for (var i = 0; i < lines.length && devices.length < MAX_DEVICES; i++) {
    var line = lines[i]
    var head = line.match(/^(\d{1,2}): (.+)$/)
    if (head) {
      current = { index: Number(head[1]), name: cleanName(head[2]), type: "", modes: [], hasOff: false, activeMode: "", kind: "openrgb" }
      if (current.name !== "" && current.index < MAX_DEVICES) devices.push(current)
      else current = null
      continue
    }
    if (!current) continue
    var type = line.match(/^\s+Type:\s+(.+)$/)
    if (type) { current.type = cleanName(type[1]).slice(0, 32); continue }
    var modes = line.match(/^\s+Modes:\s+(.*)$/)
    if (modes) {
      var parsed = parseModes(modes[1])
      for (var k = 0; k < parsed.names.length; k++) {
        var id = modeIdForCli(parsed.names[k])
        if (id === "off") current.hasOff = true
        else if (id !== "" && current.modes.indexOf(id) < 0) current.modes.push(id)
      }
      current.activeMode = modeIdForCli(parsed.active)
    }
  }
  return devices
}

function clampInt(value, lo, hi, fallback) {
  var n = Math.round(Number(value))
  if (!isFinite(n)) return fallback
  return Math.max(lo, Math.min(hi, n))
}

function validColor(hex) {
  return /^[0-9A-Fa-f]{6}$/.test(String(hex || ""))
}

function defaultState() {
  return { on: true, mode: "static", color: "00E5FF", brightness: 100, speed: 50 }
}

// Saved state is a small JSON file; anything unexpected falls back to defaults.
function parseState(text) {
  var s = defaultState()
  var raw
  try { raw = JSON.parse(String(text || "").slice(0, 4096)) } catch (e) { return s }
  if (!raw || typeof raw !== "object") return s
  if (typeof raw.on === "boolean") s.on = raw.on
  if (modeById(raw.mode)) s.mode = raw.mode
  if (validColor(raw.color)) s.color = String(raw.color).toUpperCase()
  s.brightness = clampInt(raw.brightness, 5, 100, s.brightness)
  s.speed = clampInt(raw.speed, 0, 100, s.speed)
  return s
}

function serializeState(s) {
  return JSON.stringify({ on: !!s.on, mode: s.mode, color: s.color, brightness: s.brightness, speed: s.speed }) + "\n"
}

// Scales an RRGGBB colour by a 0-100 brightness.
function scaleColor(hex, brightness) {
  if (!validColor(hex)) return "000000"
  var f = clampInt(brightness, 0, 100, 100) / 100
  var out = ""
  for (var i = 0; i < 3; i++) {
    var c = Math.round(parseInt(hex.substr(i * 2, 2), 16) * f)
    out += (c < 16 ? "0" : "") + c.toString(16)
  }
  return out.toUpperCase()
}

// The bundled TH80 helper owns USB access and preserves the screen settings.
function th80Device() {
  return { name: "EPOMAKER TH80 Pro V2", type: "Keyboard", kind: "th80",
           modes: ["static", "breathing", "spectrum", "wave"] }
}

function th80ProbeCommand(helper) {
  return boundedCommand([helper, "--json", "status"], PROBE_SECONDS, 4096)
}

function th80ProbeResult(code, output) {
  if (code === 127) return "absent"
  var result
  try { result = JSON.parse(String(output).slice(0, 4096)) } catch (e) { return "error" }
  if (code === 1 && result && result.code === "permission_denied") return "permission"
  if (code === 1 && result && result.code === "not_found") return "absent"
  return code === 0 && result && result.ok === true && result.led &&
    typeof result.led.on === "boolean" ? "ready" : "error"
}

function th80Command(helper, state) {
  if (!state.on) return [helper, "led", "--off"]
  var mode = modeById(state.mode) || MODES[0]
  var level = Math.max(1, Math.round(clampInt(state.brightness, 0, 100, 100) * 9 / 100))
  var args = [helper, "led", "--effect", mode.id, "--brightness", String(level)]
  if (mode.usesColor) {
    if (!validColor(state.color)) return null
    args.push("--rainbow", "0", "--color", String(state.color).toUpperCase())
  } else {
    args.push("--rainbow", "1")
  }
  // The firmware uses 0 for fastest and 9 for slowest.
  if (mode.usesSpeed) args.push("--speed", String(9 - Math.round(clampInt(state.speed, 0, 100, 50) * 9 / 100)))
  return args
}

// The HP OMEN case/fan lighting, reached through the root helper omen-light
// (installed by setup-hp-lighting.sh, run with a NOPASSWD sudo rule).
// It shows a single static colour: no effects, no hardware brightness.
var HP_HELPER = "/usr/local/bin/omen-light"

function hpDevice() {
  return { index: -1, name: "HP OMEN case lighting", type: "Case", modes: ["static"], hasOff: true, activeMode: "static", kind: "hp" }
}

// "RRGGBB" from `omen-light get-color`, or "" when the helper is unusable.
function parseHpColor(text) {
  var t = String(text || "").trim().slice(0, 16)
  return validColor(t) ? t.toUpperCase() : ""
}

// These LEDs look nearly full at low values, so brightness follows a gamma
// curve: 50% on the slider is about a fifth of the raw value.
function scaleColorGamma(hex, brightness) {
  var b = clampInt(brightness, 0, 100, 100)
  return scaleColor(hex, Math.round(Math.pow(b / 100, 2.2) * 100))
}

function hpCommand(state) {
  var rgb = state.on ? scaleColorGamma(state.color, state.brightness) : "000000"
  if (state.on && rgb === "000000") rgb = "010101"
  return ["sudo", "-n", HP_HELPER, "set-color", rgb]
}

// Detection must never hang the widget or fill memory: each probe gets a
// deadline (timeout sends TERM, then KILL 2 s later) and its stdout is cut at
// a byte limit before the shell collects it. Exit codes: 124 deadline passed,
// 127 command not found, 141 output over the limit, else the command's own.
var PROBE_SECONDS = 10
var APPLY_SECONDS = 15
var HP_OUTPUT_BYTES = 256

// argv only: the command and its arguments are passed as positional
// parameters, never spliced into the script text.
function boundedCommand(argv, seconds, maxBytes, includeErrors) {
  var redirect = includeErrors ? "2>&1" : "2>/dev/null"
  return ["bash", "-c",
    "set -o pipefail; s=$1 n=$2; shift 2; timeout -k 2 \"$s\" \"$@\" " + redirect + " | head -c \"$n\"",
    "bounded", String(seconds), String(maxBytes)].concat(argv)
}

// For commands whose output is not read: a deadline only.
function limitedCommand(argv, seconds) {
  return ["timeout", "-k", "2", String(seconds)].concat(argv)
}

function hpProbeCommand() {
  return boundedCommand(["sudo", "-n", HP_HELPER, "get-color"], PROBE_SECONDS, HP_OUTPUT_BYTES, true)
}

// Never display raw command output in the popup.
function hpProbeError(code, output) {
  if (code === 124) return "error.hpProbe"
  if (code === 0 && parseHpColor(output)) return ""
  // The firmware can come up with no colour stored: the helper then reports
  // "FAIL 0" (return code 0 is success). Writing a colour fills the table, so
  // this counts as available; if the write fails, hpProc shows its own error.
  if (code === 1 && String(output || "").trim() === "FAIL 0") return ""
  if (/acpi_call.*Key was rejected by service/.test(output)) return "error.hpSignature"
  return "error.hpUnavailable"
}

function openrgbProbeCommand() {
  return boundedCommand(["openrgb", "--noautoconnect", "-ld"], PROBE_SECONDS, MAX_OUTPUT)
}

// argv for one openrgb call applying the state to the given devices
// (OpenRGB devices only; others are skipped). Null when there are none.
// Every element is a fixed string, a validated number, or a validated colour.
function buildCommand(state, devices) {
  var argv = ["openrgb", "--noautoconnect"]
  var mode = modeById(state.mode) || MODES[0]
  var any = false
  for (var i = 0; i < devices.length; i++) {
    var d = devices[i]
    if (d.kind && d.kind !== "openrgb") continue
    var idx = clampInt(d.index, 0, MAX_DEVICES - 1, -1)
    if (idx < 0) continue
    any = true
    argv.push("-d", String(idx))
    if (!state.on) {
      if (d.hasOff) argv.push("-m", "Off")
      else argv.push("-m", d.modes.indexOf("static") >= 0 ? "Static" : "Direct", "-c", "000000")
      continue
    }
    var useMode = d.modes.indexOf(mode.id) >= 0 ? mode : (d.modes.indexOf("static") >= 0 ? modeById("static") : null)
    if (useMode) {
      argv.push("-m", useMode.cli)
      if (useMode.usesColor) argv.push("-c", scaleColor(state.color, state.brightness))
      else argv.push("-b", String(clampInt(state.brightness, 0, 100, 100)))
      if (useMode.usesSpeed) argv.push("-s", String(clampInt(state.speed, 0, 100, 50)))
    } else {
      // Devices with only direct control get the plain colour.
      argv.push("-c", scaleColor(state.color, state.brightness))
    }
  }
  return any ? argv : null
}

// Modes any of the devices supports, in display order.
function availableModes(devices) {
  var out = []
  for (var i = 0; i < MODES.length; i++) {
    for (var j = 0; j < devices.length; j++) {
      if (devices[j].modes.indexOf(MODES[i].id) >= 0) { out.push(MODES[i].id); break }
    }
  }
  return out
}
