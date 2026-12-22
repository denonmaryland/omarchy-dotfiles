import "../../denon.bar/i18n"
import QtQuick
import Quickshell
import Quickshell.Io
import "../../denon.bar/panels" as Kit
import ".." as Settings
import "../../io.github.denonmaryland.tricky-tiles/lib/spring.js" as Spring

Column {
  id: body
  property var host: null
  readonly property string pluginDir: Quickshell.env("HOME") + "/.config/omarchy/plugins/io.github.denonmaryland.tricky-tiles"
  spacing: 28

  readonly property string helper: pluginDir + "/helpers/control.py"
  readonly property string settingsFile: ((Quickshell.env("XDG_CONFIG_HOME") || "").startsWith("/") ? Quickshell.env("XDG_CONFIG_HOME") : Quickshell.env("HOME") + "/.config") + "/omarchy/tricky-tiles.json"

  // ---- state, as the helper reports it -----------------------------------------
  property var values: ({enabled: true, preset: "spring", duration: 290, bounce: 15, travel: 30, focus_fade: true,
                         scope: "switching", workspace_axis: "vertical", swipes: false, swipe_horizontal: "windows",
                         swipe_vertical: "workspaces", tracking: "follow", wrap: false, sensitivity: 100,
                         power_saver: "off", fingers: "3", preview_windows: false})
  property var presets: ({})
  property var conflicts: []
  property var conflictsByFingers: null
  property var skipped: []
  property var monitor: null
  property string overrideName: ""
  property string layoutName: ""
  property bool animationsOff: false
  property bool loaded: false
  property bool installed: true
  property string message: ""
  property var draft: ({})             // slider values while dragging, for the preview
  property var pending: []
  property bool writing: false
  property int tab: 0                  // 0 Motion · 1 Swipes · 2 More
  property bool customOpen: false
  property bool comparing: false
  property bool compareOnce: false

  readonly property var effective: Object.assign({}, values, draft)
  readonly property var presetOrder: ["spring", "glide", "snappy", "lively", "reduced"]
  readonly property var presetHints: ({spring: PebbleText.t("Default"), glide: PebbleText.t("No overshoot"), snappy: PebbleText.t("Quick arrival"), lively: PebbleText.t("Visible bounce"), reduced: PebbleText.t("Least motion")})
  readonly property real distance: monitor && monitor.width ? monitor.width - 32 : 1500
  readonly property var stats: Spring.settle(effective.duration, effective.bounce, distance)
  readonly property var swipeInfo: Spring.swipeConflicts(conflicts, conflictsByFingers, values.fingers)
  readonly property bool hasConflicts: swipeInfo.list.length > 0 || (values.swipes && skipped.length > 0)
  readonly property bool axisLocked: values.swipes && (values.swipe_horizontal === "workspaces" || values.swipe_vertical === "workspaces")
  // The panel's swipe setups (SETUPS in control.py): both axes in one change.
  readonly property var setups: [
    {id: "both", horizontal: "windows", vertical: "workspaces", title: PebbleText.t("Windows and workspaces"), detail: PebbleText.t("Sideways for windows, up and down for workspaces"),
     path: "M4 12h16M7 9l-3 3 3 3M17 9l3 3-3 3M12 4v16M9 7l3-3 3 3M9 17l3 3 3-3"},
    {id: "side", horizontal: "workspaces", vertical: "off", title: PebbleText.t("Workspaces side to side"), detail: PebbleText.t("Up and down stay free for your own config"),
     path: "M4 12h16M8 8l-4 4 4 4M16 8l4 4-4 4"},
    {id: "vertical", horizontal: "off", vertical: "workspaces", title: PebbleText.t("Workspaces up and down"), detail: PebbleText.t("Sideways stays free for your own config"),
     path: "M12 4v16M8 8l4-4 4 4M8 16l4 4 4-4"}
  ]
  readonly property string currentSetup: {
    for (var i = 0; i < setups.length; i++)
      if (setups[i].horizontal === values.swipe_horizontal && (setups[i].vertical === values.swipe_vertical
          || values.swipe_horizontal === "workspaces")) return setups[i].id
    return ""
  }
  readonly property bool customShown: customOpen || currentSetup === ""
  readonly property string fingersWord: values.fingers === "4" ? PebbleText.t("four") : PebbleText.t("three")

  function fmt(key, v) {
    if (key === "duration") return Math.round(v) + " ms"
    return Math.round(v) + "%"
  }
  function slideWords(v) {
    if (v <= 0) return PebbleText.t("Crossfade only")
    if (v >= 100) return PebbleText.t("Full slide")
    return v <= 40 ? PebbleText.t("Short lift with fade") : PebbleText.t("Long slide with fade")
  }
  function swipeSummary() {
    var v = values, parts = []
    if (!v.enabled) return PebbleText.t("Paused while spring motion is off · settings are remembered")
    if (!v.swipes) return PebbleText.t("Let Tricky Tiles handle ") + v.fingers + PebbleText.t("-finger swipes")
    if (v.swipe_horizontal === "windows") parts.push(PebbleText.t("left and right move through windows"))
    else if (v.swipe_horizontal === "workspaces") parts.push(PebbleText.t("left and right move through workspaces"))
    if (v.swipe_horizontal !== "workspaces" && v.swipe_vertical === "workspaces") parts.push(PebbleText.t("up and down through workspaces"))
    if (!parts.length) return PebbleText.t("On, but no direction is picked")
    var s = parts.join(", ")
    return s.charAt(0).toUpperCase() + s.slice(1)
  }
  function skippedOn(axis) {
    var dirs = axis === "h" ? ["left", "right"] : ["up", "down"]
    var out = []
    for (var i = 0; i < skipped.length; i++) {
      var d = typeof skipped[i] === "string" ? skipped[i] : skipped[i] && skipped[i].direction ? String(skipped[i].direction) : ""
      if (dirs.indexOf(d) >= 0) out.push(d)
    }
    return out
  }

  // ---- talking to the helper ------------------------------------------------------
  function refresh() { if (!writing && !readProc.running && pending.length === 0) readProc.running = true }
  function receive(text) {
    try {
      var r = JSON.parse(text)
      if (r.presets) presets = r.presets
      values = Object.assign({}, values, Spring.withPending(r.values, pending))
      conflicts = r.conflicts || []
      conflictsByFingers = r.conflicts_by_fingers || null
      if (Array.isArray(r.skipped)) skipped = r.skipped
      else if (r.applied || !values.swipes) skipped = []
      monitor = r.monitor || null
      overrideName = r.override || ""
      layoutName = r.layout || ""
      animationsOff = r.animations === false
      installed = r.installed !== false
      var first = !loaded
      loaded = true
      message = r.ok ? "" : (r.error || PebbleText.t("That did not apply."))
      if (first) preview.play()
    } catch (e) { message = PebbleText.t("Could not read the Tricky Tiles settings.") }
  }
  // Commands run one at a time, in order; a newer change to the same key
  // replaces a queued one. `patch` is laid over replies until it has run.
  function send(args, patch) {
    if (!loaded || !installed) return
    var key = args[0] === "set" ? "set:" + args[1] : args[0]
    var q = pending.filter(function(item) { return item.key !== key })
    q.push({key: key, args: args, patch: patch || null})
    pending = q
    drain()
  }
  function drain() {
    if (writing || readProc.running || pending.length === 0) return
    var next = pending[0]
    pending = pending.slice(1)
    writing = true
    writeProc.command = ["/usr/bin/python3", helper].concat(next.args)
    writeProc.running = true
  }
  function matching(v) {
    for (var i = 0; i < presetOrder.length; i++) {
      var p = presets[presetOrder[i]]
      if (p && p.duration === v.duration && p.bounce === v.bounce && p.travel === v.travel && p.focus_fade === v.focus_fade) return presetOrder[i]
    }
    return "custom"
  }
  function commit(key, value) {
    if (!loaded || !installed) return
    var d = Object.assign({}, draft); delete d[key]; draft = d
    if (values[key] === value) return
    var v = Object.assign({}, values)
    var patch = {}
    patch[key] = value
    if (key === "duration" || key === "bounce" || key === "travel" || key === "focus_fade") { v[key] = value; patch.preset = matching(v) }
    values = Object.assign(v, patch)
    send(["set", key, String(value)], patch)
    if (key === "duration" || key === "bounce" || key === "travel" || key === "focus_fade" || key === "enabled" || key === "workspace_axis") preview.play()
  }
  function setDraft(key, value) { var d = Object.assign({}, draft); d[key] = value; draft = d }
  function pickPreset(id) {
    var p = presets[id]
    if (!loaded || !installed || !p) return
    draft = {}
    var patch = {preset: id, duration: p.duration, bounce: p.bounce, travel: p.travel, focus_fade: p.focus_fade}
    values = Object.assign({}, values, patch)
    send(["preset", id], patch)
    preview.play()
  }
  function pickSetup(id) {
    var s = setups.filter(function(x) { return x.id === id })[0]
    if (!loaded || !installed || !s) return
    customOpen = false
    var patch = {swipe_horizontal: s.horizontal, swipe_vertical: s.vertical}
    values = Object.assign({}, values, patch)
    send(["setup", id], patch)
  }

  Process {
    id: readProc
    command: ["/usr/bin/python3", body.helper, "state"]
    stdout: StdioCollector { onStreamFinished: body.receive(text) }
    onExited: Qt.callLater(body.drain)
  }
  Process {
    id: writeProc
    stdout: StdioCollector { onStreamFinished: body.receive(text) }
    onExited: { body.writing = false; Qt.callLater(body.drain) }
  }
  Process {
    id: animProc
    command: ["omarchy-toggle-animations", "on"]
    onExited: body.refresh()
  }
  // Changes made elsewhere (the bar panel, the CLI): inotify, no polling.
  FileView {
    path: body.settingsFile
    watchChanges: true
    printErrors: false
    onFileChanged: body.refresh()
  }
  Component.onCompleted: { refresh(); followRoute() }
  // `page motion/swipes` or `motion/more` opens on that tab.
  readonly property string route: host && host.route ? String(host.route) : ""
  function followRoute() {
    if (route === "swipes" || route === "setup") tab = 1
    else if (route === "more") tab = 2
    else tab = 0
  }
  onRouteChanged: followRoute()
  onTabChanged: { customOpen = false }

  // ---- header: title, subtitle, Spring motion ------------------------------------------
  Item {
    width: parent.width
    height: header.implicitHeight
    Settings.PageHeader {
      id: header
      width: parent.width - springRow.width - 16
      title: PebbleText.t("Motion")
      subtitle: body.tab === 1 ? PebbleText.t("Swipe setup: what ") + body.fingersWord + PebbleText.t(" fingers on the trackpad do in each direction.")
        : PebbleText.t("How windows and workspaces move. Springs start from rest and settle.")
    }
    Row {
      id: springRow
      anchors.right: parent.right
      height: 32
      spacing: 10
      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: PebbleText.t("Spring motion")
        color: Kit.SgTheme.textSoft
        font.family: Kit.SgTheme.font
        font.pixelSize: 13
        font.weight: Font.Medium
      }
      Kit.SgSwitch {
        anchors.verticalCenter: parent.verticalCenter
        checked: body.values.enabled
        autoToggle: false
        enabled: body.loaded && body.installed
        onToggled: (on) => body.commit("enabled", on)
      }
    }
  }

  // ---- tabs, notices ------------------------------------------------------------------
  Column {
    width: parent.width
    spacing: 12

    Item {
      width: parent.width
      height: 34
      Kit.SgSegmented {
        id: tabs
        model: [PebbleText.t("Motion"), PebbleText.t("Swipes"), PebbleText.t("More")]
        segmentWidth: 74
        currentIndex: body.tab
        autoSelect: false
        onActivated: (i) => body.tab = i
      }
      Text {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: body.tab === 0 ? PebbleText.t("Presets, drawn as their curves") : body.tab === 1 ? PebbleText.t("Swipes you already define are left alone") : PebbleText.t("Workspace direction")
        color: Kit.SgTheme.faint
        font.family: Kit.SgTheme.font
        font.pixelSize: 12
        font.weight: Font.Medium
      }
    }


    Kit.SgGroup {
      visible: body.loaded && !body.installed
      width: parent.width
      Kit.SgGroupRow {
        title: PebbleText.t("Set up Tricky Tiles")
        subtitle: PebbleText.t("Open Tricky Tiles from your bar to finish setup, then reopen Motion.")
      }
    }

    // Hyprland's own animations are off: springs are kept but nothing moves.
    Kit.SgGroup {
      visible: body.loaded && body.installed && body.values.enabled && body.animationsOff
      width: parent.width
      Item {
        property bool divider: false
        width: parent.width
        height: 72
        Kit.SgStatusDot { x: 18; y: 21; status: "waiting" }
        Column {
          x: 36
          y: 14
          width: parent.width - 36 - 16
          spacing: 2
          Text { text: PebbleText.t("Animations are off"); color: Kit.SgTheme.text; font.family: Kit.SgTheme.font; font.pixelSize: 13; font.weight: Font.Medium }
          Text { text: PebbleText.t("Springs wait until they are on again."); color: Kit.SgTheme.faint; font.family: Kit.SgTheme.font; font.pixelSize: 13 }
        }
        Kit.SgButton {
          anchors.right: parent.right
          anchors.rightMargin: 16
          anchors.verticalCenter: parent.verticalCenter
          small: true
          text: PebbleText.t("Turn animations on")
          enabled: !animProc.running
          onClicked: animProc.running = true
        }
      }
    }

    // ---- Motion: presets ------------------------------------------------------------
    Row {
      visible: body.tab === 0 && body.installed
      width: parent.width
      spacing: 8
      opacity: body.values.enabled ? 1 : 0.5
      Repeater {
        model: body.presetOrder
        PresetCard {
          required property string modelData
          width: (parent.width - 32) / 5
          presetId: modelData
        }
      }
    }
  }

  // ---- Motion: tuning ---------------------------------------------------------------
  Kit.SgGroup {
    visible: body.tab === 0 && body.installed
    width: parent.width
    enabled: body.loaded && body.values.enabled

    SliderRow { key: "duration"; title: PebbleText.t("Duration"); from: 150; to: 500; step: 10 }
    SliderRow { key: "bounce"; title: PebbleText.t("Bounce"); from: 0; to: 40; step: 1 }
    Item {
      id: slideRow
      property bool divider: true
      width: parent.width
      height: slideCol.implicitHeight + 24
      readonly property real shown: slide.dragging || slideSettle.running ? slide.live : Number(body.values.travel)
      Column {
        id: slideCol
        x: 16
        y: 12
        width: parent.width - 32
        spacing: 10
        Item {
          width: parent.width
          height: slideTexts.implicitHeight
          Column {
            id: slideTexts
            width: parent.width - 64
            spacing: 2
            Text { text: PebbleText.t("Workspace slide"); color: slideRow.enabled ? Kit.SgTheme.text : Kit.SgTheme.disabled; font.family: Kit.SgTheme.font; font.pixelSize: 13; font.weight: Font.Medium }
            Text { text: PebbleText.t("How far workspaces travel when you switch"); color: slideRow.enabled ? Kit.SgTheme.faint : Kit.SgTheme.disabled; font.family: Kit.SgTheme.font; font.pixelSize: 13 }
          }
          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: Math.round(slideRow.shown) + "%"
            color: slideRow.enabled ? Kit.SgTheme.muted : Kit.SgTheme.disabled
            font.family: Kit.SgTheme.mono
            font.pixelSize: 12
          }
        }
        Column {
          width: parent.width
          spacing: 8
          Kit.SgSlider {
            id: slide
            width: parent.width
            height: 18
            showValue: false
            from: 0; to: 100; stepSize: 5
            Binding on value { value: Number(body.values.travel); when: !slide.dragging && !slideSettle.running; restoreMode: Binding.RestoreNone }
            property real live: 0
            onMoved: (v) => { live = v; body.setDraft("travel", v); if (!dragging) slideSettle.restart() }
            onDraggingChanged: if (!dragging) body.commit("travel", live)
          }
          Item {
            width: parent.width
            height: 16
            Text { text: PebbleText.t("Crossfade"); color: Kit.SgTheme.faint; font.family: Kit.SgTheme.font; font.pixelSize: 12 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: body.slideWords(slideRow.shown); color: Kit.SgTheme.textSoft; font.family: Kit.SgTheme.font; font.pixelSize: 12 }
            Text { anchors.right: parent.right; text: PebbleText.t("Full slide"); color: Kit.SgTheme.faint; font.family: Kit.SgTheme.font; font.pixelSize: 12 }
          }
        }
      }
      Timer { id: slideSettle; interval: 450; onTriggered: body.commit("travel", slide.live) }
      Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Kit.SgTheme.groupDivider; visible: slideRow.divider }
    }
    Kit.SgGroupRow {
      title: PebbleText.t("Focus fade")
      subtitle: PebbleText.t("The arriving window fades up as it slides in")
      Kit.SgSwitch {
        checked: body.values.focus_fade
        autoToggle: false
        onToggled: (on) => body.commit("focus_fade", on)
      }
    }
  }

  // ---- Motion: live preview -----------------------------------------------------------
  Column {
    visible: body.tab === 0 && body.installed
    width: parent.width
    spacing: 10
    Item {
      width: parent.width
      height: 16
      Text {
        text: body.comparing ? PebbleText.t("Live preview · stock Omarchy") : PebbleText.t("Live preview · sample windows")
        color: Kit.SgTheme.faint
        font.family: Kit.SgTheme.font
        font.pixelSize: 12
        font.weight: Font.Medium
      }
      Text {
        anchors.right: parent.right
        text: PebbleText.t("Arrives ") + body.stats.arrive + PebbleText.t(" ms · at rest ") + body.stats.rest + " ms · " + (body.stats.overshoot > 0 ? PebbleText.t("overshoot ") + body.stats.overshoot + " px" : PebbleText.t("no overshoot"))
        color: Kit.SgTheme.faint
        font.family: Kit.SgTheme.mono
        font.pixelSize: 11
      }
    }
    Kit.SgCard {
      width: parent.width
      kind: "group"
      padding: 12
      Row {
        width: parent.width
        spacing: 12
        Rectangle {
          id: stage
          width: parent.width - compareControls.width - parent.spacing
          height: 112
          radius: Kit.SgTheme.radius
          clip: true
          color: Kit.SgTheme.pebble ? Kit.SgTheme.page : Kit.SgTheme.light ? "#e4e5e9" : "#0d0d0d"
          border.width: 1
          border.color: Kit.SgTheme.wellRing
          MotionPreview {
            id: preview
            anchors.fill: parent
            duration: body.effective.duration
            bounce: body.values.enabled ? body.effective.bounce : 0
            travel: body.values.enabled ? body.effective.travel : 100
            focusFade: body.values.enabled && body.effective.focus_fade
            stock: body.comparing || !body.values.enabled
            vertical: body.values.workspace_axis !== "horizontal"
            onPlayed: if (body.compareOnce) { body.compareOnce = false; body.comparing = false }
          }
          Text {
            x: 10
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 7
            text: body.comparing ? PebbleText.t("STOCK OMARCHY") : preview.caption
            color: Kit.SgTheme.faint
            font.family: Kit.SgTheme.mono
            font.pixelSize: 10
            font.letterSpacing: 0.4
          }
          Text {
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 7
            visible: !preview.running
            text: PebbleText.t("Replay")
            color: stageMouse.containsMouse ? Kit.SgTheme.text : Kit.SgTheme.faint
            font.family: Kit.SgTheme.font
            font.pixelSize: 11
          }
          MouseArea {
            id: stageMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: preview.play()
          }
        }
        Column {
          id: compareControls
          width: Math.max(176, compareButton.implicitWidth)
          anchors.verticalCenter: parent.verticalCenter
          spacing: 8
          Kit.SgButton {
            id: compareButton
            width: parent.width
            text: PebbleText.t("Hold to compare")
            armed: body.comparing
            // Holding shows stock Omarchy; letting go plays yours again.
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onPressed: { body.compareOnce = false; body.comparing = true; preview.play() }
              onReleased: { body.comparing = false; preview.play() }
              onCanceled: body.comparing = false
            }
          }
          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: PebbleText.t("Holding shows stock motion")
            color: Kit.SgTheme.faint
            font.family: Kit.SgTheme.font
            font.pixelSize: 12
          }
        }
      }
    }
  }

  // ---- Motion: power saver --------------------------------------------------------------
  Kit.SgGroup {
    visible: body.tab === 0 && body.installed
    width: parent.width
    enabled: body.loaded && body.installed
    Kit.SgGroupRow {
      title: PebbleText.t("Power saver")
      subtitle: body.overrideName ? PebbleText.t("Using ") + (body.presets[body.overrideName] ? PebbleText.t(body.presets[body.overrideName].label) : body.overrideName) + PebbleText.t(" now: the power-saver profile is on")
        : PebbleText.t("Motion to switch to while the power-saver profile is on")
      Kit.SgSegmented {
        model: [PebbleText.t("No change"), PebbleText.t("Snappy"), PebbleText.t("Reduced")]
        segmentWidth: 88
        currentIndex: ["off", "snappy", "reduced"].indexOf(body.values.power_saver)
        autoSelect: false
        onActivated: (i) => body.commit("power_saver", ["off", "snappy", "reduced"][i])
      }
    }
  }

  // ---- Swipes --------------------------------------------------------------------
  Kit.SgGroup {
    id: swipeGroup
    visible: body.tab === 1
    width: parent.width
    enabled: body.loaded && body.installed

    Kit.SgGroupRow {
      title: PebbleText.t("Trackpad swipes")
      subtitle: body.swipeSummary()
      Kit.SgSwitch {
        checked: body.values.swipes
        autoToggle: false
        onToggled: (on) => body.commit("swipes", on)
      }
    }
    Kit.SgGroupRow {
      enabled: body.values.swipes
      title: PebbleText.t("Feel")
      subtitle: body.values.tracking === "step" ? PebbleText.t("A flick jumps exactly one window or workspace") : PebbleText.t("Drag it; it springs into place when you let go")
      Kit.SgSegmented {
        enabled: body.values.swipes
        model: [PebbleText.t("Follow fingers"), PebbleText.t("One per swipe")]
        segmentWidth: 118
        currentIndex: body.values.tracking === "step" ? 1 : 0
        autoSelect: false
        onActivated: (i) => body.commit("tracking", i === 1 ? "step" : "follow")
      }
    }
    Kit.SgGroupRow {
      id: wrapRow
      readonly property bool applies: body.values.swipes && body.values.tracking === "step" && body.values.swipe_horizontal === "windows"
      enabled: applies
      title: PebbleText.t("Wrap around")
      subtitle: applies || !body.values.swipes ? PebbleText.t("Past the last window, the first one comes round again")
        : PebbleText.t("Only with One per swipe and windows on left and right")
      Kit.SgSwitch {
        enabled: wrapRow.applies
        checked: body.values.wrap
        autoToggle: false
        onToggled: (on) => body.commit("wrap", on)
      }
    }
    Kit.SgGroupRow {
      enabled: body.values.swipes || body.hasConflicts
      title: PebbleText.t("Fingers")
      Kit.SgSegmented {
        enabled: body.values.swipes || body.hasConflicts
        model: ["3", "4"]
        segmentWidth: 44
        currentIndex: body.values.fingers === "4" ? 1 : 0
        autoSelect: false
        onActivated: (i) => body.commit("fingers", i === 1 ? "4" : "3")
      }
    }
    SliderRow {
      enabled: body.values.swipes && body.values.tracking === "follow"
      key: "sensitivity"; title: PebbleText.t("Finger travel"); from: 50; to: 200; step: 10
    }
    Kit.SgGroupRow {
      title: PebbleText.t("Everything mode")
      subtitle: PebbleText.t("Opening, closing, menus and fades share the same duration")
      Kit.SgSwitch {
        checked: body.values.scope === "everything"
        autoToggle: false
        onToggled: (on) => body.commit("scope", on ? "everything" : "switching")
      }
    }
  }

  // ---- Swipe setup (V1) ---------------------------------------------------------------
  Column {
    visible: body.tab === 1 && body.values.swipes && body.installed
    width: parent.width
    spacing: 12
    Row {
      width: parent.width
      spacing: 8
      Repeater {
        model: body.setups
        SetupCard {
          required property var modelData
          width: (parent.width - 24) / 4
          title: modelData.title
          detail: modelData.detail
          glyph: modelData.path
          checked: body.currentSetup === modelData.id && !body.customOpen
          onClicked: body.pickSetup(modelData.id)
        }
      }
      SetupCard {
        width: (parent.width - 24) / 4
        title: PebbleText.t("Customise each direction")
        detail: PebbleText.t("Pick what every swipe does, below")
        glyph: "M12 3v18M3 12h18M9 6l3-3 3 3M9 18l3 3 3-3M6 9l-3 3 3 3M18 9l3 3-3 3"
        checked: body.customShown
        onClicked: body.customOpen = !body.customOpen || body.currentSetup === ""
      }
    }
    Kit.SgGroup {
      visible: body.customShown
      width: parent.width
      DirectionRow {
        glyph: "M4 12h16M8 8l-4 4 4 4M16 8l4 4-4 4"
        title: PebbleText.t("Swipe left or right")
        note: body.skippedOn("h").length ? PebbleText.t("Left to your config") : ""
        choices: [{text: PebbleText.t("Windows"), hint: PebbleText.t("Move through windows")}, {text: PebbleText.t("Workspaces"), hint: PebbleText.t("Next or previous workspace")}, {text: PebbleText.t("Off"), hint: PebbleText.t("Leave it to your config")}]
        values: ["windows", "workspaces", "off"]
        current: body.values.swipe_horizontal
        onPicked: (v) => body.commit("swipe_horizontal", v)
      }
      DirectionRow {
        glyph: "M12 4v16M8 8l4-4 4 4M8 16l4 4 4-4"
        title: PebbleText.t("Swipe up or down")
        enabled: body.values.swipe_horizontal !== "workspaces"
        note: !enabled ? PebbleText.t("Off while left and right switch workspaces") : body.skippedOn("v").length ? PebbleText.t("Left to your config") : ""
        choices: [{text: PebbleText.t("Workspaces"), hint: PebbleText.t("Next or previous workspace")}, {text: PebbleText.t("Off"), hint: PebbleText.t("Leave it to your config")}]
        values: ["workspaces", "off"]
        current: enabled ? body.values.swipe_vertical : "off"
        onPicked: (v) => body.commit("swipe_vertical", v)
      }
    }
  }

  // ---- Swipes the user's config already defines ---------------------------------------------
  Column {
    visible: body.tab === 1 && body.installed && body.hasConflicts
    width: parent.width
    spacing: 10
    Text {
      text: PebbleText.t("Your config already has ") + body.values.fingers + PebbleText.t("-finger swipes · these stay yours")
      color: Kit.SgTheme.faint
      font.family: Kit.SgTheme.font
      font.pixelSize: 12
      font.weight: Font.Medium
    }
    Kit.SgGroup {
      id: conflictGroup
      width: parent.width
      Repeater {
        model: body.swipeInfo.list
        Item {
          required property var modelData
          property bool divider: false
          width: conflictGroup.width - 2
          height: 38
          Row {
            x: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 28
            Text {
              text: "~/" + modelData.file + ":" + modelData.line
              textFormat: Text.PlainText
              color: Kit.SgTheme.textSoft
              font.family: Kit.SgTheme.mono
              font.pixelSize: 12
            }
            Text {
              width: conflictGroup.width - 330
              elide: Text.ElideRight
              text: modelData.text || ""
              textFormat: Text.PlainText
              color: Kit.SgTheme.faint
              font.family: Kit.SgTheme.mono
              font.pixelSize: 12
            }
          }
          Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Kit.SgTheme.groupDivider; visible: parent.divider }
        }
      }
      Kit.SgGroupRow {
        visible: body.swipeInfo.otherFree
        title: body.swipeInfo.other + PebbleText.t("-finger swipes are free")
        subtitle: PebbleText.t("Move this setup to ") + (body.swipeInfo.other === "4" ? PebbleText.t("four") : PebbleText.t("three")) + PebbleText.t(" fingers and keep every line above working")
        Kit.SgButton { small: true; text: PebbleText.t("Use ") + body.swipeInfo.other + PebbleText.t(" fingers"); onClicked: body.commit("fingers", body.swipeInfo.other) }
      }
      Kit.SgGroupRow {
        visible: !body.swipeInfo.otherFree
        title: body.values.swipes && body.skipped.length > 0 ? PebbleText.t("Left to your config: ") + Spring.listText(body.skipped) : PebbleText.t("Tricky Tiles handles the rest")
        subtitle: PebbleText.t("Comment those lines out to hand them over")
      }
    }

  }

  // ---- More ---------------------------------------------------------------------------------
  Kit.SgGroup {
    visible: body.tab === 2
    width: parent.width
    enabled: body.loaded && body.installed
    Kit.SgGroupRow {
      title: PebbleText.t("Workspaces travel")
      subtitle: body.axisLocked ? PebbleText.t("Set by your workspace swipes: workspaces slide the way you swipe") : PebbleText.t("The way the workspace slide moves")
      Kit.SgSegmented {
        enabled: !body.axisLocked
        model: [PebbleText.t("Up and down"), PebbleText.t("Side to side")]
        segmentWidth: 104
        currentIndex: body.values.workspace_axis === "horizontal" ? 1 : 0
        autoSelect: false
        onActivated: (i) => body.commit("workspace_axis", i === 1 ? "horizontal" : "vertical")
      }
    }
  }
  Text {
    visible: body.message !== ""
    width: parent.width
    wrapMode: Text.Wrap
    textFormat: Text.PlainText
    text: body.message
    color: Kit.SgTheme.danger
    font.family: Kit.SgTheme.font
    font.pixelSize: 13
  }


  // ======================================================================= parts

  // A preset drawn as its own spring curve: 64 x 32 curve over the
  // name and a short line. The chosen one is the one state with a strong rim.
  component PresetCard: Item {
    id: card
    property string presetId: ""
    readonly property var spec: body.presets[presetId] || ({label: presetId, duration: 300, bounce: 0})
    readonly property bool chosen: body.values.enabled && body.values.preset === presetId
    height: 100
    Rectangle {
      anchors.fill: parent
      radius: Kit.SgTheme.radius
      color: card.chosen ? Kit.SgTheme.ctlFill : cardMouse.containsMouse ? Kit.SgTheme.ghostHover : Kit.SgTheme.group
      border.width: 1
      border.color: card.chosen ? Kit.SgTheme.focus : cardMouse.containsMouse ? Kit.SgTheme.ctlHoverBorder : Kit.SgTheme.groupBorder
      Kit.SolidEdge { force: true; shown: card.chosen; edgeColor: "transparent"; rimColor: Kit.SgTheme.ctlTop }
    }
    CurveGlyph {
      x: 12
      y: 12
      width: 64
      height: 32
      samples: Spring.curve(card.spec.duration, card.spec.bounce, 450, 48)
      stroke: card.chosen ? Kit.SgTheme.text : Kit.SgTheme.muted
      guide: Kit.SgTheme.hairline
    }
    Column {
      x: 12
      y: 52
      width: parent.width - 24
      spacing: 1
      Text { width: parent.width; elide: Text.ElideRight; text: PebbleText.t(card.spec.label); color: card.chosen ? Kit.SgTheme.text : Kit.SgTheme.textSoft; font.family: Kit.SgTheme.font; font.pixelSize: 13; font.weight: Font.Medium }
      Text { width: parent.width; elide: Text.ElideRight; text: body.presetHints[card.presetId] || ""; color: Kit.SgTheme.faint; font.family: Kit.SgTheme.font; font.pixelSize: 12 }
    }
    MouseArea {
      id: cardMouse
      anchors.fill: parent
      enabled: body.loaded
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: body.pickPreset(card.presetId)
    }
  }

  // The curve: position over 450 ms, the rest line dotted; overshoot drawn
  // six times taller so a small settle shows. Repaints only when it changes.
  component CurveGlyph: Canvas {
    id: glyph
    property var samples: []
    property color stroke: "white"
    property color guide: "gray"
    onSamplesChanged: requestPaint()
    onStrokeChanged: requestPaint()
    onGuideChanged: requestPaint()
    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      var top = 7, bottom = height - 4
      function yAt(p) { return Math.max(1, bottom - (bottom - top) * (p <= 1 ? p : 1 + (p - 1) * 6)) }
      ctx.strokeStyle = glyph.guide
      ctx.lineWidth = 1
      ctx.setLineDash([2, 3])
      ctx.beginPath(); ctx.moveTo(2, top + 0.5); ctx.lineTo(width - 2, top + 0.5); ctx.stroke()
      ctx.setLineDash([])
      if (samples.length < 2) return
      ctx.strokeStyle = glyph.stroke
      ctx.lineWidth = 1.8
      ctx.lineCap = "round"; ctx.lineJoin = "round"
      ctx.beginPath()
      for (var i = 0; i < samples.length; i++) {
        var x = 2 + (width - 4) * i / (samples.length - 1), y = yAt(samples[i])
        if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y)
      }
      ctx.stroke()
    }
  }

  // A slider row in a group: title, a 180 well, the value in mono.
  // Drags preview through `draft` and save on release; keys save once they rest.
  component SliderRow: Item {
    id: row
    property string key: ""
    property string title: ""
    property real from: 0
    property real to: 100
    property real step: 1
    property bool divider: false
    width: parent ? parent.width : 450
    height: 48
    Text {
      x: 16
      anchors.verticalCenter: parent.verticalCenter
      text: row.title
      color: row.enabled ? Kit.SgTheme.text : Kit.SgTheme.disabled
      font.family: Kit.SgTheme.font
      font.pixelSize: 13
      font.weight: Font.Medium
    }
    Kit.SgSlider {
      id: s
      anchors.right: valueLabel.left
      anchors.rightMargin: 16
      anchors.verticalCenter: parent.verticalCenter
      width: 180
      height: 18
      showValue: false
      from: row.from; to: row.to; stepSize: row.step
      Binding on value { value: Number(body.values[row.key] || 0); when: !s.dragging && !settle.running; restoreMode: Binding.RestoreNone }
      // The Binding comes back the moment the drag ends, so save what was moved to.
      property real live: 0
      onMoved: (v) => { live = v; body.setDraft(row.key, v); if (!dragging) settle.restart() }
      onDraggingChanged: if (!dragging) body.commit(row.key, live)
    }
    Text {
      id: valueLabel
      anchors.right: parent.right
      anchors.rightMargin: 16
      anchors.verticalCenter: parent.verticalCenter
      width: 48
      horizontalAlignment: Text.AlignRight
      text: body.fmt(row.key, s.value)
      color: row.enabled ? Kit.SgTheme.muted : Kit.SgTheme.disabled
      font.family: Kit.SgTheme.mono
      font.pixelSize: 12
    }
    Timer { id: settle; interval: 450; onTriggered: body.commit(row.key, s.live) }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Kit.SgTheme.groupDivider; visible: row.divider }
  }

  // A swipe setup: a glyph tile, the name and what the other axis does.
  component SetupCard: Item {
    id: sc
    property string title: ""
    property string detail: ""
    property string glyph: ""
    property bool checked: false
    signal clicked()
    height: 152
    Rectangle {
      anchors.fill: parent
      radius: Kit.SgTheme.radius
      color: sc.checked ? Kit.SgTheme.ctlFill : scMouse.containsMouse ? Kit.SgTheme.ghostHover : Kit.SgTheme.group
      border.width: 1
      border.color: sc.checked ? Kit.SgTheme.focus : scMouse.containsMouse ? Kit.SgTheme.ctlHoverBorder : Kit.SgTheme.groupBorder
      Kit.SolidEdge { force: true; shown: sc.checked; edgeColor: "transparent"; rimColor: Kit.SgTheme.ctlTop }
    }
    Rectangle {
      x: 12
      y: 12
      width: 48
      height: 30
      radius: 7
      color: Kit.SgTheme.ctlFill
      border.width: 1
      border.color: Kit.SgTheme.ctlBorder
      Kit.SgIcon { anchors.centerIn: parent; path: sc.glyph; size: 18; color: sc.checked ? Kit.SgTheme.text : Kit.SgTheme.muted }
    }
    Column {
      x: 12
      y: 52
      width: parent.width - 24
      spacing: 4
      Text { width: parent.width; wrapMode: Text.Wrap; text: sc.title; color: sc.checked ? Kit.SgTheme.text : Kit.SgTheme.textSoft; font.family: Kit.SgTheme.font; font.pixelSize: 13; font.weight: Font.Medium }
      Text { width: parent.width; wrapMode: Text.Wrap; text: sc.detail; color: Kit.SgTheme.faint; font.family: Kit.SgTheme.font; font.pixelSize: 12 }
    }
    MouseArea {
      id: scMouse
      anchors.fill: parent
      enabled: body.loaded
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: sc.clicked()
    }
  }

  // One axis of the custom setup: an arrow, the swipe, a note, a dropdown.
  component DirectionRow: Item {
    id: dr
    property string glyph: ""
    property string title: ""
    property string note: ""
    property var choices: []
    property var values: []
    property string current: ""
    property bool divider: false
    signal picked(string value)
    width: parent ? parent.width : 450
    height: 44
    Kit.SgIcon { x: 16; anchors.verticalCenter: parent.verticalCenter; path: dr.glyph; size: 16; color: dr.enabled ? Kit.SgTheme.muted : Kit.SgTheme.disabled }
    Text {
      x: 44
      anchors.verticalCenter: parent.verticalCenter
      text: dr.title
      color: dr.enabled ? Kit.SgTheme.text : Kit.SgTheme.disabled
      font.family: Kit.SgTheme.font
      font.pixelSize: 13
      font.weight: Font.Medium
    }
    Text {
      anchors.right: dd.left
      anchors.rightMargin: 12
      anchors.verticalCenter: parent.verticalCenter
      text: dr.note
      color: Kit.SgTheme.faint
      font.family: Kit.SgTheme.font
      font.pixelSize: 12
    }
    Kit.SgDropdown {
      id: dd
      anchors.right: parent.right
      anchors.rightMargin: 8
      anchors.verticalCenter: parent.verticalCenter
      width: 200
      fill: true
      menuWidth: 300
      model: dr.choices
      currentIndex: dr.values.indexOf(dr.current)
      autoSelect: false
      enabled: dr.enabled
      onActivated: (i) => { if (dr.values[i] !== dr.current) dr.picked(dr.values[i]) }
    }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Kit.SgTheme.groupDivider; visible: dr.divider }
  }

  // The live preview (a port of Tricky Tiles' MotionPreview): workspace A is a
  // strip of three windows, B holds two half-width ones. The camera steps along
  // A, hops to B and back, integrating the same spring Hyprland runs, per real
  // frame. Stock mode replays Omarchy's defaults: windows ease out, workspaces
  // cut. Runs only while playing.
  component MotionPreview: Item {
    id: mp
    property real duration: 290
    property real bounce: 15
    property real travel: 30
    property bool focusFade: true
    property bool stock: false
    property bool vertical: true
    readonly property bool running: frames.running || script.running
    property string caption: PebbleText.t("LIVE · YOUR SETTINGS")
    signal played()
    property real camX: 0
    property real camV: 0
    property real targetX: 0
    property real ws: 0
    property real wsV: 0
    property real targetWs: 0
    property int focusIndex: 0
    property int step: 0
    property real stockT: 1
    property real stockFromX: 0
    readonly property real winW: 150
    readonly property real winH: 84
    readonly property real gap: 10
    readonly property real pitch: winW + gap
    readonly property real startX: (width - winW) / 2
    readonly property var steps: [{x: 1}, {x: 2}, {ws: 1}, {ws: 0}, {x: 1}, {x: 0}]

    function play() { stop(); step = 0; caption = PebbleText.t("LIVE · YOUR SETTINGS"); script.interval = 220; script.start() }
    function stop() { script.stop(); frames.stop(); camX = 0; camV = 0; targetX = 0; ws = 0; wsV = 0; targetWs = 0; focusIndex = 0 }
    function next() {
      if (step >= steps.length) { caption = PebbleText.t("LIVE · YOUR SETTINGS"); played(); return }
      var s = steps[step++]
      if (s.x !== undefined) { targetX = s.x; focusIndex = s.x; caption = PebbleText.t("WINDOW ") + (s.x + 1) + PebbleText.t(" OF 3") }
      else {
        targetWs = s.ws; caption = s.ws ? PebbleText.t("NEXT WORKSPACE") : PebbleText.t("BACK")
        if (stock) { ws = s.ws; wsV = 0 }
      }
      stockT = 0; stockFromX = camX
      frames.start()
      script.interval = s.ws !== undefined ? 620 : 520
      script.start()
    }
    Component.onDestruction: stop()

    Timer { id: script; repeat: false; onTriggered: mp.next() }
    FrameAnimation {
      id: frames
      onTriggered: {
        var dt = Math.min(0.05, frameTime)
        if (mp.stock) {
          mp.stockT += dt / 0.379
          mp.camX = mp.stockFromX + (mp.targetX - mp.stockFromX) * Spring.bezier(0.23, 1, 0.32, 1, Math.min(1, mp.stockT))
          if (mp.stockT >= 1) { mp.camX = mp.targetX; stop() }
          return
        }
        var s = Spring.springOf(mp.duration, mp.bounce)
        var nx = Spring.advance(s, mp.camX - mp.targetX, mp.camV, dt)
        mp.camX = mp.targetX + nx[0]; mp.camV = nx[1]
        var nw = Spring.advance(s, mp.ws - mp.targetWs, mp.wsV, dt)
        mp.ws = mp.targetWs + nw[0]; mp.wsV = nw[1]
        if (Math.abs(nx[0]) < 0.0005 && Math.abs(nx[1]) < 0.001 && Math.abs(nw[0]) < 0.0005 && Math.abs(nw[1]) < 0.001) {
          mp.camX = mp.targetX; mp.ws = mp.targetWs; mp.camV = 0; mp.wsV = 0; stop()
        }
      }
    }

    readonly property real t: stock ? 1 : travel / 100
    readonly property real fadeOn: !stock && travel < 100 ? 1 : 0
    readonly property real wsP: Math.max(-0.2, Math.min(1.2, ws))
    readonly property real span: vertical ? height : width

    Item {
      width: parent.width; height: parent.height
      x: mp.vertical ? 0 : -mp.wsP * mp.t * mp.span
      y: mp.vertical ? -mp.wsP * mp.t * mp.span : 0
      opacity: 1 - mp.fadeOn * Math.max(0, Math.min(1, mp.wsP))
      Repeater {
        model: 3
        MiniWin {
          required property int index
          x: mp.startX + (index - mp.camX) * mp.pitch
          y: 10
          width: mp.winW; height: mp.winH
          focused: mp.targetWs === 0 && mp.focusIndex === index
          fade: mp.focusFade && !mp.stock
          fadeMs: Math.max(120, mp.duration * 0.8)
          lines: index
        }
      }
    }
    Item {
      width: parent.width; height: parent.height
      x: mp.vertical ? 0 : (1 - mp.wsP) * mp.t * mp.span
      y: mp.vertical ? (1 - mp.wsP) * mp.t * mp.span : 0
      opacity: mp.fadeOn ? Math.max(0, Math.min(1, mp.wsP)) : 1
      visible: mp.wsP > 0.001 || mp.targetWs > 0
      Repeater {
        model: 2
        MiniWin {
          required property int index
          x: mp.startX - mp.winW / 2 + index * (mp.winW + mp.gap)
          y: 10
          width: mp.winW; height: mp.winH
          focused: mp.targetWs === 1 && index === 0
          fade: mp.focusFade && !mp.stock
          fadeMs: Math.max(120, mp.duration * 0.8)
          lines: index + 3
        }
      }
    }
  }

  // A sample window: the focused one lifts (stronger rim, brighter lines).
  component MiniWin: Rectangle {
    id: win
    property bool focused: false
    property bool fade: true
    property real fadeMs: 230
    property int lines: 0
    radius: 9
    color: Kit.SgTheme.pebble ? Kit.SgTheme.pane : Kit.SgTheme.light ? (focused ? "#ffffff" : "#f4f5f7") : (focused ? "#1d1d1d" : "#1a1a1a")
    border.width: 1
    border.color: focused ? Kit.SgTheme.focus : Kit.SgTheme.wellRing
    opacity: focused ? 1 : 0.7
    Behavior on opacity { enabled: win.fade; NumberAnimation { duration: win.fadeMs; easing.type: Easing.OutQuart } }
    Column {
      x: 10; y: 10
      spacing: 6
      Rectangle { width: 44 + 8 * (win.lines % 3); height: 5; radius: 3; color: Kit.SgTheme.light ? Qt.rgba(0.16, 0.18, 0.22, win.focused ? 0.3 : 0.2) : Qt.rgba(1, 1, 1, win.focused ? 0.3 : 0.14) }
      Rectangle { width: 96 - 6 * (win.lines % 2); height: 5; radius: 3; color: Kit.SgTheme.light ? Qt.rgba(0.16, 0.18, 0.22, 0.1) : Qt.rgba(1, 1, 1, win.focused ? 0.1 : 0.07) }
      Rectangle { width: 72; height: 5; radius: 3; color: Kit.SgTheme.light ? Qt.rgba(0.16, 0.18, 0.22, 0.1) : Qt.rgba(1, 1, 1, win.focused ? 0.1 : 0.07) }
    }
  }
}
