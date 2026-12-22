// settings-page
// title: Rail
// icon: sidebar
// group: Look
// order: 60
// subtitle: Position, motion and corners.
// keywords: rail, edge, position, movement, speed, grip, trail, bar, frame
import "../../denon.bar/i18n"
import QtQuick
import Quickshell
import Quickshell.Io
import "../../denon.bar/panels" as Kit
import ".." as Settings
import "../../denon.bar/panels/RailPresets.js" as RailPresets

Column {
  id: page
  property var host: null
  spacing: 28

  readonly property bool pebbleRail: !!Kit.PanelMotion.bar && Kit.PanelMotion.bar.shellMode === true
  readonly property var motion: pebbleRail && Kit.PanelMotion.bar.railSettings
    ? RailPresets.presets[Kit.PanelMotion.bar.railSettings.preset] : null
  Settings.PageHeader {
    title: PebbleText.t("Rail")
    subtitle: PebbleText.t("Choose an edge or drag the rail there.")
  }

  // Use the same position setter as a drag. The shell owns persistence and
  // animates the move. These thumbnails contain no real window contents.
  Row {
    visible: page.pebbleRail
    width: parent.width
    spacing: 10
    Repeater {
      model: page.pebbleRail ? [PebbleText.t("Left"), PebbleText.t("Top"), PebbleText.t("Right"), PebbleText.t("Bottom")] : []
      Kit.SgChoiceCard {
        id: choice
        required property int index
        required property string modelData
        readonly property string edge: ["left", "top", "right", "bottom"][index]
        readonly property bool vertical: edge === "left" || edge === "right"
        width: Math.floor((parent.width - 30) / 4)
        previewHeight: Math.round((width - 20) * 0.68)
        text: modelData
        checked: page.pebbleRail && Kit.PanelMotion.bar.position === edge
        onClicked: if (!checked && page.pebbleRail) Kit.PanelMotion.bar.setBarPosition(edge)
        Rectangle {
          anchors.fill: parent
          color: Kit.SgTheme.page
          radius: Kit.SgTheme.radiusSmall
          Rectangle {
            id: strip
            x: choice.edge === "right" ? parent.width - width - 4 : 4
            y: choice.edge === "bottom" ? parent.height - height - 4 : 4
            width: choice.vertical ? 10 : parent.width - 8
            height: choice.vertical ? parent.height - 8 : 10
            radius: 5
            color: Kit.SgTheme.ctlFill
            Repeater {
              model: 5
              Rectangle {
                required property int index
                width: !choice.vertical && index === 1 ? 9 : 4
                height: choice.vertical && index === 1 ? 9 : 4
                x: (strip.width - width) / 2 + (choice.vertical ? 0 : (index - 2) * 10)
                y: (strip.height - height) / 2 + (choice.vertical ? (index - 2) * 10 : 0)
                radius: 2
                color: index === 1 ? Kit.SgTheme.ink : Kit.SgTheme.muted
              }
            }
          }
          Item {
            anchors.fill: parent
            anchors.leftMargin: choice.edge === "left" ? 18 : 5
            anchors.topMargin: choice.edge === "top" ? 18 : 5
            anchors.rightMargin: choice.edge === "right" ? 18 : 5
            anchors.bottomMargin: choice.edge === "bottom" ? 18 : 5
            Repeater {
              model: 2
              Rectangle {
                required property int index
                x: index === 0 ? 0 : parent.width - width
                width: Math.floor((parent.width - 4) * (index === 0 ? 0.6 : 0.4))
                height: parent.height
                radius: Kit.DesktopShape.radius("windows", 6)
                color: index === 0 ? Kit.SgTheme.wash : Kit.SgTheme.group
                border.width: 1
                border.color: choice.checked && index === 0 ? Kit.SgTheme.ink : Kit.SgTheme.line
              }
            }
          }
        }
      }
    }
  }

  Kit.SgGroup {
    visible: page.pebbleRail
    width: parent.width
    Kit.SgGroupRow {
      title: page.motion ? PebbleText.t("Movement  ·  ") + PebbleText.t(page.motion.label) : PebbleText.t("Custom movement")
      subtitle: page.motion ? PebbleText.t(page.motion.sub) : PebbleText.t("Adjust speed, grip and trail in Studio")
      Kit.SgButton {
        text: PebbleText.t("Open Studio")
        icon: "settings"
        onClicked: {
          Quickshell.execDetached(["omarchy-shell", "denon.studio.page", "show", "rail"])
          if (page.host) page.host.close()
        }
      }
    }
    Kit.SgGroupRow {
      title: PebbleText.t("Rail and frame")
      subtitle: PebbleText.t("Adjust the corners separately from your windows")
      Kit.SgButton {
        text: PebbleText.t("Shape")
        icon: "app"
        onClicked: if (page.host) page.host.open("windows/shape")
      }
    }
  }
  Text {
    visible: !page.pebbleRail
    text: PebbleText.t("Choose Pebble Shell as your bar to position the rail.")
    color: Kit.SgTheme.muted
    font.family: Kit.SgTheme.font
    font.pixelSize: 13
  }
}
