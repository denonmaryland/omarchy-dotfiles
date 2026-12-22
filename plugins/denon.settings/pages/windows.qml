// settings-page
// title: Windows
// icon: app
// group: Look
// order: 40
// subtitle: Adjust transparency, depth, corners and spacing.
// keywords: opacity, transparent, blur, backdrop, glass, material, depth, recess, recessed, raised, pebble, shadow, shape, corners, radius, rounding, roundness, gaps, ratio, aspect
import "../../denon.bar/i18n"
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import "../../denon.bar/panels" as Kit
import ".." as Settings

// Routes: "" overview, "material", "depth", "shape" (`page windows/depth`).
// Nothing here keeps its own copy of a setting; every control calls the tool
// that owns it and reads the result back:
//   Material   ~/.local/share/omarchy-glass/control.py   (glass.json, glass-presets.json)
//   Depth      ~/.local/share/omarchy-recess/control.py  (recess.json)
//   Shape      ~/.local/share/omarchy-shape/control.py   (shape.json via Kit.DesktopShape)
//   Gaps       omarchy-hyprland-toggle window-no-gaps
//   1-window   omarchy-hyprland-toggle single-window-aspect-ratio
Column {
  id: wpage
  property var host: null
  spacing: 28

  readonly property string route: host ? String(host.route || "") : ""
  readonly property string home: Quickshell.env("HOME")
  readonly property string glassHelper: home + "/.local/share/omarchy-glass/control.py"
  readonly property string recessHelper: home + "/.local/share/omarchy-recess/control.py"
  readonly property string shapeHelper: home + "/.local/share/omarchy-shape/control.py"
  readonly property string toggles: home + "/.local/state/omarchy/toggles/hypr/"

  // ---- state read back from the tools ------------------------------------------
  property var glass: ({})             // glass.json values
  property var glassPresets: []
  property string glassPreset: ""
  property bool glassLoaded: false
  property var recess: ({ enabled: false, style: "recessed", styles: {} })
  property var looks: ({})             // style -> look -> profile -> sliders
  property string themeProfile: "dark" // the active theme's side
  property string profile: ""          // the side being tuned on the Depth page
  property bool recessLoaded: false
  property var shapePresets: []
  property bool noGaps: false
  property bool squareRatio: false
  property string error: ""
  property bool naming: false          // Material: the name field is open
  property string renamingId: ""       // Material: renaming this user preset
  property bool allLooks: false        // Material: built-in looks listed
  property bool details: false         // Depth: the four raw sliders
  property string lightLook: ""        // Depth: the look "Light from above" was turned off from

  readonly property string tuning: profile !== "" ? profile : themeProfile

  // ---- Material (Glass) ------------------------------------------------------------
  readonly property var lookKeys: ["active", "inactive", "browser_active", "browser_inactive", "size", "contrast", "brightness", "vibrancy"]
  readonly property var activeGlassPreset: {
    for (var i = 0; i < glassPresets.length; i++) if (glassPresets[i].id === glassPreset) return glassPresets[i]
    return null
  }
  readonly property bool glassModified: {
    if (!glassLoaded || !activeGlassPreset) return glassLoaded
    for (var i = 0; i < lookKeys.length; i++)
      if (Math.abs(Number(glass[lookKeys[i]]) - Number(activeGlassPreset.values[lookKeys[i]])) > 0.0015) return true
    return false
  }
  readonly property bool glassOn: glass.enabled !== false
  // Opaque = glass off. Transparent and Glassy are the two kinds of glass:
  // light blur (7 or less) or a frosted one.
  readonly property int opacityKind: !glassLoaded ? -1 : !glassOn ? 0 : Number(glass.size) >= 8 ? 2 : 1
  function presetById(id) {
    for (var i = 0; i < glassPresets.length; i++) if (glassPresets[i].id === id) return glassPresets[i]
    return null
  }
  function glassSet(key, value) {
    var v = Object.assign({}, glass); v[key] = value; glass = v
    enqueue("glass", ["/usr/bin/python3", glassHelper, "set", key, String(value)], "glass:" + key)
  }
  function glassRun(args) { enqueue("glass", ["/usr/bin/python3", glassHelper].concat(args), "") }
  function chooseOpacity(i) {
    if (i === opacityKind) return
    if (i === 0) { glassSet("enabled", false); return }
    if (!glassOn) glassSet("enabled", true)
    var want = i === 2 ? "frosted" : "clear"
    var p = presetById(want)
    if (p && (Number(p.values.size) >= 8) !== (i === 2)) return
    glassRun(["preset", want])
  }
  function pct(v) { return Math.round(Number(v || 0) * 100) + "%" }

  // ---- Depth (Recess) ---------------------------------------------------------------
  readonly property bool depthOn: recess.enabled === true
  readonly property string depthStyle: recess.style === "raised" ? "raised" : "recessed"
  function prof(style, side) {
    var s = recess.styles && recess.styles[style] ? recess.styles[style][side] : null
    return s || ({})
  }
  readonly property var tuned: prof(depthStyle, tuning)
  readonly property var shown: prof(depthStyle, themeProfile)
  readonly property var depthLooks: [
    { id: "subtle", label: PebbleText.t("Subtle"), style: "recessed" },
    { id: "carved", label: PebbleText.t("Carved"), style: "recessed" },
    { id: "deep", label: PebbleText.t("Deep"), style: "recessed" },
    { id: "soft", label: PebbleText.t("Soft"), style: "raised" },
    { id: "pebble", label: "Pebble", style: "raised" },
    { id: "lifted", label: PebbleText.t("Lifted"), style: "raised" }
  ]
  function recessRun(args, side, style, key) {
    enqueue("recess", ["/usr/bin/python3", recessHelper].concat(args).concat(["--profile", side, "--style", style]), key || "")
  }
  // Mirrors control.py scaled() so the page shows the result before it lands.
  function scaled(style, look, side, intensity) {
    var base = looks[style] && looks[style][look] ? looks[style][look][side] : null
    if (!base) return {}
    var k = intensity / 50
    return { win_depth: Math.min(1, base.win_depth * k), win_soft: Math.max(2, Math.min(30, Math.round(base.win_soft * (0.5 + 0.5 * k)))),
             win_light: base.win_light, win_lip: Math.min(1, base.win_lip * k) }
  }
  function editRecess(fn) {
    var v = JSON.parse(JSON.stringify(recess)); fn(v); recess = v
  }
  function setDepth(kind) {           // "recessed", "flat", "raised"
    if (kind === "flat") {
      if (!depthOn) return
      editRecess(function(v) { v.enabled = false })
      recessRun(["set", "enabled", "false"], themeProfile, depthStyle)
      return
    }
    if (!depthOn) {
      editRecess(function(v) { v.enabled = true })
      recessRun(["set", "enabled", "true"], themeProfile, depthStyle)
    }
    if (kind !== depthStyle) {
      editRecess(function(v) { v.style = kind })
      recessRun(["set", "style", kind], themeProfile, kind)
    }
  }
  function pickLook(l, keepOnOff) {
    if (!keepOnOff) setDepth(l.style)
    editRecess(function(v) {
      var t = v.styles[l.style][wpage.tuning]
      var n = t.intensity === undefined ? 50 : t.intensity
      t.look = l.id
      Object.assign(t, wpage.scaled(l.style, l.id, wpage.tuning, n))
    })
    recessRun(["preset", l.id], tuning, l.style)
  }
  function setIntensity(n, side) {
    var style = depthStyle
    editRecess(function(v) {
      var t = v.styles[style][side]
      t.intensity = n
      Object.assign(t, wpage.scaled(style, t.look, side, n))
    })
    recessRun(["set", "intensity", String(n)], side, style, "recess:intensity:" + side)
  }
  function setRaw(key, value) {
    var style = depthStyle, side = tuning
    editRecess(function(v) { var t = v.styles[style][side]; t[key] = value; t.look = "custom" })
    recessRun(["set", key, String(value)], side, style, "recess:" + key + ":" + side)
  }

  // ---- Shape ----------------------------------------------------------------------
  readonly property var shapeNow: Kit.DesktopShape.values        // preview while dragging
  // Sliders follow what is saved, not the preview: a slider whose target
  // moved with its own drag would think nothing changed and never commit.
  readonly property var shapeSaved: Kit.DesktopShape.committed
  readonly property real base: Kit.DesktopShape.windowBaseline
  readonly property bool linked: !shapeNow.original && Object.keys(shapeNow.overrides || {}).length === 0
  function amountOf(v, k) {
    if (v.original) return 50
    var ov = v.overrides || {}
    return ov[k] !== undefined ? Number(ov[k]) : Number(v.amount)
  }
  function pxOf(k) { return Math.round(base * amountOf(shapeSaved, k) / 50) }
  function clampAmt(n) { return Math.max(0, Math.min(100, Math.round(n * 100) / 100)) }
  function shapeWith(edit) {
    var v = JSON.parse(JSON.stringify(Kit.DesktopShape.committed))
    var next = { version: 1, original: false, amount: v.original ? 50 : Number(v.amount), overrides: {}, preset: "custom" }
    if (!v.original) for (var k in (v.overrides || {})) next.overrides[k] = v.overrides[k]
    edit(next, v)
    return next
  }
  property bool shapeCommitting: false
  function shapePreview(next) {
    Kit.DesktopShape.draft = next
    if (!previewTimer.running) previewTimer.start()
  }
  function shapeCommit() {
    previewTimer.stop()
    if (!Kit.DesktopShape.draft) return
    shapeCommitting = true
    enqueue("shape-apply", ["/usr/bin/python3", shapeHelper, "apply", JSON.stringify(Kit.DesktopShape.draft)], "shape:apply")
  }
  function shapeApplyNow(next) { Kit.DesktopShape.draft = next; shapeCommit() }
  // Windows and cards move together (Appearance > Corners does the same).
  function cornerShape(px) {
    return shapeWith(function(n, v) {
      var oldW = wpage.amountOf(v, "windows")
      var newW = wpage.clampAmt(px * 50 / Math.max(1, wpage.base))
      n.overrides.panels = wpage.clampAmt(oldW > 0 ? wpage.amountOf(v, "panels") * newW / oldW : newW)
      n.overrides.windows = newW
    })
  }
  Timer {
    id: previewTimer
    interval: 140
    onTriggered: if (Kit.DesktopShape.draft && !wpage.shapeCommitting) Quickshell.execDetached(["/usr/bin/python3", wpage.shapeHelper, "preview", JSON.stringify(Kit.DesktopShape.draft)])
  }
  Component.onDestruction: {
    if (Kit.DesktopShape.draft && !shapeCommitting) {
      Kit.DesktopShape.draft = null
      Quickshell.execDetached(["/usr/bin/python3", shapeHelper, "restore"])
    }
  }

  // ---- one command at a time ---------------------------------------------------------
  // A newer write to the same setting replaces a queued one (sliders).
  property var jobs: []
  property bool inFlight: false        // Process.running turns true a little later
  readonly property bool busy: inFlight || jobs.length > 0
  function enqueue(kind, argv, key) {
    var list = jobs.slice()
    if (key) for (var i = 0; i < list.length; i++) if (list[i].key === key) { list[i] = { kind: kind, argv: argv, key: key }; jobs = list; return }
    list.push({ kind: kind, argv: argv, key: key || "" })
    jobs = list
    pump()
  }
  function pump() {
    if (inFlight || jobs.length === 0) return
    inFlight = true
    var job = jobs[0]
    jobs = jobs.slice(1)
    runner.kind = job.kind
    runner.out = ""
    runner.err = ""
    runner.command = job.argv
    runner.running = true
  }
  function receive(kind, text, code, err) {
    var r = null
    try { r = JSON.parse(text) } catch (e) {}
    if (kind === "glass" && r) {
      if (r.values) glass = r.values
      if (r.presets) glassPresets = r.presets
      glassPreset = r.preset || (r.values ? r.values.preset || "" : "")
      glassLoaded = true
      if (r.ok === false) error = r.error || PebbleText.t("Glass did not apply")
    } else if (kind === "recess" && r) {
      if (r.looks) looks = r.looks
      if (r.values) recess = r.values
      if (r.theme) themeProfile = r.theme
      recessLoaded = true
      if (r.ok === false) error = r.error || PebbleText.t("Depth did not apply")
    } else if (kind === "shape" || kind === "shape-apply") {
      if (r && r.presets) shapePresets = r.presets
      if (r && r.values && (kind === "shape-apply" || !Kit.DesktopShape.draft)) Kit.DesktopShape.committed = r.values
      if (kind === "shape-apply") { Kit.DesktopShape.draft = null; shapeCommitting = false }
    } else if (kind === "flags") {
      var lines = text.split("\n")
      noGaps = lines.indexOf("window-no-gaps") >= 0
      squareRatio = lines.indexOf("single-window-aspect-ratio") >= 0
    }
    if (code !== 0) error = PebbleText.t("Could not apply the selected window setting.")
  }
  Process {
    id: runner
    property string kind: ""
    property string out: ""
    property string err: ""
    stdout: StdioCollector { onStreamFinished: runner.out = text }
    stderr: StdioCollector { onStreamFinished: runner.err = text }
    onExited: (code) => {
      var kind = runner.kind
      Qt.callLater(function() {
        wpage.inFlight = false
        wpage.receive(kind, runner.out, code, runner.err)
        wpage.pump()
      })
    }
  }
  function readAll() {
    enqueue("glass", ["/usr/bin/python3", glassHelper, "state"], "glass:state")
    enqueue("recess", ["/usr/bin/python3", recessHelper, "state"], "recess:state")
    enqueue("shape", ["/usr/bin/python3", shapeHelper, "state"], "shape:state")
    readFlags()
  }
  function readFlags() {
    enqueue("flags", ["/bin/sh", "-c", "cd \"$1\" 2>/dev/null && for f in window-no-gaps single-window-aspect-ratio; do [ -f \"$f.lua\" ] && echo \"$f\"; done; true", "sh", toggles], "flags")
  }
  function setFlag(name, on) {
    if (name !== "window-no-gaps" && name !== "single-window-aspect-ratio") return
    enqueue("toggle", ["omarchy-hyprland-toggle", name, on ? "on" : "off"], "")
    readFlags()
  }
  Component.onCompleted: readAll()

  // Another tool (a drawer, a script) changed a setting while the page is open.
  FileView {
    path: wpage.home + "/.config/omarchy/glass.json"
    watchChanges: true
    printErrors: false
    onFileChanged: if (!wpage.busy) wpage.enqueue("glass", ["/usr/bin/python3", wpage.glassHelper, "state"], "glass:state")
  }
  FileView {
    path: wpage.home + "/.config/omarchy/recess.json"
    watchChanges: true
    printErrors: false
    onFileChanged: if (!wpage.busy) wpage.enqueue("recess", ["/usr/bin/python3", wpage.recessHelper, "state"], "recess:state")
  }

  // A route change keeps this page; start the new view at the top.
  onRouteChanged: {
    naming = false; renamingId = ""
    for (var p = wpage.parent; p; p = p.parent) if (p.contentY !== undefined && p.contentHeight !== undefined) { p.contentY = 0; break }
  }

  // ---- views ----------------------------------------------------------------------
  Loader {
    width: parent.width
    sourceComponent: wpage.route === "material" ? materialView
      : wpage.route === "depth" ? depthView
      : wpage.route === "shape" ? shapeView : overview
  }

  Text {
    visible: wpage.error !== "" || wpage.busy
    width: parent.width
    text: wpage.error !== "" ? wpage.error : PebbleText.t("Applying…")
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: wpage.error !== "" ? Kit.SgTheme.danger : Kit.SgTheme.faint
    font.family: Kit.SgTheme.font
    font.pixelSize: 13
  }

  // A slider that previews while held and commits when let go (or 450 ms
  // after the last arrow key). It follows `target` whenever it is not held.
  component WSlider: Kit.SgSlider {
    id: ws
    property real target: 0
    signal commit(real v)
    width: 236
    value: target
    onTargetChanged: if (!dragging) value = target
    onMoved: (v) => { if (!dragging) keyTimer.restart() }
    onDraggingChanged: if (!dragging) { keyTimer.stop(); finish() }
    function finish() {
      if (Math.abs(value - target) > 1e-6) commit(value)
      else value = Qt.binding(function() { return ws.target })
    }
    Timer { id: keyTimer; interval: 450; onTriggered: ws.finish() }
  }

  component Label: Kit.SgSectionHeader { width: parent ? parent.width : 680; kind: "label" }

  // A picture of a window corner (T5 Corner radius, U24 rows).
  component CornerTile: Rectangle {
    id: ct
    property real cornerRadius: 12
    property string kind: "windows"
    width: 92; height: 52
    radius: 9
    color: Kit.SgTheme.page
    border.width: 1
    border.color: Kit.SgTheme.line
    clip: true
    Rectangle {
      visible: ct.kind === "windows" || ct.kind === "panels"
      x: 16; y: 14; width: parent.width; height: parent.height
      topLeftRadius: ct.cornerRadius
      color: Kit.SgTheme.pane
      border.width: 1
      border.color: Kit.SgTheme.focus
      Rectangle { x: 12; y: 10; width: 26; height: 3; radius: 1.5; color: Kit.SgTheme.faint; opacity: 0.6 }
      Rectangle { visible: ct.kind === "panels"; x: 12; y: 18; width: 40; height: 3; radius: 1.5; color: Kit.SgTheme.faint; opacity: 0.35 }
    }
    Rectangle {
      visible: ct.kind === "frame"
      x: 6; y: 6; width: 12; height: parent.height - 12
      radius: Math.min(6, ct.cornerRadius / 2)
      color: Kit.SgTheme.pane
      border.width: 1
      border.color: Kit.SgTheme.focus
    }
    Rectangle {
      visible: ct.kind === "frame"
      x: 24; y: 6; width: parent.width; height: parent.height
      topLeftRadius: ct.cornerRadius
      color: Kit.SgTheme.pane
      border.width: 1
      border.color: Kit.SgTheme.focus
    }
    Row {
      visible: ct.kind === "controls"
      anchors.centerIn: parent
      spacing: 6
      Rectangle { width: 40; height: 22; radius: Math.min(11, ct.cornerRadius); color: Kit.SgTheme.ink
        Rectangle { anchors.centerIn: parent; width: 18; height: 3; radius: 1.5; color: Kit.SgTheme.inkFg } }
      Rectangle { width: 22; height: 22; radius: Math.min(11, ct.cornerRadius); color: "transparent"; border.width: 1; border.color: Kit.SgTheme.boxRingHover }
    }
  }

  // =============================== T5 · overview ===================================
  Component {
    id: overview
    Column {
      width: parent ? parent.width : 680
      spacing: 28

      Settings.PageHeader {
        title: PebbleText.t("Windows")
        subtitle: PebbleText.t("Adjust transparency, depth, corners and spacing.")
      }

      Column {
        width: parent.width
        spacing: 10
        Label { text: PebbleText.t("Presets") }
        Item {
          width: parent.width
          height: 34
          Row {
            spacing: 8
            Repeater {
              // Your own looks first, then two of the built-in ones.
              model: wpage.glassPresets.filter(function(p) { return !p.builtin || p.id === "frosted" || p.id === "clear" || p.id === wpage.glassPreset })
                .sort(function(a, b) { return (a.builtin ? 1 : 0) - (b.builtin ? 1 : 0) }).slice(0, 5)
              Kit.SgButton {
                required property var modelData
                readonly property bool chosen: wpage.glassOn && modelData.id === wpage.glassPreset && !wpage.glassModified
                text: PebbleText.preset(modelData)
                icon: chosen ? "check" : ""
                armed: chosen
                onClicked: { if (!wpage.glassOn) wpage.glassSet("enabled", true); wpage.glassRun(["preset", modelData.id]) }
              }
            }
          }
          Row {
            anchors.right: parent.right
            spacing: 8
            Kit.SgButton {
              kind: "ghost"
              text: PebbleText.t("Reset")
              tooltip: PebbleText.t("Restore the Balanced look")
              onClicked: wpage.glassRun(["reset"])
            }
            Kit.SgButton {
              kind: "primary"
              text: PebbleText.t("Save as preset")
              onClicked: { wpage.host.open("windows/material"); wpage.naming = true }
            }
          }
        }
      }

      Kit.SgGroup {
        width: parent.width
        Kit.SgGroupRow {
          title: PebbleText.t("Window opacity")
          subtitle: PebbleText.t("Choose how much of the desktop shows through")
          Kit.SgSegmented {
            model: [PebbleText.t("Opaque"), PebbleText.t("Transparent"), PebbleText.t("Glassy")]
            autoSelect: false
            currentIndex: wpage.opacityKind
            enabled: wpage.glassLoaded
            onActivated: (i) => wpage.chooseOpacity(i)
          }
        }
        Kit.SgGroupRow {
          title: PebbleText.t("Blur strength")
          subtitle: PebbleText.t("Used by Transparent and Glassy")
          enabled: wpage.glassOn
          WSlider {
            enabled: wpage.glassOn && wpage.glassLoaded
            from: 1; to: 12; stepSize: 1
            target: Number(wpage.glass.size || 6)
            valueText: Math.round(value) + "px"
            onCommit: (v) => wpage.glassSet("size", Math.round(v))
          }
        }
        Kit.SgGroupRow {
          title: PebbleText.t("Unfocused windows")
          subtitle: PebbleText.t("How far windows fade when you look away")
          enabled: wpage.glassOn
          WSlider {
            enabled: wpage.glassOn && wpage.glassLoaded
            from: 0.4; to: 1; stepSize: 0.01
            target: Number(wpage.glass.inactive || 0.9)
            valueText: wpage.pct(value)
            onCommit: (v) => wpage.glassSet("inactive", Math.round(v * 100) / 100)
          }
        }
        Kit.SgGroupRow {
          id: shadowRow
          readonly property bool usable: wpage.depthOn && wpage.shown.look !== "custom" && wpage.recessLoaded
          title: PebbleText.t("Shadow strength")
          subtitle: !wpage.depthOn ? PebbleText.t("Flat windows have none") : wpage.shown.look === "custom" ? PebbleText.t("Custom depth · pick a style in Depth") : (wpage.themeProfile === "light" ? PebbleText.t("For light themes") : PebbleText.t("For dark themes"))
          enabled: usable
          WSlider {
            enabled: shadowRow.usable
            from: 0; to: 100; stepSize: 1
            target: Number(wpage.shown.intensity === undefined ? 50 : wpage.shown.intensity)
            valueText: Math.round(value) + "%"
            onCommit: (v) => wpage.setIntensity(Math.round(v), wpage.themeProfile)
          }
        }
        Kit.SgGroupRow {
          title: PebbleText.t("Depth")
          subtitle: PebbleText.t("Windows sit in the page, on it, or above it")
          Kit.SgSegmented {
            model: [PebbleText.t("Recessed"), PebbleText.t("Flat"), PebbleText.t("Raised")]
            autoSelect: false
            enabled: wpage.recessLoaded
            currentIndex: !wpage.recessLoaded ? -1 : !wpage.depthOn ? 1 : wpage.depthStyle === "raised" ? 2 : 0
            onActivated: (i) => wpage.setDepth(["recessed", "flat", "raised"][i])
          }
        }
      }

      Kit.SgGroup {
        width: parent.width
        Item {
          id: cornerRow
          property bool divider: false
          width: parent.width
          height: 96
          readonly property int px: wpage.pxOf("windows")
          CornerTile { x: 16; anchors.verticalCenter: parent.verticalCenter; width: 112; height: 72; cornerRadius: Math.round(cornerSlider.value * 1.2) }
          Column {
            x: 144
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text { text: PebbleText.t("Corner radius"); color: Kit.SgTheme.text; font.family: Kit.SgTheme.font; font.pixelSize: 13; font.weight: Font.Medium }
            Text { text: PebbleText.t("Windows and view cards"); color: Kit.SgTheme.faint; font.family: Kit.SgTheme.font; font.pixelSize: 13 }
          }
          WSlider {
            id: cornerSlider
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            from: 0; to: Math.round(wpage.base * 2); stepSize: 1
            target: cornerRow.px
            enabled: !wpage.shapeCommitting
            valueText: Math.round(value) + "px"
            onMoved: (v) => wpage.shapePreview(wpage.cornerShape(Math.round(v)))
            onCommit: (v) => { wpage.shapePreview(wpage.cornerShape(Math.round(v))); wpage.shapeCommit() }
          }
          Rectangle { visible: parent.divider; anchors.bottom: parent.bottom; x: 16; width: parent.width - 32; height: 1; color: Kit.SgTheme.groupDivider }
        }
        Kit.SgGroupRow {
          title: PebbleText.t("Gaps")
          subtitle: PebbleText.t("Space between windows and around the screen edge")
          Kit.SgSwitch {
            checked: !wpage.noGaps
            autoToggle: false
            enabled: !wpage.busy
            onToggled: (on) => wpage.setFlag("window-no-gaps", !on)
          }
        }
        Kit.SgGroupRow {
          title: PebbleText.t("1-window ratio")
          subtitle: PebbleText.t("A lone window keeps a square shape instead of filling the screen")
          Kit.SgSwitch {
            checked: wpage.squareRatio
            autoToggle: false
            enabled: !wpage.busy
            onToggled: (on) => wpage.setFlag("single-window-aspect-ratio", on)
          }
        }
      }

      Kit.SgGroup {
        width: parent.width
        Kit.SgListRow {
          property bool divider: false
          width: parent.width
          label: PebbleText.t("Material")
          value: !wpage.glassOn ? PebbleText.t("Opaque") : wpage.activeGlassPreset ? PebbleText.preset(wpage.activeGlassPreset) + (wpage.glassModified ? PebbleText.t(" · edited") : "") : PebbleText.t("Custom")
          chevron: true
          onClicked: wpage.host.open("windows/material")
        }
        Kit.SgListRow {
          property bool divider: false
          width: parent.width
          label: PebbleText.t("Depth")
          value: !wpage.depthOn ? PebbleText.t("Flat") : (wpage.depthStyle === "raised" ? PebbleText.t("Raised") : PebbleText.t("Recessed")) + " · " + (wpage.shown.look === "custom" ? PebbleText.t("Custom") : String(wpage.shown.look || "").charAt(0).toUpperCase() + String(wpage.shown.look || "").slice(1))
          chevron: true
          onClicked: wpage.host.open("windows/depth")
        }
        Kit.SgListRow {
          property bool divider: false
          width: parent.width
          label: PebbleText.t("Shape")
          value: wpage.shapeNow.original ? PebbleText.t("Original") : PebbleText.preset(wpage.shapePresets.filter(function(p) { return p.id === wpage.shapeNow.preset })[0] || { name: PebbleText.t("Custom") })
          chevron: true
          onClicked: wpage.host.open("windows/shape")
        }
      }
    }
  }

  // ---- Material ===================================
  Component {
    id: materialView
    Column {
      width: parent ? parent.width : 680
      spacing: 28

      Settings.PageHeader {
        title: PebbleText.t("Material")
        subtitle: PebbleText.t("How see-through windows are, and what the glass does to what is behind it.")
        trail: [PebbleText.t("Windows")]
        onCrumbClicked: wpage.host.open("windows")
      }

      Column {
        width: parent.width
        spacing: 10
        Label { text: wpage.glassOn ? PebbleText.t("Opacity · apps and browsers are tuned apart") : PebbleText.t("Opacity · windows are opaque now; these apply when glass is on") }
        Kit.SgGroup {
          width: parent.width
          Repeater {
            model: [
              { key: "active", label: PebbleText.t("Focused apps") },
              { key: "inactive", label: PebbleText.t("Unfocused apps") },
              { key: "browser_active", label: PebbleText.t("Focused browser") },
              { key: "browser_inactive", label: PebbleText.t("Unfocused browser") }
            ]
            Kit.SgGroupRow {
              id: gr
              required property var modelData
              title: modelData.label
              WSlider {
                enabled: wpage.glassLoaded
                from: 0.4; to: 1; stepSize: 0.01
                target: Number(wpage.glass[gr.modelData.key] || 1)
                valueText: wpage.pct(value)
                onCommit: (v) => wpage.glassSet(gr.modelData.key, Math.round(v * 100) / 100)
              }
            }
          }
        }
      }

      Column {
        width: parent.width
        spacing: 10
        Label { text: PebbleText.t("Backdrop · what shows through the glass") }
        Kit.SgGroup {
          width: parent.width
          Repeater {
            model: [
              { key: "size", label: PebbleText.t("Blur size"), from: 1, to: 12, step: 1, unit: "px" },
              { key: "brightness", label: PebbleText.t("Backdrop brightness"), from: 0.6, to: 1.2, step: 0.02 },
              { key: "contrast", label: PebbleText.t("Backdrop contrast"), from: 0.5, to: 1.5, step: 0.05 },
              { key: "vibrancy", label: PebbleText.t("Backdrop colour"), hint: PebbleText.t("Set to 0% to keep the original colours"), from: 0, to: 0.5, step: 0.01 }
            ]
            Kit.SgGroupRow {
              id: gr
              required property var modelData
              title: modelData.label
              subtitle: modelData.hint || ""
              WSlider {
                enabled: wpage.glassLoaded
                from: gr.modelData.from; to: gr.modelData.to; stepSize: gr.modelData.step
                target: Number(wpage.glass[gr.modelData.key] === undefined ? gr.modelData.from : wpage.glass[gr.modelData.key])
                valueText: gr.modelData.unit === "px" ? Math.round(value) + "px" : wpage.pct(value)
                onCommit: (v) => wpage.glassSet(gr.modelData.key, gr.modelData.unit === "px" ? Math.round(v) : Math.round(v * 1000) / 1000)
              }
            }
          }
        }
      }

      Column {
        width: parent.width
        spacing: 10
        Label {
          text: PebbleText.t("Presets")
          action: wpage.naming && wpage.renamingId === "" ? "" : PebbleText.t("Save as new")
          onActionClicked: { wpage.renamingId = ""; wpage.naming = true }
        }
        Kit.SgGroup {
          id: presetGroup
          width: parent.width
          // The chosen look first, then yours, then (on request) the built-in ones.
          readonly property var presetRows: {
            var all = wpage.glassPresets, out = [], seen = {}
            var add = function(p) { if (p && !seen[p.id]) { seen[p.id] = true; out.push(p) } }
            add(wpage.activeGlassPreset)
            for (var i = 0; i < all.length; i++) if (!all[i].builtin) add(all[i])
            if (wpage.allLooks) for (var j = 0; j < all.length; j++) add(all[j])
            return out
          }
          Item {
            property bool divider: false
            visible: wpage.glassLoaded && !wpage.activeGlassPreset
            width: parent.width
            height: visible ? 44 : 0
            Text {
              x: 40; anchors.verticalCenter: parent.verticalCenter
              text: PebbleText.t("Custom look · not saved as a preset")
              color: Kit.SgTheme.muted; font.family: Kit.SgTheme.font; font.pixelSize: 13
            }
            Rectangle { visible: parent.divider; anchors.bottom: parent.bottom; x: 16; width: parent.width - 32; height: 1; color: Kit.SgTheme.groupDivider }
          }
          Item {
            property bool divider: false
            visible: wpage.naming
            width: parent.width
            height: visible ? 52 : 0
            Kit.SgTextField {
              id: nameField
              x: 40
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - x - saveName.width - cancelName.width - 16 - 16
              small: true
              maximumLength: 40
              placeholderText: wpage.renamingId !== "" ? PebbleText.t("New name") : PebbleText.t("Name this look")
              onAccepted: saveName.clicked()
              Component.onCompleted: if (wpage.naming) Qt.callLater(focusField)
              onVisibleChanged: if (visible) { text = wpage.renamingId !== "" ? (wpage.presetById(wpage.renamingId) || { name: "" }).name : ""; Qt.callLater(focusField) }
              Keys.onEscapePressed: (e) => { wpage.naming = false; wpage.renamingId = ""; e.accepted = true }
            }
            Kit.SgButton {
              id: saveName
              anchors.right: cancelName.left; anchors.rightMargin: 6
              anchors.verticalCenter: parent.verticalCenter
              small: true
              text: wpage.renamingId !== "" ? PebbleText.t("Rename") : PebbleText.t("Save")
              enabled: nameField.text.trim() !== ""
              onClicked: {
                var name = nameField.text.trim()
                if (name === "") return
                wpage.glassRun(wpage.renamingId !== "" ? ["rename-preset", wpage.renamingId, name] : ["save-preset", name])
                wpage.naming = false; wpage.renamingId = ""
              }
            }
            Kit.SgButton {
              id: cancelName
              anchors.right: parent.right; anchors.rightMargin: 12
              anchors.verticalCenter: parent.verticalCenter
              small: true
              kind: "ghost"
              text: PebbleText.t("Cancel")
              onClicked: { wpage.naming = false; wpage.renamingId = "" }
            }
            Rectangle { visible: parent.divider; anchors.bottom: parent.bottom; x: 16; width: parent.width - 32; height: 1; color: Kit.SgTheme.groupDivider }
          }
          Repeater {
            model: presetGroup.presetRows
            Item {
              id: prow
              required property var modelData
              property bool divider: false
              readonly property bool active: wpage.glassOn && modelData.id === wpage.glassPreset
              readonly property var v: modelData.values || {}
              width: parent.width
              height: 44
              Rectangle {
                anchors.fill: parent; anchors.margins: 4
                radius: 10
                color: prow.active ? Kit.SgTheme.ctlFill : rowMouse.containsMouse ? Kit.SgTheme.ghostHover : "transparent"
                border.width: prow.active ? 1 : 0
                border.color: Kit.SgTheme.ctlBorder
              }
              MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: prow.active && !wpage.glassModified ? Qt.ArrowCursor : Qt.PointingHandCursor
                onClicked: { if (!wpage.glassOn) wpage.glassSet("enabled", true); wpage.glassRun(["preset", prow.modelData.id]) }
              }
              Kit.SgIcon { visible: prow.active; x: 16; anchors.verticalCenter: parent.verticalCenter; name: "check"; size: 14; stroke: 2.2; color: Kit.SgTheme.text }
              Row {
                x: 40
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10
                Text { text: PebbleText.preset(prow.modelData); textFormat: Text.PlainText; color: Kit.SgTheme.text; font.family: Kit.SgTheme.font; font.pixelSize: 13; font.weight: prow.active ? Font.Medium : Font.Normal }
                Text { visible: prow.active && wpage.glassModified; text: PebbleText.t("Changed since saved"); color: Kit.SgTheme.faint; font.family: Kit.SgTheme.font; font.pixelSize: 12 }
              }
              Row {
                visible: prow.active
                anchors.right: parent.right; anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Kit.SgButton {
                  visible: !prow.modelData.builtin && wpage.glassModified
                  small: true; kind: "primary"; text: PebbleText.t("Update")
                  onClicked: wpage.glassRun(["update-preset", prow.modelData.id])
                }
                Kit.SgButton {
                  visible: !prow.modelData.builtin
                  small: true; text: PebbleText.t("Rename")
                  onClicked: { wpage.renamingId = prow.modelData.id; wpage.naming = true }
                }
                Kit.SgButton {
                  visible: !prow.modelData.builtin
                  small: true; text: PebbleText.t("Delete"); kind: "destructive"
                  onClicked: deleteDialog.ask(prow.modelData)
                }
              }
              Text {
                visible: !prow.active
                anchors.right: parent.right; anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                text: [prow.v.active, prow.v.inactive, prow.v.browser_active, prow.v.browser_inactive].map(function(n) { return Math.round(Number(n) * 100) }).join(" / ")
                color: Kit.SgTheme.faint; font.family: Kit.SgTheme.mono; font.pixelSize: 12
              }
              Rectangle { visible: prow.divider; anchors.bottom: parent.bottom; x: 16; width: parent.width - 32; height: 1; color: Kit.SgTheme.groupDivider }
            }
          }
          Kit.SgListRow {
            property bool divider: false
            width: parent.width
            label: wpage.allLooks ? PebbleText.t("Fewer looks") : PebbleText.t("All built-in looks")
            value: wpage.allLooks ? "" : String(wpage.glassPresets.filter(function(p) { return p.builtin }).length)
            chevron: !wpage.allLooks
            onClicked: wpage.allLooks = !wpage.allLooks
          }
        }
      }

      Kit.SgDialog {
        id: deleteDialog
        property var target: null
        function ask(p) { target = p; text = "“" + p.name + PebbleText.t("” is removed from your presets. The windows keep their current look."); open() }
        icon: "trash"
        title: PebbleText.t("Delete this preset?")
        confirmText: PebbleText.t("Delete")
        destructive: true
        onAccepted: if (target) wpage.glassRun(["delete-preset", target.id])
      }
    }
  }

  // ---- Depth ======================================
  Component {
    id: depthView
    Column {
      width: parent ? parent.width : 680
      spacing: 28

      Settings.PageHeader {
        title: PebbleText.t("Depth")
        subtitle: PebbleText.t("Windows pressed into the page or lifted off it, tuned apart for light and dark themes.")
        trail: [PebbleText.t("Windows")]
        onCrumbClicked: wpage.host.open("windows")
      }

      Column {
        width: parent.width
        spacing: 10
        Item {
          width: parent.width
          height: 16
          Label { text: PebbleText.t("Style · three pressed in, three lifted") }
          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            readonly property var t: wpage.tuned
            text: !wpage.depthOn ? PebbleText.t("Flat · off") : t.look === "custom" ? PebbleText.t("Custom") : Number(t.intensity) === 50 ? PebbleText.t("As designed") : PebbleText.t("Intensity ") + t.intensity + "%"
            color: Kit.SgTheme.text; font.family: Kit.SgTheme.font; font.pixelSize: 12; font.weight: Font.Medium
          }
        }
        Row {
          id: tiles
          width: parent.width
          spacing: 8
          Repeater {
            model: wpage.depthLooks
            Kit.SgChoiceCard {
              id: card
              required property var modelData
              readonly property var lookValues: wpage.looks[modelData.style] && wpage.looks[modelData.style][modelData.id] ? wpage.looks[modelData.style][modelData.id][wpage.tuning] : ({})
              width: (tiles.width - tiles.spacing * 5) / 6
              previewHeight: 58
              text: modelData.label
              checked: wpage.depthOn && wpage.depthStyle === modelData.style && wpage.tuned.look === modelData.id
              enabled: wpage.recessLoaded
              onClicked: wpage.pickLook(modelData)
              Rectangle {
                anchors.fill: parent
                radius: 9
                color: wpage.tuning === "light" ? "#e3e4e8" : "#141414"
                readonly property real d: Number(card.lookValues.win_depth || 0)
                RectangularShadow {
                  visible: modelData.style === "raised"
                  anchors.fill: win
                  radius: win.radius
                  offset.y: 2 + 4 * parent.d
                  blur: 4 + 10 * parent.d
                  color: Qt.rgba(0, 0, 0, wpage.tuning === "light" ? 0.18 + 0.3 * parent.d : 0.4 + 0.5 * parent.d)
                }
                Rectangle {
                  id: win
                  anchors.centerIn: parent
                  width: parent.width - 26; height: parent.height - 22
                  radius: modelData.style === "raised" ? height / 2.6 : 6
                  color: wpage.tuning === "light" ? (modelData.style === "raised" ? "#f6f6f8" : "#d6d7dc") : (modelData.style === "raised" ? "#2a2a2a" : "#0b0b0b")
                  border.width: 1
                  border.color: wpage.tuning === "light" ? "#26000000" : (modelData.style === "raised" ? "#24ffffff" : "#14ffffff")
                  // Recessed: the cut along the top edge, deeper for deeper looks.
                  Rectangle {
                    visible: modelData.style === "recessed"
                    anchors.fill: parent; anchors.margins: 1
                    radius: parent.radius - 1
                    gradient: Gradient {
                      GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.25 + 0.55 * win.parent.d) }
                      GradientStop { position: 0.45; color: "transparent" }
                    }
                  }
                }
              }
            }
          }
        }
      }

      Kit.SgGroup {
        width: parent.width
        Kit.SgGroupRow {
          title: PebbleText.t("Tuning for")
          subtitle: PebbleText.t("Each side keeps its own look and intensity") + (wpage.tuning === wpage.themeProfile ? PebbleText.t(" · this side is in use") : "")
          Kit.SgSegmented {
            model: [PebbleText.t("Light themes"), PebbleText.t("Dark themes")]
            segmentWidth: 104
            autoSelect: false
            currentIndex: wpage.tuning === "light" ? 0 : 1
            onActivated: (i) => wpage.profile = i === 0 ? "light" : "dark"
          }
        }
        Kit.SgGroupRow {
          id: intensityRow
          readonly property bool usable: wpage.recessLoaded && wpage.tuned.look !== "custom"
          title: PebbleText.t("Intensity")
          subtitle: wpage.tuned.look === "custom" ? PebbleText.t("Custom · pick a style to use this") : ""
          enabled: usable
          WSlider {
            enabled: intensityRow.usable
            from: 0; to: 100; stepSize: 1
            target: Number(wpage.tuned.intensity === undefined ? 50 : wpage.tuned.intensity)
            valueText: Math.round(value) + "%"
            onCommit: (v) => wpage.setIntensity(Math.round(v), wpage.tuning)
          }
        }
        Kit.SgGroupRow {
          title: PebbleText.t("Light from above")
          subtitle: wpage.depthStyle === "raised" ? PebbleText.t("Light the top edge and shade the bottom") : PebbleText.t("Shade the top edge and light the bottom lip")
          Kit.SgSwitch {
            checked: Number(wpage.tuned.win_light || 0) > 0
            autoToggle: false
            enabled: wpage.recessLoaded
            onToggled: (on) => {
              // Off makes the look Custom; on goes back to the look it came from.
              var t = wpage.tuned
              if (!on) { if (t.look && t.look !== "custom") wpage.lightLook = t.look; wpage.setRaw("win_light", 0) }
              else if (t.look && t.look !== "custom") wpage.pickLook({ id: t.look, style: wpage.depthStyle }, true)
              else if (wpage.lightLook !== "") wpage.pickLook({ id: wpage.lightLook, style: wpage.depthStyle }, true)
              else wpage.setRaw("win_light", 0.4)
            }
          }
        }
        Kit.SgGroupRow {
          title: PebbleText.t("Keep light themes readable")
          subtitle: PebbleText.t("On light themes, windows stay nearly solid whatever the sliders say")
          Kit.SgSwitch {
            checked: wpage.glass.light_readable !== false
            autoToggle: false
            enabled: wpage.glassLoaded
            onToggled: (on) => wpage.glassSet("light_readable", on)
          }
        }
        Kit.SgListRow {
          property bool divider: false
          width: parent.width
          label: wpage.details ? PebbleText.t("Hide the four sliders") : PebbleText.t("Fine-tune")
          value: wpage.details ? "" : PebbleText.t("Depth, softness, light, lip")
          chevron: !wpage.details
          onClicked: wpage.details = !wpage.details
        }
      }

      Column {
        visible: wpage.details
        width: parent.width
        spacing: 10
        Label { text: PebbleText.t("Fine-tune · moving these makes the style Custom") }
        Kit.SgGroup {
          width: parent.width
          Repeater {
            model: [
              { key: "win_depth", label: wpage.depthStyle === "raised" ? PebbleText.t("Height") : PebbleText.t("Depth"), from: 0, to: 1, step: 0.05 },
              { key: "win_soft", label: wpage.depthStyle === "raised" ? PebbleText.t("Shadow softness") : PebbleText.t("Softness"), from: 2, to: 30, step: 1, unit: "px" },
              { key: "win_light", label: PebbleText.t("Light from above"), from: 0, to: 1, step: 0.05 },
              { key: "win_lip", label: wpage.depthStyle === "raised" ? PebbleText.t("Top sheen") : PebbleText.t("Lower highlight"), from: 0, to: 1, step: 0.05 }
            ]
            Kit.SgGroupRow {
              id: gr
              required property var modelData
              title: modelData.label
              WSlider {
                enabled: wpage.recessLoaded
                from: gr.modelData.from; to: gr.modelData.to; stepSize: gr.modelData.step
                target: Number(wpage.tuned[gr.modelData.key] || 0)
                valueText: gr.modelData.unit === "px" ? Math.round(value) + "px" : wpage.pct(value)
                onCommit: (v) => wpage.setRaw(gr.modelData.key, gr.modelData.unit === "px" ? Math.round(v) : Math.round(v * 100) / 100)
              }
            }
          }
        }
      }
    }
  }

  // ---- Shape ======================================
  Component {
    id: shapeView
    Column {
      width: parent ? parent.width : 680
      spacing: 28

      Settings.PageHeader {
        title: PebbleText.t("Shape")
        subtitle: PebbleText.t("How round every corner is. Saved apart from your colour theme.")
        trail: [PebbleText.t("Windows")]
        onCrumbClicked: wpage.host.open("windows")
      }

      Kit.SgGroup {
        width: parent.width
        Kit.SgGroupRow {
          title: PebbleText.t("Roundness")
          subtitle: PebbleText.t("Sharp at 0% · Rounded at 50% · Extra soft at 100%")
          WSlider {
            from: 0; to: 100; stepSize: 1
            target: wpage.shapeSaved.original ? 50 : Number(wpage.shapeSaved.amount)
            enabled: !wpage.shapeCommitting
            valueText: Math.round(value) + "%"
            onMoved: (v) => wpage.shapePreview(wpage.shapeWith(function(n) { n.amount = Math.round(v) }))
            onCommit: (v) => { wpage.shapePreview(wpage.shapeWith(function(n) { n.amount = Math.round(v) })); wpage.shapeCommit() }
          }
        }
        Kit.SgGroupRow {
          title: PebbleText.t("Link everything to Roundness")
          subtitle: wpage.linked ? PebbleText.t("On: the four surfaces below follow Roundness") : PebbleText.t("Off: each surface below keeps its own corner")
          Kit.SgSwitch {
            checked: wpage.linked
            autoToggle: false
            enabled: !wpage.shapeCommitting
            onToggled: (on) => wpage.shapeApplyNow(wpage.shapeWith(function(n, v) {
              if (on) { n.overrides = {}; return }
              var cats = ["windows", "frame", "panels", "controls"]
              for (var i = 0; i < cats.length; i++) n.overrides[cats[i]] = wpage.amountOf(v, cats[i])
            }))
          }
        }
      }

      Kit.SgGroup {
        width: parent.width
        Repeater {
          model: [
            { id: "windows", title: PebbleText.t("Windows"), sub: PebbleText.t("App windows and view cards") },
            { id: "panels", title: PebbleText.t("Panels and popups"), sub: PebbleText.t("Quick-control cards, menus, toasts") },
            { id: "frame", title: PebbleText.t("Rail and frame"), sub: PebbleText.t("The rail and the edge of the screen") },
            { id: "controls", title: PebbleText.t("Controls"), sub: PebbleText.t("Buttons, fields and rows. Dots stay round") }
          ]
          Item {
            id: catRow
            required property var modelData
            property bool divider: false
            width: parent.width
            height: 66
            enabled: !wpage.linked
            CornerTile {
              x: 10; anchors.verticalCenter: parent.verticalCenter
              kind: catRow.modelData.id
              opacity: catRow.enabled ? 1 : 0.5
              cornerRadius: Math.round(catSlider.value * 0.8)
            }
            Column {
              x: 118
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - x - catSlider.width - 32
              spacing: 2
              Text { text: catRow.modelData.title; color: catRow.enabled ? Kit.SgTheme.text : Kit.SgTheme.disabled; font.family: Kit.SgTheme.font; font.pixelSize: 13; font.weight: Font.Medium }
              Text { width: parent.width; elide: Text.ElideRight; text: catRow.modelData.sub; color: catRow.enabled ? Kit.SgTheme.faint : Kit.SgTheme.disabled; font.family: Kit.SgTheme.font; font.pixelSize: 13 }
            }
            WSlider {
              id: catSlider
              anchors.right: parent.right; anchors.rightMargin: 16
              anchors.verticalCenter: parent.verticalCenter
              from: 0; to: Math.round(wpage.base * 2); stepSize: 1
              target: wpage.pxOf(catRow.modelData.id)
              enabled: catRow.enabled && !wpage.shapeCommitting
              valueText: Math.round(value) + "px"
              function shapeAt(px) {
                var id = catRow.modelData.id
                return wpage.shapeWith(function(n) { n.overrides[id] = wpage.clampAmt(px * 50 / Math.max(1, wpage.base)) })
              }
              onMoved: (v) => wpage.shapePreview(shapeAt(Math.round(v)))
              onCommit: (v) => { wpage.shapePreview(shapeAt(Math.round(v))); wpage.shapeCommit() }
            }
            Rectangle { visible: catRow.divider; anchors.bottom: parent.bottom; x: 16; width: parent.width - 32; height: 1; color: Kit.SgTheme.groupDivider }
          }
        }
      }

      Column {
        width: parent.width
        spacing: 10
        Label { text: PebbleText.t("Presets") }
        Flow {
          width: parent.width
          spacing: 8
          Repeater {
            model: wpage.shapePresets
            Kit.SgButton {
              required property var modelData
              readonly property bool chosen: wpage.shapeNow.preset === modelData.id && (modelData.id !== "original" || wpage.shapeNow.original)
              text: PebbleText.preset(modelData)
              icon: chosen ? "check" : ""
              armed: chosen
              enabled: !wpage.shapeCommitting
              onClicked: wpage.enqueue("shape-apply", ["/usr/bin/python3", wpage.shapeHelper, "preset", modelData.id], "shape:apply")
            }
          }
        }
        Item {
          width: parent.width
          height: 34
          Kit.SgTextField {
            id: shapeName
            width: parent.width - shapeSave.width - 8
            small: false
            maximumLength: 40
            placeholderText: PebbleText.t("Name these corners as a preset")
            onAccepted: shapeSave.clicked()
          }
          Kit.SgButton {
            id: shapeSave
            anchors.right: parent.right
            text: PebbleText.t("Save as preset")
            enabled: shapeName.text.trim() !== "" && !wpage.shapeCommitting
            onClicked: {
              var name = shapeName.text.trim()
              if (name === "") return
              wpage.error = ""
              wpage.enqueue("shape", ["/usr/bin/python3", wpage.shapeHelper, "save", name], "")
              shapeName.text = ""
            }
          }
        }
      }
    }
  }
}
