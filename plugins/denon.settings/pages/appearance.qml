// settings-page
// title: Appearance
// icon: sun
// group: Look
// order: 10
// subtitle: How the whole desktop looks. Changes apply as you make them.
// keywords: theme, wallpaper, glass, corners, radius, rounding, roundness, font, typeface, terminal, monospace, rail
import "../../denon.bar/i18n"
import QtQuick
import Quickshell
import Quickshell.Io
import "../../denon.bar/panels" as Kit
import ".." as Settings

Column {
  id: page
  property var host: null
  spacing: 28

  readonly property string home: Quickshell.env("HOME")

  readonly property bool pebbleRail: !!Kit.PanelMotion.bar && Kit.PanelMotion.bar.shellMode === true
  readonly property string railEdge: pebbleRail ? Kit.PanelMotion.bar.position : "left"
  property string theme: ""
  property var fonts: []
  property string font: ""
  property bool busy: false
  property string busyText: ""
  property string error: ""
  property string pendingFont: ""

  function pretty(name) {
    var s = name.replace(/[-_]+/g, " ")
    return s.replace(/(^| )[a-z]/g, function(initial) { return initial.toUpperCase() })
  }

  // ---- one command at a time --------------------------------------------------
  property var queued: null
  function run(argv, label) {
    if (busy) { queued = { argv: argv, label: label }; return }
    error = ""
    busy = true
    busyText = label
    runner.command = argv
    runner.running = true
  }
  Process {
    id: runner
    property string err: ""
    stderr: StdioCollector { onStreamFinished: runner.err = text }
    stdout: StdioCollector { id: runnerOut }
    onExited: (code) => {
      page.busy = false
      page.busyText = ""
      if (code !== 0) page.error = PebbleText.t("Could not apply this font.")
      if (page.queued) { var q = page.queued; page.queued = null; page.run(q.argv, q.label) }
    }
  }

  // ---- state, read back from the system ---------------------------------------
  FileView {
    path: page.home + "/.local/state/omarchy/current/theme.name"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: page.theme = text().trim()
  }
  Process {
    id: fontList
    running: true
    command: ["omarchy-font-list"]
    stdout: StdioCollector { onStreamFinished: page.fonts = text.split("\n").map(function(s) { return s.trim() }).filter(function(s) { return s !== "" }) }
  }
  Process {
    running: true
    command: ["omarchy-font-current"]
    stdout: StdioCollector { onStreamFinished: page.font = text.trim() }
  }

  // ---- header ----------------------------------------------------------------------
  Settings.PageHeader {
    title: PebbleText.t("Appearance")
    subtitle: PebbleText.t("Choose a theme, then tune the details.")
  }

  // A miniature of the active palette, position and corner settings.
  // Paint the desktop abstractly, without reading any window or wallpaper.
  Kit.SgCard {
    visible: Kit.SgTheme.pebble
    width: parent.width
    height: 166
    padding: 18
    Column {
      x: 4
      width: parent.width - miniature.width - 28
      anchors.verticalCenter: parent.verticalCenter
      spacing: 6
      Text {
        text: PebbleText.t("Current theme")
        font.family: Kit.SgTheme.font
        font.pixelSize: 13
        color: Kit.SgTheme.muted
      }
      Text {
        width: parent.width
        text: page.theme !== "" ? page.pretty(page.theme) : "…"
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Kit.SgTheme.text
        font.family: Kit.SgTheme.font
        font.pixelSize: 24
        font.weight: Font.Medium
        font.letterSpacing: -0.35
      }
      Item { width: 1; height: 6 }
      Row {
        spacing: 8
        Kit.SgButton {
          kind: "primary"
          icon: "palette"
          text: PebbleText.t("Themes")
          onClicked: if (page.host) page.host.open("theme")
        }
        Kit.SgButton {
          icon: "photo"
          text: PebbleText.t("Wallpaper")
          onClicked: if (page.host) page.host.open("wallpaper")
        }
      }
    }
    Rectangle {
      id: miniature
      width: 224
      height: parent.height
      anchors.right: parent.right
      radius: Kit.SgTheme.radiusPane
      readonly property color accent: Kit.SgTheme.ink
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: Kit.SgTheme.page }
        GradientStop { position: 1; color: Qt.tint(Kit.SgTheme.page, Qt.rgba(miniature.accent.r, miniature.accent.g, miniature.accent.b, 0.27)) }
      }
      border.width: 1
      border.color: Kit.SgTheme.line
      Item {
        id: rail
        readonly property bool vertical: page.railEdge === "left" || page.railEdge === "right"
        x: page.railEdge === "right" ? parent.width - width - 4 : 4
        y: page.railEdge === "bottom" ? parent.height - height - 4 : 4
        width: vertical ? 11 : parent.width - 8
        height: vertical ? parent.height - 8 : 11
        Rectangle { anchors.fill: parent; radius: 6; color: Kit.SgTheme.ctlFill }
        Repeater {
          model: 5
          Rectangle {
            required property int index
            readonly property bool selected: index === 2
            width: !rail.vertical && selected ? 11 : 5
            height: rail.vertical && selected ? 11 : 5
            x: (rail.width - width) / 2 + (rail.vertical ? 0 : (index - 2) * 11)
            y: (rail.height - height) / 2 + (rail.vertical ? (index - 2) * 11 : 0)
            radius: 3
            color: selected ? miniature.accent : Kit.SgTheme.fg
            opacity: selected ? 1 : 0.4
          }
        }
      }
      Item {
        anchors.fill: parent
        anchors.leftMargin: page.railEdge === "left" ? 20 : 6
        anchors.rightMargin: page.railEdge === "right" ? 20 : 6
        anchors.topMargin: page.railEdge === "top" ? 20 : 6
        anchors.bottomMargin: page.railEdge === "bottom" ? 20 : 6
        Repeater {
          model: 2
          Rectangle {
            required property int index
            x: index === 0 ? 0 : parent.width - width
            width: Math.floor((parent.width - 5) * (index === 0 ? 0.61 : 0.39))
            height: parent.height
            radius: Kit.DesktopShape.radius("windows", 7)
            color: Kit.SgTheme.pane
            border.width: 1
            border.color: index === 0 ? miniature.accent : Kit.SgTheme.line
            Column {
              x: 10; y: 12
              width: parent.width - 20
              spacing: 6
              Repeater {
                model: [0.62, 0.84, 0.48, 0.73, 0.9, 0.34]
                Rectangle {
                  required property int index
                  required property real modelData
                  x: index > 0 && index < 4 ? 5 : 0
                  width: parent.width * modelData
                  height: 3
                  radius: 1.5
                  color: index === 0 || index === 5 ? miniature.accent : Kit.SgTheme.fg
                  opacity: index === 0 || index === 5 ? 0.92 : 0.27
                }
              }
            }
          }
        }
      }
    }
  }

  // ---- rows ------------------------------------------------------------------------
  Kit.SgGroup {
    width: parent.width

    Kit.SgGroupRow {
      visible: Kit.SgTheme.pebble
      title: PebbleText.t("Window finish")
      subtitle: PebbleText.t("Opacity, blur, raised edges and shadows")
      Row {
        spacing: 8
        Kit.SgButton {
          text: PebbleText.t("Glass")
          onClicked: if (page.host) page.host.open("windows/material")
        }
        Kit.SgButton {
          text: PebbleText.t("Depth")
          onClicked: if (page.host) page.host.open("windows/depth")
        }
      }
    }
    Kit.SgGroupRow {
      id: corners
      title: PebbleText.t("Corners")
      subtitle: PebbleText.t("Windows and cards")
      readonly property string helper: page.home + "/.local/share/omarchy-shape/control.py"
      readonly property real base: Kit.DesktopShape.windowBaseline
      readonly property int px: Kit.DesktopShape.original ? Math.round(base) : Math.round(base * Kit.DesktopShape.amount("windows") / 50)
      property bool committing: false

      // Windows and cards (panels) move together and keep their ratio;
      // the rail and the small controls keep their own rounding.
      function shapeFor(px) {
        var v = JSON.parse(JSON.stringify(Kit.DesktopShape.committed))
        var ov = v.overrides || {}
        var amt = function(k) { return v.original ? 50 : (ov[k] !== undefined ? Number(ov[k]) : Number(v.amount)) }
        var clamp = function(n) { return Math.max(0, Math.min(100, Math.round(n * 100) / 100)) }
        var oldW = amt("windows")
        var newW = clamp(px * 50 / Math.max(1, base))
        var next = {}
        for (var k in ov) next[k] = ov[k]
        if (v.original) next = {}
        next.panels = clamp(oldW > 0 ? amt("panels") * newW / oldW : newW)
        next.windows = newW
        return { version: 1, original: false, amount: v.original ? 50 : v.amount, overrides: next, preset: "custom" }
      }
      function preview(px) {
        Kit.DesktopShape.draft = shapeFor(px)
        if (!previewTimer.running) previewTimer.start()
      }
      function commit() {
        previewTimer.stop()
        if (!Kit.DesktopShape.draft || shapeJob.running) return
        committing = true
        shapeJob.command = ["/usr/bin/python3", helper, "apply", JSON.stringify(Kit.DesktopShape.draft)]
        shapeJob.running = true
      }
      Component.onDestruction: {
        if (Kit.DesktopShape.draft && !committing) {
          Kit.DesktopShape.draft = null
          Quickshell.execDetached(["/usr/bin/python3", helper, "restore"])
        }
      }
      // Runs only while the slider moves.
      Timer {
        id: previewTimer
        interval: 140
        onTriggered: if (Kit.DesktopShape.draft && !shapeJob.running) Quickshell.execDetached(["/usr/bin/python3", corners.helper, "preview", JSON.stringify(Kit.DesktopShape.draft)])
      }
      Timer { id: keyCommit; interval: 450; onTriggered: corners.commit() }
      // DesktopShape's file watch can miss an atomic replace from another
      // writer, so read the committed shape fresh each time the page opens.
      Process {
        running: true
        command: ["/usr/bin/python3", corners.helper, "state"]
        stdout: StdioCollector {
          onStreamFinished: {
            try { var r = JSON.parse(text); if (r.values && !Kit.DesktopShape.draft) Kit.DesktopShape.committed = r.values } catch (e) {}
          }
        }
      }
      Process {
        id: shapeJob
        property string out: ""
        property string err: ""
        stdout: StdioCollector { onStreamFinished: shapeJob.out = text }
        stderr: StdioCollector { onStreamFinished: shapeJob.err = text }
        onExited: (code) => {
          if (code === 0) {
            try { var r = JSON.parse(shapeJob.out); if (r.values) Kit.DesktopShape.committed = r.values } catch (e) {}
          } else {
            page.error = PebbleText.t("Could not apply corners.")
          }
          Kit.DesktopShape.draft = null
          corners.committing = false
        }
      }

      Kit.SgSlider {
        id: cornerSlider
        width: 228
        from: 0
        to: Math.round(corners.base * 2)
        stepSize: 1
        value: corners.px
        valueText: Math.round(value) + "px"
        enabled: !corners.committing
        onMoved: (v) => {
          corners.preview(Math.round(v))
          if (!dragging) keyCommit.restart()
        }
        onDraggingChanged: if (!dragging) corners.commit()
      }
    }

    Kit.SgGroupRow {
      visible: Kit.SgTheme.pebble
      title: page.pebbleRail ? PebbleText.t("Rail and frame") : PebbleText.t("Desktop shape")
      subtitle: page.pebbleRail ? PebbleText.t("Rail movement and individual corner settings") : PebbleText.t("Separate corner settings for each surface")
      Row {
        spacing: 8
        Kit.SgButton {
          visible: page.pebbleRail
          text: PebbleText.t("Rail")
          onClicked: if (page.host) page.host.open("rail")
        }
        Kit.SgButton {
          text: PebbleText.t("Shape")
          onClicked: if (page.host) page.host.open("windows/shape")
        }
      }
    }

    Kit.SgGroupRow {
      title: PebbleText.t("Monospace font")
      subtitle: PebbleText.t("Terminals and shell text")
      Kit.SgDropdown {
        model: page.fonts
        currentIndex: page.fonts.indexOf(page.font)
        placeholderText: page.font !== "" ? page.font : PebbleText.t("Font")
        autoSelect: false
        enabled: !page.busy && page.fonts.length > 0
        menuWidth: 260
        onActivated: (i) => {
          if (page.fonts[i] === page.font) return
          page.pendingFont = page.fonts[i]
          fontDialog.open()
        }
      }
    }
  }

  Text {
    visible: page.busy || page.error !== ""
    width: parent.width
    text: page.busy ? page.busyText : page.error
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: page.busy ? Kit.SgTheme.muted : Kit.SgTheme.danger
    font.family: Kit.SgTheme.font
    font.pixelSize: 13
  }

  Kit.SgDialog {
    id: fontDialog
    icon: "terminal"
    title: PebbleText.t("Change the monospace font?")
    text: PebbleText.t("Terminals and the shell switch to ") + page.pendingFont + PebbleText.t(". You may need to reopen terminal windows to see the new font.")
    confirmText: PebbleText.t("Change font")
    onAccepted: page.run(["omarchy-font-set", page.pendingFont], PebbleText.t("Changing the font…"))
  }
}
