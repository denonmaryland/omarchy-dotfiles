import "../i18n"
import QtQuick

// Solid Glass dropdown: the trigger is clear glass with a
// chevron; the list opens 6px below with a check on the chosen item.
//   SgDropdown { model: ["Geist", "Geist Mono"]; currentIndex: 0; onActivated: (i) => ... }
// Items are strings or { text, hint, enabled }. 30 tall (large: 34). With
// `fill` the trigger spans its width and shows `placeholderText` until a
// choice is made (currentIndex -1).
Item {
  id: root
  property var model: []
  property int currentIndex: -1
  property string placeholderText: PebbleText.t("Choose")
  property bool large: false
  property bool fill: false
  property bool autoSelect: true
  property int menuWidth: Math.max(232, width)
  property string forceState: ""      // "", "hover", "focus", "open" (showcase)
  readonly property bool open: menu.opened || forceState === "open"
  signal activated(int index)

  function itemText(i) {
    var m = model[i]
    return m === undefined ? "" : typeof m === "string" ? m : (m.text || "")
  }
  readonly property string currentText: currentIndex >= 0 ? itemText(currentIndex) : ""
  readonly property bool hovered: forceState === "hover" || mouse.containsMouse || open
  readonly property bool focused: forceState === "focus" || activeFocus
  readonly property int h: large ? 34 : 30
  implicitHeight: h
  implicitWidth: fill ? 220 : row.implicitWidth + (large ? 24 : 20)
  activeFocusOnTab: enabled
  Keys.onSpacePressed: show()
  Keys.onReturnPressed: show()
  Keys.onDownPressed: show()

  function show() { if (enabled) menu.popup(0, height + 6) }
  function choose(i) {
    if (autoSelect) currentIndex = i
    activated(i)
  }

  Rectangle {
    anchors.fill: parent
    radius: root.large ? SgTheme.radius : SgTheme.radiusSmall
    color: !root.enabled ? SgTheme.ctlOffFill : root.hovered ? SgTheme.ctlHoverFill : SgTheme.ctlFill
    border.width: 1
    border.color: !root.enabled ? SgTheme.ctlOffBorder : root.focused ? SgTheme.focus
      : root.hovered ? SgTheme.ctlHoverBorder : SgTheme.ctlBorder
    SolidEdge { force: true; shown: root.enabled; edgeColor: "transparent"; rimColor: SgTheme.ctlTop }
  }
  Row {
    id: row
    x: root.large ? 12 : 10
    width: root.fill ? parent.width - x * 2 : implicitWidth
    height: parent.height
    spacing: 8
    Text {
      anchors.verticalCenter: parent.verticalCenter
      width: root.fill ? parent.width - chev.width - 8 : implicitWidth
      text: root.currentText !== "" ? root.currentText : root.placeholderText
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: !root.enabled ? SgTheme.disabled : root.currentText !== "" ? SgTheme.text : SgTheme.faint
      font.family: SgTheme.font
      font.pixelSize: 13
      font.weight: root.currentText !== "" ? Font.Medium : Font.Normal
    }
    SgIcon {
      id: chev
      anchors.verticalCenter: parent.verticalCenter
      name: root.open ? "chevronUp" : "chevronDown"
      size: 12
      stroke: 2.2
      color: !root.enabled ? SgTheme.disabled : root.hovered ? SgTheme.text : SgTheme.muted
    }
  }
  MouseArea {
    id: mouse
    anchors.fill: parent
    enabled: root.enabled
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: menu.opened ? menu.close() : root.show()
  }
  SgMenu {
    id: menu
    menuWidth: root.menuWidth
    Repeater {
      model: root.model
      delegate: SgMenuItem {
        required property var modelData
        required property int index
        text: typeof modelData === "string" ? modelData : (modelData.text || "")
        hint: typeof modelData === "string" ? "" : (modelData.hint || "")
        enabled: typeof modelData === "string" ? true : modelData.enabled !== false
        selected: index === root.currentIndex
        checked: index === root.currentIndex
        onTriggered: root.choose(index)
      }
    }
  }
}
