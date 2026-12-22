import "../denon.bar/i18n"
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../denon.bar/panels" as Kit

// Solid Glass emoji picker (Paper "4 · Pickers and deep menu", P5). A clone
// of omarchy.emojis: Super Ctrl E (and every caller of omarchy.emojis)
// reaches it unchanged, and an emoji is typed into the focused app with the
// same omarchy-menu-emoji-insert. New: category tabs, a Recent row kept in
// ~/.local/state/denon-emojis/recent.json, and the name and :shortcode: of
// the armed emoji. emoji-data.json is the stock list plus a category, a name
// and a shortcode per emoji (tools/build-data.py). Nothing ticks while closed.
Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null
  property bool opened: false
  property string filterText: ""

  property var entries: []      // emoji-data.json
  readonly property var all: PebbleText.italian ? entries.map(function(entry) {
    var info = names[entry.e]
    return info ? Object.assign({}, entry, { n: info[0], k: entry.k + " " + entry.n + " " + info[1] }) : entry
  }) : entries
  property var names: ({})      // localized names and search terms
  property var recent: []       // emoji strings, newest first
  property var items: []        // what is shown, in order: data objects
  property var itemRow: []      // items index -> rows index
  property int selected: 0      // items index

  readonly property int columns: 12
  readonly property int cell: 36
  readonly property int gap: 8
  readonly property int listHeight: 250
  readonly property var sections: [
    { id: "recent", label: PebbleText.t("Recent") }, { id: "smileys", label: PebbleText.t("Smileys") }, { id: "people", label: PebbleText.t("People") },
    { id: "nature", label: PebbleText.t("Nature") }, { id: "food", label: PebbleText.t("Food") }, { id: "travel", label: PebbleText.t("Travel") },
    { id: "objects", label: PebbleText.t("Objects") }, { id: "symbols", label: PebbleText.t("Symbols") }
  ]
  property string topSection: "recent"
  readonly property string recentPath: Quickshell.env("HOME") + "/.local/state/denon-emojis/recent.json"

  // Tones of the one state, derived from the kit's ink tone for dark and light.
  readonly property color _i: Kit.SgTheme.pebble ? Kit.SgTheme.ink : Kit.SgTheme.light ? "#292e38" : "#ffffff"
  readonly property color cellHot: Qt.rgba(_i.r, _i.g, _i.b, Kit.SgTheme.light ? 0.12 : 0.10)
  readonly property color cellHotBorder: Qt.rgba(_i.r, _i.g, _i.b, Kit.SgTheme.light ? 0.20 : 0.22)
  readonly property color cellHotTop: Kit.SgTheme.light ? "#ffffff" : "#14ffffff"

  // ------------------------------------------------------------ lifecycle
  function open(payloadJson) {
    input.text = ""
    root.filterText = ""
    root.rebuild()
    root.selected = 0
    root.opened = true
    pointerGate.reset()
    Qt.callLater(function() {
      list.positionViewAtBeginning()
      input.forceActiveFocus()
    })
  }

  function close() { root.opened = false }

  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "omarchy.emojis")
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  // ---------------------------------------------------------------- model
  function byEmoji() {
    var map = {}
    for (var i = 0; i < root.all.length; i++) map[root.all[i].e] = root.all[i]
    return map
  }

  function rebuild() {
    var needle = root.filterText.trim().toLowerCase()
    var out = []
    var groups = []   // { id, label, start, count }
    if (needle) {
      for (var i = 0; i < root.all.length && out.length < 600; i++) {
        var d = root.all[i]
        if (d.k.toLowerCase().indexOf(needle) >= 0 || d.n.toLowerCase().indexOf(needle) >= 0) out.push(d)
      }
      groups.push({ id: "results", label: out.length === 1 ? PebbleText.t("1 match") : out.length + PebbleText.t(" matches"), start: 0, count: out.length })
    } else {
      var map = root.byEmoji()
      var rec = []
      for (var r = 0; r < root.recent.length && rec.length < root.columns; r++)
        if (map[root.recent[r]]) rec.push(map[root.recent[r]])
      if (rec.length) {
        groups.push({ id: "recent", label: PebbleText.t("Recent"), start: 0, count: rec.length })
        out = rec.slice()
      }
      for (var s = 1; s < root.sections.length; s++) {
        var start = out.length
        for (var j = 0; j < root.all.length; j++) if (root.all[j].c === root.sections[s].id) out.push(root.all[j])
        groups.push({ id: root.sections[s].id, label: root.sections[s].label, start: start, count: out.length - start })
      }
    }
    var rowOf = new Array(out.length)
    rows.clear()
    for (var g = 0; g < groups.length; g++) {
      var grp = groups[g]
      rows.append({ type: "header", label: grp.label, section: grp.id, start: grp.start, count: 0 })
      for (var c = 0; c < grp.count; c += root.columns) {
        var n = Math.min(root.columns, grp.count - c)
        for (var k = 0; k < n; k++) rowOf[grp.start + c + k] = rows.count
        rows.append({ type: "cells", label: "", section: grp.id, start: grp.start + c, count: n })
      }
    }
    root.items = out
    root.itemRow = rowOf
    if (root.selected >= out.length) root.selected = Math.max(0, out.length - 1)
    root.topSection = needle ? "" : (groups.length ? groups[0].id : "")
  }

  function moveBy(delta) {
    if (root.items.length === 0) return
    root.selected = Math.max(0, Math.min(root.items.length - 1, root.selected + delta))
    root.reveal()
  }

  // Up and down keep the column, across section breaks.
  function moveRow(dir) {
    if (root.items.length === 0) return
    var r = root.itemRow[root.selected]
    var here = rows.get(r)
    var col = root.selected - here.start
    var t = r + dir
    while (t >= 0 && t < rows.count && rows.get(t).type !== "cells") t += dir
    if (t < 0 || t >= rows.count) return
    var there = rows.get(t)
    root.selected = there.start + Math.min(col, there.count - 1)
    root.reveal()
  }

  function reveal() {
    pointerGate.reset()
    var r = root.itemRow[root.selected]
    if (r === undefined) return
    // Keep a section's label in view when its first row is armed.
    if (r > 0 && rows.get(r - 1).type === "header") list.positionViewAtIndex(r - 1, ListView.Contain)
    list.positionViewAtIndex(r, ListView.Contain)
  }

  function jumpTo(sectionId) {
    if (root.filterText !== "") { input.text = "" }
    for (var i = 0; i < rows.count; i++) {
      var row = rows.get(i)
      if (row.type === "header" && row.section === sectionId) {
        list.positionViewAtIndex(i, ListView.Beginning)
        if (i + 1 < rows.count) root.selected = rows.get(i + 1).start
        pointerGate.reset()
        return
      }
    }
  }

  function updateTopSection() {
    if (root.filterText !== "") { root.topSection = ""; return }
    var i = list.indexAt(10, list.contentY + 1)
    if (i < 0) return
    root.topSection = rows.get(i).section
  }

  function insert(index) {
    var d = root.items[index]
    if (!d) return
    var next = [d.e]
    for (var i = 0; i < root.recent.length && next.length < 36; i++) if (root.recent[i] !== d.e) next.push(root.recent[i])
    root.recent = next
    recentFile.setText(JSON.stringify(next) + "\n")
    root.dismiss()
    Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-menu-emoji-insert", d.e])
  }

  ListModel { id: rows }

  FileView {
    path: PebbleText.italian ? decodeURIComponent(Qt.resolvedUrl("it.json").toString().replace(/^file:\/\//, "")) : ""
    printErrors: false
    onLoaded: root.names = PebbleText.parse(text())
  }
  onAllChanged: if (root.opened) root.rebuild()

  FileView {
    path: Qt.resolvedUrl("emoji-data.json").toString().replace(/^file:\/\//, "")
    onLoaded: {
      try { root.entries = JSON.parse(text()) } catch (e) { root.entries = [] }
    }
  }

  FileView {
    id: recentFile
    path: root.recentPath
    atomicWrites: true
    printErrors: false
    onLoaded: {
      try { var v = JSON.parse(text()); root.recent = Array.isArray(v) ? v.map(String) : [] } catch (e) { root.recent = [] }
    }
    onSaveFailed: mkdirProc.running = true
  }

  // First save: make the state folder, then save again.
  Process {
    id: mkdirProc
    command: ["mkdir", "-p", Quickshell.env("HOME") + "/.local/state/denon-emojis"]
    onExited: recentFile.setText(JSON.stringify(root.recent) + "\n")
  }

  // -------------------------------------------------------------- surface
  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "omarchy-emojis"

    Rectangle { anchors.fill: parent; color: Commons.Color.menu.scrim }
    MouseArea { anchors.fill: parent; onClicked: root.dismiss() }

    PointerMoveGate { id: pointerGate; referenceItem: card }

    Kit.SgOverlaySurface {
      id: card
      radius: Kit.SgTheme.radiusDialog
      deep: true
      width: 560
      height: 54 + 1 + 44 + root.listHeight + 1 + 38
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
            root.selected = 0
            root.rebuild()
            list.positionViewAtBeginning()
          }
          Text {
            anchors.fill: parent
            visible: input.text === ""
            text: PebbleText.t("Search emoji…")
            color: Kit.SgTheme.disabled
            font: input.font
            elide: Text.ElideRight
          }
          Keys.priority: Keys.BeforeItem
          Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
              if (input.text !== "") input.text = ""
              else root.dismiss()
            } else if (event.key === Qt.Key_Right) {
              root.moveBy(1)
            } else if (event.key === Qt.Key_Left) {
              root.moveBy(-1)
            } else if (event.key === Qt.Key_Down) {
              root.moveRow(1)
            } else if (event.key === Qt.Key_Up) {
              root.moveRow(-1)
            } else if (event.key === Qt.Key_PageDown) {
              for (var i = 0; i < 5; i++) root.moveRow(1)
            } else if (event.key === Qt.Key_PageUp) {
              for (var j = 0; j < 5; j++) root.moveRow(-1)
            } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
              var ids = root.sections.map(function(s) { return s.id })
              var at = Math.max(0, ids.indexOf(root.topSection))
              var step = event.key === Qt.Key_Tab ? 1 : -1
              root.jumpTo(ids[(at + step + ids.length) % ids.length])
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
              root.insert(root.selected)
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

      // ---- category tabs
      Item {
        y: 55
        width: parent.width
        height: 44
        Row {
          x: 12
          spacing: 2
          anchors.verticalCenter: parent.verticalCenter
          anchors.verticalCenterOffset: -1
          Repeater {
            model: root.sections
            Rectangle {
              id: tab
              required property var modelData
              readonly property bool on: root.topSection === modelData.id
              readonly property bool empty: modelData.id === "recent" && root.recent.length === 0
              height: 28
              width: tabText.implicitWidth + 20
              radius: 8
              color: on ? Kit.SgTheme.ctlFill : tabMouse.containsMouse && !empty ? Kit.SgTheme.ghostHover : "transparent"
              border.width: on ? 1 : 0
              border.color: Kit.SgTheme.ctlBorder
              Kit.SolidEdge { force: true; shown: tab.on; edgeColor: "transparent"; rimColor: Kit.SgTheme.ctlTop }
              Text {
                id: tabText
                anchors.centerIn: parent
                text: tab.modelData.label
                textFormat: Text.PlainText
                color: tab.empty ? Kit.SgTheme.disabled : tab.on ? Kit.SgTheme.text : Kit.SgTheme.muted
                font.family: Kit.SgTheme.font
                font.pixelSize: 13
                font.weight: Font.Medium
              }
              MouseArea {
                id: tabMouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: !tab.empty
                cursorShape: Qt.PointingHandCursor
                onClicked: root.jumpTo(tab.modelData.id)
              }
            }
          }
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Kit.SgTheme.hairline }
      }

      // ---- grid
      ListView {
        id: list
        x: 20
        y: 55 + 44
        width: parent.width - 40
        height: root.listHeight
        model: rows
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        topMargin: 2
        bottomMargin: 12
        cacheBuffer: 0
        visible: root.items.length > 0
        onContentYChanged: root.updateTopSection()

        delegate: Item {
          id: line
          required property int index
          required property string type
          required property string label
          required property int start
          required property int count
          width: ListView.view.width
          height: type === "header" ? (index === 0 ? 34 : 39) : 44

          Text {
            visible: line.type === "header"
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 6
            text: line.label
            textFormat: Text.PlainText
            color: Kit.SgTheme.faint
            font.family: Kit.SgTheme.font
            font.pixelSize: 12
            font.weight: Font.Medium
          }

          Row {
            visible: line.type === "cells"
            spacing: root.gap
            Repeater {
              model: line.type === "cells" ? line.count : 0
              Rectangle {
                id: cellItem
                required property int index
                readonly property int at: line.start + index
                readonly property bool hot: at === root.selected
                width: root.cell
                height: root.cell
                radius: Kit.SgTheme.radiusSmall
                color: hot ? root.cellHot : Kit.SgTheme.ghostHover
                border.width: hot ? 1 : 0
                border.color: root.cellHotBorder
                Kit.SolidEdge { force: true; shown: cellItem.hot; edgeColor: "transparent"; rimColor: root.cellHotTop }
                Text {
                  anchors.centerIn: parent
                  text: root.items[cellItem.at] ? root.items[cellItem.at].e : ""
                  textFormat: Text.PlainText
                  font.family: "Noto Color Emoji"
                  font.pixelSize: 20
                }
                MouseArea {
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onPositionChanged: function(mouse) {
                    if (pointerGate.moved(cellItem, mouse)) root.selected = cellItem.at
                  }
                  onClicked: root.insert(cellItem.at)
                }
              }
            }
          }
        }
      }

      Column {
        visible: root.items.length === 0
        x: 40
        y: 55 + 44 + 90
        width: parent.width - 80
        spacing: 6
        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: PebbleText.t("No emoji match")
          textFormat: Text.PlainText
          color: Kit.SgTheme.text
          font.family: Kit.SgTheme.font
          font.pixelSize: 14
          font.weight: Font.DemiBold
        }
        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: PebbleText.t("Try a shorter word, like “heart” or “sun”.")
          textFormat: Text.PlainText
          color: Kit.SgTheme.muted
          font.family: Kit.SgTheme.font
          font.pixelSize: 13
        }
      }

      // ---- footer
      Item {
        y: 55 + 44 + root.listHeight
        width: parent.width
        height: 39
        Rectangle { width: parent.width; height: 1; color: Kit.SgTheme.hairline }
        Row {
          x: 18
          spacing: 8
          anchors.verticalCenter: parent.verticalCenter
          anchors.verticalCenterOffset: 1
          width: parent.width - 36 - hints.width - 16
          clip: true
          readonly property var item: root.items[root.selected] || null
          Text {
            id: emojiName
            // The name comes first; a long shortcode gives way to it.
            width: Math.min(implicitWidth, parent.width)
            elide: Text.ElideRight
            text: parent.item ? parent.item.n : ""
            textFormat: Text.PlainText
            color: Kit.SgTheme.text
            font.family: Kit.SgTheme.font
            font.pixelSize: 12
            font.weight: Font.Medium
          }
          Text {
            id: shortcode
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width - emojiName.width - 8)
            elide: Text.ElideRight
            visible: !!parent.item && parent.item.s !== "" && width >= 40
            text: parent.item ? ":" + parent.item.s + ":" : ""
            textFormat: Text.PlainText
            color: Kit.SgTheme.faint
            font.family: Kit.SgTheme.mono
            font.pixelSize: 11
          }
        }
        Row {
          id: hints
          anchors.right: parent.right
          anchors.rightMargin: 18
          anchors.verticalCenter: parent.verticalCenter
          anchors.verticalCenterOffset: 1
          spacing: 16
          Repeater {
            model: [PebbleText.t("←→↑↓ move"), PebbleText.t("↵ insert"), "Super Ctrl E"]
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
