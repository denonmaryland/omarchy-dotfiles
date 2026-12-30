import "../denon.bar/i18n"
import "../denon.bar/panels" as Geometry
import "../denon.bar/panels" as Motion
import "../denon.bar/panels" as Kit
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

Panel {
  id: root
  // Glass surfaces: calm sentence-case taglines instead of tracked capitals.
  function glassSentence(v) { var t = String(v || ""); return t.length ? t.charAt(0).toUpperCase() + t.slice(1).toLowerCase() : t }

  moduleName: "omarchy.monitor"
  ipcTarget: "omarchy.monitor"
  manageIpc: false

  // manageIpc: false so this panel can own the single IpcHandler the target
  // permits — needed for the brightness + state methods below.
  property int brightnessPercent: 0
  property int pendingBrightnessPercent: 0
  property bool brightnessSetQueued: false
  property bool brightnessAvailable: false
  property string internalMonitor: ""
  property string externalMonitor: ""
  property string focusedMonitor: ""
  property bool internalEnabled: false
  property bool mirrorEnabled: false
  property string monitorScale: ""
  property var displays: []
  property int enabledDisplayCount: 0

  // Carry sub-notch touchpad deltas between wheel events.
  property real wheelAccumulator: 0
  property bool nightLightOn: false
  property int nightLightTemp: 0

  function toggleNightLight() {
    root.nightLightOn = !root.nightLightOn   // optimistic; status re-read after
    if (!nightToggleProc.running) nightToggleProc.running = true
  }
  function focusedSummary() {
    for (var i = 0; i < displays.length; i++) {
      var d = displays[i]
      if (d && d.focused) return (/^eDP/.test(d.name) ? PebbleText.t("Built-in") : d.name) + " · " + d.width + " × " + d.height
    }
    return ""
  }
  function looksLike() {
    var s = Number(root.monitorScale) || 1
    for (var i = 0; i < displays.length; i++) {
      var d = displays[i]
      if (d && d.focused) return PebbleText.t("Looks like ") + Math.round(d.width / s) + " × " + Math.round(d.height / s)
    }
    return ""
  }

  // Keyboard (Paper U5 card): Up/Down walk the rows, Left/Right change the
  // row's value (brightness 5%, text size S/M/L, the scale buttons), Enter acts.
  // The cursor is drawn only after the first key.
  readonly property var scalePresets: ["1", "1.25", "1.6", "2", "3", "4"]
  readonly property var scaleValues: {
    for (var i = 0; i < displays.length; i++) {
      var display = displays[i]
      if (display && display.focused)
        return Model.availableScales(scalePresets, display.width, display.height) || []
    }
    return scalePresets || []
  }
  property string focusSection: "brightness"
  property int selectedIndex: 0
  property bool cursorActive: false

  // Text size: Paper T8's S / M / L, in px of the shell's base size (12 is the default).
  readonly property var textSizeStops: [11, 12, 14]
  property int textSizePreviewIndex: -1
  readonly property var visibleSections: brightnessAvailable ? ["brightness", "night", "textsize", "scale", "arrange"] : ["night", "textsize", "scale", "arrange"]

  function moveCursor(delta) {
    var list = visibleSections
    var i = list.indexOf(focusSection)
    focusSection = list[Math.max(0, Math.min(list.length - 1, (i < 0 ? 0 : i + delta)))]
    if (focusSection === "scale") selectedIndex = Math.max(0, activeScaleIndex())
  }
  function moveCursorH(delta) {
    if (focusSection === "brightness") setBrightness(root.brightnessPercent + delta * 5)
    else if (focusSection === "textsize") adjustTextSize(delta)
    else if (focusSection === "scale") selectedIndex = Math.max(0, Math.min(scaleValues.length - 1, selectedIndex + delta))
    else if (focusSection === "night" && nightLightOn !== (delta > 0)) toggleNightLight()
  }
  function activateCursor() {
    if (focusSection === "night") toggleNightLight()
    else if (focusSection === "scale" && selectedIndex >= 0 && selectedIndex < scaleValues.length) setScale(scaleValues[selectedIndex])
    else if (focusSection === "arrange") openSettings()
  }
  function clampCursor() {
    if (visibleSections.indexOf(focusSection) < 0) focusSection = visibleSections[0]
    if (selectedIndex >= scaleValues.length) selectedIndex = Math.max(0, scaleValues.length - 1)
  }
  function openSettings() {
    Quickshell.execDetached(["omarchy-shell", "denon.settings", "page", "display"])
    root.close()
  }
  function adjustTextSize(delta) {
    var at = currentTextIndex()
    var idx = Math.max(0, Math.min(textSizeStops.length - 1, (at < 0 ? 1 : at) + delta))
    textSizePreviewIndex = idx
    setTextSize(textSizeStops[idx])
  }

  function brightnessIpc(percent) {
    var value = Number(percent)
    root.setBrightness(value)
    return "got " + root.pendingBrightnessPercent
  }

  function stateIpc() {
    return JSON.stringify({
      brightness: root.brightnessPercent,
      brightnessAvailable: root.brightnessAvailable,
      focusedMonitor: root.focusedMonitor,
      scale: root.monitorScale,
      displays: root.displays
    })
  }

  IpcHandler {
    target: "omarchy.monitor"

    function brightness(percent: string): string { return root.brightnessIpc(percent) }
    function state(): string { return root.stateIpc() }
    function open() { root.open() }
    function close() { root.close() }
    function toggle() { root.toggle() }
    function show() { root.open() }
    function hide() { root.close() }
  }

  function refresh() {
    if (!stateProc.running) stateProc.running = true
    if (!nightStatusProc.running) nightStatusProc.running = true
  }

  function setBrightness(value) {
    var percent = Model.clampBrightness(value)
    root.brightnessPercent = percent
    root.pendingBrightnessPercent = percent

    if (setBrightnessProc.running) {
      root.brightnessSetQueued = true
      return
    }

    root.brightnessSetQueued = false
    setBrightnessProc.command = ["omarchy-brightness-display", "--no-osd", "--monitor", root.focusedMonitor, percent + "%"]
    setBrightnessProc.running = true
  }

  function previewBrightness(value) {
    root.brightnessPercent = Model.clampBrightness(value)
    brightnessDebounce.restart()
  }

  function showBrightnessOsd(percent) {
    if (!bar || !bar.shell) return
    bar.shell.summon("omarchy.osd", JSON.stringify({
      icon: "brightness",
      value: percent
    }))
  }

  function normalizeScale(scale) {
    return Model.normalizeScale(scale)
  }

  function activeScaleIndex() {
    for (var i = 0; i < displays.length; i++) {
      var display = displays[i]
      if (display && display.focused)
        return Model.matchingScaleIndex(scaleValues, monitorScale, display.width, display.height)
    }
    return -1
  }

  function effectiveScale(scale) {
    for (var i = 0; i < displays.length; i++) {
      var display = displays[i]
      if (display && display.focused)
        return Model.cleanScale(scale, display.width, display.height)
    }
    return normalizeScale(scale)
  }

  // Playful mood-name for a given brightness percent. Bands intentionally
  // span ~10–20 points so casual tweaks change the label, while small
  // nudges within one band don't.
  function brightnessName(percent) {
    return PebbleText.t(Model.brightnessName(percent))
  }

  function updateDisplays(displaysJson) {
    var parsed = Model.parseDisplays(displaysJson)
    root.displays = parsed.displays
    root.enabledDisplayCount = parsed.enabledDisplayCount
  }

  function toggleDisplay(name, enabled) {
    if (!name) return
    if (enabled && root.enabledDisplayCount <= 1) return

    // hyprctl keyword is rejected under the Lua config ("non-legacy parsers"),
    // so drive the monitor through the hl.monitor eval API instead.
    var output = '"' + name.replace(/[\\"]/g, "\\$&") + '"'
    var expr = enabled
      ? 'hl.monitor({ output = ' + output + ', disabled = true })'
      : 'hl.monitor({ output = ' + output + ', disabled = false, mode = "preferred", position = "auto", scale = "auto" })'
    actionProc.command = ["hyprctl", "eval", expr]
    if (!actionProc.running) actionProc.running = true
  }

  function setScale(scale) {
    actionProc.command = ["omarchy-hyprland-monitor-scaling", String(scale)]
    if (!actionProc.running) actionProc.running = true
  }

  // ---- Text size (shell base font + GTK text-scaling, via one CLI) ----
  // Effective stop index: the pending choice while a change is in flight,
  // otherwise whatever Style's live base-size rounds to.
  function currentTextIndex() {
    return textSizePreviewIndex >= 0 ? textSizePreviewIndex : textSizeStops.indexOf(Math.round(Style.font.baseSize))
  }

  function setTextSize(px) {
    textScaleProc.command = ["omarchy-display-text-size", String(px)]
    if (!textScaleProc.running) textScaleProc.running = true
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Component.onCompleted: refresh()

  // KeyboardPanel primes focus at open-time, so SUPER-bound IPC summons land
  // with j/k ready to navigate. Keep a default landing point, but don't paint
  // the cursor until hover or the first navigation key.
  onOpenedChanged: {
    if (opened) {
      refresh()
      focusSection = brightnessAvailable ? "brightness" : "night"
      selectedIndex = 0
      cursorActive = false
    }
  }

  onBrightnessAvailableChanged: clampCursor()
  onDisplaysChanged: clampCursor()
  onScaleValuesChanged: clampCursor()
  onVisibleSectionsChanged: clampCursor()

  // Only poll while the panel is open; the bar glyph tracks monitor count via
  // Quickshell.screens, and open-time refresh + Component.onCompleted cover the
  // rest. External brightness changes are reflected whenever the panel is open.
  Timer {
    interval: 5000
    running: root.opened
    repeat: true
    onTriggered: root.refresh()
  }

  Process {
    id: stateProc
    command: ["omarchy-monitor-state"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").split("\n")
        var brightness = String(lines[0] || "").trim()
        root.brightnessAvailable = brightness !== "unavailable" && brightness !== ""
        root.brightnessPercent = root.brightnessAvailable ? Math.max(0, Math.min(100, parseInt(brightness, 10))) : 0
        root.internalMonitor = String(lines[1] || "").trim()
        root.externalMonitor = String(lines[2] || "").trim()
        root.internalEnabled = String(lines[3] || "").trim() !== ""
        root.mirrorEnabled = String(lines[4] || "").trim() === root.externalMonitor && root.externalMonitor !== ""
        root.focusedMonitor = String(lines[5] || "").trim()
        root.monitorScale = root.normalizeScale(String(lines[6] || "").trim())
        root.updateDisplays(String(lines[7] || "[]").trim())
      }
    }
  }

  Timer {
    id: brightnessDebounce
    interval: 180
    repeat: false
    onTriggered: root.setBrightness(root.brightnessPercent)
  }

  Process {
    id: setBrightnessProc
    stdout: StdioCollector { waitForEnd: true }
    // Do NOT call refresh() after a brightness set completes. The local
    // brightnessPercent we just wrote is authoritative; re-reading via
    // `omarchy-brightness-display` races the hardware/driver and can
    // return an empty string, which the parser then coerces to 0 —
    // visible as a "bounce to zero" after h/l keypresses. External
    // brightness changes are still picked up by the 5s periodic refresh,
    // the open-time refresh, and Component.onCompleted.
    onRunningChanged: {
      if (running) return
      if (root.brightnessSetQueued) {
        root.setBrightness(root.pendingBrightnessPercent)
      }
    }
  }

  Process {
    id: nightStatusProc
    command: ["omarchy-toggle-nightlight", "--status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var st = JSON.parse(text)
          root.nightLightOn = !!st.enabled
          root.nightLightTemp = st.temperature || 0
        } catch (e) {}
      }
    }
  }

  Process {
    id: nightToggleProc
    command: ["omarchy-toggle-nightlight"]
    onRunningChanged: if (!running) nightStatusProc.running = true
  }

  Process {
    id: actionProc
    stdout: StdioCollector { waitForEnd: true }
    onRunningChanged: if (!running) root.refresh()
  }

  // Applies text size via the CLI, which rewrites the shell override file;
  // Style picks the new base-size up through its own file watch, so there's
  // nothing to refresh here.
  Process {
    id: textScaleProc
    stdout: StdioCollector { waitForEnd: true }
  }

  // Once Style's base-size catches up to the pending choice, drop the preview.
  Connections {
    target: Style
    function onFontBaseSizeChanged() {
      if (root.textSizePreviewIndex >= 0
          && root.textSizeStops[root.textSizePreviewIndex] === Math.round(Style.font.baseSize))
        root.textSizePreviewIndex = -1
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: Quickshell.screens.length > 1 ? "󰍺" : "󰍹"
    onPressed: function(b) { if (!Motion.PanelMotion.commitHover(root)) root.toggle() }
    onWheelMoved: function(delta) {
      if (!root.brightnessAvailable) return
      var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
      root.wheelAccumulator = wheel.remainder
      if (wheel.steps === 0) return
      root.setBrightness(root.brightnessPercent + wheel.steps * 5)
      root.showBrightnessOsd(root.brightnessPercent)
    }
  }

  // ---------------------------------------------------------------- card
  // Paper U5 "Display quick card" with T8's text size row, drawn with the
  // Solid Glass controls kit. Everything else (warmth, screens, mirror,
  // resolution) lives in Settings › Display, opened from the last row.
  Motion.PopupPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    padding: 20
    contentWidth: panel.fittedContentWidth(300)
    contentHeight: panel.fittedContentHeight(card.implicitHeight, 640)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        if (dy !== 0) root.moveCursor(dy)
        else if (dx !== 0) root.moveCursorH(dx)
      }
      onActivateRequested: if (root.cursorActive) root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: card
        width: parent.width
        spacing: 14

        // ---------- Header: Display · brightness, and which screen ----------
        Column {
          width: parent.width
          spacing: 4
          Kit.SgCardHeader {
            width: parent.width
            title: PebbleText.t("Display")
            meta: root.brightnessAvailable ? Math.round(brightSlider.value) + "%" : ""
          }
          Text {
            width: parent.width
            elide: Text.ElideRight
            text: root.focusedSummary()
            textFormat: Text.PlainText
            color: Kit.SgTheme.faint
            font.family: Kit.SgTheme.font
            font.pixelSize: 13
          }
        }

        // ---------- Brightness ----------
        Item {
          visible: root.brightnessAvailable
          width: parent.width
          height: 22
          Kit.SgSlider {
            id: brightSlider
            anchors.fill: parent
            icon: "sun"
            showValue: false
            from: 1; to: 100; stepSize: 1
            Binding on value { value: root.brightnessPercent; when: !brightSlider.dragging; restoreMode: Binding.RestoreNone }
            onMoved: (v) => root.previewBrightness(Math.round(v))
            onDraggingChanged: if (!dragging) { brightnessDebounce.stop(); root.setBrightness(root.brightnessPercent) }
          }
          CursorRing { section: "brightness" }
        }

        Kit.SgSeparator { width: parent.width }

        // ---------- Night light ----------
        Item {
          width: parent.width
          height: 36
          Kit.SgIcon { anchors.verticalCenter: parent.verticalCenter; name: "moon"; color: Kit.SgTheme.muted }
          Column {
            x: 28
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - nightSwitch.width - 12
            spacing: 1
            Text { text: PebbleText.t("Night light"); color: Kit.SgTheme.text; font.family: Kit.SgTheme.font; font.pixelSize: 13; font.weight: Font.Medium }
            Text {
              width: parent.width
              elide: Text.ElideRight
              text: root.nightLightOn ? PebbleText.t("On · ") + (root.nightLightTemp || 4000) + " K" : PebbleText.t("Off")
              color: Kit.SgTheme.faint
              font.family: Kit.SgTheme.font
              font.pixelSize: 12
            }
          }
          Kit.SgSwitch {
            id: nightSwitch
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            checked: root.nightLightOn
            autoToggle: false
            enabled: !nightToggleProc.running
            onToggled: root.toggleNightLight()
          }
          CursorRing { section: "night" }
        }

        // ---------- Text size: S · M · L ----------
        Item {
          width: parent.width
          height: 28
          Text {
            width: 16
            anchors.verticalCenter: parent.verticalCenter
            text: "Aa"
            color: Kit.SgTheme.muted
            font.family: Kit.SgTheme.font
            font.pixelSize: 11
            font.weight: Font.Medium
          }
          Text {
            x: 28
            anchors.verticalCenter: parent.verticalCenter
            text: PebbleText.t("Text size")
            color: Kit.SgTheme.text
            font.family: Kit.SgTheme.font
            font.pixelSize: 13
            font.weight: Font.Medium
          }
          Kit.SgSegmented {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            small: true
            segmentWidth: 30
            model: ["S", "M", "L"]
            currentIndex: root.currentTextIndex()
            autoSelect: false
            onActivated: (i) => { root.textSizePreviewIndex = i; root.setTextSize(root.textSizeStops[i]) }
          }
          CursorRing { section: "textsize" }
        }

        // ---------- Scale ----------
        Column {
          width: parent.width
          spacing: 8
          Item {
            width: parent.width
            height: 16
            Text {
              text: PebbleText.t("Scale") + (root.enabledDisplayCount > 1 && root.focusedMonitor ? " · " + root.focusedMonitor : "")
              color: Kit.SgTheme.muted
              font.family: Kit.SgTheme.font
              font.pixelSize: 12
              font.weight: Font.Medium
            }
            Text {
              anchors.right: parent.right
              text: root.looksLike()
              color: Kit.SgTheme.faint
              font.family: Kit.SgTheme.font
              font.pixelSize: 12
            }
          }
          Row {
            width: parent.width
            spacing: 6
            Repeater {
              model: root.scaleValues
              Kit.SgButton {
                required property string modelData
                required property int index
                width: (card.width - 6 * (root.scaleValues.length - 1)) / Math.max(1, root.scaleValues.length)
                small: true
                kind: root.activeScaleIndex() === index ? "primary" : "secondary"
                text: root.effectiveScale(modelData) + "×"
                enabled: !actionProc.running
                armed: root.cursorActive && root.focusSection === "scale" && root.selectedIndex === index && kind !== "primary"
                onClicked: root.setScale(modelData)
              }
            }
          }
        }

        Kit.SgSeparator { width: parent.width }

        // ---------- Display settings… (Settings › Display) ----------
        Kit.SgMenuItem {
          x: -10
          width: parent.width + 20
          text: PebbleText.t("Display settings…")
          shortcut: root.displays.length > 1 ? root.displays.length + PebbleText.t(" connected") : PebbleText.t("Plug in a monitor")
          submenu: true
          hoverLook: root.cursorActive && root.focusSection === "arrange"
          onTriggered: root.openSettings()
        }
      }
    }
  }

  // The keyboard cursor around a row (drawn only once a key was pressed).
  component CursorRing: Rectangle {
    property string section: ""
    anchors.fill: parent
    anchors.margins: -5
    radius: 10
    color: "transparent"
    border.width: 1
    border.color: Kit.SgTheme.focus
    visible: root.cursorActive && root.focusSection === section
  }
}
