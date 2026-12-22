import "../denon.bar/i18n"
import QtQuick
import QtQuick.Effects
import qs.Commons as Commons
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../denon.bar/panels" as Kit

// Shared by the Studio drawer and command palette. Page components are
// created only while the user has the Settings window open.
Item {
  id: root
  property var shell: null

  property string page: "appearance"   // remembered across opens and restarts
  property string route: ""
  property bool scanned: false
  property var rawPages: []
  readonly property var pages: PebbleText.pages(rawPages)               // the registry, in nav order

  readonly property string stateFile: Quickshell.env("HOME") + "/.local/state/denon-settings.json"

  readonly property var current: {
    var list = root.pages
    for (var i = 0; i < list.length; i++) if (list[i].id === root.page) return list[i]
    return list.length ? list[0] : null
  }

  // Reuse the palette index. Only top-level ids can resolve to local QML.
  FileView {
    path: decodeURIComponent(Qt.resolvedUrl("pages.json").toString().replace(/^file:\/\//, ""))
    blockLoading: true
    onLoaded: {
      var index = JSON.parse(text())
      root.rawPages = index.pages.filter(function(p) { return /^[a-z0-9-]+$/.test(p.id) })
      root.scanned = true
      root.settle()
    }
  }

  function find(q) {
    var key = String(q || "").trim().toLowerCase()
    if (key === "sidebar") key = "rail"
    if (key === "") return null
    for (var i = 0; i < pages.length; i++)
      if (pages[i].id === key || rawPages[i].title.toLowerCase() === key || pages[i].title.toLowerCase() === key) return pages[i]
    return null
  }

  function matches(p, q) {
    var tokens = q.toLowerCase().split(/\s+/).filter(function(t) { return t !== "" })
    var hay = (p.title + " " + p.group + " " + p.keywords.join(" ")).toLowerCase()
    return tokens.every(function(t) { return hay.indexOf(t) >= 0 })
  }

  // ---- open / close -------------------------------------------------------------
  property string wanted: ""           // asked for before the registry was read
  function show(q) {
    var text = String(q || "").trim()
    var slash = text.indexOf("/")
    wanted = slash >= 0 ? text.slice(0, slash) : text
    route = slash >= 0 ? text.slice(slash + 1) : ""
    if (scanned) settle()
    loader.active = true
    return "ok " + (wanted !== "" ? wanted : page)
  }
  function settle() {
    if (wanted !== "") {
      var hit = find(wanted)
      if (hit) go(hit.id, route)
      wanted = ""
    }
  }
  function go(id, r) {
    route = r || ""
    if (id === page) return
    page = id
    stateView.setText(JSON.stringify({ version: 1, page: id }) + "\n")
  }
  function hide() { loader.active = false }

  IpcHandler {
    target: "denon.settings"
    function open(): string { return root.show("") }
    function page(page: string): string { return root.show(page) }
    function close(): string { root.hide(); return "ok" }
    function toggle(): string {
      if (loader.active) { root.hide(); return "hidden" }
      root.show("")
      return "shown"
    }
    function list(): string {
      return JSON.stringify(root.pages.map(function(p) { return { id: p.id, title: p.title, group: p.group, empty: false } }))
    }
  }

  FileView {
    id: stateView
    path: root.stateFile
    printErrors: false
    onLoaded: {
      try {
        var s = JSON.parse(text())
        if (s && typeof s.page === "string" && !loader.active && root.find(s.page)) root.page = root.find(s.page).id
      } catch (e) {}
    }
  }

  // ---- the window ---------------------------------------------------------------
  LazyLoader {
    id: loader
    active: false

    PanelWindow {
      id: win
      anchors { left: true; right: true; top: true; bottom: true }
      color: "transparent"
      exclusionMode: ExclusionMode.Normal
      WlrLayershell.namespace: "denon-settings"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

      readonly property bool pebble: Kit.SgTheme.pebble
      property string query: ""
      readonly property var hits: query.trim() === "" ? [] : root.pages.filter(function(p) { return root.matches(p, query) })
      // The nav: group labels and rows, or the matches while searching.
      readonly property var navModel: {
        if (query.trim() !== "") return hits.map(function(p) { return { kind: "page", page: p } })
        var out = [], last = null
        for (var i = 0; i < root.pages.length; i++) {
          var p = root.pages[i]
          if (p.group !== last) { out.push({ kind: "group", text: p.group, first: last === null }); last = p.group }
          out.push({ kind: "page", page: p })
        }
        return out
      }

      QtObject {
        id: host
        readonly property string route: root.route
        readonly property var entry: pageLoader.entry
        function open(q) { root.show(q) }
        function close() { root.hide() }
      }

      FocusScope {
        id: scope
        anchors.fill: parent
        focus: true
        Component.onCompleted: forceActiveFocus()
        Keys.onEscapePressed: root.hide()
        Keys.onPressed: (e) => {
          if ((e.key === Qt.Key_F && (e.modifiers & Qt.ControlModifier)) || e.key === Qt.Key_Slash) {
            search.focusField()
            e.accepted = true
          }
        }

        // On wide screens let the desktop show around Settings. The content
        // remains wide enough for the native display, font and theme controls.
        Rectangle {
          anchors.fill: parent
          visible: win.pebble
          color: Kit.SgTheme.light ? "#21111b24" : "#47000000"
          MouseArea { anchors.fill: parent; onClicked: root.hide() }
        }
        RectangularShadow {
          anchors.fill: card
          radius: card.radius
          offset.y: 12
          blur: 34
          color: Kit.SgTheme.light ? "#2e1f2d4c" : "#99000000"
        }
        Rectangle {
          id: card
          anchors.centerIn: parent
          width: Math.min(win.pebble ? 1056 : parent.width, parent.width - 16)
          height: Math.min(win.pebble ? 824 : parent.height, parent.height - 16)
          radius: Math.round(Kit.DesktopShape.radius("windows", 14))
          color: Kit.SgTheme.pane
          border.width: 1
          border.color: Kit.SgTheme.paneBorder
          Kit.SolidEdge { force: true; edgeColor: "transparent"; rimColor: Kit.SgTheme.paneTop }
          MouseArea { anchors.fill: parent; onClicked: scope.forceActiveFocus() }

          // ---- nav ----
          Item {
            id: nav
            width: win.pebble ? Math.min(246, Math.max(192, Math.round(card.width * 0.235))) : 232
            height: parent.height
            Rectangle {
              visible: win.pebble
              anchors.fill: parent
              anchors.margins: 1
              topLeftRadius: Math.max(0, card.radius - 1)
              bottomLeftRadius: topLeftRadius
              readonly property color tint: Kit.SgTheme.ink
              color: Qt.rgba(tint.r, tint.g, tint.b, Kit.SgTheme.light ? 0.055 : 0.04)
            }
            Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: Kit.SgTheme.groupDivider }
            Flickable {
              id: navArea
              // Keyboard focus follows the actual rows, including filtered results.
              function reveal(item) {
                var top = navCol.y + item.y - 8
                var bottom = navCol.y + item.y + item.height + 8
                if (top < contentY) contentY = Math.max(0, top)
                else if (bottom > contentY + height) contentY = Math.max(0, Math.min(contentHeight, bottom) - height)
              }
              function move(index, step) {
                for (var i = index + step; i >= 0 && i < navRows.count; i += step) {
                  var candidate = navRows.itemAt(i)
                  if (candidate && candidate.modelData.kind === "page") {
                    candidate.button.forceActiveFocus(Qt.TabFocusReason)
                    return
                  }
                }
                if (step < 0) search.focusField()
              }
              anchors.fill: parent
              anchors.rightMargin: 1
              contentHeight: navCol.y + navCol.height + 10
              boundsBehavior: Flickable.StopAtBounds
              clip: true
              Column {
                id: navCol
                x: win.pebble ? 14 : 10
                y: win.pebble ? 22 : 14
                width: nav.width - x * 2 - 1
                spacing: win.pebble ? 3 : 1
                Item {
                  width: parent.width
                  height: win.pebble ? 48 : 38
                  Kit.SgButton {
                    visible: win.pebble
                    anchors.right: parent.right
                    y: 2
                    kind: "ghost"
                    small: true
                    icon: "close"
                    tooltip: PebbleText.t("Close settings")
                    tooltipShortcut: "Esc"
                    Accessible.name: PebbleText.t("Close settings")
                    onClicked: root.hide()
                  }
                  Text {
                    x: 10
                    y: win.pebble ? 0 : 6
                    text: PebbleText.t("Settings")
                    color: Kit.SgTheme.text
                    font.family: Kit.SgTheme.font
                    font.pixelSize: win.pebble ? 25 : 14
                    font.weight: win.pebble ? Font.Light : Font.DemiBold
                    font.letterSpacing: win.pebble ? -0.45 : 0
                  }
                }
                Kit.SgSearchField {
                  id: search
                  width: parent.width
                  small: !win.pebble
                  placeholderText: PebbleText.t("Search settings")
                  count: win.hits.length
                  onTextChanged: win.query = text
                  onAccepted: if (win.hits.length) root.go(win.hits[0].id, "")
                  // Esc on an empty field lets go of it; keep the window's
                  // focus so the next Esc closes Settings.
                  Connections {
                    target: search.input
                    function onActiveFocusChanged() {
                      if (search.input.activeFocus) navArea.contentY = 0
                      else Qt.callLater(function() { if (!scope.activeFocus) scope.forceActiveFocus() })
                    }
                  }
                }
                Item { width: 1; height: 8 }
                Repeater {
                  id: navRows
                  model: win.navModel
                  Item {
                    id: entry
                    required property int index
                    readonly property alias button: navRow
                    required property var modelData
                    width: navCol.width
                    height: modelData.kind === "group" ? (modelData.first ? 26 : 40) : win.pebble ? 38 : 30
                    Text {
                      visible: entry.modelData.kind === "group"
                      x: 10
                      y: entry.height - 22
                      text: entry.modelData.kind === "group" ? entry.modelData.text : ""
                      textFormat: Text.PlainText
                      color: win.pebble ? Kit.SgTheme.muted : Kit.SgTheme.faint
                      font.family: Kit.SgTheme.font
                      font.pixelSize: 12
                      font.weight: win.pebble ? Font.DemiBold : Font.Medium
                    }
                    Kit.SgListRow {
                      id: navRow
                      visible: entry.modelData.kind === "page"
                      anchors.fill: parent
                      anchors.leftMargin: win.pebble ? 4 : 0
                      compact: true
                      icon: win.pebble && entry.modelData.kind === "page" ? entry.modelData.page.icon : ""
                      label: entry.modelData.kind === "page" ? entry.modelData.page.title : ""
                      activeFocusOnTab: win.pebble && visible
                      hoverLook: activeFocus
                      Accessible.role: Accessible.PageTab
                      Accessible.name: label
                      Accessible.selected: armed
                      Accessible.onPressAction: clicked()
                      onActiveFocusChanged: if (activeFocus) navArea.reveal(entry)
                      Keys.onUpPressed: navArea.move(entry.index, -1)
                      Keys.onDownPressed: navArea.move(entry.index, 1)
                      Keys.onReturnPressed: clicked()
                      Keys.onEnterPressed: clicked()
                      Keys.onSpacePressed: clicked()
                      value: entry.modelData.kind === "page" && win.query.trim() !== "" ? entry.modelData.page.group : ""
                      armed: entry.modelData.kind === "page" && root.current !== null && entry.modelData.page.id === root.current.id
                      onClicked: root.go(entry.modelData.page.id, "")
                    }
                    // Focus and selection can differ before Enter commits a page.
                    Rectangle {
                      anchors.fill: navRow
                      radius: Kit.SgTheme.radiusSmall
                      color: "transparent"
                      border.width: 1
                      border.color: Kit.SgTheme.focus
                      opacity: win.pebble && navRow.activeFocus ? 1 : 0
                      Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(95); easing.type: Easing.OutCubic } }
                    }
                    // Tide's short accent mark grows beside the active row.
                    Rectangle {
                      visible: win.pebble && entry.modelData.kind === "page"
                      anchors.verticalCenter: parent.verticalCenter
                      x: 3
                      width: 3
                      height: navRow.armed ? 18 : 0
                      radius: 1.5
                      color: Kit.SgTheme.ink
                      Behavior on height { NumberAnimation { duration: Commons.Style.duration(140); easing.type: Easing.OutCubic } }
                    }
                  }
                }
                Text {
                  visible: win.query.trim() !== "" && win.hits.length === 0
                  x: 10
                  width: parent.width - 20
                  topPadding: 8
                  text: PebbleText.t("No settings match.")
                  textFormat: Text.PlainText
                  wrapMode: Text.Wrap
                  color: Kit.SgTheme.faint
                  font.family: Kit.SgTheme.font
                  font.pixelSize: 13
                }
              }
            }
          }

          // ---- page ----
          Flickable {
            id: pageArea
            x: nav.width
            width: parent.width - nav.width
            height: parent.height
            contentHeight: pageCol.height + pageCol.y * 2
            contentWidth: Math.max(width, pageCol.width + 32)
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Item {
              id: pageCol
              y: win.pebble ? 46 : 56
              x: Math.round((pageArea.contentWidth - width) / 2)
              width: Math.max(648, Math.min(680, pageArea.width - (win.pebble ? 64 : 80)))
              height: pageLoader.item ? pageLoader.item.height : 0
              Loader {
                id: pageLoader
                width: parent.width
                readonly property var entry: root.scanned ? root.current : null
                active: entry !== null
                source: entry ? Qt.resolvedUrl("pages/" + entry.id + ".qml") : ""
                onLoaded: {
                  pageArea.contentX = 0
                  pageArea.contentY = 0
                  if (item && "host" in item) item.host = host
                  arrive()
                }

                // Move along the nav for page switches, across it for drill-downs.
                // Animate only the newly loaded page, never its layout or scroll
                // bounds. A registry refresh with the same route is a no-op.
                property string lastPage: ""
                property string lastRoute: ""
                property real reveal: 1
                property int offsetX: 0
                property int offsetY: 0
                function arrive() {
                  if (!item || !entry || (lastPage === entry.id && lastRoute === root.route)) return
                  var same = lastPage === entry.id
                  var before = root.pages.indexOf(root.find(lastPage))
                  var after = root.pages.indexOf(entry)
                  offsetX = same ? (root.route ? 14 : -14) : 0
                  offsetY = same ? 0 : after < before ? -12 : 12
                  lastPage = entry.id
                  lastRoute = root.route
                  slide.stop()
                  if (win.pebble && !Commons.Style.reduceMotion) slide.start()
                  else reveal = 1
                }
                Connections {
                  target: root
                  // show() writes route before page. Wait for both to settle so
                  // the outgoing page never starts a second transition.
                  function onRouteChanged() { Qt.callLater(pageLoader.arrive) }
                }
                transform: Translate {
                  x: pageLoader.offsetX * (1 - pageLoader.reveal)
                  y: pageLoader.offsetY * (1 - pageLoader.reveal)
                }
                opacity: 0.48 + 0.52 * reveal
                NumberAnimation {
                  id: slide
                  target: pageLoader
                  property: "reveal"
                  from: 0
                  to: 1
                  duration: Commons.Style.duration(180)
                  easing.type: Easing.Bezier
                  easing.bezierCurve: Commons.Style.easeOut
                }
              }
            }
          }
          Rectangle {
            visible: win.pebble && pageArea.contentHeight > pageArea.height
            x: parent.width - 10
            readonly property real track: pageArea.height - 2 * card.radius
            y: card.radius + pageArea.visibleArea.yPosition * track
            width: 3
            height: pageArea.visibleArea.heightRatio * track
            radius: 1.5
            color: Kit.SgTheme.muted
            opacity: pageArea.moving ? 0.7 : 0.28
            Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(160); easing.type: Easing.OutCubic } }
          }
        }
      }
    }
  }
}
