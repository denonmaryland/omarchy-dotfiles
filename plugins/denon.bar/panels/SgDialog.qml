import "../i18n"
import QtQuick
import QtQuick.Controls

// Solid Glass confirm dialog as a modal popup, centred in its window
// Return runs the ink button, Esc cancels. A destructive dialog
// colours the confirm label red and starts focus on Cancel.
//   SgDialog { id: forget; icon: "trash"; title: "Forget this network?"; confirmText: "Forget network"
//              destructive: true; onAccepted: doForget() }
//   ... forget.open()
Popup {
  id: root
  property string icon: ""
  property string title: ""
  property string text: ""
  property string confirmText: "OK"
  property string cancelText: PebbleText.t("Cancel")
  property bool destructive: false
  property string rememberText: ""
  readonly property bool remember: body.remember
  signal accepted()
  signal rejected()

  modal: true
  focus: true
  padding: 0
  closePolicy: Popup.NoAutoClose
  anchors.centerIn: Overlay.overlay
  background: null
  Overlay.modal: Rectangle { color: SgTheme.light ? "#331f2d4c" : "#66000000" }
  contentItem: SgDialogBody {
    id: body
    icon: root.icon
    title: root.title
    text: root.text
    confirmText: root.confirmText
    cancelText: root.cancelText
    destructive: root.destructive
    rememberText: root.rememberText
    focus: true
    onAccepted: { root.close(); root.accepted() }
    onRejected: { root.close(); root.rejected() }
  }
  onOpened: {
    if (destructive) body.cancelButton.forceActiveFocus()
    else body.forceActiveFocus()
  }
}
