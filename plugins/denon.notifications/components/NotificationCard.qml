import "../../denon.bar/i18n"
import "../../denon.bar/panels" as Geometry
// User-owned notification surface, shared by live toasts and history replays.
// Solid Glass toast (Paper page 1 "H · Toasts and volume display" and page 5
// "R8 · Empty, error and urgent states"): the floating overlay pane, a status
// dot lane, 13px title and body, ink-first action buttons, a 6px meter for the
// freedesktop `value` hint. Colours come from the controls kit (SgTheme), so
// dark and light follow SolidGlass. Nothing animates or ticks at rest.
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import "../NotificationLogic.js" as NotificationLogic

Item {
  id: root

  property string app: ""
  property string appIcon: ""
  property string summary: ""
  property string body: ""
  property string image: ""
  property string glyph: ""
  property int urgency: 1
  property double timestamp: 0
  property int cornerRadius: 0
  property string fontFamily: ""
  property string uiFontFamily: Geometry.SgTheme.font
  property real entrance: 0
  // Button labels, in order: Omarchy `--action` buttons, then the sender's
  // own (`notify-send -A`). The first is the ink button.
  property var actionLabels: []
  // The freedesktop `value` hint, 0..100; -1 draws no meter.
  property int progress: -1
  // The keyboard-mode selection (`notifications keyboard`): focus ring, and
  // the buttons show their number keys.
  property bool selected: false
  readonly property bool hovered: hoverTracker.hovered
  readonly property bool critical: urgency === 2
  readonly property string sanitizedBody: NotificationLogic.sanitizeBody(body, app, appIcon)
  readonly property string styledBody: NotificationLogic.styledBody(body, app, appIcon)

  // A picture the sender attached (avatar, screenshot thumbnail): the image
  // hint, or an app icon given as a file. Themed icon names and glyphs give
  // way to the status dot, as Paper draws every toast.
  readonly property bool imageIsThemeIcon: image.indexOf("image://icon/") === 0
  readonly property string pictureSource: {
    if (image.length > 0 && !imageIsThemeIcon) return image
    var v = String(appIcon || "")
    if (v.indexOf("file://") === 0) return v
    if (v.charAt(0) === "/") return "file://" + v
    return ""
  }
  readonly property bool hasPicture: pictureSource.length > 0 && picture.status !== Image.Error

  // Colour only for meaning: critical red, a warning amber (low battery and
  // friends), routine grey, the rest the "done well" green of Paper H.
  readonly property color dotColor: {
    if (critical) return Geometry.SgTheme.danger
    var icon = (String(appIcon || "") + " " + (imageIsThemeIcon ? image : "")).toLowerCase()
    if (/battery-(caution|low|empty)|warning|dialog-error|error/.test(icon)) return Geometry.SgTheme.waiting
    if (urgency === 0) return Geometry.SgTheme.idle
    return Geometry.SgTheme.pebble ? Commons.Color.notifications.countdown : Geometry.SgTheme.success
  }

  readonly property string appLabel: {
    var name = String(app || "").trim()
    if (!name || name === "notify-send" || name === "omarchy-action") return "Omarchy"
    return name.charAt(0).toUpperCase() + name.slice(1)
  }
  readonly property string timeLabel: {
    var age = timestamp > 0 ? Date.now() - timestamp : 0
    if (age < 60000) return "now"
    if (age < 3600000) return Math.floor(age / 60000) + "m"
    return Qt.formatDateTime(new Date(timestamp), PebbleText.t("h:mm AP"))
  }

  readonly property int padX: 16
  readonly property int padY: 14
  readonly property int laneWidth: hasPicture ? 32 : 8
  readonly property int laneGap: 12

  signal closeRequested()
  signal cardClicked()
  signal actionClicked(int index)

  implicitWidth: 372
  implicitHeight: column.implicitHeight + padY * 2
  opacity: entrance
  transform: Translate { x: (1 - root.entrance) * 18 }
  Component.onCompleted: entrance = 1
  Behavior on entrance { NumberAnimation { duration: 230; easing.type: Easing.OutCubic } }

  // Keyboard selection: a page-coloured gap, then the focus ring.
  Rectangle {
    visible: root.selected
    anchors.fill: surface
    anchors.margins: -3
    radius: surface.radius + 3
    color: "transparent"
    border.width: 1.5
    border.color: Geometry.SgTheme.focus
  }

  Geometry.SgOverlaySurface {
    id: surface
    fill: Geometry.SgTheme.pebble ? Commons.Color.notifications.background : Geometry.SgTheme.overlay
    outline: Geometry.SgTheme.pebble ? Commons.Color.notifications.border : Geometry.SgTheme.overlayBorder
    anchors.fill: parent
    radius: Geometry.DesktopShape.panel(14)
  }

  HoverHandler { id: hoverTracker }
  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: function(mouse) {
      if (mouse.button === Qt.RightButton) root.closeRequested()
      else root.cardClicked()
    }
  }

  ColumnLayout {
    id: column
    x: root.padX
    y: root.padY
    width: root.width - root.padX * 2
    spacing: 12

    RowLayout {
      Layout.fillWidth: true
      spacing: root.laneGap

      // Status lane: the dot, or the sender's picture.
      Item {
        Layout.preferredWidth: root.laneWidth
        Layout.preferredHeight: root.hasPicture ? 32 : 13
        Layout.alignment: Qt.AlignTop
        Rectangle {
          visible: !root.hasPicture
          y: 6
          width: 7
          height: 7
          radius: 3.5
          color: root.dotColor
        }
        Rectangle {
          id: pictureTile
          visible: root.hasPicture
          anchors.fill: parent
          radius: Geometry.DesktopShape.control(8)
          color: Geometry.SgTheme.tile
          border.width: 1
          border.color: Geometry.SgTheme.tileBorder
          clip: true
          Image {
            id: picture
            anchors.fill: parent
            anchors.margins: 1
            source: root.pictureSource
            sourceSize.width: 64
            sourceSize.height: 64
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            visible: status === Image.Ready
          }
        }
      }

      ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        spacing: 2

        RowLayout {
          Layout.fillWidth: true
          spacing: 8
          Text {
            Layout.fillWidth: true
            text: root.summary.length ? root.summary : root.appLabel
            textFormat: Text.PlainText
            font.family: root.uiFontFamily
            font.pixelSize: 13
            font.weight: Font.DemiBold
            lineHeightMode: Text.FixedHeight
            lineHeight: 18
            color: Geometry.SgTheme.text
            elide: Text.ElideRight
            maximumLineCount: 1
          }
          // The time; the close button takes its place while hovered, and
          // always on a critical toast (it waits for you).
          Item {
            Layout.preferredWidth: closeShown ? 18 : timeText.implicitWidth
            Layout.preferredHeight: 18
            readonly property bool closeShown: root.critical || root.hovered
            Text {
              id: timeText
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              visible: !parent.closeShown
              text: root.timeLabel
              textFormat: Text.PlainText
              font.family: root.uiFontFamily
              font.pixelSize: 12
              color: Geometry.SgTheme.faint
            }
            Rectangle {
              anchors.centerIn: parent
              visible: parent.closeShown
              width: 20
              height: 20
              radius: Geometry.DesktopShape.control(6)
              color: dismissMouse.containsMouse ? Geometry.SgTheme.ctlHoverFill : "transparent"
              Geometry.SgIcon {
                anchors.centerIn: parent
                name: "close"
                size: 14
                stroke: 2
                color: dismissMouse.containsMouse ? Geometry.SgTheme.text : Geometry.SgTheme.muted
              }
              MouseArea {
                id: dismissMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.closeRequested()
              }
            }
          }
        }

        Text {
          Layout.fillWidth: true
          visible: root.sanitizedBody.length > 0
          text: root.styledBody
          textFormat: Text.StyledText
          font.family: root.uiFontFamily
          font.pixelSize: 13
          lineHeightMode: Text.FixedHeight
          lineHeight: 18
          color: Geometry.SgTheme.pebble ? Geometry.SgTheme.textSoft : Geometry.SgTheme.muted
          linkColor: Geometry.SgTheme.pebble ? Geometry.SgTheme.ink : Geometry.SgTheme.text
          wrapMode: Text.Wrap
          elide: Text.ElideRight
          maximumLineCount: 3
        }

        // The `value` hint (Paper R8 low battery): a 6px meter and its number.
        RowLayout {
          Layout.fillWidth: true
          Layout.topMargin: 10
          visible: root.progress >= 0
          spacing: 10
          Geometry.SgMeter {
            Layout.fillWidth: true
            thickness: 6
            value: root.progress / 100
          }
          Text {
            text: root.progress + "%"
            textFormat: Text.PlainText
            font.family: Geometry.SgTheme.mono
            font.pixelSize: 11
            color: Geometry.SgTheme.faint
          }
        }
      }
    }

    // Buttons, declared after the card-wide MouseArea so a press here never
    // also clicks the card. Lined up with the text, the first one in ink.
    Row {
      id: buttons
      Layout.fillWidth: true
      Layout.leftMargin: root.laneWidth + root.laneGap
      visible: root.actionLabels.length > 0
      spacing: 8
      readonly property real share: (width - spacing * Math.max(0, root.actionLabels.length - 1)) / Math.max(1, root.actionLabels.length)

      Repeater {
        model: root.actionLabels

        ToastButton {
          required property int index
          required property var modelData
          primary: index === 0
          label: String(modelData || "")
          hint: root.selected && index < 9 ? String(index + 1) : ""
          // Natural width, unless the row runs out of room: then equal shares.
          width: Math.min(implicitWidth, buttons.share)
          onClicked: root.actionClicked(index)
        }
      }
    }
  }

  // Paper's toast button: 28 tall, radius 9, 12 inside, 13px label.
  component ToastButton: Item {
    id: btn
    property bool primary: false
    property string label: ""
    property string hint: ""
    signal clicked()
    readonly property bool hot: btnMouse.containsMouse
    readonly property bool down: btnMouse.pressed
    // Measured apart from the labels, never their own implicitWidth, which
    // would bind a width to itself.
    readonly property real hintWidth: hint !== "" ? Math.ceil(hintMetrics.advanceWidth) + 6 : 0
    implicitHeight: 28
    implicitWidth: Math.ceil(labelMetrics.advanceWidth) + hintWidth + 24
    height: 28
    TextMetrics { id: labelMetrics; font: labelText.font; text: btn.label }
    TextMetrics { id: hintMetrics; font: hintText.font; text: btn.hint }

    Rectangle {
      anchors.fill: parent
      radius: Geometry.DesktopShape.control(9)
      color: btn.primary
        ? (btn.down ? Geometry.SgTheme.inkPress : btn.hot ? Geometry.SgTheme.inkHover : Geometry.SgTheme.ink)
        : (btn.down ? Geometry.SgTheme.ctlPressFill : btn.hot ? Geometry.SgTheme.ctlHoverFill : Geometry.SgTheme.ctlFill)
      border.width: btn.primary ? 0 : 1
      border.color: btn.hot ? Geometry.SgTheme.ctlHoverBorder : Geometry.SgTheme.ctlBorder
      Geometry.SolidEdge {
        force: true
        edgeColor: "transparent"
        rimColor: btn.down ? Geometry.SgTheme.ctlPressShade : btn.primary ? Geometry.SgTheme.inkTop : Geometry.SgTheme.ctlTop
        underColor: btn.primary && !btn.down ? Geometry.SgTheme.inkUnder : "transparent"
      }
    }
    Text {
      id: hintText
      x: Math.max(12, (btn.width - btn.implicitWidth) / 2 + 12)
      anchors.verticalCenter: parent.verticalCenter
      visible: btn.hint !== ""
      text: btn.hint
      textFormat: Text.PlainText
      font.family: Geometry.SgTheme.mono
      font.pixelSize: 12
      color: btn.primary ? Geometry.SgTheme.inkFg : Geometry.SgTheme.faint
      opacity: btn.primary ? 0.6 : 1
    }
    Text {
      id: labelText
      x: hintText.x + btn.hintWidth
      width: Math.max(0, btn.width - x - 12)
      anchors.verticalCenter: parent.verticalCenter
      text: btn.label
      textFormat: Text.PlainText
      font.family: root.uiFontFamily
      font.pixelSize: 13
      font.weight: btn.primary ? Font.DemiBold : Font.Medium
      color: btn.primary ? Geometry.SgTheme.inkFg : Geometry.SgTheme.text
      elide: Text.ElideRight
      maximumLineCount: 1
    }
    MouseArea {
      id: btnMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: btn.clicked()
    }
  }
}
