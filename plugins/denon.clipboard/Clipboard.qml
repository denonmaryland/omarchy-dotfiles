import "../denon.bar/i18n"
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../denon.bar/panels" as Kit
import "ClipboardHistory.js" as ClipboardHistory

// Show the stock Omarchy history grouped by time. Use the existing capture
// and paste scripts and do not record which app was focused when copying.
Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null
  property bool opened: false
  property string filterText: ""
  property int selectedIndex: -1      // a model index, always a "row"
  property bool clearConfirmOpen: false
  property var history: []
  property double openedAt: 0

  property string historyPath: Quickshell.env("HOME") + "/.local/state/omarchy/clipboard-history.json"
  // The stock recorder: keeps the pkill pattern below matching across reloads.
  property string captureScript: root.omarchyPath + "/shell/plugins/clipboard/capture.sh"
  property int historyLimit: 500
  readonly property int maxListHeight: 560
  readonly property int rowCount: rowsCount

  property int rowsCount: 0
  property int listContentHeight: 0

  // ------------------------------------------------------------ lifecycle
  function open(payloadJson) {
    root.openedAt = Date.now()
    root.filterText = ""
    input.text = ""
    root.clearConfirmOpen = false
    root.rebuildDisplay()
    root.selectedIndex = root.firstRow()
    root.opened = true
    pointerGate.reset()
    Qt.callLater(function() { input.forceActiveFocus() })
  }

  function close() {
    root.clearConfirmOpen = false
    root.opened = false
  }

  function dismiss() {
    root.close()
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "omarchy.clipboard")
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  // ------------------------------------------------------------- history
  function loadHistory(raw) {
    root.history = ClipboardHistory.parseHistory(raw)
    if (root.opened) root.rebuildDisplay()
  }

  function saveHistory() {
    historyFile.setText(JSON.stringify(root.history.slice(0, root.historyLimit), null, 2) + "\n")
  }

  function addClipboardEntry(entry, snapshot) {
    var normalized = ClipboardHistory.normalizeEntry(entry)
    if (!normalized) return
    // The startup snapshot re-reads what is already on the clipboard: keep
    // its original time instead of stamping it as a new copy.
    if (snapshot && root.history.length > 0
        && ClipboardHistory.entryKey(root.history[0]) === ClipboardHistory.entryKey(normalized)) return
    normalized.at = Date.now()
    root.history = ClipboardHistory.addEntry(root.history, normalized, root.historyLimit)
    root.saveHistory()
    if (root.opened) root.rebuildDisplay()
  }

  function addClipboardJson(line, snapshot) {
    root.addClipboardEntry(ClipboardHistory.parseEntryJson(line), snapshot === true)
  }

  function requestClearHistory() {
    if (root.history.length === 0) return
    root.clearConfirmOpen = true
    Qt.callLater(function() { confirm.cancelButton.forceActiveFocus() })
  }

  function cancelClearHistory() {
    root.clearConfirmOpen = false
    Qt.callLater(function() { input.forceActiveFocus() })
  }

  function confirmClearHistory() {
    root.history = ClipboardHistory.clearHistory()
    root.saveHistory()
    root.clearConfirmOpen = false
    root.rebuildDisplay()
    root.selectedIndex = -1
    Qt.callLater(function() { input.forceActiveFocus() })
  }

  function removeSelected() {
    if (root.selectedIndex < 0 || root.selectedIndex >= rows.count) return
    var row = rows.get(root.selectedIndex)
    if (row.type !== "row") return
    var before = root.selectedIndex
    root.history = ClipboardHistory.removeEntryAt(root.history, row.historyIndex)
    root.saveHistory()
    root.rebuildDisplay()
    root.selectedIndex = root.nearestRow(before)
  }

  // --------------------------------------------------------------- display
  function kindOf(row) {
    if (row.entryType === "image") return "image"
    if (row.entryType === "file") return "file"
    var t = String(row.fullText || "").trim()
    if (/^(https?:\/\/|www\.)\S+$/i.test(t)) return "link"
    if (t.indexOf("\n") < 0 && (row.app === "Terminal"
        || /^(\$ |sudo |git |cd |ls |hyprctl |omarchy|npm |pnpm |yarn |cargo |python3? |pip |systemctl |journalctl |curl |ssh |docker |make |qs |jq |rg |grep |sed |awk |cat |mkdir |rm |cp |mv |chmod |wl-copy|wl-paste)/.test(t))) return "code"
    return "text"
  }

  function kindLabel(kind) {
    return kind === "image" ? PebbleText.t("Image") : kind === "file" ? PebbleText.t("Files") : kind === "link" ? PebbleText.t("Link")
      : kind === "code" ? PebbleText.t("Command") : PebbleText.t("Text")
  }

  function ago(at) {
    if (!(at > 0)) return ""
    var s = Math.max(0, Math.floor((root.openedAt - at) / 1000))
    if (s < 60) return "now"
    if (s < 3600) return Math.floor(s / 60) + "m"
    if (s < 86400) return Math.floor(s / 3600) + "h"
    return Math.floor(s / 86400) + "d"
  }

  function startOfToday() {
    var d = new Date(root.openedAt)
    d.setHours(0, 0, 0, 0)
    return d.getTime()
  }

  function rebuildDisplay() {
    var list = ClipboardHistory.displayRows(root.history, root.filterText, 60, Commons.I18n.t, Commons.I18n.tn, Commons.I18n.formatNumber)
    var today = root.startOfToday()
    var section = ""
    var height = 0
    var count = 0
    rows.clear()
    for (var i = 0; i < list.length; i++) {
      var r = list[i]
      var next = r.at >= today ? PebbleText.t("Today") : PebbleText.t("Earlier")
      if (next !== section) {
        section = next
        var first = rows.count === 0
        rows.append({ type: "header", label: next, rowHeight: first ? 26 : 32, entryType: "", kind: "", preview: "",
                      fullText: "", image: "", meta: "", when: "", mime: "", historyIndex: -1 })
        height += first ? 26 : 32
      }
      var kind = root.kindOf(r)
      var preview = kind === "link" ? r.previewText.replace(/^https?:\/\//i, "") : r.previewText
      var h = kind === "image" || r.previewImage ? 56 : 44
      rows.append({
        type: "row", label: "", rowHeight: h, entryType: r.entryType, kind: kind, preview: preview,
        fullText: "", image: r.previewImage ? Util.fileUrl(r.previewImage) : "",
        meta: r.app || root.kindLabel(kind), when: root.ago(r.at), mime: r.mime, historyIndex: r.index
      })
      height += h + 1
      count++
    }
    root.rowsCount = count
    root.listContentHeight = height
    if (root.selectedIndex >= rows.count || (root.selectedIndex >= 0 && rows.get(root.selectedIndex).type !== "row"))
      root.selectedIndex = root.nearestRow(root.selectedIndex)
  }

  function firstRow() {
    for (var i = 0; i < rows.count; i++) if (rows.get(i).type === "row") return i
    return -1
  }

  function nearestRow(index) {
    for (var i = Math.min(index, rows.count - 1); i >= 0; i--) if (rows.get(i).type === "row") return i
    return root.firstRow()
  }

  function move(delta, steps) {
    var n = steps || 1
    var i = root.selectedIndex
    var last = i
    for (var k = 0; k < n; k++) {
      var j = last
      do { j += delta } while (j >= 0 && j < rows.count && rows.get(j).type !== "row")
      if (j < 0 || j >= rows.count) {
        if (n > 1) break
        // A single step wraps around, as the stock picker does.
        j = delta > 0 ? -1 : rows.count
        do { j += delta } while (j >= 0 && j < rows.count && rows.get(j).type !== "row")
        if (j < 0 || j >= rows.count) return
      }
      last = j
    }
    root.selectedIndex = last
    pointerGate.reset()
    list.positionViewAtIndex(last, ListView.Contain)
  }

  function edge(end) {
    var i = end ? rows.count - 1 : 0
    while (i >= 0 && i < rows.count && rows.get(i).type !== "row") i += end ? -1 : 1
    if (i < 0 || i >= rows.count) return
    root.selectedIndex = i
    list.positionViewAtIndex(i, ListView.Contain)
  }

  function selectedRow() {
    if (root.selectedIndex < 0 || root.selectedIndex >= rows.count) return null
    var row = rows.get(root.selectedIndex)
    return row.type === "row" ? row : null
  }

  // Paste into the app that had focus, like the stock picker.
  function applySelected() {
    var row = root.selectedRow()
    if (!row) return
    root.dismiss()
    if (row.entryType === "image")
      Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-clipboard-paste-file", row.mime, root.pathOf(row)])
    else
      Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-clipboard-paste-text", "--shift-insert", "--history-index", String(row.historyIndex)])
  }

  function copySelected() {
    var row = root.selectedRow()
    if (!row) return
    root.dismiss()
    if (row.entryType === "image")
      Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-clipboard-paste-file", "--copy-only", row.mime, root.pathOf(row)])
    else
      Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-clipboard-paste-text", "--copy-only", "--history-index", String(row.historyIndex)])
  }

  function openSelected() {
    var row = root.selectedRow()
    if (!row) return
    root.dismiss()
    Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-clipboard-open", "--history-index", String(row.historyIndex)])
  }

  function pathOf(row) {
    var entry = root.history[row.historyIndex]
    return entry && entry.type === "image" ? String(entry.path || "") : ""
  }

  ListModel { id: rows }

  Connections {
    target: Commons.I18n
    function onStringsChanged() { if (root.opened) root.rebuildDisplay() }
  }

  // ------------------------------------------------------------ recording
  Component.onCompleted: initProc.running = true

  FileView {
    id: historyFile
    path: root.historyPath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.loadHistory(text())
    onLoadFailed: root.loadHistory("[]")
    onFileChanged: reload()
  }

  // Reap watchers left by a previous shell (stock or this clone: both run the
  // stock capture.sh), then start our own; pdeathsig ends them with the shell.
  Process {
    id: initProc
    command: ["pkill", "-f", "wl-paste .*--watch .*/shell/plugins/clipboard/capture\\.sh"]
    onExited: {
      currentProc.running = true
      textWatchProc.running = true
      imageWatchProc.running = true
    }
  }

  Process {
    id: currentProc
    command: [root.captureScript]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.addClipboardJson(text, true)
    }
  }

  Process {
    id: textWatchProc
    command: ["setpriv", "--pdeathsig", "TERM", "wl-paste", "--type", "text", "--watch", root.captureScript, "text"]
    onExited: watchRestartTimer.restart()
    stdout: SplitParser { onRead: function(data) { root.addClipboardJson(data) } }
  }

  Process {
    id: imageWatchProc
    command: ["setpriv", "--pdeathsig", "TERM", "wl-paste", "--type", "image/png", "--watch", root.captureScript, "image/png"]
    onExited: watchRestartTimer.restart()
    stdout: SplitParser { onRead: function(data) { root.addClipboardJson(data) } }
  }

  // One-shot: only runs when a watcher died.
  Timer {
    id: watchRestartTimer
    interval: 1000
    onTriggered: {
      if (!textWatchProc.running) textWatchProc.running = true
      if (!imageWatchProc.running) imageWatchProc.running = true
    }
  }

  // -------------------------------------------------------------- surface
  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "omarchy-clipboard"

    Rectangle { anchors.fill: parent; color: Commons.Color.menu.scrim }
    MouseArea { anchors.fill: parent; onClicked: root.dismiss() }

    PointerMoveGate { id: pointerGate; referenceItem: card }

    Kit.SgOverlaySurface {
      id: card
      radius: Kit.SgTheme.radiusDialog
      deep: true
      width: 640
      readonly property int listHeight: root.rowsCount === 0 ? 132 : Math.min(root.maxListHeight, root.listContentHeight + 16)
      height: 54 + 1 + listHeight + 1 + 38
      x: Math.round((panel.width - width) / 2)
      y: Math.round(panel.height * 0.125)

      MouseArea { anchors.fill: parent; onClicked: input.forceActiveFocus() }

      // ---- search
      Item {
        id: head
        width: parent.width
        height: 54

        Kit.SgIcon { x: 18; anchors.verticalCenter: parent.verticalCenter; size: 17; name: "clipboard"; color: Kit.SgTheme.muted }

        TextInput {
          id: input
          x: 18 + 17 + 12
          width: parent.width - x - escChip.width - 18 - 12
          anchors.verticalCenter: parent.verticalCenter
          color: Kit.SgTheme.text
          selectionColor: Kit.SgTheme.ctlHoverFill
          selectedTextColor: Kit.SgTheme.text
          font.family: Kit.SgTheme.font
          font.pixelSize: 15
          clip: true
          focus: true
          onTextChanged: if (text !== root.filterText) {
            root.filterText = text
            root.rebuildDisplay()
            root.selectedIndex = root.firstRow()
            list.positionViewAtBeginning()
          }

          Text {
            anchors.fill: parent
            visible: input.text === ""
            text: PebbleText.t("Search clipboard…")
            color: Kit.SgTheme.disabled
            font: input.font
            elide: Text.ElideRight
          }

          Keys.priority: Keys.BeforeItem
          Keys.onPressed: function(event) {
            if (root.clearConfirmOpen) return
            var shift = event.modifiers & Qt.ShiftModifier
            if (event.key === Qt.Key_Escape) {
              if (input.text !== "") input.text = ""
              else root.dismiss()
            } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_N && event.modifiers === Qt.ControlModifier)) {
              root.move(1)
            } else if (event.key === Qt.Key_Up || (event.key === Qt.Key_P && event.modifiers === Qt.ControlModifier)) {
              root.move(-1)
            } else if (event.key === Qt.Key_PageDown) {
              root.move(1, 6)
            } else if (event.key === Qt.Key_PageUp) {
              root.move(-1, 6)
            } else if (event.key === Qt.Key_Home && input.text === "") {
              root.edge(false)
            } else if (event.key === Qt.Key_End && input.text === "") {
              root.edge(true)
            } else if (event.key === Qt.Key_Delete && (shift || input.cursorPosition >= input.text.length)) {
              if (shift) root.requestClearHistory()
              else root.removeSelected()
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
              if (event.modifiers & Qt.AltModifier) root.openSelected()
              else if (shift) root.copySelected()
              else root.applySelected()
            } else return
            event.accepted = true
          }
        }

        Kit.SgBadge {
          id: escChip
          text: "esc"
          anchors.right: parent.right
          anchors.rightMargin: 18
          anchors.verticalCenter: parent.verticalCenter
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Kit.SgTheme.hairline }
      }

      // ---- history
      Item {
        id: body
        y: 55
        width: parent.width
        height: card.listHeight

        ListView {
          id: list
          x: 8
          y: 8
          width: parent.width - 16
          height: parent.height - 16
          model: rows
          spacing: 1
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          visible: root.rowsCount > 0

          delegate: Item {
            id: row
            required property int index
            required property string type
            required property string label
            required property int rowHeight
            required property string entryType
            required property string kind
            required property string preview
            required property string image
            required property string meta
            required property string when
            required property string mime
            readonly property bool hot: type === "row" && index === root.selectedIndex
            width: ListView.view.width
            height: rowHeight

            Text {
              visible: row.type === "header"
              x: 10
              anchors.bottom: parent.bottom
              anchors.bottomMargin: 4
              text: row.label
              textFormat: Text.PlainText
              color: Kit.SgTheme.faint
              font.family: Kit.SgTheme.font
              font.pixelSize: 12
              font.weight: Font.Medium
            }

            // The one state: clear glass under the armed row.
            Rectangle {
              visible: row.type === "row"
              anchors.fill: parent
              radius: Kit.SgTheme.radius
              color: row.hot ? (Kit.SgTheme.pebble ? Kit.SgTheme.wash : Kit.SgTheme.ctlFill) : "transparent"
              border.width: row.hot ? 1 : 0
              border.color: Kit.SgTheme.ctlBorder
              Kit.SolidEdge { force: true; shown: row.hot; edgeColor: "transparent"; rimColor: Kit.SgTheme.ctlTop }
            }

            Row {
              visible: row.type === "row"
              x: 10
              width: parent.width - 20
              height: parent.height
              spacing: 12

              Item {
                width: 16; height: 16
                anchors.verticalCenter: parent.verticalCenter
                Kit.SgIcon {
                  anchors.centerIn: parent
                  size: 16
                  color: row.hot ? Kit.SgTheme.text : Kit.SgTheme.muted
                  name: row.kind === "image" ? "photo" : row.kind === "file" ? "file" : ""
                  path: row.kind === "link" ? "M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1"
                    : row.kind === "code" ? "m8 7-5 5 5 5M16 7l5 5-5 5"
                    : row.kind === "text" ? "M5 6h14M5 12h14M5 18h9" : ""
                }
              }

              // Image thumbnail (64 x 40)
              Rectangle {
                visible: row.image !== ""
                width: 64; height: 40
                radius: 6
                anchors.verticalCenter: parent.verticalCenter
                color: Kit.SgTheme.tile
                border.width: 1
                border.color: Kit.SgTheme.tileBorder
                clip: true
                Image {
                  id: thumb
                  anchors.fill: parent
                  anchors.margins: 1
                  source: row.image !== "" && root.opened ? row.image : ""
                  sourceSize.width: 128
                  fillMode: Image.PreserveAspectCrop
                  asynchronous: true
                  cache: false
                }
              }

              Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 16 - 12 - (row.image !== "" ? 64 + 12 : 0) - 84 - 12 - 40 - 12
                spacing: 1
                Text {
                  width: parent.width
                  text: row.preview
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  maximumLineCount: 1
                  color: row.kind === "link" ? (Kit.SgTheme.pebble ? Kit.SgTheme.ink : Kit.SolidGlass.link) : row.hot ? Kit.SgTheme.text : Kit.SgTheme.textSoft
                  font.family: row.kind === "code" ? Kit.SgTheme.mono : Kit.SgTheme.font
                  font.pixelSize: row.kind === "code" ? 13 : 14
                  font.weight: row.kind === "code" ? Font.Normal : Font.Medium
                }
                Text {
                  visible: row.image !== ""
                  text: String(row.mime || "").replace(/^image\//, "").toUpperCase() + " image"
                  textFormat: Text.PlainText
                  color: Kit.SgTheme.faint
                  font.family: Kit.SgTheme.mono
                  font.pixelSize: 11
                }
              }

              Text {
                width: 84
                anchors.verticalCenter: parent.verticalCenter
                text: row.meta
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: row.hot ? Kit.SgTheme.muted : Kit.SgTheme.faint
                font.family: Kit.SgTheme.font
                font.pixelSize: 12
              }
              Text {
                width: 40
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignRight
                text: row.when
                textFormat: Text.PlainText
                color: row.hot ? Kit.SgTheme.muted : Kit.SgTheme.faint
                font.family: Kit.SgTheme.mono
                font.pixelSize: 11
              }
            }

            MouseArea {
              visible: row.type === "row"
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onPositionChanged: function(mouse) {
                if (pointerGate.moved(row, mouse)) root.selectedIndex = row.index
              }
              onClicked: { root.selectedIndex = row.index; root.applySelected() }
            }
          }
        }

        // R8: empty and no-match states.
        Column {
          visible: root.rowsCount === 0
          anchors.centerIn: parent
          width: parent.width - 80
          spacing: 6
          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.history.length === 0 ? PebbleText.t("Nothing copied yet") : PebbleText.t("No matches")
            textFormat: Text.PlainText
            color: Kit.SgTheme.text
            font.family: Kit.SgTheme.font
            font.pixelSize: 14
            font.weight: Font.DemiBold
          }
          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.history.length === 0 ? PebbleText.t("Text and images you copy show up here.") : PebbleText.t("Nothing in the clipboard matches “") + root.filterText + "”."
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            elide: Text.ElideRight
            maximumLineCount: 2
            color: Kit.SgTheme.muted
            font.family: Kit.SgTheme.font
            font.pixelSize: 13
          }
        }
      }

      // ---- footer
      Item {
        y: 55 + card.listHeight
        width: parent.width
        height: 39
        Rectangle { width: parent.width; height: 1; color: Kit.SgTheme.hairline }
        Text {
          x: 18
          anchors.verticalCenter: parent.verticalCenter
          anchors.verticalCenterOffset: 1
          text: PebbleText.t("Clipboard · ") + root.history.length + (root.history.length === 1 ? PebbleText.t(" item") : PebbleText.t(" items"))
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
            model: [PebbleText.t("↵ paste"), "Super Ctrl V", PebbleText.t("Del remove")]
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

    // Shift Del: clear everything, after asking.
    Rectangle {
      visible: root.clearConfirmOpen
      anchors.fill: parent
      color: "#33000000"
      MouseArea { anchors.fill: parent; onClicked: root.cancelClearHistory() }
      Kit.SgDialogBody {
        id: confirm
        x: Math.round((parent.width - width) / 2)
        y: card.y + 80
        width: implicitWidth
        height: implicitHeight
        icon: "trash"
        title: PebbleText.t("Clear clipboard history?")
        text: PebbleText.t("Removes all ") + root.history.length + PebbleText.t(" items. What is on the clipboard now stays.")
        confirmText: PebbleText.t("Clear history")
        destructive: true
        onAccepted: root.confirmClearHistory()
        onRejected: root.cancelClearHistory()
      }
    }
  }
}
