import "../denon.bar/panels" as Geometry
import "../denon.bar/panels" as Motion
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "omarchy.workspaces"

  function workspaceById(id) {
    var values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) {
      if (values[i].id === id) return values[i]
    }

    return null
  }

  // Omarchy 4.5 gives every monitor its own workspaces 1-10, numbered by
  // Hyprland in a block of ten per monitor (1-10, 11-20, ...; see 4.5's
  // default/hypr/monitor-workspaces.lua), and records each connector's block
  // in a file under ~/.local/state/omarchy. While that file lists any
  // monitor, each bar shows its own monitor's block, labelled 1-10, as the
  // 4.5 bar does. Without it (Omarchy 4.0.6) the widget keeps showing
  // workspaces 1-10 and the focused one, exactly as before.
  readonly property int slots: 10
  property var blocks: ({})
  readonly property bool perMonitor: Object.keys(root.blocks).length > 0

  readonly property var monitor: {
    var window = root.QsWindow.window
    var screen = window ? window.screen : null
    return screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor
  }
  readonly property string monitorName: root.monitor ? root.monitor.name : ""

  function readBlocks(text) {
    var next = {}
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var fields = lines[i].split("\t")
      var block = parseInt(fields[0], 10)
      if (fields.length >= 3 && fields[1] !== "" && !isNaN(block)) next[fields[1]] = block
    }
    root.blocks = next
  }

  // Omarchy 4.6 moved the file to monitors/workspaces; 4.5 has it at
  // monitor-workspaces. The new one wins, as an update can leave the old behind.
  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy"

  FileView {
    id: blocksFile
    path: root.stateDir + "/monitors/workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readBlocks(text())
    onLoadFailed: oldBlocksFile.reload()
  }

  FileView {
    id: oldBlocksFile
    path: root.stateDir + "/monitor-workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: blocksFile.reload()
    onLoaded: if (!blocksFile.loaded) root.readBlocks(text())
    onLoadFailed: if (!blocksFile.loaded) root.readBlocks("")
  }

  function blockOf(id) {
    return Math.floor((id - 1) / root.slots)
  }

  function slotOf(id) {
    return (id - 1) % root.slots + 1
  }

  function labelFor(id) {
    if (!(id > 0)) return ""
    var number = root.perMonitor ? root.slotOf(id) : id
    return number === 10 ? "0" : String(number)
  }

  // The workspace this bar marks: the one its monitor shows with per-monitor
  // workspaces, otherwise the focused one, as before.
  readonly property int shownId: {
    if (root.perMonitor) return root.monitor && root.monitor.activeWorkspace ? root.monitor.activeWorkspace.id : -1
    return Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : -1
  }

  // Until Hyprland has written this monitor's line, the workspace it shows
  // is in its own block.
  readonly property int block: {
    if (!root.perMonitor) return 0
    var known = root.blocks[root.monitorName]
    if (known !== undefined) return known
    return root.shownId > 0 ? root.blockOf(root.shownId) : 0
  }

  function workspaceIds() {
    if (!root.perMonitor) {
      var ids = [1, 2, 3, 4, 5]
      var values = Hyprland.workspaces.values

      for (var i = 0; i < values.length; i++) {
        var id = values[i].id
        if (id > 0 && id <= 10 && ids.indexOf(id) === -1) ids.push(id)
      }

      ids.sort(function(left, right) { return left - right })
      return ids
    }

    // The first five of the monitor's own block and any of the rest that
    // exist, then guests: workspaces of an unplugged monitor parked here.
    var base = root.block * root.slots
    var own = [base + 1, base + 2, base + 3, base + 4, base + 5]
    var guests = []
    var all = Hyprland.workspaces.values
    for (var j = 0; j < all.length; j++) {
      var wid = all[j].id
      if (wid <= 0) continue
      if (root.blockOf(wid) === root.block) {
        if (own.indexOf(wid) === -1) own.push(wid)
      } else if (all[j].monitor && all[j].monitor.name === root.monitorName) {
        guests.push(wid)
      }
    }
    own.sort(function(left, right) { return left - right })
    guests.sort(function(left, right) { return left - right })
    return own.concat(guests)
  }

  function dispatch(expression) {
    if (root.bar) root.bar.run("hyprctl dispatch " + Util.shellQuote(expression))
  }

  function focusWorkspace(id) {
    if (!root.bar) return
    // o.workspaces is defined by the same 4.5 Hyprland config that writes
    // the blocks file; it focuses this bar's monitor first.
    if (root.perMonitor && root.monitorName !== "" && root.blockOf(id) === root.block)
      root.dispatch("o.workspaces.focus(" + root.slotOf(id) + ", \"" + root.monitorName + "\")")
    else
      root.dispatch("hl.dsp.focus({ workspace = \"" + id + "\" })")
  }

  // Scrolling over the rail steps one workspace per notch (a touchpad adds
  // its small deltas up to a notch's worth) and holds at either end. Steps
  // count from where the last scroll asked to go, not from what Hyprland has
  // reported yet, so a quick flick of several notches isn't lost while the
  // switch is in flight; the pill's springs keep their speed across them.
  property real wheelAccumulator: 0
  property int pendingId: -1
  onShownIdChanged: if (root.shownId === root.pendingId) root.pendingId = -1
  Timer { id: pendingReset; interval: 600; onTriggered: root.pendingId = -1 }

  function scrollWorkspaces(delta) {
    var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
    root.wheelAccumulator = wheel.remainder
    if (wheel.steps === 0) return
    var list = root.ids
    var from = root.pendingId > 0 && list.indexOf(root.pendingId) !== -1 ? root.pendingId : root.shownId
    var index = list.indexOf(from)
    if (index === -1) return
    var next = list[Math.max(0, Math.min(list.length - 1, index - wheel.steps))]
    if (next === from) return
    root.pendingId = next
    pendingReset.restart()
    root.focusWorkspace(next)
  }

  // The slots live in a ListModel that is synced, not replaced, when the
  // workspace list changes, so existing slots keep their delegates (a plain
  // JS array model rebuilds every one). A workspace that appears opens its
  // place from nothing; one that goes is marked leaving, closes its place on
  // the same spring, and only then is removed.
  ListModel { id: slotModel }
  property bool slotsPrimed: false

  function syncSlots() {
    var want = root.ids
    var kept = []
    for (var i = 0; i < slotModel.count; i++) {
      var entry = slotModel.get(i)
      var wanted = want.indexOf(entry.wsId) !== -1
      if (entry.leaving !== !wanted) slotModel.setProperty(i, "leaving", !wanted)
      if (wanted) kept.push(entry.wsId)
    }
    // If the slots we keep are no longer in the wanted order (workspaces
    // moved between monitors), start over rather than animate a shuffle.
    var order = want.filter(function(id) { return kept.indexOf(id) !== -1 })
    if (order.join(",") !== kept.join(",")) {
      slotModel.clear()
      for (var r = 0; r < want.length; r++) slotModel.append({ wsId: want[r], leaving: false, fresh: false })
      return
    }
    for (var j = 0; j < want.length; j++) {
      if (kept.indexOf(want[j]) !== -1) continue
      // Insert just after the slot of the workspace before it.
      var at = 0
      if (j > 0) {
        for (var k = 0; k < slotModel.count; k++) if (slotModel.get(k).wsId === want[j - 1]) { at = k + 1; break }
      }
      slotModel.insert(at, { wsId: want[j], leaving: false, fresh: root.slotsPrimed })
      kept.push(want[j])
    }
  }

  function dropSlot(id) {
    for (var i = 0; i < slotModel.count; i++) {
      var entry = slotModel.get(i)
      if (entry.wsId === id && entry.leaving) { slotModel.remove(i); return }
    }
  }

  onIdsChanged: root.syncSlots()
  Component.onCompleted: { root.syncSlots(); Qt.callLater(function() { root.slotsPrimed = true }) }

  // Omarchy 4.5's layout commands call `omarchy-shell omarchy.workspaces
  // refresh`. This widget draws no layout glyph, so a refresh re-reads the
  // blocks and asks Hyprland for its monitors and workspaces. Those are
  // shared by every bar, and each bar's FileView watches the blocks file, so
  // the one instance that owns the IPC target is enough.
  function refresh() {
    blocksFile.reload()
    Hyprland.refreshMonitors()
    Hyprland.refreshWorkspaces()
  }

  IpcHandler {
    target: "omarchy.workspaces"

    function refresh(): void { root.refresh() }
  }

  // Quickshell credits every workspace switch to the focused monitor and
  // misses workspaces moved between monitors, so with per-monitor blocks ask
  // Hyprland again, as the 4.5 bar does. Single-block mode is untouched.
  Connections {
    target: Hyprland
    enabled: root.perMonitor
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      var switched = name === "workspacev2" && root.monitor !== null && root.monitor.focused
      if (switched || name === "moveworkspacev2" || name === "changeworkspaceid") {
        Hyprland.refreshMonitors()
        Hyprland.refreshWorkspaces()
      }
    }
  }

  readonly property real trailingGap: root.vertical || tideRail ? 0 : Style.spaceReal(1.5)
  // Pebble Shell rail (Paper "Fan" iteration): a recessed capsule track,
  // empty workspaces as dots, the focused one a tall accent pill with its
  // number. The chip below is that pill; rows spring between 16 and 50px.
  // A top or bottom rail lays the same track on its side (tideRow).
  readonly property bool tideRail: Motion.PanelMotion.tide
  readonly property bool tideRow: tideRail && !root.vertical
  readonly property real trackPad: tideRail ? Style.space(7) : 0
  readonly property var ids: workspaceIds()
  readonly property int focusedIndex: shownId > 0 ? ids.indexOf(shownId) : -1

  // Depth plugin link (personal; not part of the released plugin): the focus
  // chip takes the windows' material. Raised = an accent pebble standing on
  // the pill; Recessed = a socket pressed into it; Depth off = flat tint.
  property var depthSettings: ({})
  readonly property bool lightTheme: Commons.Color.bar.background.hslLightness > 0.55
  readonly property bool depthOn: depthSettings.enabled === true
  readonly property string material: !depthOn ? "flat" : depthSettings.style === "raised" ? "raised" : "recessed"
  readonly property var depthProfile: {
    var style = depthSettings.styles ? depthSettings.styles[material === "raised" ? "raised" : "recessed"] : null
    return style ? (style[lightTheme ? "light" : "dark"] || {}) : {}
  }
  function depthValue(key, fallback) { var n = Number(depthProfile[key]); return isNaN(n) ? fallback : Math.max(0, Math.min(1, n)) }
  readonly property real height01: depthValue("win_depth", 0.6)
  readonly property real sheen01: depthValue("win_lip", 0.6)
  // Solid Glass: the chip is the ink, the one solid pane; colour is kept for
  // what it means.
  readonly property bool solid: Geometry.SolidGlass.on
  readonly property color accent: solid ? Geometry.SolidGlass.primary : Commons.Color.accent
  readonly property real recessNight: {
    var c = Commons.Color.bar.background
    var brightness = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
    var t = lightTheme ? 0 : Math.max(0, Math.min(1, (0.12 - brightness) / 0.085))
    return t * t * (3 - 2 * t)
  }

  FileView {
    path: Quickshell.env("HOME") + "/.config/omarchy/recess.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { try { root.depthSettings = JSON.parse(text()) } catch (e) { root.depthSettings = {} } }
  }

  implicitWidth: grid.implicitWidth + trailingGap + (tideRow ? trackPad * 2 : 0)
  implicitHeight: grid.implicitHeight + (tideRow ? 0 : trackPad * 2)

  Rectangle {
    id: track
    visible: root.tideRail
    width: root.tideRow ? root.width : Style.space(28)
    height: root.tideRow ? Style.space(28) : root.height
    x: root.tideRow ? 0 : (root.barSize - width) / 2
    y: root.tideRow ? (root.height - height) / 2 : 0
    radius: Geometry.DesktopShape.control(Math.min(width, height) / 2)
    color: root.solid ? Geometry.SolidGlass.well : root.lightTheme ? Qt.rgba(0, 0, 0, 0.07) : Qt.rgba(0, 0, 0, 0.3)
    // Solid Glass: a groove, shaded under its upper lip and lit along the lower.
    Geometry.SolidEdge { kind: "well" }
    // Shade cast down from the rim, and a faint lit lip at the bottom.
    Rectangle {
      visible: !root.solid
      anchors.fill: parent
      radius: parent.radius
      gradient: Gradient {
        GradientStop { position: 0; color: Qt.rgba(0, 0, 0, root.lightTheme ? 0.12 : 0.35) }
        GradientStop { position: root.tideRow ? 0.3 : 0.12; color: "transparent" }
        GradientStop { position: root.tideRow ? 0.8 : 0.92; color: "transparent" }
        GradientStop { position: 1; color: Qt.rgba(1, 1, 1, root.lightTheme ? 0.35 : 0.06) }
      }
    }
  }

  // ---------------------------------------------------------- focus chip
  // Two edges, two springs (after shoji-bar-4's workspace pill): the edge in
  // front of the travel chases the new number on a quick spring, the edge
  // behind follows on a slow one. The gap between them is the stretch, so
  // the chip reaches out, then gathers itself in behind, like a caterpillar.
  // Both springs are integrated here per real frame and keep their velocity
  // when you switch again mid-flight; only the roles swap if you reverse.
  Item {
    id: chip
    // On the rail the chip carries its own number and stretches over its
    // neighbours, so it draws above their dots (it takes no input, so clicks
    // still reach the slots). Elsewhere the slots' numerals sit on top of it.
    z: root.tideRail ? 1 : 0
    // Raised: a 22px pebble (a true circle at rest, a capsule while it
    // stretches). Recessed/flat: the original 23×22 rounded socket.
    readonly property bool round: root.material === "raised" || root.tideRail
    readonly property real baseW: root.tideRail ? Style.space(root.tideRow ? 40 : 22) : round ? 22 : 23
    readonly property real baseH: root.tideRail ? Style.space(root.tideRow ? 22 : 40) : 22
    readonly property Item target: {
      var count = repeater.count
      for (var i = 0; i < count; i++) {
        var slot = repeater.itemAt(i)
        if (slot && slot.wsId === root.shownId && !slot.leaving) return slot
      }
      return null
    }
    readonly property real targetC: target ? (root.vertical ? grid.y + target.y + target.height / 2 : grid.x + target.x + target.width / 2) : (lo + hi) / 2
    // Size along the direction of travel at rest, and across it.
    readonly property real along: root.vertical ? baseH : baseW
    readonly property real across: root.vertical ? baseW : baseH
    readonly property real goalLo: targetC - along / 2
    readonly property real goalHi: targetC + along / 2
    property real lo: 0
    property real hi: 0
    property real vLo: 0
    property real vHi: 0
    // +1 while travelling toward larger x/y (the hi edge leads), -1 back.
    property int heading: 1
    property bool ready: false

    // shoji-bar-4's pair: lead 900 at damping ratio 0.7 (a quick reach with a
    // ~5% overshoot), trail 260 at 0.85 (slower, settles almost without one).
    // Damping = 2 * ratio * sqrt(stiffness).
    readonly property real leadK: 900
    readonly property real leadC: 42
    readonly property real trailK: 260
    readonly property real trailC: 27.4
    readonly property bool moving: lo !== goalLo || hi !== goalHi || vLo !== 0 || vHi !== 0

    function settle() { lo = goalLo; hi = goalHi; vLo = 0; vHi = 0 }
    function step(dt) {
      var n = Math.max(1, Math.ceil(dt / 0.004)), h = dt / n
      var hiLeads = heading > 0
      var kLo = hiLeads ? trailK : leadK, cLo = hiLeads ? trailC : leadC
      var kHi = hiLeads ? leadK : trailK, cHi = hiLeads ? leadC : trailC
      var a = lo, va = vLo, b = hi, vb = vHi, ga = goalLo, gb = goalHi
      for (var i = 0; i < n; i++) {
        va += (kLo * (ga - a) - cLo * va) * h
        a += va * h
        vb += (kHi * (gb - b) - cHi * vb) * h
        b += vb * h
      }
      if (Math.abs(ga - a) < 0.05 && Math.abs(va) < 1) { a = ga; va = 0 }
      if (Math.abs(gb - b) < 0.05 && Math.abs(vb) < 1) { b = gb; vb = 0 }
      // The leading edge's overshoot must never pass the trailing one.
      var minLen = along * 0.6
      if (b - a < minLen) { var m = (a + b) / 2; a = m - minLen / 2; b = m + minLen / 2 }
      lo = a; vLo = va; hi = b; vHi = vb
    }
    FrameAnimation {
      running: chip.ready && chip.moving
      onTriggered: chip.step(Math.min(frameTime > 0 ? frameTime : 1 / 60, 1 / 30))
    }

    onTargetCChanged: {
      // Animations off (omarchy toggle animations): jump straight there.
      if (!ready || Style.duration(100) === 0) { settle(); return }
      var c = (lo + hi) / 2
      if (Math.abs(targetC - c) > 0.5) heading = targetC > c ? 1 : -1
    }
    Component.onCompleted: {
      settle()
      shownLabel = root.labelFor(root.shownId)
      Qt.callLater(function() { chip.settle(); chip.ready = true })
    }

    // The chip spans its two edges, and thins a little across the travel as
    // it stretches (at most 8%), the way a stretched drop would.
    readonly property real len: hi - lo
    readonly property real mid: (lo + hi) / 2
    readonly property real thin: Math.min(across * 0.08, Math.max(0, len - along) * 0.05)
    readonly property real w: root.vertical ? across - thin : len
    readonly property real h: root.vertical ? len : across - thin

    // The number travels with the chip instead of switching ahead of it: the
    // old one is shown until the chip is under way, then slides out the back
    // as the new one slides in from the front. It is driven by how far the
    // chip has actually gone, so it follows the springs, mid-flight redirects
    // included, and needs no timer of its own.
    property string shownLabel: ""
    property string leavingLabel: ""
    property real fromC: 0
    readonly property real progress: {
      var span = targetC - fromC
      if (Math.abs(span) < 1) return 1
      return Math.max(0, Math.min(1, (mid - fromC) / span))
    }
    function smooth(e0, e1, x) { var t = Math.max(0, Math.min(1, (x - e0) / (e1 - e0))); return t * t * (3 - 2 * t) }
    readonly property real labelIn: leavingLabel === "" ? 1 : smooth(0.35, 0.8, progress)
    readonly property real labelOut: leavingLabel === "" ? 0 : 1 - smooth(0.1, 0.5, progress)
    // Cleared once the chip comes to rest, not when progress reads 1: right
    // after the switch the target hasn't moved yet, which also reads as 1.
    onMovingChanged: if (!moving) leavingLabel = ""

    Connections {
      target: root
      function onShownIdChanged() {
        var next = root.labelFor(root.shownId)
        if (next === chip.shownLabel) return
        if (!chip.ready || Style.duration(100) === 0) { chip.shownLabel = next; chip.leavingLabel = ""; return }
        // Mid-change, whichever number is mostly showing is the one leaving.
        chip.leavingLabel = chip.leavingLabel !== "" && chip.labelIn < 0.5 ? chip.leavingLabel : chip.shownLabel
        chip.shownLabel = next
        chip.fromC = chip.mid
      }
    }
    // Rest on whole device pixels so the edges stay crisp at fractional scale.
    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
    function snap(v) { return Math.round(v * dpr) / dpr }
    width: snap(w)
    height: snap(h)
    x: snap(root.vertical ? (root.barSize - w) / 2 : mid - w / 2)
    y: snap(root.vertical ? mid - h / 2 : (root.barSize - h) / 2)
    opacity: target ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    property real radius: Geometry.DesktopShape.control(round ? height / 2 : Math.min(7, height / 2))
    Behavior on radius { SpringAnimation { spring: 3; damping: 0.3; epsilon: 0.05 } }

    // Raised: a small drop shadow, cut away under the translucent pebble.
    OutsideShadow {
      visible: root.material === "raised"
      anchors.fill: parent
      radius: chip.radius
      offsetY: 1 + 1.5 * root.height01
      blur: 3 + 4 * root.height01
      color: Qt.rgba(0, 0, 0, root.lightTheme ? 0.1 + 0.15 * root.height01 : 0.3 + 0.3 * root.height01)
    }

    Rectangle {
      id: body
      anchors.fill: parent
      radius: chip.radius
      antialiasing: true
      color: root.tideRail ? root.accent
        : root.material === "raised"
        ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, root.lightTheme ? 0.78 : 0.62)
        : root.material === "recessed"
          ? Qt.rgba(root.accent.r * 0.45, root.accent.g * 0.45, root.accent.b * 0.45, root.lightTheme ? 0.3 : 0.45)
          : Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.40)
      Behavior on color { ColorAnimation { duration: 240; easing.type: Easing.OutCubic } }
      Geometry.SolidEdge { kind: "ink"; shown: root.tideRail }

      // Raised: convex sheen, lit on top and shaded at the bottom.
      Rectangle {
        visible: root.material === "raised"
        anchors.fill: parent
        radius: parent.radius
        gradient: Gradient {
          GradientStop { position: 0; color: Qt.rgba(1, 1, 1, root.sheen01 * (root.lightTheme ? 0.4 : 0.26)) }
          GradientStop { position: 0.55; color: "transparent" }
          GradientStop { position: 1; color: Qt.rgba(0, 0, 0, root.height01 * (root.lightTheme ? 0.1 : 0.22)) }
        }
      }
      // Recessed: shade cast down from the top edge inside the socket.
      Rectangle {
        visible: root.material === "recessed"
        anchors.fill: parent
        radius: parent.radius
        gradient: Gradient {
          GradientStop { position: 0; color: Qt.rgba(0, 0, 0, root.height01 * (root.lightTheme ? 0.3 : 0.6)) }
          GradientStop { position: 0.45 - 0.12 * root.recessNight; color: "transparent" }
        }
      }
    }

    // Incoming number: arrives from the side the chip is heading to.
    ChipLabel {
      text: chip.shownLabel
      opacity: chip.labelIn
      shift: (1 - chip.labelIn) * Style.space(9) * chip.heading
    }
    // Outgoing number: drifts out the back as it fades.
    ChipLabel {
      visible: root.tideRail && chip.leavingLabel !== ""
      text: chip.leavingLabel
      opacity: chip.labelOut
      shift: -(1 - chip.labelOut) * Style.space(9) * chip.heading
    }

    // One continuous rim, top to bottom: a pebble catches the light on top and
    // darkens into its lower edge; a socket carries the cut on top and a faint
    // lit lip at the bottom.
    RimRing {
      visible: root.material !== "flat"
      anchors.fill: parent
      radius: chip.radius
      readonly property real topA: root.material === "raised" ? root.sheen01 * (root.lightTheme ? 0.95 : 0.5) : root.height01 * (root.lightTheme ? 0.3 : 0.7)
      readonly property real bottomA: root.material === "raised"
        ? (root.lightTheme ? 0.12 + 0.12 * root.height01 : 0.3 + 0.3 * root.height01)
        : root.sheen01 * (root.lightTheme ? 0.85 : 0.16 + 0.1 * root.recessNight)
      c0: root.material === "raised" ? Qt.rgba(1, 1, 1, topA) : Qt.rgba(0, 0, 0, topA)
      c1: root.material === "raised" ? Qt.rgba(1, 1, 1, topA * 0.45) : Qt.rgba(0, 0, 0, topA * 0.4)
      c2: root.material === "raised" ? Qt.rgba(1, 1, 1, topA * 0.12) : "transparent"
      c3: root.material === "raised" ? Qt.rgba(0, 0, 0, bottomA * 0.45) : Qt.rgba(1, 1, 1, bottomA * 0.35)
      c4: root.material === "raised" ? Qt.rgba(0, 0, 0, bottomA) : Qt.rgba(1, 1, 1, bottomA)
    }
  }

  // A workspace number inside the chip, offset along the direction of travel.
  component ChipLabel: Text {
    property real shift: 0
    visible: root.tideRail
    textFormat: Text.PlainText
    x: (chip.width - width) / 2 + (root.vertical ? 0 : shift)
    y: (chip.height - height) / 2 + (root.vertical ? shift : 0)
    color: root.solid ? Geometry.SolidGlass.primaryFg : root.lightTheme ? "white" : Commons.Color.background
    font.family: root.bar ? root.bar.fontFamily : Style.font.family
    font.pixelSize: Style.space(11)
    font.weight: Font.Bold
    renderType: Text.NativeRendering
  }

  // Shows one item only where another is opaque (or clear, when inverted).
  component AlphaMask: ShaderEffect {
    id: alphaMask
    property Item sourceItem
    property Item cutItem
    property bool invert: false
    readonly property real inverted: invert ? 1 : 0
    readonly property var source: ShaderEffectSource { sourceItem: alphaMask.sourceItem }
    readonly property var cut: ShaderEffectSource { sourceItem: alphaMask.cutItem }
    fragmentShader: Qt.resolvedUrl("mask.frag.qsb")
  }

  // A 1px rounded ring whose colour follows a five-stop vertical gradient.
  component RimRing: Item {
    id: rim
    property real radius: 0
    property color c0: "transparent"
    property color c1: "transparent"
    property color c2: "transparent"
    property color c3: "transparent"
    property color c4: "transparent"
    Rectangle {
      id: rimFill
      anchors.fill: parent
      visible: false
      gradient: Gradient {
        GradientStop { position: 0; color: rim.c0 }
        GradientStop { position: 0.3; color: rim.c1 }
        GradientStop { position: 0.55; color: rim.c2 }
        GradientStop { position: 0.8; color: rim.c3 }
        GradientStop { position: 1; color: rim.c4 }
      }
    }
    Rectangle {
      id: rimShape
      anchors.fill: parent
      visible: false
      radius: rim.radius
      color: "transparent"
      antialiasing: true
      border.width: 1
      border.color: "black"
    }
    AlphaMask { anchors.fill: parent; sourceItem: rimFill; cutItem: rimShape }
  }

  // A soft drop shadow cut away wherever the shape itself is.
  component OutsideShadow: Item {
    id: outside
    property real radius: 0
    property real offsetY: 2
    property real blur: 6
    property color color: Qt.rgba(0, 0, 0, 0.3)
    readonly property real pad: Math.ceil(blur + Math.abs(offsetY) + 2)
    Item {
      id: shadowSource
      x: -outside.pad; y: -outside.pad
      width: outside.width + outside.pad * 2; height: outside.height + outside.pad * 2
      visible: false
      RectangularShadow {
        x: outside.pad; y: outside.pad
        width: outside.width; height: outside.height
        radius: outside.radius
        offset.y: outside.offsetY
        blur: outside.blur
        spread: -1
        color: outside.color
      }
    }
    Item {
      id: shadowCut
      anchors.fill: shadowSource
      visible: false
      Rectangle {
        x: outside.pad; y: outside.pad
        width: outside.width; height: outside.height
        radius: outside.radius
        antialiasing: true
        color: "black"
      }
    }
    AlphaMask { anchors.fill: shadowSource; sourceItem: shadowSource; cutItem: shadowCut; invert: true }
  }

  GridLayout {
    id: grid
    anchors.fill: parent
    anchors.rightMargin: root.trailingGap + (root.tideRow ? root.trackPad : 0)
    anchors.leftMargin: root.tideRow ? root.trackPad : 0
    anchors.topMargin: root.tideRow ? 0 : root.trackPad
    anchors.bottomMargin: root.tideRow ? 0 : root.trackPad
    columns: root.vertical ? 1 : root.ids.length
    columnSpacing: root.vertical || root.tideRail ? 0 : Style.space(2)
    rowSpacing: root.vertical && !root.tideRail ? Style.space(2) : 0

    Repeater {
      id: repeater
      model: slotModel

      Item {
        id: workspaceDelegate
        required property int wsId
        required property bool leaving
        required property bool fresh

        readonly property var workspace: root.workspaceById(wsId)
        readonly property bool occupied: workspace !== null && workspace.toplevels.values.length > 0
        readonly property bool focused: root.shownId > 0 && root.shownId === wsId && !leaving

        // The slot's length along the rail is a spring too (critically damped
        // a touch under 1, so it settles without a visible bounce): the
        // focused slot widens from 14 to 46 as the pill arrives, a new
        // workspace opens its place from 0, and a leaving one closes to 0.
        readonly property real restSize: root.tideRail ? Style.space(focused ? 46 : 14)
          : root.vertical ? root.barSize : Style.space(23)
        readonly property real goal: leaving ? 0 : restSize
        // Set once on creation (not bound), so a change of restSize is
        // something to spring to rather than an instant jump.
        property real size: 0
        property real vel: 0
        property bool primed: false
        // How far the slot has opened, measured against an unfocused slot so
        // that growing for focus doesn't read as half-open.
        readonly property real openSize: root.tideRail ? Style.space(14) : restSize
        readonly property real presence: openSize > 0 ? Math.max(0, Math.min(1, size / openSize)) : 1
        readonly property real slotK: 520
        readonly property real slotC: 41 // damping ratio 0.9

        function step(dt) {
          var n = Math.max(1, Math.ceil(dt / 0.004)), h = dt / n
          var x = size, v = vel
          for (var i = 0; i < n; i++) {
            v += (slotK * (goal - x) - slotC * v) * h
            x += v * h
          }
          if (Math.abs(goal - x) < 0.05 && Math.abs(v) < 1) { x = goal; v = 0 }
          if (x < 0) { x = 0; v = 0 }
          vel = v
          size = x
        }
        FrameAnimation {
          running: workspaceDelegate.primed && (workspaceDelegate.size !== workspaceDelegate.goal || workspaceDelegate.vel !== 0)
          onTriggered: workspaceDelegate.step(Math.min(frameTime > 0 ? frameTime : 1 / 60, 1 / 30))
        }
        onGoalChanged: if (!primed || Style.duration(100) === 0) { size = goal; vel = 0 }
        onSizeChanged: if (leaving && size <= 0.5) Qt.callLater(root.dropSlot, wsId)
        onLeavingChanged: if (leaving && (!primed || Style.duration(100) === 0)) Qt.callLater(root.dropSlot, wsId)
        Component.onCompleted: {
          size = fresh ? 0 : restSize
          Qt.callLater(function() { workspaceDelegate.primed = true })
        }

        implicitWidth: root.vertical ? root.barSize : size
        implicitHeight: root.vertical ? size : root.barSize
        clip: presence < 1 && (fresh || leaving)

        Rectangle {
          visible: root.tideRail
          anchors.centerIn: parent
          width: Style.space(7); height: width; radius: width / 2
          color: Qt.rgba(root.bar ? root.bar.foreground.r : 1, root.bar ? root.bar.foreground.g : 1, root.bar ? root.bar.foreground.b : 1, workspaceDelegate.occupied ? 0.7 : 0.28)
          // Grows in with its place, rather than popping in at full size.
          scale: 0.4 + 0.6 * workspaceDelegate.presence
          opacity: workspaceDelegate.focused ? 0 : workspaceDelegate.presence
          Behavior on opacity { enabled: workspaceDelegate.primed && workspaceDelegate.presence >= 1; NumberAnimation { duration: Style.duration(160) } }
        }

        WidgetButton {
          id: workspaceButton
          anchors.fill: parent
          bar: root.bar
          enabled: !workspaceDelegate.leaving
          text: root.labelFor(workspaceDelegate.wsId)
          // WidgetButton centers a whole font line box and rounds its anchor
          // position. Digits have no descenders, and unequal side bearings
          // (especially 1 and 4), so that leaves their ink high and off-center.
          // Keep its existing hit target/tooltip/click registration, and draw
          // the numeral ourselves around the same center the chip targets.
          labelVisible: false
          opacity: (workspaceDelegate.occupied || workspaceDelegate.focused ? 1 : 0.5) * workspaceDelegate.presence
          horizontalMargin: 6
          verticalPadding: 6
          fixedWidth: parent.width
          fixedHeight: parent.height
          onPressed: function() { root.focusWorkspace(workspaceDelegate.wsId) }
          onWheelMoved: function(delta) { root.scrollWorkspaces(delta) }

          TextMetrics {
            id: digitMetrics
            font: numeral.font
            text: numeral.text
          }
          FontMetrics {
            id: digitFontMetrics
            font: numeral.font
          }
          Text {
            id: numeral
            readonly property rect ink: digitMetrics.tightBoundingRect
            text: workspaceButton.text
            textFormat: Text.PlainText
            font.family: workspaceButton.fontFamily
            font.pixelSize: workspaceButton.fontSize
            renderType: Text.NativeRendering
            visible: !root.tideRail
            // Center each glyph's ink horizontally; vertically, use a shared
            // cap-height baseline so curved digits keep their natural tiny
            // overshoot rather than jumping relative to their neighbors.
            // No center anchors: those round narrow glyphs away from the chip.
            x: (parent.width - ink.width) / 2 - ink.x
            y: (parent.height + digitFontMetrics.capitalHeight) / 2 - baselineOffset
            color: workspaceButton.active && workspaceButton.useActiveColor
              ? workspaceButton.activeColor : workspaceButton.foreground
            Behavior on color {
              enabled: !root.bar || root.bar.foregroundAnimationEnabled
              ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
            }
          }
        }
      }
    }
  }
}
