import "../denon.bar/i18n"
import QtQuick
import Quickshell
import Quickshell.Io
import "../denon.bar/panels" as Kit
import "AboutModel.js" as Model

// The About facts and actions, shared by the card (Service.qml) and the
// Settings page (denon.settings/pages/about.qml). Create it when the view
// opens; it reads the machine once (about-sample.sh, local only) and never
// polls. "Check for updates" runs omarchy-update-available only when asked;
// the last answer is kept in ~/.local/state/denon-about.json.
Item {
  id: root
  visible: false
  width: 0
  height: 0

  property bool dryRun: false            // tests: Copy / Update log instead of acting
  property var s: ({})
  property bool loaded: false
  readonly property bool light: Kit.SgTheme.light
  readonly property var rows: Model.rows(root.s, root.light, PebbleText.t)
  readonly property string version: Model.version(root.s, PebbleText.t)
  readonly property string details: Model.details(root.s, root.light, PebbleText.t)

  // "" (never checked) | "checking" | "current" | "available" | "failed"
  property string updateState: ""
  property string updateLine: ""
  property double checkedAt: 0
  readonly property string statusText: updateState === "checking" ? PebbleText.t("Checking…")
    : updateState === "current" ? PebbleText.t("Up to date")
    : updateState === "available" ? PebbleText.t("Update available")
    : updateState === "failed" ? PebbleText.t("Couldn't check") : ""
  readonly property color statusColor: updateState === "current" ? Kit.SgTheme.success
    : updateState === "available" ? Kit.SgTheme.waiting
    : updateState === "failed" ? Kit.SgTheme.danger : Kit.SgTheme.idle
  property string lastAction: ""         // what the last Copy / Update did (tests)

  signal copied()

  function refresh() { if (!sample.running) sample.running = true }

  function checkUpdates() {
    if (check.running) return
    root.updateState = "checking"
    check.running = true
  }

  function copyDetails() {
    root.lastAction = "copy"
    if (root.dryRun) { console.log("denon.about dry run: copy " + root.details.split("\n").length + " lines"); root.copied(); return }
    Quickshell.execDetached(["wl-copy", "--type", "text/plain;charset=utf-8", root.details])
    root.copied()
  }

  function runUpdate() {
    root.lastAction = "update"
    var cmd = ["omarchy-launch-floating-terminal-with-presentation", "omarchy-update"]
    if (root.dryRun) { console.log("denon.about dry run: " + cmd.join(" ")); return }
    Quickshell.execDetached(cmd)
  }

  Component.onCompleted: refresh()

  Process {
    id: sample
    command: [decodeURIComponent(String(Qt.resolvedUrl("about-sample.sh")).replace(/^file:\/\//, ""))]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { root.s = Model.parse(text); root.loaded = true }
    }
  }

  Process {
    id: check
    command: ["omarchy-update-available"]
    stdout: StdioCollector { id: checkOut; waitForEnd: true }
    onExited: (code) => {
      var out = String(checkOut.text || "").trim()
      if (code === 0 && out !== "") { root.updateState = "available"; root.updateLine = out.split("\n")[0] }
      else if (code === 1) { root.updateState = "current"; root.updateLine = "" }
      else { root.updateState = "failed"; root.updateLine = "" }
      root.checkedAt = Date.now()
      state.setText(JSON.stringify({ version: 1, state: root.updateState, line: root.updateLine, at: root.checkedAt }) + "\n")
    }
  }

  FileView {
    id: state
    path: Quickshell.env("HOME") + "/.local/state/denon-about.json"
    printErrors: false
    onLoaded: {
      try {
        var j = JSON.parse(text())
        // A day-old answer is shown; an older one is not worth trusting.
        if (root.updateState === "" && j && (j.state === "current" || j.state === "available")
            && Date.now() - (Number(j.at) || 0) < 86400000) {
          root.updateState = j.state
          root.updateLine = String(j.line || "")
          root.checkedAt = Number(j.at) || 0
        }
      } catch (e) {}
    }
  }
}
