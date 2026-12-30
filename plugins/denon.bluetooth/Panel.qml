import "../denon.bar/i18n"
import "../denon.bar/panels" as Geometry
import "../denon.bar/panels" as Motion
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model
import "../denon.bar/panels" as Kit

Panel {
  id: root
  // Glass surfaces: calm sentence-case taglines instead of tracked capitals.
  function glassSentence(v) { var t = String(v || ""); return t.length ? t.charAt(0).toUpperCase() + t.slice(1).toLowerCase() : t }

  moduleName: "omarchy.bluetooth"
  ipcTarget: "omarchy.bluetooth"
  // manageIpc: false so this panel can own the single IpcHandler the target
  // permits — needed for the toggleBluetooth method below.
  manageIpc: false

  // Address -> "connecting" | "disconnecting" | "forgetting".
  // The actual Bluetooth sequencing lives in bin/omarchy-bluetooth-device;
  // this map only keeps the panel responsive while BlueZ catches up.
  property var pendingActions: ({})

  readonly property var adapter: Bluetooth.defaultAdapter

  // True while this instance owes BlueZ a StopDiscovery: set when it starts
  // discovery (or opens onto a session already running) and cleared once
  // discovery is confirmed down after close. Ownership, not state — BlueZ's
  // Discovering property also reflects sessions other clients hold, which are
  // never this panel's to stop.
  property bool owesDiscoveryStop: false
  readonly property var devices: Bluetooth.devices ? Bluetooth.devices.values : []
  readonly property var pipewireNodes: Pipewire.nodes ? Pipewire.nodes.values : []
  property var pendingAudioOutputDevice: null
  property int pendingAudioOutputAttempts: 0

  // Paper Q1 device glyphs, by the BlueZ icon name.
  function deviceIconPath(device) {
    var icon = String(device && device.icon || "")
    if (icon.indexOf("headset") >= 0 || icon.indexOf("headphone") >= 0 || icon.indexOf("audio") >= 0)
      return "M4 14v-2a8 8 0 0 1 16 0v2M4.8,14h0.9a1.8,1.8 0 0 1 1.8,1.8v2.9a1.8,1.8 0 0 1 -1.8,1.8h-0.9a1.8,1.8 0 0 1 -1.8,-1.8v-2.9a1.8,1.8 0 0 1 1.8,-1.8zM18.3,14h0.9a1.8,1.8 0 0 1 1.8,1.8v2.9a1.8,1.8 0 0 1 -1.8,1.8h-0.9a1.8,1.8 0 0 1 -1.8,-1.8v-2.9a1.8,1.8 0 0 1 1.8,-1.8z"
    if (icon.indexOf("keyboard") >= 0)
      return "M5,6.5h14a2.5,2.5 0 0 1 2.5,2.5v6a2.5,2.5 0 0 1 -2.5,2.5h-14a2.5,2.5 0 0 1 -2.5,-2.5v-6a2.5,2.5 0 0 1 2.5,-2.5zM6.5 10.5h.01M10 10.5h.01M14 10.5h.01M17.5 10.5h.01M8 14h8"
    if (icon.indexOf("mouse") >= 0)
      return "M12,3a5.5,5.5 0 0 1 5.5,5.5v7a5.5,5.5 0 0 1 -11,0v-7a5.5,5.5 0 0 1 5.5,-5.5zM12 7v3"
    if (icon.indexOf("phone") >= 0)
      return "M8,3h8a2,2 0 0 1 2,2v14a2,2 0 0 1 -2,2h-8a2,2 0 0 1 -2,-2v-14a2,2 0 0 1 2,-2zM11 18h2"
    return "M7 7l10 10-5 5V2l5 5L7 17"
  }

  function deviceLabel(device) {
    return Model.deviceLabel(device)
  }

  function isUuidLike(value) {
    return Model.isUuidLike(value)
  }

  function isAddressLike(value) {
    return Model.isAddressLike(value)
  }

  function hasHumanName(device) {
    return Model.hasHumanName(device)
  }

  readonly property var deviceGroups: Model.deviceLists(devices)
  readonly property var connectedDevices: deviceGroups.connected || []
  readonly property var knownDevices: deviceGroups.known || []
  readonly property var discoveredDevices: deviceGroups.discovered || []

  readonly property string icon: {
    if (!adapter) return ""
    if (!adapter.enabled) return "󰂲"
    if (connectedDevices.length > 0) return "󰂱"
    return "󰂯"
  }

  property int phraseIndex: 0
  readonly property var activePhrases: [
    PebbleText.t("Untangling wires"),
    PebbleText.t("Streaming vikings"),
    PebbleText.t("Pairing mysteries"),
    PebbleText.t("Herding headsets"),
    PebbleText.t("Taming radios"),
    PebbleText.t("Summoning speakers"),
    PebbleText.t("Wrangling codecs"),
    PebbleText.t("Polishing packets")
  ]
  readonly property bool rotatingPhrases: adapter && adapter.enabled
  readonly property string heroStatusText: {
    if (!adapter) return PebbleText.t("No adapter")
    if (!adapter.enabled) return PebbleText.t("Turned Off")
    return activePhrases[phraseIndex % activePhrases.length]
  }

  // Single cursor model shared by keyboard and mouse. Sections:
  //   "connected"  — currently connected devices; Enter disconnects.
  //   "known"      — remembered devices; Enter connects.
  //   "discovered" — unremembered devices visible while scanning; Enter connects.
  // Visuals always come from CursorSurface (hasCursor / current),
  // never from containsMouse. Mouse hover updates root cursor state too,
  // guaranteeing one highlight on screen.
  property string focusSection: "connected"
  property int selectedIndex: 0
  property bool actionFocused: false
  property bool cursorActive: false

  // Stable identity for the focused device. Devices move between sections as
  // they connect, disconnect, pair, or get forgotten, so follow the BlueZ
  // address across section changes instead of preserving a stale row index.
  property string focusedDeviceAddress: ""

  // "header" is a virtual section for the hero Bluetooth on/off toggle; it
  // sits above the device sections so the adapter can be toggled by keyboard
  // even when it is off and no device rows exist.
  readonly property bool headerHasCursor: cursorActive && focusSection === "header"
  readonly property string toggleHint: root.adapter && root.adapter.enabled ? PebbleText.t("Turn Bluetooth off") : PebbleText.t("Turn Bluetooth on")

  readonly property color hoverFill: bar
    ? Style.hoverFillFor(bar.foreground, Commons.Color.accent)
    : "transparent"
  readonly property color selectedFill: bar
    ? Style.selectedFillFor(bar.foreground, Commons.Color.accent)
    : "transparent"

  function sectionCount(section) {
    if (section === "connected") return connectedDevices.length
    if (section === "known") return knownDevices.length
    if (section === "discovered") return discoveredDevices.length
    return 0
  }

  function sectionVisible(section) {
    if (section === "connected") return connectedDevices.length > 0
    if (section === "known") return knownDevices.length > 0
    if (section === "discovered") return adapter && adapter.discovering && discoveredDevices.length > 0
    return false
  }

  readonly property var visibleSections: {
    return Model.visibleSections(deviceGroups, adapter && adapter.discovering)
  }

  function devicesForSection(section) {
    return Model.sectionDevices(deviceGroups, section)
  }

  // The scrollable half of the panel — remembered devices, then whatever the
  // scan turned up — flattened into one model so a ListView can own the
  // viewport. Each entry carries the section it came from, which is what lets
  // the delegate and the cursor keep working in section-relative terms.
  readonly property var scrollRows: {
    var rows = []
    for (var k = 0; k < knownDevices.length; k++)
      rows.push({ dev: Model.deviceRow(knownDevices[k]), section: "known", indexInSection: k })
    if (sectionVisible("discovered"))
      for (var d = 0; d < discoveredDevices.length; d++)
        rows.push({ dev: Model.deviceRow(discoveredDevices[d]), section: "discovered", indexInSection: d })
    return rows
  }

  // Connected devices render above the scroll area; same primitives-only
  // projection so those delegates never hold Device QObject wrappers either.
  readonly property var connectedRows: {
    var rows = []
    for (var i = 0; i < connectedDevices.length; i++)
      rows.push(Model.deviceRow(connectedDevices[i]))
    return rows
  }

  // Live BlueZ device behind a row. Rows carry primitives only, so actions
  // resolve the backend object here rather than holding a wrapper that can
  // dangle mid-incubation. `devices` is already the raw device array (see the
  // property declaration), so it is iterated directly.
  function deviceFor(row) {
    if (!row || !row.dev) return null
    var addr = row.dev.address || ""
    var devs = devices || []
    for (var i = 0; i < devs.length; i++) {
      if ((devs[i].address || "") === addr) return devs[i]
    }
    return null
  }

  // Flat position of the keyboard cursor, or -1 while it sits on the hero or
  // in the connected list (both of which live outside the scroll area).
  readonly property int scrollRowIndex: {
    if (focusSection !== "known" && focusSection !== "discovered") return -1
    for (var i = 0; i < scrollRows.length; i++)
      if (scrollRows[i].section === focusSection && scrollRows[i].indexInSection === selectedIndex) return i
    return -1
  }

  // A row opens a section when it is the first of its kind in the flat list.
  function scrollSectionTitle(index) {
    var rows = scrollRows
    if (index < 0 || index >= rows.length) return ""
    if (index > 0 && rows[index - 1].section === rows[index].section) return ""
    return rows[index].section === "known" ? PebbleText.t("Paired") : PebbleText.t("Available")
  }

  function audioSinks() {
    var sinks = []
    for (var i = 0; i < pipewireNodes.length; i++) {
      var node = pipewireNodes[i]
      if (node && node.isSink && !node.isStream) sinks.push(node)
    }
    return sinks
  }

  function bluetoothAudioSink(device) {
    var sinks = audioSinks()
    for (var i = 0; i < sinks.length; i++) {
      if (Model.bluetoothSinkMatchesDevice(sinks[i], device)) return sinks[i]
    }
    return null
  }

  function setDefaultAudioSink(sink) {
    if (!sink) return
    Pipewire.preferredDefaultAudioSink = sink
    if (sink.id !== undefined && sink.name) {
      Quickshell.execDetached([
        "omarchy-audio-output-set-default",
        String(sink.id),
        String(sink.name)
      ])
    }
  }

  function scheduleAudioOutputSwitch(device) {
    pendingAudioOutputDevice = {
      address: device && device.address ? device.address : "",
      name: device && device.name ? device.name : "",
      deviceName: device && device.deviceName ? device.deviceName : ""
    }
    pendingAudioOutputAttempts = 0
    audioSwitchTimer.restart()
  }

  function switchPendingAudioOutput() {
    if (!pendingAudioOutputDevice) return

    var sink = bluetoothAudioSink(pendingAudioOutputDevice)
    if (sink) {
      setDefaultAudioSink(sink)
      pendingAudioOutputDevice = null
      audioSwitchTimer.stop()
      return
    }

    pendingAudioOutputAttempts += 1
    if (pendingAudioOutputAttempts >= 8) {
      pendingAudioOutputDevice = null
      return
    }
    audioSwitchTimer.restart()
  }

  function deviceAt(section, index) {
    var list = devicesForSection(section)
    return index >= 0 && index < list.length ? list[index] : null
  }

  function cloneMap(map) {
    return Model.cloneMap(map)
  }

  function pendingAction(address) {
    return Model.pendingAction(pendingActions, address)
  }

  function setPendingAction(address, action) {
    if (!address) return
    pendingActions = Model.withPendingAction(pendingActions, address, action)
    if (action) pendingTimeout.restart()
  }

  function deviceCommand(action, address) {
    return ["omarchy-bluetooth-device", action, address]
  }

  function runDeviceAction(device, action, pending) {
    if (!device || !device.address) return
    setPendingAction(device.address, pending)
    Quickshell.execDetached(deviceCommand(action, device.address))
  }

  function connectDevice(device) {
    if (!device || device.connected) return
    if (device.paired || device.bonded || device.trusted) runDeviceAction(device, "connect", "connecting")
    else runDeviceAction(device, "pair", "connecting")
  }

  function disconnectDevice(device) {
    if (!device || !device.address) return
    if (!device.connected) return
    setPendingAction(device.address, "disconnecting")
    if (device.disconnect) device.disconnect()
    Quickshell.execDetached(deviceCommand("disconnect", device.address))
  }

  function forgetDevice(device) {
    if (!device || !device.address) return
    runDeviceAction(device, "forget", "forgetting")
  }

  function syncPendingActions() {
    var next = cloneMap(pendingActions)
    var changed = false

    for (var address in next) {
      var action = next[address]
      var found = null

      for (var i = 0; i < devices.length; i++) {
        var d = devices[i]
        if (d && d.address === address) {
          found = d
          break
        }
      }

      var finishedConnecting = action === "connecting" && found && found.connected
      if (finishedConnecting
          || (action === "disconnecting" && found && !found.connected)
          || (action === "forgetting" && (!found || (!found.paired && !found.bonded && !found.trusted)))) {
        if (finishedConnecting) scheduleAudioOutputSwitch(found)
        delete next[address]
        changed = true
      }
    }

    if (changed) pendingActions = next
  }

  // j/k navigates the hero toggle ("header") and the device sections
  // row-by-row.
  function moveCursor(delta) {
    var sections = visibleSections
    if (focusSection === "header") {
      if (delta > 0 && sections && sections.length > 0) {
        focusSection = sections[0]; selectedIndex = 0; actionFocused = false
      }
      return
    }
    if (!sections || sections.length === 0) { focusSection = "header"; actionFocused = false; return }
    var sIdx = sections.indexOf(focusSection)
    if (sIdx < 0) { focusSection = sections[0]; selectedIndex = 0; actionFocused = false; return }

    var idx = selectedIndex
    var max = sectionCount(focusSection) - 1

    if (delta > 0) {
      if (idx < max) { selectedIndex = idx + 1; actionFocused = false; return }
      if (sIdx < sections.length - 1) {
        focusSection = sections[sIdx + 1]
        selectedIndex = 0
        actionFocused = false
      }
    } else {
      if (idx > 0) { selectedIndex = idx - 1; actionFocused = false; return }
      if (sIdx > 0) {
        focusSection = sections[sIdx - 1]
        selectedIndex = sectionCount(focusSection) - 1
        actionFocused = false
      } else {
        focusSection = "header"; actionFocused = false
      }
    }
  }

  function setHeaderCursor() {
    cursorActive = true
    focusSection = "header"
    actionFocused = false
  }

  function moveCursorH(delta) {
    if (!cursorActive) { cursorActive = true; return }
    if (focusSection !== "known" && focusSection !== "connected") return
    var dev = deviceAt(focusSection, selectedIndex)
    if (!dev || !dev.address) return
    if (delta > 0) actionFocused = true
    else if (delta < 0) actionFocused = false
  }

  function activateCursor() {
    if (focusSection === "header") {
      toggleBluetooth()
      return
    }
    if (actionFocused) {
      deleteSelected()
      return
    }

    if (focusSection === "connected" || focusSection === "known") {
      var dev = deviceAt(focusSection, selectedIndex)
      if (!dev) return
      if (dev.connected) disconnectDevice(dev)
      else connectDevice(dev)
      return
    }
    if (focusSection === "discovered") {
      var d = discoveredDevices[selectedIndex]
      if (!d) return
      connectDevice(d)
    }
  }

  // 'x' forgets remembered devices. For connected devices this first
  // disconnects, then removes the BlueZ pairing record via omarchy-bluetooth-device.
  function deleteSelected() {
    if (focusSection !== "known" && focusSection !== "connected") return
    var dev = deviceAt(focusSection, selectedIndex)
    if (!dev) return
    forgetDevice(dev)
  }

  onOpenedChanged: {
    if (opened) {
      // Adopt a discovery session that is already running — a popout handoff
      // from another monitor, or one leaked by an instance that could not
      // finish its own stop — so this close settles it either way.
      if (adapter !== null && adapter.discovering) owesDiscoveryStop = true
      if (connectedDevices.length > 0) { focusSection = "connected"; selectedIndex = 0 }
      else if (knownDevices.length > 0) { focusSection = "known"; selectedIndex = 0 }
      else if (discoveredDevices.length > 0) { focusSection = "discovered"; selectedIndex = 0 }
      else { focusSection = "header" }
      actionFocused = false
      cursorActive = false
    }
  }

  // Another per-monitor instance of this widget whose panel is open, if any.
  // All instances share the default adapter, and switching the popout to a
  // different monitor closes one instance as it opens the next, so the
  // closing side has to leave the scan alone for the side still on screen.
  function openSibling() {
    if (!bar || typeof bar.moduleWidgets !== "function") return null
    var items = bar.moduleWidgets(moduleName)
    for (var i = 0; i < items.length; i++) {
      if (items[i] && items[i] !== root && items[i].opened === true) return items[i]
    }
    return null
  }

  function updateFocusedAddress() {
    var d = deviceAt(focusSection, selectedIndex)
    focusedDeviceAddress = d ? (d.address || "") : ""
  }

  function reselectFocusedDevice() {
    if (focusedDeviceAddress === "") {
      clampCursor()
      return
    }

    var sections = ["connected", "known", "discovered"]
    for (var s = 0; s < sections.length; s++) {
      var section = sections[s]
      if (!sectionVisible(section)) continue
      var list = devicesForSection(section)
      for (var i = 0; i < list.length; i++) {
        if (list[i] && list[i].address === focusedDeviceAddress) {
          focusSection = section
          selectedIndex = i
          clampCursor()
          return
        }
      }
    }

    clampCursor()
  }

  onSelectedIndexChanged: updateFocusedAddress()
  onFocusSectionChanged: updateFocusedAddress()
  onConnectedDevicesChanged: { reselectFocusedDevice(); syncPendingActions() }
  onKnownDevicesChanged: { reselectFocusedDevice(); syncPendingActions() }
  onDiscoveredDevicesChanged: { reselectFocusedDevice(); syncPendingActions() }
  onVisibleSectionsChanged: clampCursor()

  function clampCursor() {
    var sections = visibleSections
    // "header" is virtual and never appears in visibleSections, so it has to
    // be let through: toggling the adapter empties and refills the device
    // lists, and clamping would knock the cursor off the hero switch every
    // time it is used.
    if (focusSection === "header") return
    if (!sections || !sections.length) {
      selectedIndex = 0
      return
    }
    if (sections.indexOf(focusSection) < 0) {
      focusSection = sections[0]
      selectedIndex = 0
      return
    }
    var count = sectionCount(focusSection)
    if (count === 0) {
      // Section emptied out — bounce to the previous visible one.
      var sIdx = sections.indexOf(focusSection)
      focusSection = sIdx > 0 ? sections[sIdx - 1] : sections[0]
      selectedIndex = Math.max(0, sectionCount(focusSection) - 1)
      return
    }
    if (selectedIndex > count - 1) selectedIndex = count - 1
    if (selectedIndex < 0) selectedIndex = 0
  }

  visible: adapter !== null
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // BlueZ rejects StartDiscovery while the adapter is still powering up, and
  // discovery can also time out on its own. While the panel is open, keep
  // nudging it back on so an enabled adapter is always scanning.
  Timer {
    id: discoveryRetry
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: root.opened && root.adapter !== null && root.adapter.enabled && !root.adapter.discovering
    onTriggered: {
      root.owesDiscoveryStop = true
      root.adapter.discovering = true
    }
  }

  // The way back down. The BlueZ discovery session behind adapter.discovering
  // is held by quickshell's D-Bus connection, so nothing ends it at close:
  // without this timer, one visit to the panel left the radio in inquiry
  // until the next shell restart, starving A2DP audio on the same controller
  // into stutters.
  //
  // A timer bound to the confirmed state rather than a write at close time:
  // quickshell only forwards a discovering write that differs from the last
  // state BlueZ reported, so a stop issued while a just-fired StartDiscovery
  // is still awaiting confirmation would be swallowed and leak the session.
  // Binding to adapter.discovering means a confirmation landing at any point
  // after close re-arms the stop, and a reopen inside the first interval
  // keeps the scan running uninterrupted. Attempts are bounded so a session
  // some other BlueZ client keeps up cannot draw StopDiscovery fire forever.
  Timer {
    id: discoveryStop
    interval: 1000
    repeat: true
    property int attempts: 0
    running: !root.opened && root.owesDiscoveryStop && root.adapter !== null && root.adapter.discovering === true
    onRunningChanged: if (running) attempts = 0
    onTriggered: {
      // The scan now serves the open panel, so the debt moves with it — B may
      // have opened before BlueZ confirmed A's start, in which case B's own
      // open-time adoption saw nothing to adopt.
      var sibling = root.openSibling()
      if (sibling) {
        sibling.owesDiscoveryStop = true
        root.owesDiscoveryStop = false
        return
      }
      attempts += 1
      if (attempts > 3) { root.owesDiscoveryStop = false; return }
      root.adapter.discovering = false
    }
  }

  // The debt is settled the moment BlueZ reports discovery down — whether
  // because the stop above landed or the session ended some other way — so a
  // stale claim never touches a scan another client starts later. While the
  // panel is open, discoveryRetry re-incurs it as it restarts the scan.
  Connections {
    target: root.adapter
    function onDiscoveringChanged() {
      if (!root.adapter.discovering) root.owesDiscoveryStop = false
    }
  }

  // A destroyed instance cannot wait for BlueZ confirmations, so it hands any
  // debt to a surviving sibling — whose declarative stop catches even a start
  // confirmed after this object is gone — and only writes the stop directly
  // when it is the last one standing.
  Component.onDestruction: {
    if (!owesDiscoveryStop) return
    var items = bar && typeof bar.moduleWidgets === "function" ? bar.moduleWidgets(moduleName) : []
    for (var i = 0; i < items.length; i++) {
      if (items[i] && items[i] !== root) { items[i].owesDiscoveryStop = true; return }
    }
    if (adapter !== null && adapter.discovering) adapter.discovering = false
  }

  Timer {
    id: pendingTimeout
    interval: 20000
    repeat: false
    onTriggered: root.pendingActions = ({})
  }

  Timer {
    id: audioSwitchTimer
    interval: 500
    repeat: false
    onTriggered: root.switchPendingAudioOutput()
  }

  // Not adapter.enabled: that writes BlueZ's Powered, which nothing persists, so
  // the adapter came back on at the next boot. omarchy-bluetooth-power moves the
  // rfkill soft block instead, which systemd-rfkill restores across reboots.
  // Powered still follows the block, so the switch and icon read it as before.
  //
  // Asking for a direction rather than a toggle: the helper runs detached and the
  // switch only moves once BlueZ catches up, so a second click inside that window
  // would re-read the old state and undo the first.
  function toggleBluetooth() {
    if (!adapter) return
    Quickshell.execDetached(["omarchy-bluetooth-power", adapter.enabled ? "off" : "on"])
  }

  IpcHandler {
    target: "omarchy.bluetooth"

    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
    function toggleBluetooth() { root.toggleBluetooth() }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.icon
    onPressed: function(b) {
      if (b === Qt.RightButton) root.toggleBluetooth()
      else if (!Motion.PanelMotion.commitHover(root)) root.toggle()
    }
  }

  Motion.PopupPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    padding: 18
    contentWidth: panel.fittedContentWidth(340)
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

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
      onDeleteRequested: if (root.cursorActive) root.deleteSelected()
      onTextKey: function(t) {
        if (t === "b" || t === "B") root.toggleBluetooth()
      }

      // ---------- Solid Glass card (Paper Q1 "Bluetooth") ----------
      Column {
        id: column
        width: parent.width
        spacing: 16

        Kit.SgCardHeader {
          width: parent.width
          title: "Bluetooth"
          meta: !root.adapter ? "" : root.adapter.enabled ? PebbleText.t("On") : PebbleText.t("Off")
          Kit.SgSwitch {
            id: powerSwitch
            visible: !!root.adapter
            checked: !!root.adapter && root.adapter.enabled
            autoToggle: false
            onToggled: root.toggleBluetooth()
            Kit.SgTooltip { visible: powerSwitch.hovered; text: root.toggleHint }
          }
        }

        Kit.SgSeparator { width: parent.width }

        Column {
          id: connectedList
          visible: root.connectedDevices.length > 0
          width: parent.width
          spacing: 2
          SectionLabel { text: PebbleText.t("Connected") }
          Repeater {
            model: root.connectedRows
            DeviceRow {
              required property var modelData
              required property int index
              width: connectedList.width
              dev: modelData
              rowIndex: index
              sectionName: "connected"
              isDiscovered: false
            }
          }
        }

        // Paired, then whatever the scan found. ListView, not a Flickable: it
        // owns the scroll position, keeps the current row visible on j/k and
        // re-clamps itself when discovery shortens the list.
        ListView {
          id: deviceListView
          visible: root.scrollRows.length > 0
          width: parent.width
          height: Math.min(contentHeight, 280)
          spacing: 0
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          model: root.scrollRows
          currentIndex: root.scrollRowIndex
          // Deferred by a turn: scrollRows is rebuilt every time discovery
          // reports, and swapping the model resets the view under the call.
          onCurrentIndexChanged: if (currentIndex >= 0) Qt.callLater(keepCurrentVisible)
          function keepCurrentVisible() {
            if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
          }

          delegate: Item {
            required property var modelData
            required property int index
            readonly property string sectionTitle: root.scrollSectionTitle(index)
            width: ListView.view.width
            height: delegateColumn.implicitHeight + 2

            Column {
              id: delegateColumn
              width: parent.width
              spacing: 0
              Item { visible: index > 0 && sectionTitle !== ""; width: 1; height: visible ? 14 : 0 }
              SectionLabel { visible: sectionTitle !== ""; height: visible ? 22 : 0; text: sectionTitle }
              DeviceRow {
                width: parent.width
                dev: modelData.dev
                rowIndex: modelData.indexInSection
                sectionName: modelData.section
                isDiscovered: modelData.section === "discovered"
              }
            }
          }
        }

        Text {
          visible: !root.adapter || !root.adapter.enabled
          x: 8
          width: parent.width - 16
          text: !root.adapter ? PebbleText.t("No Bluetooth adapter") : PebbleText.t("Turn Bluetooth on to see your devices")
          textFormat: Text.PlainText
          wrapMode: Text.WordWrap
          color: Kit.SgTheme.faint
          font.family: Kit.SgTheme.font
          font.pixelSize: 13
        }

        Kit.SgSeparator { visible: !!root.adapter && root.adapter.enabled; width: parent.width }

        // ---------- Footer: pair, and the scan's progress ----------
        Column {
          visible: !!root.adapter && root.adapter.enabled
          width: parent.width
          spacing: 2
          FooterRow {
            width: parent.width
            iconPath: "M12 5v14M5 12h14"
            label: PebbleText.t("Pair new device")
            tooltip: PebbleText.t("Scan for devices nearby")
            onClicked: {
              root.owesDiscoveryStop = true
              if (root.adapter && !root.adapter.discovering) root.adapter.discovering = true
            }
          }
          FooterRow {
            width: parent.width
            iconPath: "M12 4a8 8 0 0 1 8 8"
            trackPath: "M4,12a8,8 0 1 0 16,0a8,8 0 1 0 -16,0"
            label: root.adapter && root.adapter.discovering ? PebbleText.t("Scanning for devices…") : PebbleText.t("Not scanning")
            quiet: true
            meta: root.discoveredDevices.length + PebbleText.t(" found")
            interactive: false
          }
        }
      }
    }
  }

  // Device row (Paper Q1): 34 tall, radius 11. The connected device is the
  // armed row with its battery; paired ones say "Not connected". Click
  // connects or disconnects; hover reveals Forget. Pending state is owned by
  // the panel so it survives rows moving between sections.
  component DeviceRow: Item {
    id: row
    required property var dev
    required property int rowIndex
    required property string sectionName
    required property bool isDiscovered

    readonly property bool isConnected: dev && dev.connected
    readonly property int devState: dev && dev.state !== undefined ? dev.state : -1
    readonly property string action: root.pendingAction(dev ? dev.address : "")
    readonly property string actionTooltip: {
      if (!dev) return ""
      if (isConnected) return PebbleText.t("Disconnect")
      if (isDiscovered) return PebbleText.t("Pair")
      return PebbleText.t("Connect")
    }
    readonly property bool rowSelected: root.cursorActive && root.focusSection === sectionName && root.selectedIndex === rowIndex
    readonly property bool hasCursor: rowSelected && !root.actionFocused
    readonly property bool forgetAvailable: (sectionName === "known" || sectionName === "connected") && !isDiscovered
    readonly property bool showForgetButton: forgetAvailable && (rowMouse.containsMouse || forgetMouse.containsMouse || rowSelected)
    readonly property bool armed: sectionName === "connected"
    readonly property bool hot: rowMouse.containsMouse || forgetMouse.containsMouse

    readonly property string statusText: {
      if (!dev) return ""
      if (action === "forgetting") return PebbleText.t("Forgetting…")
      if (action === "disconnecting" || devState === 2) return PebbleText.t("Disconnecting…")
      if (isConnected) return dev.batteryAvailable ? "" : (sectionName === "connected" ? "" : PebbleText.t("Connected"))
      if (action === "connecting" || devState === 3 || dev.pairing === true) return PebbleText.t("Connecting…")
      if (isDiscovered) return ""
      return PebbleText.t("Not connected")
    }

    implicitHeight: 34
    height: 34

    Rectangle {
      anchors.fill: parent
      radius: Kit.SgTheme.radius
      color: row.armed ? (row.hot ? Kit.SgTheme.ctlHoverFill : Kit.SgTheme.ctlFill) : row.hot ? Kit.SgTheme.ghostHover : "transparent"
      border.width: row.armed || row.hasCursor ? 1 : 0
      border.color: row.hasCursor ? Kit.SgTheme.focus : row.hot ? Kit.SgTheme.ctlHoverBorder : Kit.SgTheme.ctlBorder
      Kit.SolidEdge { force: true; shown: row.armed; edgeColor: "transparent"; rimColor: Kit.SgTheme.ctlTop }
    }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: row.dev ? Qt.PointingHandCursor : Qt.ArrowCursor
      onContainsMouseChanged: if (containsMouse) {
        root.focusSection = row.sectionName
        root.selectedIndex = row.rowIndex
        root.actionFocused = false
      }
      onClicked: function(mouse) {
        var dev = root.deviceFor(row)
        if (!dev) return
        if (mouse.button === Qt.RightButton) {
          if (row.isConnected) root.disconnectDevice(dev)
          else if (!row.isDiscovered) root.forgetDevice(dev)
          return
        }
        if (row.isConnected) root.disconnectDevice(dev)
        else root.connectDevice(dev)
      }
    }
    Kit.SgTooltip { visible: row.actionTooltip !== "" && rowMouse.containsMouse; text: row.actionTooltip }

    Row {
      x: row.armed ? 8 : 9
      width: parent.width - 2 * x
      height: parent.height
      spacing: 10
      Kit.SgIcon {
        anchors.verticalCenter: parent.verticalCenter
        size: 16
        path: root.deviceIconPath(row.dev)
        color: row.armed || row.hot ? Kit.SgTheme.text : Kit.SgTheme.muted
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - 16 - 10 - tail.width - 10
        text: root.deviceLabel(row.dev) || PebbleText.t("Device")
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: row.armed || row.hot ? Kit.SgTheme.text : Kit.SgTheme.textSoft
        font.family: Kit.SgTheme.font
        font.pixelSize: 13
        font.weight: Font.Medium
      }
      Row {
        id: tail
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10
        Text {
          visible: text !== "" && !row.showForgetButton
          anchors.verticalCenter: parent.verticalCenter
          text: row.statusText
          textFormat: Text.PlainText
          color: Kit.SgTheme.faint
          font.family: Kit.SgTheme.font
          font.pixelSize: 12
        }
        Kit.SgIcon {
          visible: row.isConnected && !!row.dev && row.dev.batteryAvailable && !row.showForgetButton
          anchors.verticalCenter: parent.verticalCenter
          size: 16
          path: "M5,7.5h11a2.5,2.5 0 0 1 2.5,2.5v4a2.5,2.5 0 0 1 -2.5,2.5h-11a2.5,2.5 0 0 1 -2.5,-2.5v-4a2.5,2.5 0 0 1 2.5,-2.5zM21.5 11v2M6 10.5v3M9 10.5v3M12 10.5v3"
          color: Kit.SgTheme.muted
        }
        Text {
          visible: row.isConnected && !!row.dev && row.dev.batteryAvailable && !row.showForgetButton
          anchors.verticalCenter: parent.verticalCenter
          width: 30
          horizontalAlignment: Text.AlignRight
          text: row.dev ? Math.round(row.dev.battery * 100) + "%" : ""
          textFormat: Text.PlainText
          color: Kit.SgTheme.muted
          font.family: Kit.SgTheme.mono
          font.pixelSize: 11
        }
        Item {
          visible: row.showForgetButton
          width: 14
          height: 14
          anchors.verticalCenter: parent.verticalCenter
          Kit.SgIcon {
            size: 14
            name: "close"
            color: forgetMouse.containsMouse || (row.rowSelected && root.actionFocused) ? Kit.SgTheme.danger : Kit.SgTheme.faint
          }
          MouseArea {
            id: forgetMouse
            anchors.fill: parent
            anchors.margins: -6
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onContainsMouseChanged: if (containsMouse) {
              root.focusSection = row.sectionName
              root.selectedIndex = row.rowIndex
              root.actionFocused = true
            }
            onClicked: {
              var dev = root.deviceFor(row)
              if (dev) root.forgetDevice(dev)
            }
          }
          Kit.SgTooltip { visible: forgetMouse.containsMouse; text: PebbleText.t("Forget") }
        }
      }
    }
  }

  // A 34px footer row (Paper Q1 "Pair new device", "Scanning for devices…").
  component FooterRow: Item {
    id: fr
    property string iconPath: ""
    property string trackPath: ""
    property string label: ""
    property string meta: ""
    property bool quiet: false
    property bool interactive: true
    property string tooltip: ""
    signal clicked()
    readonly property bool hot: interactive && frMouse.containsMouse
    height: 34
    Rectangle {
      anchors.fill: parent
      radius: Kit.SgTheme.radius
      color: fr.hot ? Kit.SgTheme.ghostHover : "transparent"
    }
    Row {
      x: 9
      width: parent.width - 18
      height: parent.height
      spacing: 10
      Item {
        width: 16
        height: 16
        anchors.verticalCenter: parent.verticalCenter
        Kit.SgIcon {
          visible: fr.trackPath !== ""
          size: 16
          path: fr.trackPath
          color: Kit.SgTheme.light ? Qt.rgba(0.16, 0.18, 0.22, 0.18) : "#4a4a4a"
        }
        Kit.SgIcon { size: 16; path: fr.iconPath; color: fr.hot ? Kit.SgTheme.text : Kit.SgTheme.muted }
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - 26 - (metaText.visible ? metaText.width + 10 : 0)
        text: fr.label
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: fr.quiet ? Kit.SgTheme.faint : fr.hot ? Kit.SgTheme.text : Kit.SgTheme.textSoft
        font.family: Kit.SgTheme.font
        font.pixelSize: 13
        font.weight: fr.quiet ? Font.Normal : Font.Medium
      }
      Text {
        id: metaText
        visible: fr.meta !== ""
        anchors.verticalCenter: parent.verticalCenter
        text: fr.meta
        textFormat: Text.PlainText
        color: Kit.SgTheme.faint
        font.family: Kit.SgTheme.mono
        font.pixelSize: 11
      }
    }
    MouseArea {
      id: frMouse
      anchors.fill: parent
      enabled: fr.interactive
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: fr.clicked()
    }
    Kit.SgTooltip { visible: fr.tooltip !== "" && frMouse.containsMouse; text: fr.tooltip }
  }

  // A section label over a list (Paper Q1): 12 medium, 8 in, 6 below.
  component SectionLabel: Item {
    property alias text: sl.text
    width: parent ? parent.width : 0
    height: 22
    Text {
      id: sl
      x: 8
      textFormat: Text.PlainText
      color: Kit.SgTheme.faint
      font.family: Kit.SgTheme.font
      font.pixelSize: 12
      font.weight: Font.Medium
    }
  }
}
