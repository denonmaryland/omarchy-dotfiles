import "../denon.bar/i18n"
import "../denon.bar/panels" as Geometry
import "../denon.bar/panels" as Motion
import "../denon.bar/panels" as Kit
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  // Glass surfaces: calm sentence-case taglines instead of tracked capitals.
  function glassSentence(v) { var t = String(v || ""); return t.length ? t.charAt(0).toUpperCase() + t.slice(1).toLowerCase() : t }

  moduleName: "omarchy.power"
  ipcTarget: "omarchy.power"
  // manageIpc: false so this panel can own the single IpcHandler the target
  // permits — needed for the togglePercentage method below.
  manageIpc: false
  property var batteryInfo: ({})
  property var systemInfo: ({})
  property var profiles: []
  property string activeProfile: ""
  property int profileIndex: 0
  property bool cursorActive: false
  readonly property bool showPercentage: setting("showPercentage", false) === true
  // With the percentage shown the button paints a text block wider than an
  // icon, so the open-panel mark takes the painted width instead of the
  // icon-sized fraction of the slot the fallback assumes.
  readonly property real openPanelIndicatorWidth: showPercentage && !button.vertical ? button.glyphPaintedWidth : 0
  readonly property bool batteryPresent: {
    var device = UPower.displayDevice
    return !!(device && device.isPresent)
  }

  function upowerStates() {
    return {
      Charging: UPowerDeviceState.Charging,
      Discharging: UPowerDeviceState.Discharging,
      FullyCharged: UPowerDeviceState.FullyCharged,
      PendingCharge: UPowerDeviceState.PendingCharge
    }
  }

  function selectProfileByDelta(delta) {
    profileIndex = Model.selectProfileIndex(profileIndex, delta, profiles)
  }

  function activateSelectedProfile() {
    if (profileIndex < 0 || profileIndex >= profiles.length) return
    setProfile(profiles[profileIndex])
  }

  function batteryIcon() {
    var device = UPower.displayDevice
    return Model.batteryIcon(device, root.discharging, upowerStates())
  }

  function modeLabel() {
    var device = UPower.displayDevice
    return PebbleText.t(Model.modeLabel(device, root.discharging, upowerStates()))
  }

  function profileIcon(name) {
    return Model.profileIcon(name)
  }

  readonly property bool fullyCharged: {
    var device = UPower.displayDevice
    return device && device.isPresent && device.state === UPowerDeviceState.FullyCharged && !root.chargeThresholdActive
  }
  readonly property bool discharging: {
    var device = UPower.displayDevice
    return !!(device && device.isPresent && UPower.onBattery)
  }
  readonly property bool chargeThresholdActive: {
    var device = UPower.displayDevice
    return Model.chargeThresholdActive(device, root.discharging, upowerStates())
  }
  readonly property bool batteryFull: fullyCharged || (!root.discharging && batteryFraction >= 1)
  readonly property bool batteryFlowIdle: batteryFull || chargeThresholdActive

  // 0..1 charge level, used by the visual progress bar.
  readonly property real batteryFraction: {
    if (root.previewLow) return 0.14
    var d = UPower.displayDevice
    return Model.batteryFraction(d)
  }

  readonly property bool charging: {
    var d = UPower.displayDevice
    return d && d.isPresent && !UPower.onBattery && !root.batteryFlowIdle
  }

  // Charging must be obvious at a glance: plugged in tints the bar icon and the
  // panel in the theme accent; actively charging adds a breathing icon, a
  // "Charging" badge and current flowing through the battery bar.
  property bool previewCharging: false   // IPC: omarchy-shell omarchy.power previewCharging
  property bool previewLow: false         // IPC: omarchy-shell omarchy.power previewLow
  readonly property bool pluggedIn: previewCharging || (batteryPresent && !UPower.onBattery)
  readonly property bool chargingNow: previewCharging || charging
  readonly property color chargeColor: Commons.Color.accent

  // Every state shares one look: battery = frosted, low = urgent, plugged in = accent.
  readonly property bool lowBattery: previewLow || !pluggedIn && batteryPresent && batteryFraction <= 0.2
  // The bar can be null while the panel is first built.
  readonly property color barInk: bar ? bar.foreground : Commons.Color.foreground
  readonly property color stateColor: pluggedIn ? chargeColor : lowBattery ? Commons.Color.urgent : (bar ? bar.foreground : Commons.Color.foreground)
  readonly property color floodColor: (pluggedIn || lowBattery) ? stateColor : Qt.rgba(stateColor.r, stateColor.g, stateColor.b, 0.17)
  readonly property color floodInk: (pluggedIn || lowBattery) ? Commons.Color.background : (bar ? bar.foreground : Commons.Color.foreground)

  readonly property color batteryFillColor: {
    if (root.pluggedIn) return root.chargeColor
    return root.bar ? root.barInk : Commons.Color.foreground
  }

  function chargeLine() {
    var bits = [PebbleText.t("Plugged in")]
    if (root.chargeThresholdActive) bits.push(PebbleText.t("holding at limit"))
    else if (root.batteryFull) bits.push(PebbleText.t("fully charged"))
    else {
      if (root.batteryInfo.time) bits.push(PebbleText.t("full in ") + root.batteryInfo.time)
      if (root.batteryInfo.rate) bits.push(root.batteryInfo.rate + PebbleText.t(" in"))
    }
    return bits.join(" · ")
  }

  function floodSubline() {
    if (!root.pluggedIn) {
      var left = root.batteryInfo.time ? root.batteryInfo.time + PebbleText.t(" left") : ""
      return root.lowBattery ? (left ? left + PebbleText.t(" · plug in soon") : PebbleText.t("Plug in soon")) : left
    }
    if (root.chargeThresholdActive) return root.batteryInfo.threshold ? PebbleText.t("limit ") + root.batteryInfo.threshold : ""
    if (root.batteryFull) return PebbleText.t("Fully charged")
    return root.batteryInfo.time ? PebbleText.t("Full in ") + root.batteryInfo.time : ""
  }

  // Cute agent-flavored phrases shown in the hero status line, rotated on a
  // timer so the panel feels alive when current is flowing (either direction).
  readonly property var chargingPhrases: [
    PebbleText.t("Pumping power"),
    PebbleText.t("Injecting electrons"),
    PebbleText.t("Pouring juice"),
    PebbleText.t("Amassing watts"),
    PebbleText.t("Hoarding joules"),
    PebbleText.t("Sucking volts"),
    PebbleText.t("Topping reserves"),
    PebbleText.t("Soaking amps"),
    PebbleText.t("Inhaling kilowatts")
  ]
  readonly property var onBatteryPhrases: [
    PebbleText.t("Slurping power"),
    PebbleText.t("Spending joules"),
    PebbleText.t("Draining watts"),
    PebbleText.t("Burning electrons"),
    PebbleText.t("Sipping juice"),
    PebbleText.t("Spending coulombs"),
    PebbleText.t("Bleeding amps"),
    PebbleText.t("Guzzling volts"),
    PebbleText.t("Munching reserves")
  ]
  property int phraseIndex: 0

  // Whichever list is "active" given the current power state.
  readonly property var activePhrases: {
    if (fullyCharged) return []
    if (charging) return chargingPhrases
    if (discharging) return onBatteryPhrases
    return []
  }
  readonly property bool rotatingPhrases: activePhrases.length > 0

  readonly property string heroStatusText: {
    if (fullyCharged) return PebbleText.t("Fully charged")
    if (rotatingPhrases) return activePhrases[phraseIndex % activePhrases.length]
    return modeLabel()
  }

  function refresh() {
    if (!batteryPresent) return

    if (!batteryProc.running) batteryProc.running = true
    if (!profilesProc.running) profilesProc.running = true
    if (!systemProc.running) systemProc.running = true
  }

  function updateKeyValue(raw, targetName) {
    var next = Model.parseKeyValue(raw)
    // Keep last known good data if a refresh briefly returns nothing — happens
    // around AC plug/unplug events. Avoids the section collapsing mid-transition.
    if (Object.keys(next).length === 0) return
    if (targetName === "battery") batteryInfo = next
    else systemInfo = next
  }

  function updateProfiles(raw) {
    var parsed = Model.parseProfiles(raw, profileIndex)
    // Same guard as battery: preserve the last known profile list across
    // transient empty payloads so the buttons don't blink out.
    if (parsed.profiles.length === 0) return
    profiles = parsed.profiles
    activeProfile = parsed.activeProfile
    profileIndex = parsed.profileIndex
    if (opened && !cursorActive) {
      var idx = profiles.indexOf(activeProfile)
      if (idx >= 0) profileIndex = idx
    }
  }

  function setProfile(profile) {
    if (!profile || actionProc.running) return
    actionProc.command = ["omarchy-powerprofiles-set", root.discharging ? "battery" : "ac", profile]
    actionProc.running = true
  }

  function togglePercentage() {
    root.settings = Object.assign({}, root.settings, { showPercentage: !root.showPercentage })
    if (root.bar && root.bar.shell) root.bar.shell.updateEntryInline(root.moduleName, root.settings)
  }

  IpcHandler {
    target: "omarchy.power"

    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
    function togglePercentage() { root.togglePercentage() }
    function previewLow() { root.previewLow = !root.previewLow; return root.previewLow ? "low preview on" : "low preview off" }
    function previewCharging() { root.previewCharging = !root.previewCharging; return root.previewCharging ? "preview on" : "preview off" }
    function menu(): string { return root.openFace("menu") }
    function system(): string { return root.openFace("system") }
    function battery(): string { return root.openFace("battery") }
    function confirm(action: string): string {
      if (action !== "restart" && action !== "shutdown") return "restart|shutdown"
      // Tests only: the IPC route never starts a live countdown.
      if (!root.dryRun) return "refused: turn on dryRun first"
      if (!root.opened) { root.pendingFace = "menu"; root.open() }
      root.menuAction(action)
      return "confirm (dry run)"
    }
    // Package 11 (Paper X8): the in-session confirm for any caller, e.g. the
    // menu's System > Restart / Shut down. Opens the 7 s countdown; Cancel,
    // Esc, Enter or closing the card stops it. With dryRun on it only logs.
    function ask(action: string): string {
      if (action === "reboot") action = "restart"
      if (action !== "restart" && action !== "shutdown") return "restart|shutdown"
      if (!root.batteryPresent) return "unavailable"
      if (!root.opened) { root.pendingFace = "menu"; root.open() }
      root.menuAction(action)
      return root.dryRun ? "confirm (dry run)" : "confirm"
    }
    function cancel(): string { if (root.face === "confirm") root.cancelConfirm(); return "ok" }
    function dryRun(on: string): string { root.dryRun = on === "on"; return root.dryRun ? "dry run on" : "dry run off" }
    function state(): string { return JSON.stringify({ opened: root.opened, face: root.face, dryRun: root.dryRun, confirm: root.confirmAction, left: root.confirmLeft, brightness: root.brightness }) }
  }


  onBatteryPresentChanged: if (!batteryPresent) close()

  visible: batteryPresent
  implicitWidth: batteryPresent ? button.implicitWidth : 0
  implicitHeight: batteryPresent ? button.implicitHeight : 0

  Process {
    id: batteryProc
    command: ["omarchy-battery-status", "--shell"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateKeyValue(text, "battery") }
  }

  Process {
    id: profilesProc
    command: ["omarchy-powerprofiles-list", "--active-state"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateProfiles(text) }
  }

  Process {
    id: systemProc
    command: ["omarchy-system-stats"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateKeyValue(text, "system") }
  }

  Process {
    id: actionProc
    onExited: root.refresh()
  }

  Timer { interval: 5000; running: root.opened; repeat: true; onTriggered: root.refresh() }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.showPercentage && !vertical
      ? Math.round(root.batteryFraction * 100) + "% " + root.batteryIcon()
      : root.batteryIcon()
    // Horizontal bar: a capsule replaces the glyph in every state — frosted
    // "▭ 82%" on battery, urgent when low, solid accent "󱐋 89%" when plugged in.
    readonly property bool capsule: !vertical
    slotSize: capsule
      ? capsuleMetrics.width + Style.space(26)
      : Style.bar.iconSlot * (root.showPercentage && !vertical ? 2 : 1)
    iconComponent: capsule ? chargeCapsule : null
    tooltipText: (root.chargingNow ? PebbleText.t("Charging · ") : root.pluggedIn ? PebbleText.t("Plugged in · ") : PebbleText.t("On battery · ")) + Math.round(root.batteryFraction * 100) + "%"
    active: root.pluggedIn && !capsule
    useActiveColor: true
    activeColor: root.chargeColor

    TextMetrics {
      id: capsuleMetrics
      font.family: root.bar ? root.bar.fontFamily : Style.font.family
      font.pixelSize: Style.font.caption + 1
      font.weight: Font.Bold
      text: "▭ 100%"
    }

    Component {
      id: chargeCapsule
      Item {
        Rectangle {
          anchors.centerIn: parent
          height: Style.space(17)
          width: capsuleRow.implicitWidth + Style.space(12)
          radius: Geometry.DesktopShape.control(height / 2)
          readonly property bool solid: root.pluggedIn || root.lowBattery
          readonly property color ink: solid ? Commons.Color.background : root.barInk
          color: solid ? root.stateColor : Qt.rgba(root.barInk.r, root.barInk.g, root.barInk.b, 0.13)
          Behavior on color { ColorAnimation { duration: 220 } }
          Row {
            id: capsuleRow
            anchors.centerIn: parent
            spacing: Style.space(3)
            // Mini battery (not plugged in): outline + level fill.
            Item {
              visible: !root.pluggedIn
              width: Style.space(14)
              height: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              Rectangle {
                width: parent.width - Style.space(2)
                height: parent.height
                radius: Style.space(2)
                color: "transparent"
                border.width: 1
                border.color: capsuleRow.parent.ink
                Rectangle {
                  x: Style.space(2); y: Style.space(2)
                  height: parent.height - Style.space(4)
                  width: Math.max(Style.space(1.5), (parent.width - Style.space(4)) * Math.max(0, Math.min(1, root.batteryFraction)))
                  radius: Style.space(1)
                  color: capsuleRow.parent.ink
                }
              }
              Rectangle {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(1.5); height: Style.space(3); radius: width / 2
                color: capsuleRow.parent.ink
              }
            }
            Text {
              id: capsuleBolt
              visible: root.pluggedIn
              text: "󱐋"
              color: Commons.Color.background
              font.family: Style.font.family
              font.pixelSize: Style.font.caption + 1
              anchors.verticalCenter: parent.verticalCenter
              // Current flowing in: the bolt pulses; the capsule stays solid.
              SequentialAnimation on opacity {
                running: root.chargingNow && !root.batteryFull
                loops: Animation.Infinite
                onRunningChanged: if (!running) capsuleBolt.opacity = 1
                NumberAnimation { from: 1.0; to: 0.35; duration: 900; easing.type: Easing.InOutSine }
                NumberAnimation { from: 0.35; to: 1.0; duration: 900; easing.type: Easing.InOutSine }
              }
            }
            Text {
              text: Math.round(root.batteryFraction * 100) + "%"
              color: capsuleRow.parent.ink
              font: capsuleMetrics.font
              anchors.verticalCenter: parent.verticalCenter
            }
          }
        }
      }
    }

    // Vertical bars keep the glyph; it breathes in the accent while charging.
    SequentialAnimation on opacity {
      running: !button.capsule && root.chargingNow && !root.batteryFull
      loops: Animation.Infinite
      onRunningChanged: if (!running) button.opacity = 1
      NumberAnimation { from: 1.0; to: 0.55; duration: 1100; easing.type: Easing.InOutSine }
      NumberAnimation { from: 0.55; to: 1.0; duration: 1100; easing.type: Easing.InOutSine }
    }
    onPressed: function(b) {
      if (!root.batteryPresent) return
      if (b === Qt.RightButton) root.togglePercentage()
      else if (!Motion.PanelMotion.commitHover(root)) root.toggle()
    }
  }

  // ======================= Package 4: quick cards ==========================
  // Four faces share the one popup: the battery card (Paper Q2), the power
  // menu (Paper K), its restart / shut down confirm (Paper X8, left half) and
  // the system card (Paper T8). The bar button opens the battery card; IPC
  // `menu` and `system` open the others. Nothing here runs while closed.
  property string face: "battery"
  property string pendingFace: ""
  property int brightness: -1
  property bool sleepAllowed: true
  property string hostLabel: ""
  property string uptimeText: ""
  property string confirmAction: ""     // "restart" | "shutdown"
  property int confirmLeft: 0
  readonly property int confirmTotal: 7
  property bool dryRun: false            // IPC: tests stop at the log line, never the action
  property int menuCursor: -1
  property var sys: ({})

  function openFace(name) {
    if (root.opened && root.face === name) { root.close(); return "closed" }
    if (root.opened) { root.face = name; root.faceOpened(); return "ok" }
    root.pendingFace = name
    root.open()
    return "ok"
  }
  function faceOpened() {
    root.menuCursor = -1
    if (root.face === "battery") brightnessReadProc.running = true
    if (root.face === "menu") {
      sleepCheckProc.running = true
      uptimeProc.running = true
      if (root.hostLabel === "") hostProc.running = true
    }
    if (root.face === "system" && !sysProc.running) sysProc.running = true
  }
  function profileLabel(name) {
    var n = String(name)
    if (n === "power-saver") return PebbleText.t("Saver")
    return n.charAt(0).toUpperCase() + n.slice(1)
  }
  function spokenTime(t) {
    return String(t || "").replace(/(\d+)\s*h\b/, "$1 h").replace(/(\d+)\s*m\b/, "$1 min")
  }
  function batteryMeta() {
    if (root.chargeThresholdActive) return PebbleText.t("Holding at limit")
    if (root.batteryFull && root.pluggedIn) return PebbleText.t("Fully charged")
    if (root.chargingNow) return PebbleText.t("Charging")
    if (root.pluggedIn) return PebbleText.t("Plugged in")
    return PebbleText.t("On battery")
  }
  function batterySuffix() {
    var t = root.spokenTime(root.batteryInfo.time)
    if (root.chargeThresholdActive) return root.batteryInfo.threshold ? PebbleText.t("limit ") + root.batteryInfo.threshold : ""
    if (root.batteryFull) return ""
    if (!t) return ""
    return root.pluggedIn ? PebbleText.t("full in ") + t : t + PebbleText.t(" remaining")
  }
  function setBrightness(v) {
    root.brightness = Math.round(v)
    brightnessDebounce.restart()
  }
  function rate(bytes) {
    var b = Number(bytes) || 0
    if (b >= 1048576) return (b / 1048576).toFixed(1) + " MB/s"
    if (b >= 1024) return Math.round(b / 1024) + " KB/s"
    return b + " B/s"
  }
  function uptimeLine(raw) {
    var s = Math.floor(parseFloat(String(raw).split(" ")[0]) || 0)
    var d = Math.floor(s / 86400), h = Math.floor(s / 3600), m = Math.floor(s / 60)
    var up = d >= 1 ? (d === 1 ? PebbleText.t("Up 1 day") : PebbleText.t("Up ") + d + PebbleText.t(" days")) : h >= 1 ? PebbleText.t("Up ") + h + " h" : PebbleText.t("Up ") + Math.max(1, m) + " min"
    return root.batteryPresent ? up + PebbleText.t(" · battery ") + Math.round(root.batteryFraction * 100) + "%" : up
  }
  function menuAction(name) {
    if (name === "lock") { root.close(); runAction(["omarchy-system-lock"], "lock") }
    else if (name === "sleep" && root.sleepAllowed) { root.close(); runAction(["systemctl", "suspend"], "sleep") }
    else if (name === "restart" || name === "shutdown") {
      root.confirmAction = name
      root.confirmLeft = root.confirmTotal
      root.face = "confirm"
    }
  }
  function runAction(cmd, label) {
    if (root.dryRun) { console.log("denon.power dry run: " + label + " (" + cmd.join(" ") + ")"); return }
    sysActionProc.command = cmd
    sysActionProc.running = true
  }
  function confirmNow() {
    var a = root.confirmAction
    root.confirmAction = ""
    root.close()
    if (a === "restart") runAction(["omarchy-system", "reboot"], "restart")
    else if (a === "shutdown") runAction(["omarchy-system", "shutdown"], "shutdown")
  }
  function cancelConfirm() {
    root.confirmAction = ""
    root.close()
  }
  readonly property var menuItems: ["lock", "sleep", "restart", "shutdown"]
  onSleepAllowedChanged: {
    if (!root.sleepAllowed && root.menuItems[root.menuCursor] === "sleep") root.menuCursor = -1
  }
  function menuMove(d) {
    if (!d) return
    var n = root.menuItems.length, i = root.menuCursor
    if (i < 0 && d < 0) i = 0
    do { i = (i + d + n) % n } while (root.menuItems[i] === "sleep" && !root.sleepAllowed)
    root.menuCursor = i
  }

  onOpenedChanged: {
    if (opened) {
      if (!batteryPresent) { close(); return }
      refresh()
      var idx = profiles.indexOf(activeProfile)
      profileIndex = idx >= 0 ? idx : 0
      cursorActive = false
      root.face = root.pendingFace !== "" ? root.pendingFace : "battery"
      root.pendingFace = ""
      root.faceOpened()
    } else {
      // Closing the confirm by any route cancels it.
      root.confirmAction = ""
    }
  }


  Process {
    id: brightnessReadProc
    command: ["omarchy-brightness-display", "--no-osd"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: {
      var v = parseInt(String(text).trim())
      if (!isNaN(v)) { root.brightness = v; brightSlider.value = v }
    } }
  }
  Process {
    id: brightnessSetProc
    onRunningChanged: if (!running && root.brightnessQueued) { root.brightnessQueued = false; brightnessDebounce.restart() }
  }
  property bool brightnessQueued: false
  Timer {
    id: brightnessDebounce
    interval: 120
    onTriggered: {
      if (brightnessSetProc.running) { root.brightnessQueued = true; return }
      brightnessSetProc.command = ["omarchy-brightness-display", "--no-osd", Math.max(1, root.brightness) + "%"]
      brightnessSetProc.running = true
    }
  }
  Process {
    id: sleepCheckProc
    command: ["bash", "-c", "! omarchy-toggle-enabled suspend-off && ! omarchy-sleep-disabled && echo yes || echo no"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.sleepAllowed = String(text).trim() === "yes" }
  }
  Process {
    id: uptimeProc
    command: ["cat", "/proc/uptime"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.uptimeText = root.uptimeLine(text) }
  }
  Process {
    id: hostProc
    command: ["bash", "-c", "n=$(hostnamectl --pretty 2>/dev/null); [ -n \"$n\" ] && echo \"$n\" || cat /etc/hostname"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.hostLabel = String(text).trim() }
  }
  Process { id: sysActionProc }
  Process {
    id: sysProc
    command: [String(Qt.resolvedUrl("system-sample.sh")).replace("file://", "")]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: {
      var next = Model.parseKeyValue(text)
      if (Object.keys(next).length > 0) root.sys = next
    } }
  }
  Timer { interval: 2000; repeat: true; running: root.opened && root.face === "system"; onTriggered: if (!sysProc.running) sysProc.running = true }
  Timer {
    interval: 1000; repeat: true
    running: root.opened && root.face === "confirm" && root.confirmAction !== ""
    onTriggered: {
      root.confirmLeft = Math.max(0, root.confirmLeft - 1)
      if (root.confirmLeft === 0) root.confirmNow()
    }
  }

  Motion.PopupPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened && root.batteryPresent
    focusTarget: keyCatcher
    padding: root.face === "menu" ? 6 : root.face === "confirm" ? 24 : 18
    contentWidth: panel.fittedContentWidth(root.face === "menu" ? 248 : root.face === "confirm" ? 420 : root.face === "system" ? 320 : 340)
    contentHeight: panel.fittedContentHeight(root.face === "menu" ? menuFace.implicitHeight : root.face === "confirm" ? confirmFace.implicitHeight : root.face === "system" ? systemFace.implicitHeight : batteryFace.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (root.face === "menu") { root.menuMove(dy !== 0 ? dy : dx); return }
        if (root.face !== "battery") return
        if (!root.cursorActive) { root.cursorActive = true; return }
        if (dx !== 0) root.selectProfileByDelta(dx)
        else if (dy !== 0) root.selectProfileByDelta(dy)
      }
      onActivateRequested: {
        if (root.face === "menu" && root.menuCursor >= 0) root.menuAction(root.menuItems[root.menuCursor])
        else if (root.face === "confirm") root.cancelConfirm()
        else if (root.face === "battery" && root.cursorActive) root.activateSelectedProfile()
      }
      onCloseRequested: root.face === "confirm" ? root.cancelConfirm() : root.close()
      onTabRequested: function(direction) { if (root.face === "battery") root.switchPanel(direction) }

      // ---------------- Battery (Paper Q2) ----------------
      Column {
        id: batteryFace
        visible: root.face === "battery"
        width: parent.width
        spacing: 16

        Kit.SgCardHeader { width: parent.width; title: PebbleText.t("Battery"); meta: root.batteryMeta() }

        Column {
          width: parent.width
          spacing: 12
          Kit.SgBigValue {
            width: parent.width
            value: Math.round(root.batteryFraction * 100) + "%"
            suffix: root.batterySuffix()
            valueColor: root.lowBattery ? Kit.SgTheme.danger : Kit.SgTheme.text
          }
          Kit.SgMeter {
            width: parent.width
            value: root.batteryFraction
            fill: root.lowBattery ? Kit.SgTheme.danger : Kit.SgTheme.ink
          }
        }

        Kit.SgSeparator { visible: root.profiles.length > 0 }
        Column {
          visible: root.profiles.length > 0
          width: parent.width
          spacing: 8
          SectionLabel { text: PebbleText.t("Power profile") }
          Kit.SgSegmented {
            width: parent.width
            segmentWidth: root.profiles.length > 0 ? Math.floor((width - 4 - 2 * (root.profiles.length - 1)) / root.profiles.length) : 84
            model: root.profiles.map(function(p) { return root.profileLabel(p) })
            currentIndex: Math.max(0, root.profiles.indexOf(root.activeProfile))
            hoverIndex: root.cursorActive && root.profiles[root.profileIndex] !== root.activeProfile ? root.profileIndex : -1
            autoSelect: false
            onActivated: function(i) { root.setProfile(root.profiles[i]) }
          }
        }

        Kit.SgSeparator { visible: root.brightness >= 0 }
        Column {
          visible: root.brightness >= 0
          width: parent.width
          spacing: 10
          Item {
            width: parent.width
            height: 16
            SectionLabel { text: PebbleText.t("Screen brightness") }
            Text {
              anchors.right: parent.right
              anchors.rightMargin: 8
              anchors.verticalCenter: parent.verticalCenter
              text: Math.max(0, root.brightness) + "%"
              color: Kit.SgTheme.faint
              font.family: Kit.SgTheme.mono
              font.pixelSize: 11
            }
          }
          Kit.SgSlider {
            id: brightSlider
            width: parent.width
            height: 18
            icon: "sun"
            showValue: false
            from: 1; to: 100; stepSize: 1
            onMoved: function(v) { root.setBrightness(v) }
          }
        }
      }

      // ---------------- Power menu (Paper K) ----------------
      Column {
        id: menuFace
        visible: root.face === "menu"
        width: parent.width
        spacing: 1
        Column {
          x: 10
          width: parent.width - 20
          topPadding: 8
          bottomPadding: 10
          spacing: 1
          Text { width: parent.width; elide: Text.ElideRight; text: root.hostLabel; textFormat: Text.PlainText; color: Kit.SgTheme.text; font.family: Kit.SgTheme.font; font.pixelSize: 13; font.weight: Font.DemiBold }
          Text { width: parent.width; elide: Text.ElideRight; text: root.uptimeText; color: Kit.SgTheme.faint; font.family: Kit.SgTheme.font; font.pixelSize: 12 }
        }
        Kit.SgSeparator {}
        Item { width: 1; height: 4 }
        Kit.SgMenuItem {
          text: PebbleText.t("Lock"); shortcut: "Super Ctrl L"; armed: root.menuCursor === 0
          onTriggered: root.menuAction("lock")
        }
        Kit.SgMenuItem {
          visible: root.sleepAllowed
          text: PebbleText.t("Sleep"); armed: root.menuCursor === 1
          onTriggered: root.menuAction("sleep")
        }
        Item { width: 1; height: 4 }
        Kit.SgSeparator {}
        Item { width: 1; height: 4 }
        Kit.SgMenuItem {
          text: PebbleText.t("Restart"); armed: root.menuCursor === 2
          onTriggered: root.menuAction("restart")
        }
        Kit.SgMenuItem {
          text: PebbleText.t("Shut down"); destructive: true; armed: root.menuCursor === 3
          onTriggered: root.menuAction("shutdown")
        }
      }

      // ---------------- Restart / shut down confirm (Paper X8) ----------------
      Column {
        id: confirmFace
        visible: root.face === "confirm"
        width: parent.width
        spacing: 18
        readonly property string verb: root.confirmAction === "restart" ? PebbleText.t("Restart") : PebbleText.t("Shut down")
        Kit.SgCountdownRing { value: root.confirmLeft; total: root.confirmTotal }
        Column {
          width: parent.width
          spacing: 6
          Text {
            width: parent.width
            text: confirmFace.verb + " " + root.hostLabel + "?"
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Kit.SgTheme.text
            font.family: Kit.SgTheme.font
            font.pixelSize: 17
            font.weight: Font.Medium
            font.letterSpacing: -0.17
          }
          Text {
            width: parent.width
            wrapMode: Text.Wrap
            lineHeight: 19
            lineHeightMode: Text.FixedHeight
            text: root.hostLabel + (root.confirmAction === "restart" ? PebbleText.t(" restarts") : PebbleText.t(" shuts down")) + PebbleText.t(" in ") + root.confirmLeft + (root.confirmLeft === 1 ? PebbleText.t(" second.") : PebbleText.t(" seconds.")) + PebbleText.t(" Open apps are closed first.")
            textFormat: Text.PlainText
            color: Kit.SgTheme.muted
            font.family: Kit.SgTheme.font
            font.pixelSize: 13
          }
        }
        Row {
          anchors.right: parent.right
          spacing: 8
          Kit.SgButton { kind: "secondary"; text: PebbleText.t("Cancel"); onClicked: root.cancelConfirm() }
          Kit.SgButton { kind: "primary"; text: confirmFace.verb + PebbleText.t(" now"); onClicked: root.confirmNow() }
        }
      }

      // ---------------- System (Paper T8) ----------------
      Column {
        id: systemFace
        visible: root.face === "system"
        width: parent.width
        spacing: 16
        readonly property var cores: String(root.sys.cores || "").split(",").filter(function(v) { return v !== "" }).map(Number)

        Kit.SgCardHeader { width: parent.width; title: PebbleText.t("System"); meta: root.sys.temp ? root.sys.temp + "°C" : "" }
        Item {
          width: parent.width
          height: 56
          Kit.SgBigValue {
            anchors.bottom: parent.bottom
            width: parent.width - bars.width - 16
            label: PebbleText.t("Processor")
            value: root.sys.cpu !== undefined ? root.sys.cpu + "%" : "–"
          }
          Row {
            id: bars
            anchors.right: parent.right
            height: 56
            spacing: 12
            Repeater {
              model: 8
              Rectangle {
                required property int index
                width: 8
                height: 56
                radius: 4
                color: Kit.SgTheme.hairline
                Rectangle {
                  readonly property real v: systemFace.cores.length > index ? systemFace.cores[index] / 100 : 0
                  anchors.bottom: parent.bottom
                  width: 8
                  height: Math.max(8, Math.round(56 * Math.min(1, v)))
                  radius: 4
                  color: Kit.SgTheme.ink
                }
              }
            }
          }
        }
        Column {
          width: parent.width
          spacing: 8
          Item {
            width: parent.width
            height: 18
            Text { anchors.verticalCenter: parent.verticalCenter; text: PebbleText.t("Memory"); color: Kit.SgTheme.textSoft; font.family: Kit.SgTheme.font; font.pixelSize: 13; font.weight: Font.Medium }
            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              text: root.sys.memTotal ? root.sys.memUsed + PebbleText.t(" of ") + root.sys.memTotal + " GB" : ""
              color: Kit.SgTheme.muted
              font.family: Kit.SgTheme.mono
              font.pixelSize: 12
            }
          }
          Kit.SgMeter { width: parent.width; value: root.sys.memTotal ? Number(root.sys.memUsed) / Number(root.sys.memTotal) : 0 }
        }
        Kit.SgSeparator {}
        Row {
          width: parent.width
          spacing: 16
          Repeater {
            model: [{ icon: "arrowDown", key: "down", label: PebbleText.t("Down") }, { icon: "arrowUp", key: "up", label: PebbleText.t("Up") }]
            Row {
              required property var modelData
              width: (systemFace.width - 16) / 2
              spacing: 8
              Kit.SgIcon { anchors.verticalCenter: parent.verticalCenter; name: modelData.icon }
              Column {
                Text { text: root.sys[modelData.key] !== undefined ? root.rate(root.sys[modelData.key]) : "–"; color: Kit.SgTheme.text; font.family: Kit.SgTheme.mono; font.pixelSize: 13; font.weight: Font.Medium }
                Text { text: modelData.label; color: Kit.SgTheme.faint; font.family: Kit.SgTheme.font; font.pixelSize: 12 }
              }
            }
          }
        }
      }
    }
  }

  component SectionLabel: Text {
    x: 8
    textFormat: Text.PlainText
    color: Kit.SgTheme.faint
    font.family: Kit.SgTheme.font
    font.pixelSize: 12
    font.weight: Font.Medium
  }
}
