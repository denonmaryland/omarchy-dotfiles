pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The English source text doubles as the key. Keep IDs, filenames, keyboard
// shortcuts and command arguments out of the translation layer.
QtObject {
  id: root
  readonly property string configDir: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")
  readonly property string omarchyDir: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  readonly property string language: {
    var code = selection.text().trim()
    return /^[a-z]{2,3}(-[A-Za-z]{2})?$/.test(code) ? code : "en"
  }
  readonly property bool italian: language === "it"
  readonly property var locale: Qt.locale(italian ? "it_IT" : language === "en" ? "en_US" : language.replace("-", "_"))
  readonly property var strings: italian ? parse(labels.text()) : ({})
  readonly property var menu: language === "en" ? ({}) : parse(menuFile.text())
  readonly property bool canSwitch: {
    var languages = parse(registry.text())
    return !!languages.it && !!languages.en
  }

  component TextFile: FileView {
    blockLoading: true
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
  }
  // Older Omarchy versions lack both the language command and its registry.
  readonly property TextFile selection: TextFile {
    path: Quickshell.env("OMARCHY_LANGUAGE_FILE") || root.configDir + "/omarchy/language"
  }
  readonly property TextFile registry: TextFile {
    path: Quickshell.env("OMARCHY_LOCALES_JSON") || root.omarchyDir + "/default/i18n/locales.json"
  }
  readonly property TextFile labels: TextFile {
    path: root.italian ? decodeURIComponent(Qt.resolvedUrl("it.json").toString().replace(/^file:\/\//, "")) : ""
  }
  readonly property TextFile menuFile: TextFile {
    path: root.language === "en" ? "" : root.omarchyDir + "/default/i18n/" + root.language + "/menu.json"
  }

  function parse(text) {
    try {
      var value = JSON.parse(text)
      if (value && typeof value === "object" && !Array.isArray(value)) return value
    } catch (e) {}
    return {}
  }

  function t(key, fallback) {
    var value = root.strings[key]
    if (typeof value === "string" && value.length) return value
    return fallback === undefined ? (key || "") : fallback
  }

  function titlePage(p) {
    var q = Object.assign({}, p)
    q.title = root.t(p.title)
    q.group = p.group ? root.t("group." + p.group, p.group) : ""
    q.keywords = (p.keywords || []).concat([p.title])
    if (p.items) q.items = root.pages(p.items)
    return q
  }

  function pages(raw) {
    return raw.map(function(p) { return root.titlePage(p) })
  }

  function preset(p) {
    if (!p) return ""
    var shape = ["square", "subtle", "rounded", "pillowy", "original"].indexOf(p.id) >= 0
    return p.builtin || shape ? root.t("preset." + p.name, p.name) : p.name
  }
}
