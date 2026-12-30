import "../i18n"
import QtQuick

// The body of a confirm dialog, drawn in place: 420 wide, 24
// padding, radius 20; an optional icon tile, the question, a line of
// context, an optional remembered choice, actions on the right.
// SgDialog shows one as a modal popup.
FocusScope {
  id: root
  property string icon: ""
  property string title: ""
  property string text: ""
  property string confirmText: "OK"
  property string cancelText: PebbleText.t("Cancel")
  property bool destructive: false
  property string rememberText: ""      // a checkbox above the actions when set
  property alias remember: rememberBox.checked
  property alias cancelButton: cancelBtn
  property alias confirmButton: confirmBtn
  property int dialogWidth: icon !== "" ? 420 : 360
  signal accepted()
  signal rejected()

  implicitWidth: dialogWidth
  implicitHeight: col.implicitHeight + 48
  Keys.onReturnPressed: root.accepted()
  Keys.onEnterPressed: root.accepted()
  Keys.onEscapePressed: root.rejected()

  SgOverlaySurface {
    anchors.fill: parent
    radius: SgTheme.radiusDialog
    deep: true
  }
  Column {
    id: col
    x: 24
    y: 24
    width: parent.width - 48
    spacing: 18
    Rectangle {
      visible: root.icon !== ""
      width: 36
      height: 36
      radius: SgTheme.radius
      color: SgTheme.ctlFill
      border.width: 1
      border.color: SgTheme.ctlBorder
      SgIcon { anchors.centerIn: parent; name: root.icon; size: 17; color: SgTheme.text }
    }
    Column {
      width: parent.width
      spacing: 6
      Text {
        width: parent.width
        text: root.title
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: SgTheme.text
        font.family: SgTheme.font
        font.pixelSize: 17
        font.weight: Font.Medium
        font.letterSpacing: -0.17
      }
      Text {
        visible: root.text !== ""
        width: parent.width
        text: root.text
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        lineHeight: 19
        lineHeightMode: Text.FixedHeight
        color: SgTheme.muted
        font.family: SgTheme.font
        font.pixelSize: 13
      }
    }
    SgCheckbox {
      id: rememberBox
      visible: root.rememberText !== ""
      text: root.rememberText
    }
    Item {
      width: parent.width
      height: 34
      Row {
        anchors.right: parent.right
        spacing: 8
        SgButton {
          id: cancelBtn
          text: root.cancelText
          onClicked: root.rejected()
        }
        SgButton {
          id: confirmBtn
          text: root.confirmText
          kind: root.destructive ? "destructive" : "primary"
          onClicked: root.accepted()
        }
      }
    }
  }
}
