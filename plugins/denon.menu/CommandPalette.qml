import "../denon.bar/i18n"
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "../denon.bar/panels" as Kit
import "PaletteData.js" as Data

// Ctrl+K searches commands, Settings, open windows and applications.
// Theme and font pickers share this layout.
//
// Owned by Menu.qml: it keeps the menu model (items, providers, guards,
// routes) and calls rebuild() whenever that changes. Nothing here runs while
// the menu is closed: the window is hidden, the processes run once per open
// or per keystroke that needs them, and there are no timers.
Item {
  id: pal
  property var menu: null
  anchors.fill: parent

  // ---------------------------------------------------------------- state
  property string picker: ""            // "", "theme", "font", "files"
  property bool pickerFromMenu: false   // Back returns to the menu it came from
  property int cursor: -1
  property bool pointerArmed: false
  readonly property string query: menu ? menu.filterText : ""
  readonly property bool searching: query.trim().length > 0
  readonly property string active: menu ? menu.activeMenu : "root"
  readonly property bool atRoot: active === "root" && picker === ""
  readonly property bool globalSearch: searching && atRoot

  property var windows: []
  property var rawPages: []
  readonly property var settingsPages: PebbleText.pages(rawPages)
  readonly property bool settingsFromPlugin: settingsPages.length > 0
  property var themes: []
  property string currentTheme: ""
  property var fonts: []
  property string currentFont: ""
  property var files: []
  property string filesQuery: ""
  property bool filesUnavailable: false
  property var values: ({})
  property var armedColors: ({})
  property var uninstallTarget: null

  readonly property bool showPreview: picker === "theme" && width >= 848 && maxListHeight >= 463
  readonly property int listWidth: showPreview ? 300 : cardWidth
  readonly property int cardWidth: showPreview ? 820 : Math.min(640, Math.max(1, width - 24))
  readonly property int cardTop: Math.round(height * 0.125)
  readonly property int maxListHeight: Math.max(160, Math.min(height - cardTop - 48 - 54 - 38, picker === "theme" ? 463 : 560))
  property int contentHeight: 0
  readonly property int listHeight: showPreview ? 463 : Math.min(maxListHeight, contentHeight + 16)

  ListModel { id: rows }
  property string lastView: ""

  function blank() {
    return { type: "row", kind: "", rid: "", label: "", desc: "", value: "", shortcut: "", icon: "",
             chevron: false, checked: false, disabled: false, hint: "", verb: "", badge: "",
             action: "", target: "", extra: "", swatch: "", rowHeight: 38 }
  }
  function mk(fields) {
    var r = blank()
    for (var k in fields) r[k] = fields[k]
    return r
  }
  function header(text, first) {
    return mk({ type: "header", label: text, rowHeight: first ? 26 : 32 })
  }

  // ----------------------------------------------------------- open / close
  // Called by Menu.qml each time the menu opens in menu mode.
  function opened(initialPicker) {
    picker = ""
    pickerFromMenu = false
    lastView = ""
    files = []
    filesQuery = ""
    armedColors = ({})
    uninstallTarget = null
    pointerArmed = false
    resolveShortcuts()
    windowsProc.collected = ""
    windowsProc.running = true
    settingsFile.reload()
    if (initialPicker) openPicker(initialPicker, false)
    else loadValues()
    rebuild()
    Qt.callLater(function() { input.forceActiveFocus() })
  }

  function openPicker(kind, fromMenu) {
    picker = kind
    pickerFromMenu = !!fromMenu
    if (menu.filterText !== "") menu.filterText = ""
    input.text = ""
    if (kind === "theme") { themesProc.collected = ""; themesProc.running = true }
    if (kind === "font") { fontsProc.collected = ""; fontsProc.running = true }
    cursor = -1
    rebuild()
    input.forceActiveFocus()
  }

  function leavePicker() {
    var was = picker
    picker = ""
    files = []
    if (menu.mode === "picker") { menu.returnToTide(); return }
    if (!pickerFromMenu && was !== "files") { menu.cancel(); return }
    pickerFromMenu = false
    menu.setActiveMenu(menu.activeMenu, false)
    if (was === "files" && filesQuery) menu.setFilter(filesQuery)
    loadValues()
  }

  function close() { menu.cancel() }

  function back() {
    if (picker !== "") { leavePicker(); return true }
    if (menu.activeMenu === "root") return false
    menu.goBack()
    loadValues()
    return true
  }

  // ------------------------------------------------------------ the list
  // Routes a binding opens, resolved through the menu's aliases once per open.
  property var routeKeys: ({})
  function resolveShortcuts() {
    var map = ({})
    for (var route in Data.routeShortcuts) {
      if (route === "root") continue
      var id = menu.resolveRoute(route)
      if (id && !map[id]) map[id] = Data.routeShortcuts[route]
    }
    routeKeys = map
  }
  function shortcutFor(id) {
    return Data.idShortcuts[id] || routeKeys[id] || ""
  }

  function entryRow(entry, inSearch) {
    var id = entry.id
    var isMenu = entry.kind === "menu" || entry.kind === "link"
    var isPicker = !!menu.pickerFor(id)
    var checked = !!(entry.checked && menu.checkedResults[id]) || entry.icon === "✓"
    var disabled = menu.isDisabled(entry)
    var value = ""
    if (!inSearch) {
      if (values[id] !== undefined) value = values[id]
      else if (disabled) value = PebbleText.t("Installed")
      else if (entry.description && menu.activeMenu !== "root") value = entry.description
    }
    var parentPath = menu.parentPathFor(id)
    return mk({
      kind: isPicker ? "picker" : entry.kind,
      rid: id,
      label: entry.label,
      desc: menu.activeMenu === "root" && !inSearch ? (PebbleText.t(Data.rootDescriptions[id]) || entry.description || "") : "",
      value: inSearch ? (parentPath || (entry.parent === "root" ? "Menu" : "")) : value,
      shortcut: id === "pebble-language" ? "Super Ctrl Alt L" : inSearch ? "" : shortcutFor(id),
      icon: id.indexOf("pebble-language") === 0 ? "browser" : Data.iconFor(id),
      chevron: !inSearch && (isMenu || isPicker),
      checked: checked,
      disabled: disabled,
      hint: (isMenu || isPicker ? PebbleText.t("Open ") : PebbleText.t("Run ")) + (menu.pathFor(id) || entry.label),
      verb: isMenu || isPicker ? "open" : "run",
      action: entry.action || "",
      target: entry.kind === "link" ? (entry.target || id) : id
    })
  }

  function appRow(entry) {
    return mk({ kind: "app", rid: entry.id, label: entry.label, value: entry.description || "App",
                icon: "app", hint: PebbleText.t("Launch ") + entry.label, verb: "launch", extra: entry.appId || "" })
  }

  function rebuild() {
    if (!menu) return
    if (input.text !== menu.filterText) input.text = menu.filterText
    var out = []
    var q = query.trim()

    if (picker === "theme") out = themeRows(q)
    else if (picker === "font") out = fontRows(q)
    else if (picker === "files") out = fileRows()
    else if (q && atRoot) out = searchRows(q)
    else if (q) out = filterRows(q)
    else out = menuRows()

    // A new view starts on its first row; stepping back lands on the
    // submenu just left.
    var view = picker + "|" + menu.activeMenu
    var cameFrom = ""
    if (view !== lastView) {
      var prev = lastView.split("|")
      if (picker === "" && prev[0] === "" && prev[1] && menu.item(prev[1]) && menu.item(prev[1]).parent === menu.activeMenu) cameFrom = prev[1]
      cursor = -1
      lastView = view
    }

    rows.clear()
    var h = 0
    for (var i = 0; i < out.length; i++) {
      rows.append(out[i])
      h += out[i].rowHeight + (i > 0 ? 1 : 0)
    }
    contentHeight = h
    if (cameFrom) for (var c = 0; c < rows.count; c++) if (rows.get(c).rid === cameFrom) { cursor = c; break }
    settle()
  }

  function menuRows() {
    var out = []
    var active = menu.activeMenu
    for (var j = 0; j < menu.itemOrder.length; j++) {
      var child = menu.item(menu.itemOrder[j])
      if (!child || child.parent !== active) continue
      if (!menu.isVisible(child)) continue
      if (child.kind === "app") out.push(appRow(child))
      else out.push(entryRow(child, false))
    }
    if (active === "apps") out.sort(function(a, b) { return a.label.toLowerCase() < b.label.toLowerCase() ? -1 : 1 })
    return out
  }

  // Inside a submenu, typing narrows that submenu and everything below it.
  function filterRows(q) {
    var active = menu.activeMenu
    var hits = []
    for (var i = 0; i < menu.itemOrder.length; i++) {
      var entry = menu.item(menu.itemOrder[i])
      if (!entry || entry.id === "root") continue
      if (!menu.isDescendantOf(entry.id, active)) continue
      if (!menu.matchesQuery(entry, q)) continue
      var row = entry.kind === "app" ? appRow(entry) : entryRow(entry, true)
      row.score = menu.searchScore(entry, q)
      hits.push(row)
    }
    hits.sort(function(a, b) { return a.score - b.score })
    var out = []
    for (var k = 0; k < hits.length; k++) { delete hits[k].score; out.push(hits[k]) }
    if (out.length === 0) return noResults(q)
    return out
  }

  // The root: one list, grouped. Commands, Settings, Windows, Apps.
  function searchRows(q) {
    var commands = [], apps = [], settings = [], wins = []
    for (var i = 0; i < menu.itemOrder.length; i++) {
      var entry = menu.item(menu.itemOrder[i])
      if (!entry || entry.id === "root") continue
      if (!menu.matchesQuery(entry, q)) continue
      var score = menu.searchScore(entry, q)
      if (entry.kind === "app") { var a = appRow(entry); a.score = score; apps.push(a) }
      else { var c = entryRow(entry, true); c.score = score; commands.push(c) }
    }

    for (var s = 0; s < settingsPages.length; s++) {
      var page = settingsPages[s]
      var words = [page.title].concat(page.keywords || []).join(" ")
      if (Data.textMatches(q, words)) {
        settings.push(mk({ kind: "setting", rid: "settings." + page.id, label: page.title,
                           value: PebbleText.t("Settings"), icon: Data.settingsIcons[page.id.split("/")[0]] || "settings",
                           hint: PebbleText.t("Open Settings › ") + page.title, verb: "open", extra: page.id,
                           score: Data.textScore(q, page.title) }))
      }
      var items = page.items || []
      for (var t = 0; t < items.length; t++) {
        var it = items[t]
        if (!Data.textMatches(q, [it.title].concat(it.keywords || []).join(" "))) continue
        settings.push(mk({ kind: "setting", rid: "settings." + page.id + "." + t, label: it.title,
                           value: page.title, icon: Data.settingsIcons[page.id.split("/")[0]] || "settings",
                           hint: PebbleText.t("Open Settings › ") + page.title, verb: "open", extra: page.id,
                           score: Data.textScore(q, it.title) + 1 }))
      }
    }

    for (var w = 0; w < windows.length; w++) {
      var win = windows[w]
      var text = [win.title, win.cls, PebbleText.t(Data.prettyClass(win.cls))].join(" ")
      if (!Data.textMatches(q, text)) continue
      wins.push(mk({ kind: "window", rid: "window." + win.address, label: win.title || PebbleText.t(Data.prettyClass(win.cls)),
                     value: PebbleText.t(Data.prettyClass(win.cls)), badge: win.workspace, icon: Data.windowIcon(win.cls),
                     hint: PebbleText.t("Switch to ") + (win.workspace ? PebbleText.t("workspace ") + win.workspace : PebbleText.t("this window")),
                     verb: "focus", extra: win.address, score: Data.textScore(q, win.title) }))
    }

    var byScore = function(a, b) { return a.score - b.score }
    commands.sort(byScore); settings.sort(byScore); wins.sort(byScore); apps.sort(byScore)

    var out = []
    var add = function(title, list, limit) {
      if (list.length === 0) return
      out.push(header(title, out.length === 0))
      for (var n = 0; n < Math.min(limit, list.length); n++) { delete list[n].score; out.push(list[n]) }
    }
    add(PebbleText.t("Commands"), commands, 6)
    add(PebbleText.t("Settings"), settings, 4)
    add(PebbleText.t("Windows"), wins, 5)
    add(PebbleText.t("Apps"), apps, 6)
    if (out.length === 0) return noResults(q)
    return out
  }

  // R8: nothing matched. Say so, then offer to look elsewhere.
  function noResults(q) {
    return [
      mk({ type: "empty", label: PebbleText.t("No results for “") + q + "”",
           desc: atRoot ? PebbleText.t("Try an app name, a window title, a setting or a command.") : PebbleText.t("Try another word, or search everything from the menu root."),
           rowHeight: 104 }),
      header(PebbleText.t("Look elsewhere"), true),
      mk({ kind: "web", rid: "web", label: PebbleText.t("Search the web for “") + q + "”", value: "Browser", icon: "browser",
           hint: PebbleText.t("Opens your browser"), verb: "search", extra: q }),
      mk({ kind: "files", rid: "files", label: PebbleText.t("Search files for “") + q + "”", value: PebbleText.t("Files"), icon: "folder",
           hint: PebbleText.t("Finds files by name in your home folder"), verb: "search", extra: q })
    ]
  }

  function fileRows() {
    var out = []
    if (filesProc.running) return [mk({ type: "empty", label: PebbleText.t("Searching files for “") + filesQuery + "”…", desc: PebbleText.t("Looking in your home folder."), rowHeight: 104 })]
    if (filesUnavailable) return [mk({ type: "empty", label: PebbleText.t("File search unavailable"), desc: PebbleText.t("Install fd to search files from the palette."), rowHeight: 104 })]
    if (files.length === 0) return [mk({ type: "empty", label: PebbleText.t("No files named like “") + filesQuery + "”", desc: PebbleText.t("Hidden folders are skipped."), rowHeight: 104 })]
    out.push(header(PebbleText.t("Files"), true))
    var home = Quickshell.env("HOME")
    for (var i = 0; i < files.length; i++) {
      var path = files[i]
      var slash = path.lastIndexOf("/", path.length - 2)
      var name = path.slice(slash + 1).replace(/\/$/, "")
      var dir = path.slice(0, slash).replace(home, "~")
      out.push(mk({ kind: "file", rid: "file." + i, label: name, value: dir, icon: /\/$/.test(path) ? "folder" : "file",
                    hint: PebbleText.t("Show in Files"), verb: "show", extra: path }))
    }
    return out
  }

  function themeRows(q) {
    var out = [header(PebbleText.t("Installed"), true)]
    for (var i = 0; i < themes.length; i++) {
      var t = themes[i]
      if (q && !Data.textMatches(q, t.name + " " + t.slug)) continue
      out.push(mk({ kind: "theme", rid: "theme." + t.slug, label: t.name, checked: t.slug === currentTheme,
                    swatch: t.bg || "#1d1d1d", hint: t.name, verb: "apply", extra: t.slug }))
    }
    if (out.length === 1) {
      out = [mk({ type: "empty", label: PebbleText.t("No themes match “") + q + "”", desc: PebbleText.t("Install one, or try another name."), rowHeight: 104 })]
    }
    var install = menu.item("install.style.theme")
    if (install && install.action && menu.isVisible(install) && !menu.isDisabled(install))
      out.push(mk({ kind: "install", rid: "install.theme", label: PebbleText.t("Install a theme…"), icon: "plus",
                    hint: PebbleText.t("Install a theme"), verb: "open", action: install.action }))
    return out
  }

  function fontRows(q) {
    var out = [header(PebbleText.t("Monospace · used in terminals, editors and the shell"), true)]
    for (var i = 0; i < fonts.length; i++) {
      var f = fonts[i]
      if (q && !Data.textMatches(q, f)) continue
      out.push(mk({ type: "font", kind: "font", rid: "font." + i, label: f, checked: f === currentFont,
                    value: f === currentFont ? PebbleText.t("Current") : (Data.ligatureFonts.test(f) ? PebbleText.t("Ligatures") : ""),
                    hint: f, verb: "apply", extra: f, rowHeight: 56 }))
    }
    if (out.length === 1) return [mk({ type: "empty", label: PebbleText.t("No fonts match “") + q + "”", desc: PebbleText.t("Install more from Install › Style › Font."), rowHeight: 104 })]
    return out
  }

  // ------------------------------------------------------------- cursor
  function selectable(i) {
    if (i < 0 || i >= rows.count) return false
    var r = rows.get(i)
    return r.type !== "header" && r.type !== "empty" && !r.disabled
  }
  function settle() {
    if (picker === "theme" && cursor < 0) {
      for (var t = 0; t < rows.count; t++) if (rows.get(t).extra === currentTheme && rows.get(t).kind === "theme") { cursor = t; break }
    }
    if (picker === "font" && cursor < 0) {
      for (var f = 0; f < rows.count; f++) if (rows.get(f).checked) { cursor = f; break }
    }
    if (!selectable(cursor)) cursor = step(Math.max(0, cursor), 1, true)
    rearm()
    Qt.callLater(function() { if (cursor >= 0) list.positionViewAtIndex(cursor, ListView.Contain) })
  }
  // The next selectable row from `from` in `dir`; `inclusive` checks `from`.
  function step(from, dir, inclusive) {
    var n = rows.count
    if (n === 0) return -1
    var i = inclusive ? from : from + dir
    for (var k = 0; k < n; k++) {
      i = ((i % n) + n) % n
      if (selectable(i)) return i
      i += dir
    }
    return -1
  }
  function move(dir, count) {
    var c = cursor
    for (var k = 0; k < (count || 1); k++) {
      var next = c < 0 ? step(dir > 0 ? 0 : rows.count - 1, dir, true) : step(c, dir, false)
      if (next < 0) break
      if (count > 1 && ((dir > 0 && next < c) || (dir < 0 && next > c))) break
      c = next
    }
    pointerArmed = false
    cursor = c
    rearm()
    if (cursor >= 0) list.positionViewAtIndex(cursor, ListView.Contain)
  }
  // The armed row, refreshed whenever the cursor or the rows move.
  property var armed: null
  function rearm() {
    armed = cursor >= 0 && cursor < rows.count ? rows.get(cursor) : null
    if (picker === "theme") loadArmedTheme()
  }

  // ----------------------------------------------------------- activation
  function activate(i) {
    if (!selectable(i)) return
    var r = rows.get(i)
    var kind = r.kind
    if (kind === "menu" || kind === "link") {
      menu.setActiveMenu(r.target || r.rid, true)
      loadValues()
    } else if (kind === "picker") {
      openPicker(menu.pickerFor(r.rid), true)
    } else if (kind === "action") {
      menu.applySelected(r.rid, r.action)
    } else if (kind === "app") {
      var app = r.extra, label = r.label
      close()
      if (menu.appLibrary) menu.appLibrary.launch(app, label)
    } else if (kind === "window") {
      var address = r.extra
      close()
      Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ window = \"address:" + address + "\" })"])
    } else if (kind === "setting") {
      var pageId = r.extra
      close()
      Quickshell.execDetached(["omarchy-shell", "denon.settings", "page", pageId])
    } else if (kind === "web") {
      var q = r.extra
      close()
      Quickshell.execDetached(["omarchy-launch-browser", "https://www.google.com/search?q=" + encodeURIComponent(q)])
    } else if (kind === "files") {
      searchFiles(r.extra)
    } else if (kind === "file") {
      var path = r.extra
      close()
      // Open the containing folder, never execute a search result.
      var folder = path.endsWith("/") ? path : path.slice(0, path.lastIndexOf("/") + 1)
      Quickshell.execDetached(["xdg-open", folder])
    } else if (kind === "theme") {
      var slug = r.extra
      close()
      Quickshell.execDetached(["omarchy-theme-set", slug])
    } else if (kind === "font") {
      var font = r.extra
      close()
      if (font !== currentFont) Quickshell.execDetached(["omarchy-font-set", font])
    } else if (kind === "install") {
      menu.applySelected("install.style.theme", r.action)
    }
  }

  function searchFiles(q) {
    filesQuery = q
    files = []
    picker = "files"
    pickerFromMenu = true
    filesProc.collected = ""
    filesUnavailable = false
    filesProc.command = ["timeout", "3", "fd", "--absolute-path", "--ignore-case", "--max-results", "40",
                         "--fixed-strings", "--", q, Quickshell.env("HOME")]
    filesProc.running = true
    if (menu.filterText !== "") menu.filterText = ""
    input.text = ""
    cursor = -1
    rebuild()
  }

  // ------------------------------------------------------------ live data
  // Values drawn in a submenu's value column. One small script per
  // drill-in, only for the rows that are on screen.
  readonly property var valueScripts: ({
    "style.theme": "omarchy-theme-current",
    "style.font": "omarchy-font-current",
    "appearance.theme": "omarchy-theme-current",
    "appearance.font": "omarchy-font-current",
    "setup.language": "omarchy-language 2>/dev/null",
    "update.kernel": "omarchy-kernel get",
    "setup.monitors": "n=$(hyprctl monitors -j | jq length); [[ $n == 1 ]] && echo '1 display' || echo \"$n displays\""
  })
  function loadValues() {
    if (!menu || menu.activeMenu === "root") return
    var script = ""
    for (var id in valueScripts) {
      var e = menu.item(id)
      if (!e || e.parent !== menu.activeMenu) continue
      script += "v=$(timeout 2 bash -c " + Util.shellQuote(valueScripts[id]) + " 2>/dev/null | head -1); [[ -n $v ]] && printf '%s\\t%s\\n' " + Util.shellQuote(id) + " \"$v\"\n"
    }
    if (!script || valuesProc.running) return
    valuesProc.collected = ""
    valuesProc.command = ["bash", "-c", script]
    valuesProc.running = true
  }

  function loadArmedTheme() {
    var r = armed
    if (!r || r.kind !== "theme") return
    var slug = r.extra
    var user = Quickshell.env("HOME") + "/.config/omarchy/themes/" + slug + "/colors.toml"
    var shipped = Quickshell.env("OMARCHY_PATH") + "/themes/" + slug + "/colors.toml"
    var t = null
    for (var i = 0; i < themes.length; i++) if (themes[i].slug === slug) { t = themes[i]; break }
    colorsFile.path = t && t.user ? user : shipped
  }

  FileView {
    id: colorsFile
    printErrors: false
    onLoaded: pal.armedColors = Data.parseColors(text())
    onLoadFailed: pal.armedColors = ({})
  }

  // A missing or empty Settings registry leaves the native menu usable.
  FileView {
    id: settingsFile
    path: decodeURIComponent(Qt.resolvedUrl("../denon.settings/pages.json").toString().replace(/^file:\/\//, ""))
    watchChanges: true
    onFileChanged: reload()
    printErrors: false
    onLoaded: {
      try {
        var parsed = JSON.parse(text())
        var list = Array.isArray(parsed) ? parsed : (parsed.pages || [])
        var pages = []
        for (var i = 0; i < list.length; i++) {
          if (!list[i] || !list[i].id) continue
          pages.push({ id: String(list[i].id), title: String(list[i].title || list[i].id),
                       keywords: list[i].keywords || [], items: list[i].items || [] })
        }
        pal.rawPages = pages
      } catch (e) { pal.rawPages = [] }
    }
    onLoadFailed: { pal.rawPages = [] }
  }

  Process {
    id: windowsProc
    property string collected: ""
    command: ["hyprctl", "clients", "-j"]
    stdout: SplitParser { onRead: function(data) { windowsProc.collected += data + "\n" } }
    onExited: {
      var list = []
      try {
        var raw = JSON.parse(windowsProc.collected)
        for (var i = 0; i < raw.length; i++) {
          var c = raw[i]
          if (!c.mapped || c.hidden || !/^0x[0-9a-f]+$/i.test(c.address)) continue
          list.push({ address: c.address, title: c.title || "", cls: c["class"] || c.initialClass || "",
                      workspace: c.workspace && c.workspace.name ? String(c.workspace.name).replace(/^special:/, "") : "",
                      focus: c.focusHistoryID })
        }
        list.sort(function(a, b) { return a.focus - b.focus })
      } catch (e) { }
      pal.windows = list
      if (pal.globalSearch) pal.rebuild()
    }
  }

  Process {
    id: valuesProc
    property string collected: ""
    stdout: SplitParser { onRead: function(data) { valuesProc.collected += data + "\n" } }
    onExited: {
      var next = ({})
      var lines = valuesProc.collected.split("\n")
      for (var i = 0; i < lines.length; i++) {
        var tab = lines[i].indexOf("\t")
        if (tab > 0) next[lines[i].slice(0, tab)] = lines[i].slice(tab + 1)
      }
      pal.values = next
      if (pal.menu && pal.menu.opened && !pal.searching && pal.picker === "") pal.rebuild()
    }
  }

  Process {
    id: themesProc
    property string collected: ""
    command: ["bash", "-c", "cat \"$HOME/.local/state/omarchy/current/theme.name\" 2>/dev/null; echo; "
      + "{ for d in \"$HOME\"/.config/omarchy/themes/*/; do [[ -d $d ]] && printf 'u\\t%s\\n' \"${d%/}\"; done; "
      + "for d in \"$OMARCHY_PATH\"/themes/*/; do [[ -d $d ]] && printf 's\\t%s\\n' \"${d%/}\"; done; } | "
      + "while IFS=$'\\t' read -r src d; do s=$(basename \"$d\"); "
      + "bg=$([[ -f $d/colors.toml ]] && sed -n 's/^background *= *\"\\(#[0-9a-fA-F]*\\)\".*/\\1/p' \"$d/colors.toml\" | head -1); "
      + "printf '%s\\t%s\\t%s\\n' \"$s\" \"$src\" \"$bg\"; done"]
    stdout: SplitParser { onRead: function(data) { themesProc.collected += data + "\n" } }
    onExited: {
      var lines = themesProc.collected.split("\n")
      pal.currentTheme = (lines.shift() || "").trim()
      var seen = ({}), list = []
      for (var i = 0; i < lines.length; i++) {
        var p = lines[i].split("\t")
        if (p.length < 2 || !p[0] || seen[p[0]]) continue
        seen[p[0]] = true
        list.push({ slug: p[0], name: Data.themeName(p[0]), user: p[1] === "u", bg: p[2] || "" })
      }
      list.sort(function(a, b) { return a.name.toLowerCase() < b.name.toLowerCase() ? -1 : 1 })
      pal.themes = list
      if (pal.picker === "theme") { pal.cursor = -1; pal.rebuild() }
    }
  }

  Process {
    id: fontsProc
    property string collected: ""
    command: ["bash", "-c", "omarchy-font-current 2>/dev/null | head -1; omarchy-font-list 2>/dev/null"]
    stdout: SplitParser { onRead: function(data) { fontsProc.collected += data + "\n" } }
    onExited: {
      var lines = fontsProc.collected.split("\n")
      pal.currentFont = (lines.shift() || "").trim()
      var list = []
      for (var i = 0; i < lines.length; i++) if (lines[i].trim()) list.push(lines[i].trim())
      pal.fonts = list
      if (pal.picker === "font") { pal.cursor = -1; pal.rebuild() }
    }
  }

  Process {
    id: filesProc
    property string collected: ""
    stdout: SplitParser { onRead: function(data) { filesProc.collected += data + "\n" } }
    onExited: (code) => {
      pal.filesUnavailable = code === 127
      var list = []
      var lines = filesProc.collected.split("\n")
      var homePrefix = Quickshell.env("HOME") + "/"
      for (var i = 0; i < lines.length; i++)
        if (lines[i].startsWith(homePrefix)) list.push(lines[i])
      pal.files = list
      if (pal.picker === "files") { pal.cursor = -1; pal.rebuild() }
    }
  }

  // ------------------------------------------------------------- the card
  Kit.SgOverlaySurface {
    id: card
    radius: Kit.SgTheme.radiusDialog
    deep: true
    width: pal.cardWidth
    height: 54 + 1 + pal.listHeight + 1 + 38
    x: Math.round((pal.width - width) / 2)
    y: pal.cardTop

    MouseArea { anchors.fill: parent; onClicked: input.forceActiveFocus() }

    // Header: search field, or Back plus breadcrumb chips inside a submenu.
    Item {
      id: head
      width: parent.width
      height: 54

      readonly property bool drill: pal.picker === "" && pal.active !== "root"
      readonly property var crumbs: {
        if (!drill || !pal.menu) return []
        var chain = []
        var cur = pal.menu.item(pal.active)
        var guard = 0
        while (cur && cur.id !== "root" && guard++ < 16) {
          chain.unshift({ id: cur.id, label: String(cur.title || cur.label).replace(/…$/, "") })
          cur = pal.menu.item(cur.parent)
        }
        return [{ id: "root", label: "Menu" }].concat(chain)
      }

      Row {
        x: 18
        height: parent.height
        spacing: 10

        Item {
          width: 17; height: 17
          anchors.verticalCenter: parent.verticalCenter
          Kit.SgIcon { anchors.centerIn: parent; size: 17; name: head.drill ? "arrowLeft" : "search"; color: Kit.SgTheme.muted }
          MouseArea {
            anchors.fill: parent
            anchors.margins: -6
            enabled: head.drill
            cursorShape: Qt.PointingHandCursor
            onClicked: pal.back()
          }
        }

        Row {
          id: crumbsRow
          visible: head.drill
          spacing: 6
          anchors.verticalCenter: parent.verticalCenter
          Repeater {
            model: head.crumbs
            Row {
              required property var modelData
              required property int index
              readonly property bool last: index === head.crumbs.length - 1
              spacing: 6
              Text {
                visible: index > 0
                text: "›"
                color: Kit.SgTheme.disabled
                font.family: Kit.SgTheme.font
                font.pixelSize: 13
                anchors.verticalCenter: parent.verticalCenter
              }
              Rectangle {
                height: 24
                width: chipText.implicitWidth + 16
                radius: 6
                anchors.verticalCenter: parent.verticalCenter
                color: last ? Kit.SgTheme.ctlFill : Kit.SgTheme.ghostHover
                border.width: 1
                border.color: last ? Kit.SgTheme.ctlBorder : Kit.SgTheme.hairline
                Kit.SolidEdge { force: true; shown: last; edgeColor: "transparent"; rimColor: Kit.SgTheme.ctlTop }
                Text {
                  id: chipText
                  anchors.centerIn: parent
                  text: modelData.label
                  textFormat: Text.PlainText
                  color: last ? Kit.SgTheme.text : Kit.SgTheme.muted
                  font.family: Kit.SgTheme.font
                  font.pixelSize: 13
                  font.weight: Font.Medium
                }
                MouseArea {
                  anchors.fill: parent
                  enabled: !last
                  cursorShape: Qt.PointingHandCursor
                  onClicked: { pal.menu.setActiveMenu(modelData.id, false); pal.loadValues() }
                }
              }
            }
          }
        }
      }

      TextInput {
        id: input
        x: head.drill ? 18 + crumbsRow.x + crumbsRow.width + 10 : 18 + 17 + 12
        width: parent.width - x - escChip.width - 18 - 12
        anchors.verticalCenter: parent.verticalCenter
        color: Kit.SgTheme.text
        selectionColor: Kit.SgTheme.ctlHoverFill
        selectedTextColor: Kit.SgTheme.text
        font.family: Kit.SgTheme.font
        font.pixelSize: 15
        clip: true
        focus: true
        onTextChanged: if (pal.menu && text !== pal.menu.filterText) { pal.cursor = -1; pal.menu.setFilter(text) }

        Text {
          anchors.fill: parent
          visible: input.text === ""
          text: pal.picker === "theme" ? PebbleText.t("Search themes…")
            : pal.picker === "font" ? PebbleText.t("Search fonts…")
            : pal.picker === "files" ? PebbleText.t("Filter files…")
            : head.drill ? PebbleText.t("Filter ") + String((pal.menu && pal.menu.item(pal.active)) ? pal.menu.item(pal.active).label : "").toLowerCase().replace(/…$/, "") + "…"
            : PebbleText.t("Search the menu…")
          color: Kit.SgTheme.disabled
          font: input.font
          elide: Text.ElideRight
        }

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          var plain = event.modifiers === Qt.NoModifier || event.modifiers === Qt.KeypadModifier
          if (uninstall.visible) return
          if (event.key === Qt.Key_Comma && event.modifiers === Qt.ControlModifier && pal.settingsFromPlugin) {
            pal.menu.quickControls()
          } else if (event.key === Qt.Key_Escape) {
            if (input.text !== "") input.text = ""
            else pal.close()
          } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_N && event.modifiers === Qt.ControlModifier)
                     || (event.key === Qt.Key_Tab && plain)) {
            pal.move(1)
          } else if (event.key === Qt.Key_Up || (event.key === Qt.Key_P && event.modifiers === Qt.ControlModifier)
                     || event.key === Qt.Key_Backtab) {
            pal.move(-1)
          } else if (event.key === Qt.Key_PageDown) {
            pal.move(1, 6)
          } else if (event.key === Qt.Key_PageUp) {
            pal.move(-1, 6)
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            pal.activate(pal.cursor)
          } else if (event.key === Qt.Key_Right && input.text === "") {
            var r = pal.armed
            if (r && (r.kind === "menu" || r.kind === "link" || r.kind === "picker")) pal.activate(pal.cursor)
            else return
          } else if ((event.key === Qt.Key_Left || event.key === Qt.Key_Backspace) && input.text === "") {
            if (!pal.back()) return
          } else if (event.key === Qt.Key_Delete && pal.armed && pal.armed.kind === "app") {
            pal.uninstallTarget = { appId: pal.armed.extra, label: pal.armed.label }
            uninstall.open()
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

    // The list, and for themes the preview beside it.
    Item {
      id: body
      y: 55
      width: parent.width
      height: pal.listHeight

      ListView {
        id: list
        x: 8
        y: 8
        width: pal.listWidth - 16
        height: parent.height - 16
        model: rows
        spacing: 1
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: pal.cursor
        highlightFollowsCurrentItem: false

        delegate: Item {
          id: row
          required property int index
          required property string type
          required property string kind
          required property string label
          required property string desc
          required property string value
          required property string shortcut
          required property string icon
          required property bool chevron
          required property bool checked
          required property bool disabled
          required property string verb
          required property string badge
          required property string swatch
          required property string extra
          required property int rowHeight
          readonly property bool isRow: type === "row" || type === "font"
          readonly property bool hot: isRow && index === pal.cursor
          readonly property color ink: disabled ? Kit.SgTheme.disabled : hot ? Kit.SgTheme.text : Kit.SgTheme.textSoft
          readonly property color meta: hot ? Kit.SgTheme.muted : Kit.SgTheme.faint
          width: ListView.view.width
          height: rowHeight

          // Group header (Commands, Windows, Apps, Look elsewhere…)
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

          // R8: nothing matched.
          Column {
            visible: row.type === "empty"
            anchors.centerIn: parent
            width: parent.width - 40
            spacing: 6
            Text {
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              text: row.label
              textFormat: Text.PlainText
              elide: Text.ElideRight
              color: Kit.SgTheme.text
              font.family: Kit.SgTheme.font
              font.pixelSize: 14
              font.weight: Font.DemiBold
            }
            Text {
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              text: row.desc
              textFormat: Text.PlainText
              wrapMode: Text.WordWrap
              color: Kit.SgTheme.muted
              font.family: Kit.SgTheme.font
              font.pixelSize: 13
            }
          }

          // The one state: clear glass under the armed row.
          Rectangle {
            visible: row.isRow
            anchors.fill: parent
            radius: Kit.SgTheme.radius
            color: row.hot ? Kit.SgTheme.ctlFill : (rowMouse.containsMouse && !row.disabled ? Kit.SgTheme.ghostHover : "transparent")
            border.width: row.hot ? 1 : 0
            border.color: Kit.SgTheme.ctlBorder
            Kit.SolidEdge { force: true; shown: row.hot; edgeColor: "transparent"; rimColor: Kit.SgTheme.ctlTop }
          }

          Row {
            visible: row.isRow
            x: 10
            width: parent.width - 20
            height: parent.height
            spacing: 12

            // Lane 1: icon, or a theme's page colour.
            Item {
              visible: row.type === "row"
              width: 16; height: 16
              anchors.verticalCenter: parent.verticalCenter
              Kit.SgIcon {
                anchors.centerIn: parent
                visible: row.kind !== "theme"
                name: row.icon
                size: row.kind === "install" ? 14 : 16
                color: row.hot ? Kit.SgTheme.text : Kit.SgTheme.muted
              }
              Rectangle {
                visible: row.kind === "theme"
                anchors.fill: parent
                radius: 4
                color: row.swatch || "transparent"
                border.width: 1
                border.color: Kit.SgTheme.boxRing
              }
            }

            // Lane 2: label (fixed lane at the root, so descriptions line up).
            Column {
              id: labels
              anchors.verticalCenter: parent.verticalCenter
              width: row.type === "font" ? parent.width - fontTrail.width - 12
                : row.desc !== "" ? 104
                : parent.width - (row.type === "row" ? 16 + 12 : 0) - trail.width - (trail.width > 0 ? 12 : 0)
              spacing: 2
              Text {
                width: parent.width
                text: row.type === "font" ? PebbleText.t("The quick brown fox 0123") : row.label
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: row.ink
                font.family: row.type === "font" ? row.extra : Kit.SgTheme.font
                font.pixelSize: row.type === "font" ? 16 : 14
                font.weight: row.type === "font" ? Font.Normal : Font.Medium
              }
              Text {
                visible: row.type === "font"
                width: parent.width
                text: row.label
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: row.meta
                font.family: Kit.SgTheme.font
                font.pixelSize: 12
              }
            }

            // Root description lane.
            Text {
              visible: row.desc !== "" && row.type === "row"
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - 16 - 12 - 104 - 12 - trail.width - 12
              text: row.desc
              textFormat: Text.PlainText
              elide: Text.ElideRight
              color: row.hot ? Kit.SgTheme.textSoft : Kit.SgTheme.muted
              font.family: Kit.SgTheme.font
              font.pixelSize: 13
            }
          }

          // Trailing lanes: value, shortcut, workspace, check, ↵, chevron.
          Row {
            id: trail
            visible: row.type === "row"
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Text {
              visible: row.value !== ""
              anchors.verticalCenter: parent.verticalCenter
              width: Math.min(implicitWidth, 260)
              elide: Text.ElideLeft
              text: row.value
              textFormat: Text.PlainText
              color: row.meta
              font.family: Kit.SgTheme.font
              font.pixelSize: 12
            }
            Text {
              visible: row.shortcut !== ""
              anchors.verticalCenter: parent.verticalCenter
              text: row.shortcut
              textFormat: Text.PlainText
              color: row.meta
              font.family: Kit.SgTheme.mono
              font.pixelSize: 11
            }
            Kit.SgBadge {
              visible: row.badge !== ""
              anchors.verticalCenter: parent.verticalCenter
              text: row.badge
            }
            Kit.SgIcon {
              visible: row.checked
              anchors.verticalCenter: parent.verticalCenter
              name: "check"
              size: 14
              stroke: 2
              color: Kit.SgTheme.text
            }
            Text {
              visible: row.hot && !row.chevron && pal.picker !== "" || row.hot && pal.searching && !row.chevron
              anchors.verticalCenter: parent.verticalCenter
              text: "↵"
              color: Kit.SgTheme.muted
              font.family: Kit.SgTheme.mono
              font.pixelSize: 11
            }
            Item {
              visible: pal.picker === "" && !pal.searching
              width: 16; height: 16
              anchors.verticalCenter: parent.verticalCenter
              Kit.SgIcon {
                anchors.centerIn: parent
                visible: row.chevron
                name: "chevron"
                size: 14
                color: row.hot ? Kit.SgTheme.text : Kit.SgTheme.faint
              }
            }
          }

          // A font's trailing lane.
          Row {
            id: fontTrail
            visible: row.type === "font"
            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Text {
              visible: row.value !== ""
              anchors.verticalCenter: parent.verticalCenter
              text: row.value
              color: row.meta
              font.family: Kit.SgTheme.font
              font.pixelSize: 12
            }
            Kit.SgIcon { visible: row.checked; anchors.verticalCenter: parent.verticalCenter; name: "check"; size: 14; stroke: 2; color: Kit.SgTheme.text }
            Text {
              visible: row.hot && !row.checked
              anchors.verticalCenter: parent.verticalCenter
              text: "↵"
              color: Kit.SgTheme.muted
              font.family: Kit.SgTheme.mono
              font.pixelSize: 11
            }
          }

          MouseArea {
            id: rowMouse
            anchors.fill: parent
            enabled: row.isRow
            hoverEnabled: true
            cursorShape: row.disabled ? Qt.ArrowCursor : Qt.PointingHandCursor
            // The pointer arms a row only once it really moves, so a card
            // opening under a resting pointer keeps the keyboard's row.
            onPositionChanged: {
              if (!pal.pointerArmed) { pal.pointerArmed = true; return }
              if (pal.selectable(row.index) && pal.cursor !== row.index) { pal.cursor = row.index; pal.rearm() }
            }
            onClicked: { pal.cursor = row.index; pal.activate(row.index) }
          }
        }
      }

      // Preview the selected theme without applying it.
      Item {
        id: preview
        visible: pal.showPreview
        x: pal.listWidth
        width: pal.showPreview ? parent.width - x : 520
        height: parent.height
        readonly property var c: pal.armedColors
        readonly property var sw: Data.themeSwatches(c)
        readonly property color bg: sw[1]
        readonly property color deep: sw[0]
        readonly property color raised: sw[2]
        readonly property color fg: sw[3]
        readonly property color acc: Data.pick(c, ["accent", "blue", "color4"], "#7aa2f7")
        readonly property bool lightTheme: (c.mode || "") === "light" || ((c.mode || "") === "" && Data.lightness(String(bg)) > 0.5)
        readonly property color line: Qt.rgba(fg.r, fg.g, fg.b, 0.22)
        readonly property color lineSoft: Qt.rgba(fg.r, fg.g, fg.b, 0.12)

        Rectangle { width: 1; height: parent.height; color: Kit.SgTheme.hairline }

        Item {
          x: 18; y: 18
          width: parent.width - 36
          height: parent.height - 36

          Text {
            id: pvTitle
            text: pal.armed && pal.armed.kind === "theme" ? pal.armed.label : ""
            textFormat: Text.PlainText
            color: Kit.SgTheme.text
            font.family: Kit.SgTheme.font
            font.pixelSize: 16
            font.weight: Font.DemiBold
          }
          Text {
            anchors.right: parent.right
            anchors.baseline: pvTitle.baseline
            text: (preview.lightTheme ? PebbleText.t("Light") : PebbleText.t("Dark")) + " · " + (pal.armed && pal.armed.extra === pal.currentTheme ? PebbleText.t("current") : PebbleText.t("preview only"))
            color: Kit.SgTheme.faint
            font.family: Kit.SgTheme.font
            font.pixelSize: 12
          }

          // A small desktop painted in the armed theme's colours.
          Rectangle {
            id: mini
            y: 36
            width: parent.width
            height: 300
            radius: 10
            color: preview.deep
            border.width: 1
            border.color: Kit.SgTheme.hairline
            Column {
              x: 8; y: 10; spacing: 8
              Repeater {
                model: 4
                Rectangle { required property int index; width: 10; height: 10; radius: 3; color: index === 0 ? preview.fg : index === 2 ? preview.acc : preview.line }
              }
            }
            Rectangle {
              id: mainWin
              x: 28; y: 6
              width: Math.round((parent.width - 40) * 0.6)
              height: parent.height - 12
              radius: 7
              color: preview.bg
              border.width: 1
              border.color: preview.acc
              Rectangle { x: 10; y: 8; width: 5; height: 5; radius: 2.5; color: preview.line }
              Rectangle { x: 20; y: 9; width: 60; height: 3; radius: 1.5; color: preview.line }
              Rectangle { x: 12; y: 30; width: 110; height: 8; radius: 3; color: Qt.rgba(preview.fg.r, preview.fg.g, preview.fg.b, 0.7) }
              Rectangle { x: 12; y: 50; width: parent.width - 24; height: 88; radius: 5; color: preview.raised; border.width: 1; border.color: preview.lineSoft }
              Rectangle { x: 12; y: 150; width: parent.width - 60; height: 3; radius: 1.5; color: preview.line }
              Rectangle { x: 12; y: 160; width: parent.width - 90; height: 3; radius: 1.5; color: preview.line }
              Rectangle { x: 12; y: 170; width: parent.width - 70; height: 3; radius: 1.5; color: preview.line }
              Rectangle { x: 12; y: 186; width: 58; height: 16; radius: 4; color: preview.acc }
            }
            Column {
              x: mainWin.x + mainWin.width + 6
              y: 6
              spacing: 6
              Repeater {
                model: 2
                Rectangle {
                  id: sideWin
                  required property int index
                  width: mini.width - mainWin.x - mainWin.width - 12
                  height: (mini.height - 18) / 2
                  radius: 7
                  color: preview.bg
                  border.width: 1
                  border.color: preview.lineSoft
                  Column {
                    x: 10; y: 12; spacing: 7
                    Repeater {
                      model: sideWin.index === 0 ? 4 : 2
                      Row {
                        required property int index
                        spacing: 6
                        Rectangle { width: 22; height: 3; radius: 1.5; color: preview.sw[4 + (index + sideWin.index * 2) % 5] }
                        Rectangle { width: 60 + (index % 2) * 20; height: 3; radius: 1.5; color: preview.line }
                      }
                    }
                  }
                }
              }
            }
          }

          Text {
            id: paletteLabel
            y: mini.y + mini.height + 14
            text: PebbleText.t("Palette")
            color: Kit.SgTheme.faint
            font.family: Kit.SgTheme.font
            font.pixelSize: 12
            font.weight: Font.Medium
          }
          Row {
            id: swatches
            y: paletteLabel.y + 22
            spacing: 6
            Repeater {
              model: preview.sw
              Rectangle {
                required property var modelData
                width: Math.floor((mini.width - 6 * 8) / 9)
                height: 32
                radius: 8
                color: modelData
                border.width: 1
                border.color: Kit.SgTheme.boxRing
              }
            }
          }
          Text {
            y: swatches.y + 32 + 10
            text: PebbleText.t("bg ") + String(preview.bg) + PebbleText.t("   text ") + String(preview.fg) + PebbleText.t("   accent ") + String(preview.acc)
            color: Kit.SgTheme.faint
            font.family: Kit.SgTheme.mono
            font.pixelSize: 11
          }
        }
      }
    }

    // Footer: the armed row's hint on the left, live key hints on the right.
    Item {
      y: 55 + pal.listHeight
      width: parent.width
      height: 39
      Rectangle { width: parent.width; height: 1; color: Kit.SgTheme.hairline }
      Text {
        x: 18
        y: 1
        height: 38
        width: parent.width - 36 - keys.width - 16
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        textFormat: Text.PlainText
        color: Kit.SgTheme.faint
        font.family: Kit.SgTheme.font
        font.pixelSize: 12
        text: {
          var r = pal.armed
          if (pal.picker === "theme") return pal.themes.length + (pal.showPreview ? PebbleText.t(" themes · preview follows selection") : PebbleText.t(" themes"))
          if (pal.picker === "font") return pal.fonts.length + PebbleText.t(" fonts installed")
          if (pal.picker === "files") return pal.files.length + PebbleText.t(" files · ") + (r ? r.value + "/" + r.label : "")
          if (pal.searching) return r && r.hint ? r.hint : (pal.atRoot ? PebbleText.t("Apps, windows, settings and commands") : "")
          if (pal.active === "root") return "Menu"
          var n = 0
          for (var i = 0; i < rows.count; i++) if (rows.get(i).type === "row") n++
          var e = pal.menu ? pal.menu.item(pal.active) : null
          return n + (n === 1 ? PebbleText.t(" item in ") : PebbleText.t(" items in ")) + (e ? String(e.label).replace(/…$/, "") : "")
        }
      }
      Row {
        id: keys
        anchors.right: parent.right
        anchors.rightMargin: 18
        y: 1
        height: 38
        spacing: 16
        Repeater {
          model: {
            var r = pal.armed
            var verb = PebbleText.t(r && r.verb ? r.verb : "open")
            if (pal.picker === "theme") return [PebbleText.t("↑↓ move"), PebbleText.t("↵ apply"), Data.routeShortcuts.theme]
            if (pal.picker === "font") return [PebbleText.t("↑↓ move"), PebbleText.t("↵ apply")]
            if (pal.picker === "files") return [PebbleText.t("↑↓ move"), PebbleText.t("← back"), PebbleText.t("↵ show")]
            if (pal.searching) return [PebbleText.t("↑↓ move"), "↵ " + verb]
            if (pal.active === "root") return [Data.routeShortcuts.root, PebbleText.t("↑↓ move"), "↵ " + verb]
            return [PebbleText.t("↑↓ move"), PebbleText.t("← back"), "↵ " + verb]
          }
          Text {
            required property var modelData
            anchors.verticalCenter: parent.verticalCenter
            text: modelData
            color: Kit.SgTheme.faint
            font.family: Kit.SgTheme.mono
            font.pixelSize: 11
          }
        }
      }
    }
  }

  Kit.SgDialog {
    id: uninstall
    icon: "trash"
    title: PebbleText.t("Uninstall ") + (pal.uninstallTarget ? pal.uninstallTarget.label : "") + "?"
    text: PebbleText.t("The app and its menu entry are removed.")
    confirmText: PebbleText.t("Uninstall")
    destructive: true
    onAccepted: {
      var t = pal.uninstallTarget
      pal.uninstallTarget = null
      pal.close()
      if (t && pal.menu.appLibrary) pal.menu.appLibrary.remove(t.appId, t.label)
    }
    onRejected: { pal.uninstallTarget = null; input.forceActiveFocus() }
  }
}
