import "../denon.bar/i18n"
import QtQuick
import "../denon.bar/panels" as Kit

// Paper X7's buttons: Copy details (glass) and the one ink action, which is
// "Check for updates" until a check finds one, then "Update" (the Omarchy
// menu's Update > Omarchy: omarchy-update in a floating terminal).
Row {
  id: root
  property var about: null
  property bool justCopied: false
  spacing: 8
  layoutDirection: Qt.RightToLeft

  Kit.SgButton {
    kind: "primary"
    enabled: !!root.about && root.about.updateState !== "checking"
    text: !root.about ? PebbleText.t("Check for updates")
      : root.about.updateState === "checking" ? PebbleText.t("Checking…")
      : root.about.updateState === "available" ? PebbleText.t("Update")
      : PebbleText.t("Check for updates")
    tooltip: root.about && root.about.updateState === "available" ? root.about.updateLine : ""
    onClicked: root.about.updateState === "available" ? root.about.runUpdate() : root.about.checkUpdates()
  }
  Kit.SgButton {
    kind: "secondary"
    text: root.justCopied ? PebbleText.t("Copied") : PebbleText.t("Copy details")
    enabled: !!root.about && root.about.loaded
    onClicked: root.about.copyDetails()
  }
  Connections {
    target: root.about
    function onCopied() { root.justCopied = true }
  }
}
