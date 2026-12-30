// settings-page
// title: About
// icon: info
// group: Machine
// order: 90
// subtitle: Hardware, Omarchy version and available updates.
// keywords: about, system, version, omarchy, machine, computer, hardware, processor, cpu, memory, ram, graphics, gpu, kernel, uptime, update, updates
import "../../denon.bar/i18n"
import QtQuick
import "../../denon.bar/panels" as Kit
import "../../denon.about" as About
import ".." as Settings

Column {
  id: page
  property var host: null
  spacing: 28

  About.AboutData { id: facts }

  Settings.PageHeader {
    title: PebbleText.t("About")
    subtitle: PebbleText.t("Hardware, Omarchy version and available updates.")
  }

  Column {
    width: parent.width
    spacing: 12

    Item {
      width: parent.width
      height: 22
      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - status.width - 14
        text: facts.loaded ? "Omarchy " + facts.version.replace(/^Version /, "") : " "
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Kit.SgTheme.text
        font.family: Kit.SgTheme.font
        font.pixelSize: 15
        font.weight: Font.Medium
      }
      About.AboutStatus {
        id: status
        about: facts
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    About.AboutRows {
      width: parent.width
      labelWidth: 160
      rows: facts.rows
    }
  }

  About.AboutActions {
    about: facts
    anchors.right: parent.right
  }
}
