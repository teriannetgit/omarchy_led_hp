// Loads the QML JS library under node and checks its helpers.
const fs = require("fs")
const path = require("path")
const assert = require("assert")
const src = fs.readFileSync(path.join(__dirname, "../Lights.js"), "utf8").replace(".pragma library", "")
const L = new Function(src + "\nreturn { MODES, PRESETS, parseDevices, parseState, serializeState, buildCommand, scaleColor, availableModes, validColor, th80Device, th80ProbeResult, th80ProbeCommand, th80Command, hpDevice, hpCommand, parseHpColor, scaleColorGamma, boundedCommand, limitedCommand, hpProbeCommand, hpProbeError, openrgbProbeCommand, PROBE_SECONDS, MAX_OUTPUT, HP_OUTPUT_BYTES }")()

let passed = 0
function test(name, fn) { fn(); passed++; console.log("ok - " + name) }

const firefly = `0: Razer Firefly V2
  Type:           Mousemat
  Description:    Razer Device, Black
  Location:       HID: /dev/hidraw2
  Modes: [Direct] Off Static Breathing 'Spectrum Cycle' Wave
  Zones: 'LED Strip'
  LEDs: 'LED Strip LED 1' 'LED Strip LED 2'
`

test("parses the Firefly V2", () => {
  const d = L.parseDevices(firefly)
  assert.strictEqual(d.length, 1)
  assert.strictEqual(d[0].index, 0)
  assert.strictEqual(d[0].name, "Razer Firefly V2")
  assert.strictEqual(d[0].type, "Mousemat")
  assert.deepStrictEqual(d[0].modes, ["static", "breathing", "spectrum", "wave"])
  assert.strictEqual(d[0].hasOff, true)
})

test("parses no devices from empty or junk output", () => {
  assert.deepStrictEqual(L.parseDevices(""), [])
  assert.deepStrictEqual(L.parseDevices("garbage\n\u0000\n"), [])
})

test("strips control characters and caps device names", () => {
  const d = L.parseDevices("1: Evil\u001b[31m" + "x".repeat(200) + "\n  Modes: Static\n")
  assert.ok(!/[\u0000-\u001f]/.test(d[0].name))
  assert.ok(d[0].name.length <= 64)
})

test("markup-shaped device names stay inert text, never reach argv", () => {
  const d = L.parseDevices("0: <img src=\"https://example.invalid/t\">\n  Modes: Static\n")
  assert.strictEqual(d[0].name, "<img src=\"https://example.invalid/t\">")
  const argv = L.buildCommand({ on: true, mode: "static", color: "FF0000", brightness: 100, speed: 50 }, d)
  assert.ok(argv.every(a => !a.includes("<")))
})

test("caps the device count", () => {
  let text = ""
  for (let i = 0; i < 40; i++) text += i + ": Device " + i + "\n  Modes: Static\n"
  assert.ok(L.parseDevices(text).length <= 16)
})

test("state falls back to defaults on bad input", () => {
  const s = L.parseState('{"on":"yes","mode":"rm -rf","color":"red; reboot","brightness":9999,"speed":-3}')
  assert.strictEqual(s.on, true)
  assert.strictEqual(s.mode, "static")
  assert.strictEqual(s.color, "00E5FF")
  assert.strictEqual(s.brightness, 100)
  assert.strictEqual(s.speed, 0)
  assert.deepStrictEqual(L.parseState("not json"), L.parseState(""))
})

test("state round-trips", () => {
  const s = { on: false, mode: "wave", color: "FF2BD6", brightness: 40, speed: 70 }
  assert.deepStrictEqual(L.parseState(L.serializeState(s)), s)
})

test("scales colour for brightness", () => {
  assert.strictEqual(L.scaleColor("FF8000", 100), "FF8000")
  assert.strictEqual(L.scaleColor("FF8000", 50), "804000")
  assert.strictEqual(L.scaleColor("bad", 50), "000000")
})

const dev = L.parseDevices(firefly)
test("builds static command with scaled colour", () => {
  assert.deepStrictEqual(L.buildCommand({ on: true, mode: "static", color: "FF0000", brightness: 50, speed: 50 }, dev),
    ["openrgb", "--noautoconnect", "-d", "0", "-m", "Static", "-c", "800000"])
})
test("builds spectrum command with brightness and speed", () => {
  assert.deepStrictEqual(L.buildCommand({ on: true, mode: "spectrum", color: "FF0000", brightness: 70, speed: 30 }, dev),
    ["openrgb", "--noautoconnect", "-d", "0", "-m", "Spectrum Cycle", "-b", "70", "-s", "30"])
})
test("builds off command", () => {
  assert.deepStrictEqual(L.buildCommand({ on: false, mode: "wave", color: "FF0000", brightness: 70, speed: 30 }, dev),
    ["openrgb", "--noautoconnect", "-d", "0", "-m", "Off"])
})
test("falls back to static for an unsupported mode", () => {
  const d = L.parseDevices("0: Strip\n  Modes: [Direct] Static\n")
  assert.deepStrictEqual(L.buildCommand({ on: true, mode: "wave", color: "00FF00", brightness: 100, speed: 50 }, d),
    ["openrgb", "--noautoconnect", "-d", "0", "-m", "Static", "-c", "00FF00"])
  assert.deepStrictEqual(L.availableModes(d), ["static"])
})

test("openrgb command skips the HP device and is null without OpenRGB devices", () => {
  const st = { on: true, mode: "static", color: "FF0000", brightness: 100, speed: 50 }
  assert.deepStrictEqual(L.buildCommand(st, dev.concat([L.hpDevice()])), ["openrgb", "--noautoconnect", "-d", "0", "-m", "Static", "-c", "FF0000"])
  assert.strictEqual(L.buildCommand(st, [L.hpDevice()]), null)
})

test("HP command: colour, gamma brightness, off, never black while on", () => {
  const base = { on: true, mode: "static", color: "FF8000", brightness: 100, speed: 50 }
  assert.deepStrictEqual(L.hpCommand(base), ["sudo", "-n", "/usr/local/bin/omen-light", "set-color", "FF8000"])
  assert.deepStrictEqual(L.hpCommand(Object.assign({}, base, { on: false })).slice(-1), ["000000"])
  assert.strictEqual(L.scaleColorGamma("FF0000", 50), "380000")
  assert.deepStrictEqual(L.hpCommand(Object.assign({}, base, { color: "010000", brightness: 5 })).slice(-1), ["010101"])
  // Spectrum/wave keep the HP lighting on its static colour.
  assert.deepStrictEqual(L.hpCommand(Object.assign({}, base, { mode: "wave" })).slice(-1), ["FF8000"])
})

test("HP probe output is validated", () => {
  assert.strictEqual(L.parseHpColor("ff0000\n"), "FF0000")
  assert.strictEqual(L.parseHpColor("FAIL 5"), "")
  assert.strictEqual(L.parseHpColor("<b>x</b>"), "")
  assert.strictEqual(L.parseHpColor(""), "")
})

// Probes are bounded in time and output; run the real wrapper with bash.
const { spawnSync } = require("child_process")
function runArgv(argv) {
  const r = spawnSync(argv[0], argv.slice(1), { encoding: "utf8", timeout: 20000 })
  return { code: r.status, out: r.stdout }
}

test("bounded command passes output and exit code through", () => {
  assert.deepStrictEqual(runArgv(L.boundedCommand(["printf", "a b\n"], 5, 100)), { code: 0, out: "a b\n" })
  assert.strictEqual(runArgv(L.boundedCommand(["false"], 5, 100)).code, 1)
})

test("bounded command stops a stalled probe", () => {
  const t0 = Date.now()
  const r = runArgv(L.boundedCommand(["sleep", "30"], 1, 100))
  assert.strictEqual(r.code, 124)
  assert.ok(Date.now() - t0 < 5000, "took " + (Date.now() - t0) + " ms")
})

test("bounded command caps output and fails on overflow", () => {
  const r = runArgv(L.boundedCommand(["yes"], 5, 1000))
  assert.ok(r.out.length <= 1000, "got " + r.out.length + " bytes")
  assert.notStrictEqual(r.code, 0)
})

test("bounded command reports a missing program as 127", () => {
  assert.strictEqual(runArgv(L.boundedCommand(["no-such-program-xyz"], 5, 100)).code, 127)
})

test("bounded command never splices arguments into the script", () => {
  const r = runArgv(L.boundedCommand(["printf", "%s", "$(echo pwned); `id`"], 5, 100))
  assert.deepStrictEqual(r, { code: 0, out: "$(echo pwned); `id`" })
})

test("HP probe distinguishes rejected module keys from other failures", () => {
  const message = "modprobe: ERROR: could not insert 'acpi_call': Key was rejected by service"
  const r = runArgv(L.boundedCommand(["bash", "-c", 'echo "$1" >&2; exit 1', "_", message], 5, L.HP_OUTPUT_BYTES, true))
  assert.strictEqual(L.hpProbeError(r.code, r.out), "error.hpSignature")
  assert.strictEqual(L.hpProbeError(124, ""), "error.hpProbe")
  assert.strictEqual(L.hpProbeError(1, "abcdef"), "error.hpUnavailable")
  assert.strictEqual(L.hpProbeError(0, "FAIL"), "error.hpUnavailable")
  assert.strictEqual(L.hpProbeError(0, "abcdef"), "")
})

test("HP probe accepts firmware with no stored colour, not other failures", () => {
  assert.strictEqual(L.hpProbeError(1, "FAIL 0\n"), "")
  assert.strictEqual(L.hpProbeError(1, "FAIL 5\n"), "error.hpUnavailable")
  assert.strictEqual(L.hpProbeError(1, "FAIL 01\n"), "error.hpUnavailable")
  assert.strictEqual(L.hpProbeError(124, "FAIL 0\n"), "error.hpProbe")
})

test("probe commands are bounded", () => {
  const hp = L.hpProbeCommand(), orgb = L.openrgbProbeCommand()
  assert.deepStrictEqual(hp.slice(3), ["bounded", String(L.PROBE_SECONDS), String(L.HP_OUTPUT_BYTES), "sudo", "-n", "/usr/local/bin/omen-light", "get-color"])
  assert.deepStrictEqual(orgb.slice(3), ["bounded", String(L.PROBE_SECONDS), String(L.MAX_OUTPUT), "openrgb", "--noautoconnect", "-ld"])
  assert.deepStrictEqual(L.limitedCommand(["openrgb", "-d", "0"], 15), ["timeout", "-k", "2", "15", "openrgb", "-d", "0"])
})

const keyboard = "/home/test user/.config/omarchy/plugins/teriannet.rgblights/th80-led"
const orange = { on: true, mode: "static", color: "ff6a00", brightness: 34, speed: 42 }
test("TH80 uses the shared colour, native brightness and power", () => {
  assert.deepStrictEqual(L.th80Command(keyboard, orange),
    [keyboard, "led", "--effect", "static", "--brightness", "3", "--rainbow", "0", "--color", "FF6A00"])
  assert.deepStrictEqual(L.th80Command(keyboard, {...orange, on: false}), [keyboard, "led", "--off"])
  assert.strictEqual(L.th80Command(keyboard, {...orange, color: "--off"}), null)
})
test("TH80 maps animation speed and brightness limits", () => {
  assert.deepStrictEqual(L.th80Command(keyboard, {...orange, mode: "breathing", brightness: 5, speed: 100}),
    [keyboard, "led", "--effect", "breathing", "--brightness", "1", "--rainbow", "0", "--color", "FF6A00", "--speed", "0"])
  for (const mode of ["spectrum", "wave"]) {
    assert.deepStrictEqual(L.th80Command(keyboard, {...orange, mode, brightness: 100, speed: 0}),
      [keyboard, "led", "--effect", mode, "--brightness", "9", "--rainbow", "1", "--speed", "9"])
  }
})
test("TH80 probe distinguishes an absent helper or keyboard from a failure", () => {
  assert.deepStrictEqual(L.th80ProbeCommand(keyboard).slice(-3), [keyboard, "--json", "status"])
  assert.strictEqual(L.th80ProbeResult(0, '{"ok":true,"led":{"on":false}}'), "ready")
  assert.strictEqual(L.th80ProbeResult(127, ""), "absent")
  assert.strictEqual(L.th80ProbeResult(1, '{"ok":false,"code":"not_found"}'), "absent")
  assert.strictEqual(L.th80ProbeResult(1, '{"ok":false,"code":"permission"}'), "error")
  assert.strictEqual(L.th80ProbeResult(1, '{"ok":false,"code":"permission_denied"}'), "permission")
  assert.strictEqual(L.th80ProbeResult(124, ""), "error")
  assert.strictEqual(L.th80ProbeResult(0, "{}"), "error")
})
test("TH80 adds modes independently without targeting an OpenRGB device", () => {
  const devices = [L.hpDevice(), L.th80Device()]
  assert.deepStrictEqual(L.availableModes(devices), ["static", "breathing", "spectrum", "wave"])
  assert.strictEqual(L.buildCommand(orange, devices), null)
  assert.deepStrictEqual(L.buildCommand(orange, dev.concat(devices)), L.buildCommand(orange, dev))
})

console.log(passed + " tests passed")
