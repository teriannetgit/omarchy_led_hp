import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Lights.js" as Lights

// Controls RGB lighting through OpenRGB, omen-light and the bundled TH80 helper.
// Left click opens a card with power, effect, colour, brightness and speed;
// right click turns the lights off or back on. The chosen look is saved and
// re-applied when the shell starts, since some devices forget it on reboot.
// openrgb runs only at start, on Refresh, and when a setting changes.
BarWidget {
  id: root
  moduleName: "teriannet.rgblights"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property bool popupOpen: false
  function close() { popupOpen = false }

  // Off only for previews (omarchy agent look --set hardware=false):
  // then no openrgb process runs and the state file is left alone.
  property bool hardware: true

  readonly property string th80Helper: decodeURIComponent(Qt.resolvedUrl("th80-led").toString().replace(/^file:\/\//, ""))
  property var openrgbDevices: []
  property bool hpAvailable: false
  property bool th80Available: false
  readonly property var devices: openrgbDevices.concat(hpAvailable ? [Lights.hpDevice()] : [],
                                                      th80Available ? [Lights.th80Device()] : [])
  // One detection run: all probes report once, by exit or by the watchdog.
  property bool openrgbProbed: true
  property bool hpProbed: true
  property bool th80Probed: true
  property bool detecting: false
  property bool detected: false
  // One message per backend, so a success on one doesn't hide the other's error.
  property string openrgbError: ""
  property string hpError: ""
  property string th80Error: ""
  readonly property string errorText: [openrgbError, hpError, th80Error].filter(function(e) { return e !== "" }).join("\n")

  // The look, mirrored into the state file.
  property bool lightsOn: true
  property string mode: "static"
  property string ledColor: "00E5FF"
  property int brightness: 100
  property int speed: 50

  property bool stateLoaded: false
  property bool restored: false
  // False until a look has been saved: until then the lights are left as found.
  property bool hasSavedState: false
  property bool applyPending: false
  property bool hpPending: false
  property bool th80Pending: false

  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/teriannet.rgblights"
  readonly property var modeInfo: Lights.modeById(mode) || Lights.MODES[0]
  readonly property var modes: Lights.availableModes(devices)
  readonly property string accentHex: String(Commons.Color.accent).replace("#", "").slice(-6).toUpperCase()

  function currentState() {
    return { on: lightsOn, mode: mode, color: ledColor, brightness: brightness, speed: speed }
  }

  function modeLabel(id) { return strings.t("mode." + id) }

  // Saves the look, then sends it to the devices. One call per backend runs at
  // a time; changes made meanwhile are folded into one follow-up call.
  function commit() {
    if (!hardware) return
    hasSavedState = true
    stateFile.setText(Lights.serializeState(currentState()))
    applyOpenrgb()
    applyHp()
    applyTh80()
  }

  function applyTh80() {
    if (!th80Available) return
    if (th80Proc.running) { th80Pending = true; return }
    var argv = Lights.th80Command(th80Helper, currentState())
    if (!argv) return
    th80Proc.command = Lights.limitedCommand(argv, Lights.APPLY_SECONDS)
    th80Proc.running = true
    th80Watchdog.restart()
  }

  function applyOpenrgb() {
    var argv = Lights.buildCommand(currentState(), openrgbDevices)
    if (!argv) return
    if (applyProc.running) { applyPending = true; return }
    applyProc.command = Lights.limitedCommand(argv, Lights.APPLY_SECONDS)
    applyProc.running = true
    applyWatchdog.restart()
  }

  function applyHp() {
    if (!hpAvailable) return
    if (hpProc.running) { hpPending = true; return }
    hpProc.command = Lights.limitedCommand(Lights.hpCommand(currentState()), Lights.APPLY_SECONDS)
    hpProc.running = true
    hpWatchdog.restart()
  }

  function setMode(id) {
    if (!Lights.modeById(id)) return
    mode = id
    lightsOn = true
    commit()
  }

  function setColor(hex) {
    if (!Lights.validColor(hex)) return
    ledColor = hex.toUpperCase()
    lightsOn = true
    // A colour means a colour effect: leave spectrum or wave for static.
    if (!modeInfo.usesColor) mode = "static"
    commit()
  }

  function togglePower() {
    lightsOn = !lightsOn
    commit()
  }

  // Each probe is bounded (Lights.boundedCommand); the watchdog below also
  // stops any probe still running, so Refresh always becomes usable again.
  function detect() {
    if (!hardware || detecting) return
    // A probe stopped by the watchdog may still be exiting; Refresh again then.
    if (detectProc.running || hpCheckProc.running || hpProbeProc.running || th80ProbeProc.running) return
    detecting = true
    openrgbError = ""
    hpError = ""
    th80Error = ""
    openrgbProbed = false
    hpProbed = false
    th80Probed = false
    probeWatchdog.restart()
    detectProc.running = true
    hpCheckProc.running = true
    th80ProbeProc.running = true
  }

  function openrgbProbeDone(devices, error) {
    if (openrgbProbed) return
    openrgbProbed = true
    openrgbDevices = devices
    openrgbError = error
    probesFinished()
  }

  function hpProbeDone(available, error) {
    if (hpProbed) return
    hpProbed = true
    hpAvailable = available
    hpError = error
    probesFinished()
  }

  function th80ProbeDone(result) {
    if (th80Probed) return
    th80Probed = true
    th80Available = result === "ready"
    th80Error = result === "permission" ? strings.t("error.th80Permission")
      : result === "error" ? strings.t("error.th80Probe") : ""
    // Refresh also resyncs a reconnected keyboard. Startup uses maybeRestore.
    if (restored && hasSavedState) applyTh80()
    probesFinished()
  }

  function probesFinished() {
    if (!openrgbProbed || !hpProbed || !th80Probed) return
    probeWatchdog.stop()
    detecting = false
    detected = true
    maybeRestore()
  }

  Timer {
    id: probeWatchdog
    interval: (Lights.PROBE_SECONDS + 5) * 1000
    onTriggered: {
      detectProc.running = false
      hpCheckProc.running = false
      hpProbeProc.running = false
      th80ProbeProc.running = false
      root.th80ProbeDone("error")
      root.openrgbProbeDone([], strings.t("error.timeout"))
      root.hpProbeDone(false, strings.t("error.hpProbe"))
    }
  }

  // Apply calls are bounded too, so a stalled one can't block later changes.
  Timer {
    id: applyWatchdog
    interval: (Lights.APPLY_SECONDS + 5) * 1000
    onTriggered: applyProc.running = false
  }
  Timer {
    id: hpWatchdog
    interval: (Lights.APPLY_SECONDS + 5) * 1000
    onTriggered: hpProc.running = false
  }

  Timer {
    id: th80Watchdog
    interval: (Lights.APPLY_SECONDS + 5) * 1000
    onTriggered: th80Proc.running = false
  }

  function maybeRestore() {
    if (restored || !stateLoaded || !detected) return
    restored = true
    if (hasSavedState && devices.length > 0) commit()
  }

  function loadState(text, saved) {
    var s = Lights.parseState(text)
    hasSavedState = saved
    lightsOn = s.on
    mode = s.mode
    ledColor = s.color
    brightness = s.brightness
    speed = s.speed
    stateLoaded = true
    maybeRestore()
  }

  Component.onCompleted: if (hardware) mkdirProc.running = true

  Process {
    id: mkdirProc
    command: ["mkdir", "-p", root.stateDir]
    onExited: {
      stateFile.path = root.stateDir + "/state.json"
      root.detect()
    }
  }

  FileView {
    id: stateFile
    atomicWrites: true
    printErrors: false
    onLoaded: if (!root.stateLoaded) root.loadState(text(), true)
    onLoadFailed: if (!root.stateLoaded) root.loadState("", false)
  }

  Process {
    id: detectProc
    // Exit 127 (no openrgb) is not an error: the HP lighting works without it.
    // 124 means it ran past its deadline, 141 that its output was too long.
    command: Lights.openrgbProbeCommand()
    stdout: StdioCollector { id: detectOut }
    onExited: function(exitCode) {
      if (exitCode === 0) root.openrgbProbeDone(Lights.parseDevices(detectOut.text), "")
      else if (exitCode === 127) root.openrgbProbeDone([], "")
      else if (exitCode === 124) root.openrgbProbeDone([], strings.t("error.timeout"))
      else root.openrgbProbeDone([], strings.t("error.detect"))
    }
  }

  Process {
    id: th80ProbeProc
    command: Lights.th80ProbeCommand(root.th80Helper)
    stdout: StdioCollector { id: th80Out }
    onExited: function(exitCode) {
      root.th80ProbeDone(Lights.th80ProbeResult(exitCode, th80Out.text))
    }
  }

  Process {
    id: th80Proc
    onExited: function(exitCode) {
      th80Watchdog.stop()
      root.th80Error = exitCode === 0 ? "" : strings.t("error.th80")
      if (root.th80Pending) {
        root.th80Pending = false
        root.applyTh80()
      }
    }
  }

  // Only machines with the helper installed get the sudo probe below.
  Process {
    id: hpCheckProc
    command: ["test", "-x", Lights.HP_HELPER]
    onExited: function(exitCode) {
      if (root.hpProbed) return
      if (exitCode === 0) hpProbeProc.running = true
      else root.hpProbeDone(false, "")
    }
  }

  // Asks the HP helper for the current colour (none stored yet is fine too).
  Process {
    id: hpProbeProc
    command: Lights.hpProbeCommand()
    stdout: StdioCollector { id: hpProbeOut }
    onExited: function(exitCode) {
      var errorKey = Lights.hpProbeError(exitCode, hpProbeOut.text)
      root.hpProbeDone(!errorKey, errorKey ? strings.t(errorKey) : "")
    }
  }

  Process {
    id: hpProc
    onExited: function(exitCode) {
      hpWatchdog.stop()
      root.hpError = exitCode === 0 ? "" : strings.t("error.hp")
      if (root.hpPending) {
        root.hpPending = false
        root.applyHp()
      }
    }
  }

  Process {
    id: applyProc
    onExited: function(exitCode) {
      applyWatchdog.stop()
      root.openrgbError = exitCode === 0 ? "" : strings.t("error.apply")
      if (root.applyPending) {
        root.applyPending = false
        root.applyOpenrgb()
      }
    }
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.lightsOn ? "\u{F06E8}" : "\u{F0E4F}"
    tooltipText: root.popupOpen ? "" : (root.devices.length === 0
      ? strings.t("tooltip.none")
      : (root.lightsOn
        ? strings.t("tooltip.on").arg(root.modeLabel(root.mode))
        : strings.t("tooltip.off")))
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.togglePower()
      } else {
        root.popupOpen = !root.popupOpen
      }
    }
  }

  component PlainText: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  component SectionLabel: PlainText {
    font.pixelSize: Style.font.caption
    opacity: 0.6
  }

  component Swatch: Rectangle {
    id: swatch
    property string hex: "000000"
    property bool chosen: false
    property string tooltip: ""
    signal picked()
    width: Style.space(24)
    height: width
    radius: Style.cornerRadius > 0 ? width / 2 : 0
    color: "#" + hex
    border.width: chosen ? Style.space(3) : 1
    border.color: chosen ? Commons.Color.popups.text : Qt.alpha(Commons.Color.popups.text, 0.25)
    scale: swatchMouse.pressed ? 0.92 : 1
    Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

    MouseArea {
      id: swatchMouse
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: swatch.picked()
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(300))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(12)

      // Title, refresh and power.
      Item {
        width: column.width
        height: Math.max(title.implicitHeight, power.implicitHeight, refresh.implicitHeight)

        PlainText {
          id: title
          anchors.left: parent.left
          anchors.right: refresh.left
          anchors.verticalCenter: parent.verticalCenter
          text: strings.t("title")
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }
        Button {
          id: refresh
          anchors.right: power.left
          anchors.rightMargin: Style.space(4)
          anchors.verticalCenter: parent.verticalCenter
          iconText: "\u{F0450}"
          iconSpinning: root.detecting
          foreground: Commons.Color.popups.text
          tooltipText: strings.t("refresh")
          onClicked: root.detect()
        }
        ToggleSwitch {
          id: power
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          checked: root.lightsOn
          interactive: root.devices.length > 0
          foreground: Commons.Color.popups.text
          onToggled: root.togglePower()
        }
      }

      // Devices.
      Column {
        width: column.width
        spacing: Style.space(4)

        SectionLabel { text: strings.t("devices") }
        PlainText {
          visible: root.devices.length === 0
          width: parent.width
          wrapMode: Text.Wrap
          text: root.detecting ? strings.t("detecting") : strings.t("none")
        }
        Repeater {
          model: root.devices
          delegate: PlainText {
            required property var modelData
            width: column.width
            text: modelData.kind === "hp" ? strings.t("hpDevice")
              : (modelData.type !== "" ? strings.t("deviceRow").arg(modelData.name).arg(modelData.type) : modelData.name)
          }
        }
      }

      Column {
        width: column.width
        spacing: Style.space(12)
        visible: root.devices.length > 0
        opacity: root.lightsOn ? 1 : 0.5
        Behavior on opacity { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }

        // Effect.
        Column {
          width: column.width
          spacing: Style.space(6)
          SectionLabel { text: strings.t("effect") }
          Flow {
            width: column.width
            spacing: Style.space(4)
            Repeater {
              model: root.modes
              delegate: Button {
                required property string modelData
                text: root.modeLabel(modelData)
                bordered: true
                selected: root.lightsOn && root.mode === modelData
                foreground: Commons.Color.popups.text
                onClicked: root.setMode(modelData)
              }
            }
          }
        }

        // Colour.
        Column {
          width: column.width
          spacing: Style.space(6)
          visible: root.modeInfo.usesColor
          SectionLabel { text: strings.t("color") }
          Flow {
            width: column.width
            spacing: Style.space(8)
            Repeater {
              model: Lights.PRESETS
              delegate: Swatch {
                required property string modelData
                hex: modelData
                chosen: root.ledColor === modelData
                onPicked: root.setColor(modelData)
              }
            }
            Swatch {
              hex: root.accentHex
              chosen: root.ledColor === root.accentHex && Lights.PRESETS.indexOf(root.accentHex) < 0
              onPicked: root.setColor(root.accentHex)
              PlainText {
                anchors.centerIn: parent
                text: "\u{F03D8}"
                font.pixelSize: Style.font.caption
                color: Commons.Color.background
              }
            }
          }
        }

        // Brightness.
        Column {
          width: column.width
          spacing: Style.space(2)
          Item {
            width: column.width
            height: brightLabel.implicitHeight
            SectionLabel { id: brightLabel; text: strings.t("brightness") }
            SectionLabel {
              anchors.right: parent.right
              text: strings.t("percent").arg(Commons.I18n.formatNumber(brightSlider.dragging ? Math.round(brightSlider.liveValue) : root.brightness))
            }
          }
          PanelSlider {
            id: brightSlider
            bar: root.bar
            width: column.width
            minimum: 5
            maximum: 100
            step: 5
            integer: true
            value: root.brightness
            onReleased: function(v) { root.brightness = Math.round(v); root.lightsOn = true; root.commit() }
          }
        }

        // Speed, for animated effects.
        Column {
          width: column.width
          spacing: Style.space(2)
          visible: root.modeInfo.usesSpeed
          Item {
            width: column.width
            height: speedLabel.implicitHeight
            SectionLabel { id: speedLabel; text: strings.t("speed") }
            SectionLabel {
              anchors.right: parent.right
              text: strings.t("percent").arg(Commons.I18n.formatNumber(speedSlider.dragging ? Math.round(speedSlider.liveValue) : root.speed))
            }
          }
          PanelSlider {
            id: speedSlider
            bar: root.bar
            width: column.width
            minimum: 0
            maximum: 100
            step: 5
            integer: true
            value: root.speed
            onReleased: function(v) { root.speed = Math.round(v); root.lightsOn = true; root.commit() }
          }
        }
      }

      SectionLabel {
        visible: root.hpAvailable && root.lightsOn && root.mode !== "static"
        width: column.width
        wrapMode: Text.Wrap
        text: strings.t("hpStatic")
      }

      PlainText {
        visible: root.errorText !== ""
        width: column.width
        wrapMode: Text.Wrap
        text: root.errorText
        color: Commons.Color.urgent
      }

      SectionLabel {
        width: column.width
        wrapMode: Text.Wrap
        text: strings.t("hint")
      }
    }
  }
}
