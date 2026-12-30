import "../denon.bar/i18n"
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import "../denon.bar/panels" as Kit
import "AppSearch.js" as AppSearch

// Apps (Solid Glass build-out, Package 7). Two surfaces over the same app
// list the stock dock grid and menu show: Quickshell's DesktopEntries, the
// stock hidden-entry rules (launcher.hides plus desktop-entries.sh), the stock
// search order (AppSearch.js, copied) and the stock launch path (gtk-launch in
// a uwsm scope; terminal apps through omarchy-launch-tui). A service plugin is
// not handed shell.appLibrary (only "menu" plugins are), hence the copies.
//
//   view  Paper page 1 "M · Apps": a full view beside the sidebar with a
//         filter field, the dock's pinned apps as cards and every app as a
//         row (name, category, where it is open).
//   grid  Paper page 5 "R4 · Dock": the compact app grid floating over the
//         dock strip (pinned and running apps, the Apps tile, the trash).
//
//   omarchy-shell denon.apps view | grid | toggle | toggleGrid | close | state
//   omarchy-shell denon.apps icons on|off    theme icons instead of letter tiles
//   omarchy-shell denon.apps dryRun on|off   (tests) report launches only
//
// Type to filter, arrows move, Return launches, Esc clears the filter and
// then closes. Nothing exists until a surface opens; closing destroys it.
Item {
  id: root
  property var shell: null
  property var manifest: null

  property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  readonly property string home: Quickshell.env("HOME") || ""
  // The dock's pins: ~/.config/omarchy/shell.json "dock.pinned", else the
  // Omarchy default. Read when a surface opens.
  property var pins: []
  property var hidden: ({})          // desktop id -> true

  property string mode: ""        // "", "view", "grid"
  property string lastLaunch: ""  // name of the last app launched (for `state`)
  // Test hook: report launches instead of running them (`dryRun on`).
  property bool dryRun: false
  // Paper draws every app as a letter tile (W10: one line family, no colour),
  // so theme icons stay off until the icon theme is a line family
  // (Package 10). `icons on` turns them on for this session.
  property bool useAppIcons: false

  function show(m) {
    root.mode = ""
    root.mode = m
    if (!hiddenScan.running) hiddenScan.running = true
    if (!pinRead.running) pinRead.running = true
    return "ok " + m
  }
  function hide() { root.mode = "" }

  function pinnedIds() { return root.pins }

  function normalizeId(v) { return String(v || "").trim().replace(/\.desktop$/, "") }

  function isHidden(entry) { return root.hidden[String((entry && entry.id) || "")] === true }

  function sortedEntries(query) {
    return AppSearch.sortedEntries(DesktopEntries.applications.values || [], query, root.isHidden)
  }

  // One-shot reads, run only when a surface opens.
  Process {
    id: hiddenScan
    property string acc: ""
    command: ["bash", "-c", "cat \"$1\" 2>/dev/null; printf '\\n'; if [ -f \"$2/desktop-entries.sh\" ]; then bash \"$2/desktop-entries.sh\" \"$3\" | sed -n 's/^hidden\\t//p'; else bash \"$2/hidden-entries.sh\" \"$3\"; fi", "sh",
              root.omarchyPath + "/default/omarchy/launcher.hides",
              root.omarchyPath + "/shell/services",
              [Quickshell.env("XDG_CURRENT_DESKTOP"), Quickshell.env("XDG_SESSION_DESKTOP"), Quickshell.env("DESKTOP_SESSION")]
                .filter(function(v) { return String(v || "") !== "" }).join(":")]
    stdout: StdioCollector {
      onStreamFinished: {
        var next = ({})
        var lines = String(text || "").split("\n")
        for (var i = 0; i < lines.length; i++) {
          var id = root.normalizeId(lines[i])
          if (id !== "" && id.charAt(0) !== "#") next[id] = true
        }
        root.hidden = next
      }
    }
  }
  Process {
    id: pinRead
    command: ["bash", "-c", "jq -c '.dock.pinned // empty' \"$1\" 2>/dev/null | grep . || jq -c '.dock.pinned // []' \"$2\" 2>/dev/null",
              "sh", root.home + "/.config/omarchy/shell.json", root.omarchyPath + "/config/omarchy/shell.json"]
    stdout: StdioCollector {
      onStreamFinished: {
        var list = []
        try { list = JSON.parse(String(text || "").trim().split("\n")[0] || "[]") } catch (e) { list = [] }
        var ids = []
        for (var i = 0; i < (Array.isArray(list) ? list.length : 0); i++) {
          var id = root.normalizeId(list[i])
          if (id && ids.indexOf(id) < 0) ids.push(id)
        }
        root.pins = ids
      }
    }
  }

  readonly property var categoryNames: ({
    Utility: PebbleText.t("Utility"), Development: PebbleText.t("Development"), Graphics: PebbleText.t("Graphics"), AudioVideo: PebbleText.t("Media"),
    Audio: "Audio", Video: "Video", Office: PebbleText.t("Office"), Network: "Internet", WebBrowser: PebbleText.t("Web browser"),
    Game: PebbleText.t("Game"), Settings: PebbleText.t("Settings"), System: PebbleText.t("System"), Education: PebbleText.t("Education"), Science: PebbleText.t("Science"),
    FileManager: PebbleText.t("File manager"), TerminalEmulator: PebbleText.t("Terminal"), TextEditor: PebbleText.t("Text editor")
  })

  // The second column of Paper M: the entry's generic name, else its first
  // main category in words.
  function categoryOf(entry) {
    var generic = String(entry.genericName || "")
    if (generic !== "") return generic
    var cats = []
    try { cats = entry.categories || [] } catch (e) { cats = [] }
    var specific = ["WebBrowser", "FileManager", "TerminalEmulator", "TextEditor"]
    for (var s = 0; s < specific.length; s++) if (cats.indexOf(specific[s]) >= 0) return categoryNames[specific[s]]
    for (var i = 0; i < cats.length; i++) if (categoryNames[cats[i]]) return categoryNames[cats[i]]
    return ""
  }

  function itemFor(entry) {
    if (!entry) return null
    var name = AppSearch.entryName(entry)
    return {
      id: String(entry.id || ""),
      name: name,
      category: root.categoryOf(entry),
      icon: String(entry.icon || ""),
      letter: name.replace(/[^A-Za-z0-9]/g, "").charAt(0) || "?"
    }
  }

  function iconUrl(icon) {
    var value = String(icon || "")
    if (value === "") return ""
    if (value.charAt(0) === "/") return "file://" + value
    if (value.indexOf("file://") === 0 || value.indexOf("image://") === 0) return value
    return Quickshell.iconPath(value, true)
  }

  function shellQuote(v) { return "'" + String(v).replace(/'/g, "'\\''") + "'" }

  // The stock launch path (AppLibrary.launch).
  function launchId(id) {
    var entry = DesktopEntries.byId(id)
    if (entry && entry.runInTerminal) {
      var words = (entry.command || []).filter(function(w) { return !/^%[a-zA-Z]$/.test(String(w)) })
      if (words.length > 0) {
        Quickshell.execDetached(["bash", "-c", "omarchy-launch-tui " + words.map(root.shellQuote).join(" ")])
        return
      }
    }
    Quickshell.execDetached(["uwsm-app", "--", "gtk-launch", id + ".desktop"])
  }

  function launch(item) {
    if (!item || !item.id) return
    root.lastLaunch = item.name
    root.hide()
    if (root.dryRun) return
    root.launchId(item.id)
  }

  // Dock strip: a running app comes forward, one that is not running starts.
  function activate(item, info) {
    if (!item) return
    if (!info || info.count === 0 || !info.address) { root.launch(item); return }
    root.lastLaunch = item.name
    root.hide()
    if (root.dryRun) return
    var address = String(info.address)
    if (address.indexOf("0x") !== 0) address = "0x" + address
    Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ window = \"address:" + address + "\" })"])
  }

  function focusedScreen() {
    var mon = Hyprland.focusedMonitor
    var list = Quickshell.screens
    for (var i = 0; i < list.length; i++) if (mon && list[i].name === mon.name) return list[i]
    return list.length ? list[0] : null
  }

  IpcHandler {
    target: "denon.apps"
    function view(): string { return root.show("view") }
    function grid(): string { return root.show("grid") }
    function toggle(): string {
      if (root.mode === "view") { root.hide(); return "hidden" }
      return root.show("view")
    }
    function toggleGrid(): string {
      if (root.mode === "grid") { root.hide(); return "hidden" }
      return root.show("grid")
    }
    function close(): string { root.hide(); return "ok" }
    function dryRun(on: string): string { root.dryRun = (on === "on" || on === "true" || on === "1"); return root.dryRun ? "on" : "off" }
    function icons(on: string): string { root.useAppIcons = (on === "on" || on === "true" || on === "1"); return root.useAppIcons ? "on" : "off" }
    function state(): string {
      return JSON.stringify({ mode: root.mode, dryRun: root.dryRun, lastLaunch: root.lastLaunch,
                              pinned: root.pins.length, hidden: Object.keys(root.hidden).length,
                              apps: root.sortedEntries("").length })
    }
  }

  // ---- the shared model (lives only while a surface is open) -----------------
  component AppsModel: QtObject {
    id: m
    property string query: ""
    property bool withPinned: true
    property int revision: 0
    readonly property var apps: {
      var rev = m.revision
      var hid = root.hidden
      var rows = root.sortedEntries(m.query)
      var out = []
      for (var i = 0; i < rows.length; i++) {
        var it = root.itemFor(rows[i].entry)
        if (it) out.push(it)
      }
      return out
    }
    readonly property var pinned: {
      var rev = m.revision
      var n = DesktopEntries.applications.values.length
      var out = []
      var ids = root.pins
      for (var i = 0; i < ids.length; i++) {
        var e = DesktopEntries.byId(ids[i])
        if (e && !e.noDisplay && !root.isHidden(e)) out.push(root.itemFor(e))
      }
      return out
    }
    // desktop id -> { count, workspace, active, address }
    readonly property var running: {
      var out = {}
      var list = Hyprland.toplevels.values
      var active = Hyprland.activeToplevel
      for (var i = 0; i < list.length; i++) {
        var t = list[i]
        var w = t.wayland
        if (!w || !w.appId || w.parent) continue
        var e = DesktopEntries.heuristicLookup(w.appId)
        if (!e) continue
        var r = out[e.id]
        if (!r) r = out[e.id] = { count: 0, workspace: "", active: false, address: "", order: i }
        r.count++
        var ws = t.workspace
        if (ws && ws.id >= 1 && r.workspace === "")
          r.workspace = String(ws.id) + (ws.name && String(ws.name) !== String(ws.id) ? " · " + ws.name : "")
        if (r.address === "") r.address = String(t.address || "")
        if (active && t === active) { r.active = true; r.address = String(t.address || "") }
      }
      return out
    }
    // Pinned cards only while not filtering; then every match.
    readonly property var shownPinned: withPinned && query.trim() === "" ? pinned : []
    readonly property int total: shownPinned.length + apps.length
    function itemAt(i) {
      if (i < 0) return null
      if (i < shownPinned.length) return shownPinned[i]
      return apps[i - shownPinned.length] || null
    }
    function info(id) { return running[id] || null }
  }

  component Tile: Item {
    id: tile
    property var item: null
    property int size: 36
    property bool strong: false
    width: size
    height: size
    readonly property string src: tile.item && root.useAppIcons ? root.iconUrl(tile.item.icon) : ""
    Kit.SgLetterTile {
      visible: !icon.visible
      size: tile.size
      letter: tile.item ? tile.item.letter : ""
    }
    IconImage {
      id: icon
      visible: tile.src !== "" && status === Image.Ready
      anchors.centerIn: parent
      implicitSize: tile.size
      source: tile.src
      asynchronous: true
    }
  }

  // A key catcher that edits the filter itself, the way the stock grid does,
  // so the field never has to own focus.
  function editKey(model, event, nav) {
    if (event.key === Qt.Key_Escape) {
      if (model.query !== "") model.query = ""
      else root.hide()
    } else if (event.key === Qt.Key_Backspace) {
      if (event.modifiers & Qt.ControlModifier) model.query = ""
      else model.query = model.query.slice(0, -1)
    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      nav.activate()
    } else if (event.key === Qt.Key_Left) { nav.move(-1, 0)
    } else if (event.key === Qt.Key_Right) { nav.move(1, 0)
    } else if (event.key === Qt.Key_Up) { nav.move(0, -1)
    } else if (event.key === Qt.Key_Down) { nav.move(0, 1)
    } else if (event.key === Qt.Key_Tab) { nav.move(1, 0)
    } else if (event.key === Qt.Key_Backtab) { nav.move(-1, 0)
    } else if (event.key === Qt.Key_Home) { nav.select(0)
    } else if (event.key === Qt.Key_End) { nav.select(model.total - 1)
    } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127
               && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
      model.query = model.query + event.text
    } else return
    event.accepted = true
  }

  Connections {
    target: DesktopEntries.applications
    function onValuesChanged() { if (viewLoader.item) viewLoader.item.model.revision++; if (gridLoader.item) gridLoader.item.model.revision++ }
  }

  // ===========================================================================
  // M · Apps: the full view
  // ===========================================================================
  LazyLoader {
    id: viewLoader
    active: root.mode === "view"

    PanelWindow {
      id: vw
      screen: root.focusedScreen()
      anchors { left: true; right: true; top: true; bottom: true }
      color: "transparent"
      exclusionMode: ExclusionMode.Normal
      WlrLayershell.namespace: "denon-apps"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

      property alias model: vm
      AppsModel { id: vm; withPinned: true; onQueryChanged: nav.select(0) }

      property int selected: 0
      readonly property int cols: 4

      QtObject {
        id: nav
        function select(i) {
          vw.selected = Math.max(0, Math.min(vm.total - 1, i))
        }
        function move(dx, dy) {
          var n = vm.shownPinned.length
          var s = vw.selected
          if (dy === 0) { select(s + dx); return }
          if (s < n) {
            if (dy > 0) select(s + vw.cols < n ? s + vw.cols : n)
            else if (s - vw.cols >= 0) select(s - vw.cols)
          } else {
            if (dy < 0 && s === n && n > 0) select(Math.floor((n - 1) / vw.cols) * vw.cols)
            else select(s + dy)
          }
        }
        function activate() { root.launch(vm.itemAt(vw.selected)) }
      }

      function ensureVisible(it) {
        if (!it) return
        var p = it.mapToItem(body.contentItem, 0, 0)
        if (p.y < body.contentY + 8) body.contentY = Math.max(0, p.y - 8)
        else if (p.y + it.height > body.contentY + body.height - 8)
          body.contentY = Math.min(body.contentHeight - body.height, p.y + it.height - body.height + 8)
      }

      Item {
        id: keys
        anchors.fill: parent
        focus: true
        Component.onCompleted: forceActiveFocus()
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: (event) => root.editKey(vm, event, nav)

        RectangularShadow {
          anchors.fill: pane
          radius: pane.radius
          offset.y: 12
          blur: 34
          color: Kit.SgTheme.light ? "#2e1f2d4c" : "#99000000"
        }
        Rectangle {
          id: pane
          anchors.fill: parent
          anchors.margins: 8
          radius: Kit.SgTheme.radiusDialog
          color: Kit.SgTheme.pane
          border.width: 1
          border.color: Kit.SgTheme.paneBorder
          clip: true
          Kit.SolidEdge { force: true; edgeColor: "transparent"; rimColor: Kit.SgTheme.paneTop }
          MouseArea { anchors.fill: parent; onClicked: keys.forceActiveFocus() }

          // ---- header ----
          Item {
            id: header
            width: parent.width
            height: 48
            Text {
              x: 24
              anchors.verticalCenter: parent.verticalCenter
              text: PebbleText.t("Apps")
              color: Kit.SgTheme.text
              font.family: Kit.SgTheme.font
              font.pixelSize: 14
              font.weight: Font.DemiBold
            }
            FilterField {
              anchors.right: parent.right
              anchors.rightMargin: 24
              anchors.verticalCenter: parent.verticalCenter
              width: 280
              query: vm.query
              placeholder: PebbleText.t("Filter apps")
              count: vm.query !== "" ? vm.apps.length : -1
              onCleared: vm.query = ""
            }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Kit.SgTheme.rowDivider }
          }

          Flickable {
            id: body
            y: 49
            width: parent.width
            height: parent.height - 49
            contentHeight: content.height + 20
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            Column {
              id: content
              width: body.width

              // ---- pinned ----
              Column {
                visible: vm.shownPinned.length > 0
                x: 32
                width: parent.width - 64
                topPadding: 28
                bottomPadding: 8
                spacing: 14
                Text {
                  text: PebbleText.t("Pinned")
                  color: Kit.SgTheme.faint
                  font.family: Kit.SgTheme.font
                  font.pixelSize: 12
                  font.weight: Font.Medium
                }
                Grid {
                  id: pinGrid
                  width: parent.width
                  columns: vw.cols
                  columnSpacing: 12
                  rowSpacing: 12
                  readonly property real cell: (width - columnSpacing * (columns - 1)) / columns
                  Repeater {
                    model: vm.shownPinned
                    delegate: Rectangle {
                      id: card
                      required property var modelData
                      required property int index
                      readonly property bool chosen: vw.selected === index
                      readonly property var run: vm.info(modelData.id)
                      onChosenChanged: if (chosen) vw.ensureVisible(card)
                      width: pinGrid.cell
                      height: 62
                      radius: Kit.SgTheme.radiusPane
                      color: chosen ? Kit.SgTheme.ctlFill : (cardMouse.containsMouse ? Kit.SgTheme.ghostHover : "transparent")
                      border.width: 1
                      border.color: chosen ? Kit.SgTheme.ctlBorder : Kit.SgTheme.groupBorder
                      Kit.SolidEdge { force: true; shown: card.chosen; kind: "state"; edgeColor: "transparent"; rimColor: Kit.SgTheme.ctlTop }
                      Row {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 12
                        Tile { item: card.modelData; size: 36; anchors.verticalCenter: parent.verticalCenter }
                        Column {
                          anchors.verticalCenter: parent.verticalCenter
                          width: card.width - 12 - 36 - 12 - 40
                          Text {
                            width: parent.width
                            text: card.modelData.name
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: Kit.SgTheme.text
                            font.family: Kit.SgTheme.font
                            font.pixelSize: 13
                            font.weight: Font.Medium
                          }
                          Text {
                            visible: text !== ""
                            width: parent.width
                            text: card.run && card.run.count > 0 ? card.run.count + PebbleText.t(" open") : card.modelData.category
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: Kit.SgTheme.faint
                            font.family: Kit.SgTheme.font
                            font.pixelSize: 12
                          }
                        }
                      }
                      Text {
                        visible: card.chosen
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: "↵"
                        color: Kit.SgTheme.faint
                        font.family: Kit.SgTheme.mono
                        font.pixelSize: 11
                      }
                      MouseArea {
                        id: cardMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.launch(card.modelData)
                      }
                    }
                  }
                }
              }

              // ---- all apps ----
              Column {
                x: 20
                width: parent.width - 40
                topPadding: 20
                spacing: 2
                Text {
                  leftPadding: 12
                  bottomPadding: 10
                  text: vm.query !== "" ? (vm.apps.length === 1 ? PebbleText.t("1 match") : vm.apps.length + PebbleText.t(" matches")) : PebbleText.t("All apps")
                  color: Kit.SgTheme.faint
                  font.family: Kit.SgTheme.font
                  font.pixelSize: 12
                  font.weight: Font.Medium
                }
                Text {
                  visible: vm.apps.length === 0
                  leftPadding: 12
                  topPadding: 8
                  text: vm.query !== "" ? PebbleText.t("No apps match “") + vm.query + "”." : PebbleText.t("No apps found.")
                  textFormat: Text.PlainText
                  color: Kit.SgTheme.faint
                  font.family: Kit.SgTheme.font
                  font.pixelSize: 13
                }
                Repeater {
                  model: vm.apps
                  delegate: Rectangle {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property int flat: index + vm.shownPinned.length
                    readonly property bool chosen: vw.selected === flat
                    readonly property var run: vm.info(modelData.id)
                    readonly property bool last: index === vm.apps.length - 1
                    onChosenChanged: if (chosen) vw.ensureVisible(row)
                    width: parent.width
                    height: 42
                    radius: Kit.SgTheme.radius
                    color: chosen ? Kit.SgTheme.ctlFill : (rowMouse.containsMouse ? Kit.SgTheme.ghostHover : "transparent")
                    border.width: chosen ? 1 : 0
                    border.color: Kit.SgTheme.ctlBorder
                    Kit.SolidEdge { force: true; shown: row.chosen; kind: "state"; edgeColor: "transparent"; rimColor: Kit.SgTheme.ctlTop }
                    Rectangle {
                      visible: !row.chosen && !row.last && !(vw.selected === row.flat + 1)
                      anchors.bottom: parent.bottom
                      anchors.bottomMargin: -1
                      width: parent.width
                      height: 1
                      color: Kit.SgTheme.rowDivider
                    }
                    Tile { x: 12; anchors.verticalCenter: parent.verticalCenter; item: row.modelData; size: 24 }
                    Text {
                      x: 12 + 24 + 14
                      width: 280
                      anchors.verticalCenter: parent.verticalCenter
                      text: row.modelData.name
                      textFormat: Text.PlainText
                      elide: Text.ElideRight
                      color: Kit.SgTheme.text
                      font.family: Kit.SgTheme.font
                      font.pixelSize: 13
                      font.weight: Font.Medium
                    }
                    Text {
                      x: 12 + 24 + 14 + 280 + 14
                      width: parent.width - x - 260
                      anchors.verticalCenter: parent.verticalCenter
                      text: row.modelData.category
                      textFormat: Text.PlainText
                      elide: Text.ElideRight
                      color: Kit.SgTheme.faint
                      font.family: Kit.SgTheme.font
                      font.pixelSize: 13
                    }
                    Row {
                      anchors.right: parent.right
                      anchors.rightMargin: 12
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: 14
                      Kit.SgStatusDot {
                        visible: !!row.run
                        anchors.verticalCenter: parent.verticalCenter
                        status: "success"
                      }
                      Text {
                        visible: !!row.run
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.run ? (row.run.workspace !== "" ? PebbleText.t("open on ") + row.run.workspace : PebbleText.t("app.open", "open")) : ""
                        textFormat: Text.PlainText
                        color: Kit.SgTheme.faint
                        font.family: Kit.SgTheme.font
                        font.pixelSize: 12
                      }
                      Text {
                        visible: row.chosen
                        anchors.verticalCenter: parent.verticalCenter
                        text: "↵"
                        color: Kit.SgTheme.faint
                        font.family: Kit.SgTheme.mono
                        font.pixelSize: 11
                      }
                    }
                    MouseArea {
                      id: rowMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: root.launch(row.modelData)
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  // ===========================================================================
  // R4 · Dock: the compact grid over the dock strip
  // ===========================================================================
  LazyLoader {
    id: gridLoader
    active: root.mode === "grid"

    PanelWindow {
      id: gw
      screen: root.focusedScreen()
      anchors { left: true; right: true; top: true; bottom: true }
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "denon-apps-grid"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

      property alias model: gm
      AppsModel { id: gm; withPinned: false; onQueryChanged: gnav.select(0) }

      property int selected: 0
      readonly property int cols: 5
      readonly property int cellH: 74
      readonly property int maxRows: 5

      // The dock strip: pinned apps, then running ones that are not pinned.
      readonly property var dockItems: {
        var out = gm.pinned.slice()
        var seen = {}
        for (var i = 0; i < out.length; i++) seen[out[i].id] = true
        var extra = []
        for (var id in gm.running) {
          if (seen[id]) continue
          var e = DesktopEntries.byId(id)
          if (e && !e.noDisplay) extra.push({ item: root.itemFor(e), order: gm.running[id].order })
        }
        extra.sort(function(a, b) { return a.order - b.order })
        for (var k = 0; k < extra.length; k++) out.push(extra[k].item)
        return out
      }

      QtObject {
        id: gnav
        function select(i) {
          gw.selected = Math.max(0, Math.min(gm.total - 1, i))
          var row = Math.floor(gw.selected / gw.cols)
          var y = row * (gw.cellH + 4)
          if (y < gridFlick.contentY) gridFlick.contentY = y
          else if (y + gw.cellH > gridFlick.contentY + gridFlick.height) gridFlick.contentY = y + gw.cellH - gridFlick.height
        }
        function move(dx, dy) {
          if (dy === 0) select(gw.selected + dx)
          else {
            var t = gw.selected + dy * gw.cols
            if (t >= 0 && t < gm.total) select(t)
            else if (dy > 0) select(gm.total - 1)
          }
        }
        function activate() { root.launch(gm.itemAt(gw.selected)) }
      }

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: root.hide()
      }

      Item {
        id: gkeys
        anchors.fill: parent
        focus: true
        Component.onCompleted: forceActiveFocus()
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: (event) => root.editKey(gm, event, gnav)

        // ---- the grid card ----
        Kit.SgOverlaySurface {
          id: gridCard
          width: 404
          height: field.height + gridFlick.height + 12 + 14
          radius: Kit.SgTheme.radiusDialog
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: dock.top
          anchors.bottomMargin: 10
          MouseArea { anchors.fill: parent; onClicked: gkeys.forceActiveFocus() }

          Item {
            id: field
            width: parent.width
            height: 48
            Kit.SgIcon {
              x: 16
              anchors.verticalCenter: parent.verticalCenter
              name: "search"
              size: 16
              color: Kit.SgTheme.muted
            }
            Text {
              id: gq
              x: 16 + 16 + 10
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - x - 80
              text: gm.query !== "" ? gm.query : PebbleText.t("Search apps")
              textFormat: Text.PlainText
              elide: Text.ElideLeft
              color: gm.query !== "" ? Kit.SgTheme.text : Kit.SgTheme.faint
              font.family: Kit.SgTheme.font
              font.pixelSize: 13
            }
            Rectangle {
              // the caret, drawn after the typed text
              visible: gm.query !== ""
              x: gq.x + Math.min(gq.width, gq.contentWidth) + 1
              anchors.verticalCenter: parent.verticalCenter
              width: 1
              height: 16
              color: Kit.SgTheme.text
            }
            Text {
              anchors.right: parent.right
              anchors.rightMargin: 16
              anchors.verticalCenter: parent.verticalCenter
              text: gm.apps.length === 1 ? "1 app" : gm.apps.length + PebbleText.t(" apps")
              color: Kit.SgTheme.faint
              font.family: Kit.SgTheme.mono
              font.pixelSize: 11
            }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Kit.SgTheme.hairline }
          }

          Flickable {
            id: gridFlick
            x: 20
            y: field.height + 12
            width: gw.cols * 72
            readonly property int rows: Math.max(1, Math.ceil(gm.apps.length / gw.cols))
            height: Math.min(rows, gw.maxRows) * gw.cellH + (Math.min(rows, gw.maxRows) - 1) * 4
            contentHeight: rows * gw.cellH + (rows - 1) * 4
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            Text {
              visible: gm.apps.length === 0
              anchors.centerIn: parent
              text: PebbleText.t("No apps match.")
              color: Kit.SgTheme.faint
              font.family: Kit.SgTheme.font
              font.pixelSize: 13
            }
            Grid {
              columns: gw.cols
              rowSpacing: 4
              Repeater {
                model: gm.apps
                delegate: Rectangle {
                  id: cell
                  required property var modelData
                  required property int index
                  readonly property bool chosen: gw.selected === index
                  width: 72
                  height: gw.cellH
                  radius: Kit.SgTheme.radius
                  color: chosen ? Kit.SgTheme.ctlFill : (cellMouse.containsMouse ? Kit.SgTheme.ghostHover : "transparent")
                  border.width: 1
                  border.color: chosen ? Kit.SgTheme.ctlBorder : "transparent"
                  Kit.SolidEdge { force: true; shown: cell.chosen; kind: "state"; edgeColor: "transparent"; rimColor: Kit.SgTheme.ctlTop }
                  Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 8
                    spacing: 6
                    Tile { anchors.horizontalCenter: parent.horizontalCenter; item: cell.modelData; size: 36 }
                    Text {
                      width: 66
                      horizontalAlignment: Text.AlignHCenter
                      text: cell.modelData.name
                      textFormat: Text.PlainText
                      elide: Text.ElideRight
                      color: cell.chosen ? Kit.SgTheme.text : Kit.SgTheme.muted
                      font.family: Kit.SgTheme.font
                      font.pixelSize: 11
                      font.weight: cell.chosen ? Font.Medium : Font.Normal
                    }
                  }
                  MouseArea {
                    id: cellMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.launch(cell.modelData)
                  }
                }
              }
            }
          }
        }

        // ---- the dock strip ----
        Kit.SgOverlaySurface {
          id: dock
          radius: Kit.SgTheme.radiusDialog
          height: 66
          width: dockRow.width + 24
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: parent.bottom
          anchors.bottomMargin: 12
          MouseArea { anchors.fill: parent; onClicked: gkeys.forceActiveFocus() }

          Row {
            id: dockRow
            x: 12
            y: 10
            spacing: 8
            Repeater {
              model: gw.dockItems
              delegate: Item {
                id: slot
                required property var modelData
                readonly property var run: gm.info(modelData.id)
                width: 36
                height: 44
                Tile { item: slot.modelData; size: 36 }
                Rectangle {
                  visible: !!slot.run
                  y: 40
                  anchors.horizontalCenter: parent.horizontalCenter
                  width: slot.run && slot.run.active ? 12 : 4
                  height: 4
                  radius: 2
                  color: slot.run && slot.run.active ? Kit.SgTheme.text : Kit.SgTheme.muted
                }
                MouseArea {
                  id: slotMouse
                  width: 36
                  height: 36
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.activate(slot.modelData, slot.run)
                }
                Kit.SgTooltip { visible: slotMouse.containsMouse; text: slot.modelData.name; side: "above" }
              }
            }
            Rectangle { width: 1; height: 36; color: Kit.SgTheme.vDivider }
            Kit.SgButton {
              icon: "grid"
              armed: true
              tooltip: PebbleText.t("Apps")
              onClicked: root.hide()
            }
            Kit.SgButton {
              kind: "ghost"
              icon: "trash"
              tooltip: PebbleText.t("Trash")
              onClicked: {
                root.hide()
                if (!root.dryRun) Quickshell.execDetached(["gio", "open", "trash:///"])
              }
            }
          }
        }
      }
    }
  }

  // The filter field of Paper M, drawn: the window's key catcher types into it.
  component FilterField: Rectangle {
    id: ff
    property string query: ""
    property string placeholder: ""
    property int count: -1
    signal cleared()
    height: 30
    radius: Kit.SgTheme.radiusSmall
    color: Kit.SgTheme.field
    border.width: 1
    border.color: ff.query !== "" ? Kit.SgTheme.ctlHoverBorder : Kit.SgTheme.fieldBorder
    Kit.SgIcon {
      id: ffIcon
      x: 10
      anchors.verticalCenter: parent.verticalCenter
      name: "search"
      size: 14
      color: Kit.SgTheme.faint
    }
    Text {
      id: ffText
      x: 10 + 14 + 8
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width - x - trail.width - 16
      text: ff.query !== "" ? ff.query : ff.placeholder
      textFormat: Text.PlainText
      elide: Text.ElideLeft
      color: ff.query !== "" ? Kit.SgTheme.text : Kit.SgTheme.faint
      font.family: Kit.SgTheme.font
      font.pixelSize: 13
    }
    Rectangle {
      visible: ff.query !== ""
      x: ffText.x + Math.min(ffText.width, ffText.contentWidth) + 1
      anchors.verticalCenter: parent.verticalCenter
      width: 1
      height: 15
      color: Kit.SgTheme.text
    }
    Row {
      id: trail
      anchors.right: parent.right
      anchors.rightMargin: 8
      anchors.verticalCenter: parent.verticalCenter
      spacing: 6
      Text {
        visible: ff.count >= 0
        anchors.verticalCenter: parent.verticalCenter
        text: ff.count
        color: Kit.SgTheme.faint
        font.family: Kit.SgTheme.mono
        font.pixelSize: 11
      }
      Kit.SgBadge { visible: ff.query !== ""; kind: "key"; text: "esc" }
    }
    MouseArea {
      anchors.fill: parent
      enabled: ff.query !== ""
      cursorShape: Qt.PointingHandCursor
      onClicked: ff.cleared()
    }
  }
}
