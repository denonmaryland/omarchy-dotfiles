import "../denon.bar/i18n"
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../denon.bar/panels" as Kit
import "ImagePickerModel.js" as ImagePickerModel

// Solid Glass background picker (Paper "4 · Pickers and deep menu", P6).
// A clone of omarchy.image-picker that keeps its protocol: the shell's
// `image-selector` IPC and omarchy-menu-images hand it rows, a selection file
// and a done file, so Super Ctrl Space / Super Ctrl W (omarchy-theme-bg-switcher)
// and every other caller of omarchy.image-picker reach it unchanged, and the
// caller still applies the pick (omarchy-theme-bg-set). Theme Studio picks
// and saves wallpapers in the same folders, so its downloads show up here.
//
// New: a grid instead of the carousel; for backgrounds the desktop previews the
// armed picture through the background service (the current-background link is
// not touched) and Esc puts the original back. A flat picture shows its hex
// (colors.sh, cached). The theme route ({"source":"themes"}) goes to the
// palette's theme picker (Package 5, P7). Nothing loads or ticks while closed.
Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null
  readonly property string home: Quickshell.env("HOME")

  property bool opened: false
  property var images: []                // { filePath, fileName, thumbnailPath }
  property var shown: []                 // indices into images that match the filter
  property int selected: -1              // index into shown
  property string filterText: ""
  property string selectedImage: ""
  property string selectionFile: ""
  property string doneFile: ""
  property bool requestActive: false
  property string loadedRows: ""
  property string imageDirs: ""
  property int requestSerial: 0
  property var colors: ({})              // thumbnail path -> { hex, sd }

  // Background mode: rows come from the theme's or the user's background
  // folders. Only then does moving preview on the desktop.
  property bool backgroundMode: false
  property string originalBackground: ""
  property string previewed: ""
  property string themeName: ""

  readonly property int columns: 4
  readonly property int tileW: 195
  readonly property int tileH: 152
  readonly property int gapW: 4
  readonly property int visibleRows: 3
  readonly property int rowCount: Math.ceil(shown.length / columns)
  readonly property int gridHeight: rowCount === 0 ? 132
    : 28 + Math.min(rowCount, visibleRows) * tileH + (Math.min(rowCount, visibleRows) - 1) * gapW

  // ------------------------------------------------------------ lifecycle
  // omarchy-shell summon/hide; the shell's image-selector IPC calls open()
  // with the same payload omarchy-menu-images builds.
  function open(payload) {
    var args = {}
    try { args = JSON.parse(payload || "{}") || {} } catch (e) { args = {} }
    if (args.source === "themes") {
      Util.execArgv(["omarchy-shell", "shell", "summon", "omarchy.menu", JSON.stringify({ menu: "theme" })])
      return
    }
    var rows = String(args.imageRows || "")
    var sel = String(args.selectedImage || "")
    var selFile = String(args.selectionFile || "")
    var done = String(args.doneFile || "")

    // Pressed again while open (Super Ctrl Space): the earlier request ends
    // without a pick and the armed picture moves to the next one.
    var again = root.opened && rows !== "" && rows === root.loadedRows
    if (root.requestActive && root.doneFile && root.doneFile !== done) root.release(root.doneFile)

    root.requestSerial += 1
    root.selectionFile = selFile
    root.doneFile = done
    root.requestActive = done !== ""

    if (again) {
      root.move(1)
      return
    }

    root.selectedImage = sel
    root.filterText = ""
    input.text = ""
    root.previewed = ""
    if (rows) {
      root.loadRows(rows)
    } else {
      root.imageDirs = String(args.imageDirs || "")
      scanProc.serial = root.requestSerial
      scanProc.command = [root.omarchyPath + "/shell/plugins/image-picker/list.sh", root.imageDirs]
      scanProc.running = true
    }
  }

  function close() { root.cancel() }

  function toggle() {
    if (root.opened) root.cancel()
  }

  // Called by the shell's image-selector cancel IPC.
  function closeSelector(nextDoneFile) {
    if (nextDoneFile && nextDoneFile !== root.doneFile) root.release(nextDoneFile)
    root.cancel()
  }

  function preloadRows() {}   // nothing is kept warm: zero idle cost

  function loadRows(rows) {
    root.loadedRows = rows
    root.images = ImagePickerModel.loadRows(rows)
    var bgDirs = [root.home + "/.local/state/omarchy/current/theme/backgrounds/", root.home + "/.config/omarchy/backgrounds/"]
    var bg = false
    for (var i = 0; i < root.images.length && !bg; i++)
      for (var d = 0; d < bgDirs.length; d++)
        if (root.images[i].filePath.indexOf(bgDirs[d]) === 0) bg = true
    root.backgroundMode = bg
    root.refilter()
    var at = ImagePickerModel.indexForSelectedImage(root.images, root.selectedImage)
    root.selected = Math.max(0, root.shown.indexOf(at))
    root.opened = true
    Qt.callLater(function() {
      grid.positionViewAtIndex(root.selected, GridView.Contain)
      input.forceActiveFocus()
    })
    if (bg) { themeNameFile.reload(); originalProc.running = true }
    var thumbs = root.images.map(function(img) { return img.thumbnailPath })
    if (thumbs.length > 0 && thumbs.length <= 200) {
      colorProc.command = [Qt.resolvedUrl("colors.sh").toString().replace(/^file:\/\//, "")].concat(thumbs)
      colorProc.collected = ""
      colorProc.running = true
    }
  }

  function refilter() {
    root.shown = ImagePickerModel.matchingIndices(root.images, root.filterText)
  }

  function current() {
    if (root.selected < 0 || root.selected >= root.shown.length) return null
    return root.images[root.shown[root.selected]]
  }

  function move(delta) {
    if (root.shown.length === 0) return
    var next = root.selected + delta
    if (Math.abs(delta) === 1) next = (next + root.shown.length) % root.shown.length
    else if (next < 0 || next >= root.shown.length) return
    root.selected = next
    pointerGate.reset()
    grid.positionViewAtIndex(root.selected, GridView.Contain)
  }

  onSelectedChanged: if (root.opened && root.backgroundMode) previewTimer.restart()

  // A short settle so holding an arrow does not fade through every picture.
  Timer {
    id: previewTimer
    interval: 140
    onTriggered: {
      var img = root.current()
      if (!root.opened || !img || root.isVideo(img.filePath) || img.filePath === root.previewed) return
      root.previewed = img.filePath
      Quickshell.execDetached(["omarchy-shell", "-q", "background", "set", img.filePath])
    }
  }

  function isVideo(path) {
    return /\.(mp4|m4v|mov|webm|mkv|avi)$/i.test(String(path || ""))
  }

  function restorePreview() {
    previewTimer.stop()
    if (root.previewed && root.originalBackground && root.previewed !== root.originalBackground)
      Quickshell.execDetached(["omarchy-shell", "-q", "background", "set", root.originalBackground])
    root.previewed = ""
  }

  function apply() {
    var img = root.current()
    if (!img || !root.selectionFile) { root.cancel(); return }
    previewTimer.stop()
    root.previewed = ""
    var sel = root.selectionFile
    var done = root.doneFile
    root.requestActive = false
    root.selectionFile = ""
    root.doneFile = ""
    root.opened = false
    // The caller (omarchy-menu-images) waits for the done file, then applies.
    Quickshell.execDetached(["bash", "-c", "printf '%s\\n' \"$1\" > \"$2\"; : > \"$3\"", "apply", img.filePath, sel, done])
  }

  function cancel() {
    root.restorePreview()
    if (root.requestActive && root.doneFile) root.release(root.doneFile)
    root.requestActive = false
    root.selectionFile = ""
    root.doneFile = ""
    root.opened = false
  }

  function release(path) {
    if (path) Quickshell.execDetached(["bash", "-c", ": > \"$1\"", "release", path])
  }

  function label(img) {
    var l = ImagePickerModel.labelForPath(img.filePath).replace(/^\d+\s+/, "")
    return l || ImagePickerModel.labelForPath(img.filePath)
  }

  function meta(img) {
    if (img.filePath === root.originalBackground && root.backgroundMode) return PebbleText.t("Current")
    if (root.isVideo(img.filePath)) return "Video"
    var c = root.colors[img.thumbnailPath]
    return c && c.sd < 0.01 ? c.hex : ""
  }

  function prettyTheme(name) {
    return String(name || "").split(/[-_]+/).map(function(w) { return w ? w[0].toUpperCase() + w.slice(1) : w }).join(" ")
  }

  // ------------------------------------------------------------- helpers
  FileView {
    id: themeNameFile
    path: root.home + "/.local/state/omarchy/current/theme.name"
    printErrors: false
    onLoaded: root.themeName = String(text() || "").trim()
  }

  Process {
    id: originalProc
    command: ["readlink", "-f", root.home + "/.local/state/omarchy/current/background"]
    stdout: StdioCollector { onStreamFinished: root.originalBackground = String(text || "").trim() }
  }

  Process {
    id: scanProc
    property int serial: 0
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (scanProc.serial === root.requestSerial) root.loadRows(String(text || ""))
    }
  }

  Process {
    id: colorProc
    property string collected: ""
    stdout: SplitParser { onRead: function(line) { colorProc.collected += line + "\n" } }
    onExited: {
      var next = {}
      var lines = colorProc.collected.split("\n")
      for (var i = 0; i < lines.length; i++) {
        var f = lines[i].split("\t")
        if (f.length === 3) next[f[0]] = { hex: f[1], sd: Number(f[2]) }
      }
      root.colors = next
    }
  }

  // -------------------------------------------------------------- surface
  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "omarchy-image-selector"

    Rectangle { anchors.fill: parent; color: Commons.Color.menu.scrim; visible: !root.backgroundMode }
    MouseArea { anchors.fill: parent; onClicked: root.cancel() }

    PointerMoveGate { id: pointerGate; referenceItem: card }

    Kit.SgOverlaySurface {
      id: card
      radius: Kit.SgTheme.radiusDialog
      deep: true
      width: 820
      height: 54 + 1 + root.gridHeight + 1 + 38
      x: Math.round((panel.width - width) / 2)
      y: Math.round(panel.height * 0.125)

      MouseArea { anchors.fill: parent; onClicked: input.forceActiveFocus() }

      // ---- search
      Item {
        width: parent.width
        height: 55
        Kit.SgIcon { x: 18; anchors.verticalCenter: parent.verticalCenter; size: 17; name: "search"; color: Kit.SgTheme.muted }
        TextInput {
          id: input
          x: 18 + 17 + 12
          width: parent.width - x - tail.width - 18 - 12
          anchors.verticalCenter: parent.verticalCenter
          color: Kit.SgTheme.text
          selectionColor: Kit.SgTheme.ctlHoverFill
          selectedTextColor: Kit.SgTheme.text
          font.family: Kit.SgTheme.font
          font.pixelSize: 15
          clip: true
          focus: true
          onTextChanged: if (text !== root.filterText) {
            var keep = root.current()
            root.filterText = text
            root.refilter()
            var at = keep ? root.shown.indexOf(root.images.indexOf(keep)) : -1
            root.selected = at >= 0 ? at : (root.shown.length ? 0 : -1)
            grid.positionViewAtBeginning()
          }
          Text {
            anchors.fill: parent
            visible: input.text === ""
            text: root.backgroundMode ? PebbleText.t("Search backgrounds…") : PebbleText.t("Search images…")
            color: Kit.SgTheme.disabled
            font: input.font
            elide: Text.ElideRight
          }
          Keys.priority: Keys.BeforeItem
          Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
              if (input.text !== "") input.text = ""
              else root.cancel()
            } else if (event.key === Qt.Key_Right) {
              root.move(1)
            } else if (event.key === Qt.Key_Left) {
              root.move(-1)
            } else if (event.key === Qt.Key_Down) {
              root.move(root.columns)
            } else if (event.key === Qt.Key_Up) {
              root.move(-root.columns)
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
              root.apply()
            } else return
            event.accepted = true
          }
        }
        Row {
          id: tail
          anchors.right: parent.right
          anchors.rightMargin: 18
          anchors.verticalCenter: parent.verticalCenter
          spacing: 12
          Rectangle {
            height: 24
            width: countText.implicitWidth + 16
            radius: 6
            color: Kit.SgTheme.ghostHover
            border.width: 1
            border.color: Kit.SgTheme.wellRing
            Text {
              id: countText
              anchors.centerIn: parent
              text: root.backgroundMode && root.themeName ? root.prettyTheme(root.themeName) + " · " + root.images.length
                : root.images.length + (root.images.length === 1 ? PebbleText.t(" image") : PebbleText.t(" images"))
              textFormat: Text.PlainText
              color: Kit.SgTheme.muted
              font.family: Kit.SgTheme.font
              font.pixelSize: 12
              font.weight: Font.Medium
            }
          }
          Kit.SgBadge { text: "esc"; anchors.verticalCenter: parent.verticalCenter }
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Kit.SgTheme.hairline }
      }

      // ---- grid
      GridView {
        id: grid
        x: 14
        y: 55 + 14
        width: root.columns * (root.tileW + root.gapW)
        height: root.gridHeight - 28 + 14
        cellWidth: root.tileW + root.gapW
        cellHeight: root.tileH + root.gapW
        clip: true
        cacheBuffer: 0
        boundsBehavior: Flickable.StopAtBounds
        model: root.opened ? root.shown.length : 0
        visible: root.shown.length > 0

        delegate: Item {
          id: tile
          required property int index
          readonly property var img: root.images[root.shown[index]] || null
          readonly property bool hot: index === root.selected
          readonly property bool isCurrent: !!img && root.backgroundMode && img.filePath === root.originalBackground
          readonly property string metaText: img ? root.meta(img) : ""
          width: root.tileW
          height: root.tileH

          Rectangle {
            anchors.fill: parent
            radius: Kit.SgTheme.radiusPane
            color: tile.hot ? (Kit.SgTheme.pebble ? Kit.SgTheme.wash : Kit.SgTheme.ctlFill) : tileMouse.containsMouse ? Kit.SgTheme.ghostHover : "transparent"
            border.width: tile.hot ? 1 : 0
            border.color: Kit.SgTheme.ctlBorder
            Kit.SolidEdge { force: true; shown: tile.hot; edgeColor: "transparent"; rimColor: Kit.SgTheme.ctlTop }
          }

          Rectangle {
            id: frame
            x: 6; y: 6
            width: parent.width - 12
            height: 114
            radius: Kit.SgTheme.radiusSmall
            color: Kit.SgTheme.tileOff
            clip: true
            Image {
              anchors.fill: parent
              source: tile.img && root.opened ? Util.fileUrl(tile.img.thumbnailPath) : ""
              sourceSize.width: 2 * 183
              sourceSize.height: 2 * 114
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              cache: false
              smooth: true
              layer.enabled: false
            }
            // Hairline on top of the picture; the armed one gets the focus line.
            Rectangle {
              anchors.fill: parent
              radius: Kit.SgTheme.radiusSmall
              color: "transparent"
              border.width: 1
              border.color: tile.hot ? Kit.SgTheme.focus : Kit.SgTheme.hairline
            }
            // The current background: an ink check in the corner.
            Rectangle {
              visible: tile.isCurrent
              width: 18; height: 18; radius: 9
              anchors.right: parent.right; anchors.rightMargin: 7
              anchors.top: parent.top; anchors.topMargin: 7
              color: Kit.SgTheme.ink
              Kit.SgIcon { anchors.centerIn: parent; size: 11; stroke: 3; name: "check"; color: Kit.SgTheme.inkFg }
            }
          }

          Row {
            x: 10
            y: 6 + 114 + 8
            width: parent.width - 20
            spacing: 8
            Text {
              width: parent.width - metaLabel.width - (metaLabel.text ? 8 : 0)
              text: tile.img ? root.label(tile.img) : ""
              textFormat: Text.PlainText
              elide: Text.ElideRight
              color: tile.hot || tile.isCurrent ? Kit.SgTheme.text : Kit.SgTheme.textSoft
              font.family: Kit.SgTheme.font
              font.pixelSize: 13
              font.weight: Font.Medium
            }
            Text {
              id: metaLabel
              anchors.baseline: parent.children[0].baseline
              text: tile.metaText
              textFormat: Text.PlainText
              color: tile.hot ? Kit.SgTheme.muted : Kit.SgTheme.faint
              font.family: tile.metaText.charAt(0) === "#" ? Kit.SgTheme.mono : Kit.SgTheme.font
              font.pixelSize: tile.metaText.charAt(0) === "#" ? 11 : 12
            }
          }

          MouseArea {
            id: tileMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPositionChanged: function(mouse) {
              if (pointerGate.moved(tile, mouse)) root.selected = tile.index
            }
            onClicked: { root.selected = tile.index; root.apply() }
          }
        }
      }

      Column {
        visible: root.shown.length === 0
        x: 40
        y: 55 + 40
        width: parent.width - 80
        spacing: 6
        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: root.images.length === 0 ? PebbleText.t("No pictures here yet") : PebbleText.t("No matches")
          textFormat: Text.PlainText
          color: Kit.SgTheme.text
          font.family: Kit.SgTheme.font
          font.pixelSize: 14
          font.weight: Font.DemiBold
        }
        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: root.images.length === 0 ? PebbleText.t("Add pictures to ~/.config/omarchy/backgrounds/<theme>, or find some in Theme Studio.")
            : PebbleText.t("Nothing matches “") + root.filterText + "”."
          textFormat: Text.PlainText
          wrapMode: Text.WordWrap
          color: Kit.SgTheme.muted
          font.family: Kit.SgTheme.font
          font.pixelSize: 13
        }
      }

      // ---- footer
      Item {
        y: 55 + root.gridHeight
        width: parent.width
        height: 39
        Rectangle { width: parent.width; height: 1; color: Kit.SgTheme.hairline }
        Text {
          x: 18
          anchors.verticalCenter: parent.verticalCenter
          anchors.verticalCenterOffset: 1
          text: root.backgroundMode ? PebbleText.t("Previews on the desktop as you move") : ""
          textFormat: Text.PlainText
          color: Kit.SgTheme.faint
          font.family: Kit.SgTheme.font
          font.pixelSize: 12
        }
        Row {
          anchors.right: parent.right
          anchors.rightMargin: 18
          anchors.verticalCenter: parent.verticalCenter
          anchors.verticalCenterOffset: 1
          spacing: 16
          Repeater {
            model: root.backgroundMode ? [PebbleText.t("←→↑↓ move"), PebbleText.t("↵ set"), PebbleText.t("Super Ctrl Space next")] : [PebbleText.t("←→↑↓ move"), PebbleText.t("↵ choose")]
            Text {
              required property string modelData
              text: modelData
              textFormat: Text.PlainText
              color: Kit.SgTheme.faint
              font.family: Kit.SgTheme.mono
              font.pixelSize: 11
            }
          }
        }
      }
    }
  }
}
