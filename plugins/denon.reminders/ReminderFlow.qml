import "../denon.bar/i18n"
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../denon.bar/panels" as Kit

// Solid Glass reminders (Paper "4 · Pickers and deep menu", P10). A clone of
// omarchy.reminders: Super Ctrl R (the menu's reminder-set route, which runs
// `omarchy-reminder -i`) opens the New reminder card, and setting one still
// goes through `omarchy-reminder <minutes> [message]` (a systemd user timer).
// New: the Reminders card ({"view":"list"} — Super Ctrl Alt R in the user's
// bindings.lua) lists `omarchy-reminder show --json` with a countdown, removes
// one (stops its timer, as `omarchy-reminder clear` does for all) or clears
// all. The countdown ticks only while that card is open.
Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null

  property bool opened: false
  property string view: "new"            // "new" | "list"
  property var reminders: []
  property double now: Date.now()
  readonly property var quick: [5, 15, 30, 60]
  readonly property int minutesValue: /^[0-9]+$/.test(minutesField.text.trim()) ? parseInt(minutesField.text.trim(), 10) : 0
  property string minutesError: ""

  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") || {} } catch (e) { payload = ({}) }
    root.view = payload.view === "list" ? "list" : "new"
    root.now = Date.now()
    root.minutesError = ""
    minutesField.text = "15"
    messageField.text = ""
    root.refresh()
    root.opened = true
    Qt.callLater(root.focusView)
  }

  function focusView() {
    if (root.view === "new") {
      minutesField.focusField()
      minutesField.input.selectAll()
    } else {
      listCard.forceActiveFocus()
    }
  }

  function close() { root.opened = false }

  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "omarchy.reminders")
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  function showView(v) {
    root.view = v
    root.minutesError = ""
    if (v === "list") root.refresh()
    Qt.callLater(root.focusView)
  }

  function refresh() {
    if (!listProc.running) listProc.running = true
  }

  function submit() {
    var m = root.minutesValue
    if (m <= 0) {
      root.minutesError = PebbleText.t("Whole minutes, 1 or more")
      minutesField.focusField()
      return
    }
    var args = [root.omarchyPath + "/bin/omarchy-reminder", String(m)]
    var msg = messageField.text
    if (msg.trim().length > 0) args.push(msg)
    root.dismiss()
    Quickshell.execDetached(args)
  }

  function fireTime(m) {
    if (m <= 0) return ""
    return new Date(root.now + m * 60000).toLocaleTimeString(PebbleText.locale, Locale.ShortFormat)
  }

  function remaining(r) {
    var s = Math.max(0, Math.round(r.at - root.now / 1000))
    if (s < 300) return Math.floor(s / 60) + ":" + ("0" + (s % 60)).slice(-2)
    if (s < 3600) return Math.ceil(s / 60) + " min"
    var h = Math.floor(s / 3600)
    var mm = Math.floor((s % 3600) / 60)
    return h + " h " + ("0" + mm).slice(-2)
  }

  function soon(r) { return r.at - root.now / 1000 < 300 }

  function removeOne(r) {
    var dir = Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
    var unit = String(r.unit || "")
    if (!/^omarchy-reminder-[A-Za-z0-9_.-]+$/.test(unit)) return
    // What `omarchy-reminder clear` does, for one timer.
    removeProc.command = ["bash", "-c",
      'systemctl --user stop "$1.timer" "$1.service" 2>/dev/null; rm -f "$2/omarchy-reminders/$1.message"; omarchy-shell -q omarchy.indicators refresh >/dev/null 2>&1 || true',
      "remove", unit, dir]
    root.reminders = root.reminders.filter(function(x) { return x.unit !== unit })
    removeProc.running = true
  }

  function clearAll() {
    clearProc.running = true
    root.reminders = []
  }

  Process {
    id: listProc
    command: [root.omarchyPath + "/bin/omarchy-reminder", "show", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var data = {}
        try { data = JSON.parse(String(text || "{}")) } catch (e) { data = {} }
        var list = Array.isArray(data.reminders) ? data.reminders : []
        list.sort(function(a, b) { return a.at - b.at })
        root.now = Date.now()
        root.reminders = list
      }
    }
  }

  Process { id: removeProc; onExited: root.refresh() }
  Process {
    id: clearProc
    command: [root.omarchyPath + "/bin/omarchy-reminder", "clear"]
    onExited: root.refresh()
  }

  // Runs only while the Reminders card is open: each second when one is
  // under five minutes (m:ss), otherwise every 15 seconds.
  Timer {
    running: root.opened && root.view === "list" && root.reminders.length > 0
    repeat: true
    interval: root.reminders.some(function(r) { return r.at - root.now / 1000 < 330 }) ? 1000 : 15000
    onTriggered: {
      root.now = Date.now()
      if (root.reminders.some(function(r) { return r.at <= root.now / 1000 })) root.refresh()
    }
  }

  // -------------------------------------------------------------- surface
  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "omarchy-reminders"

    Rectangle { anchors.fill: parent; color: Commons.Color.menu.scrim }
    MouseArea { anchors.fill: parent; onClicked: root.dismiss() }

    // ---- New reminder (P10, middle)
    Kit.SgOverlaySurface {
      id: newCard
      visible: root.view === "new"
      width: 400
      height: newCol.implicitHeight + 40
      x: Math.round((panel.width - width) / 2)
      y: Math.round(panel.height * 0.125)
      radius: Kit.SgTheme.radiusDialog
      MouseArea { anchors.fill: parent }

      Keys.onEscapePressed: root.dismiss()

      Column {
        id: newCol
        x: 20; y: 20
        width: parent.width - 40
        spacing: 16

        Item {
          width: parent.width
          height: 22
          Text {
            text: PebbleText.t("New reminder")
            textFormat: Text.PlainText
            color: Kit.SgTheme.text
            font.family: Kit.SgTheme.font
            font.pixelSize: Kit.SgTheme.pebble ? 20 : 17
            font.weight: Kit.SgTheme.pebble ? Font.Light : Font.Medium
            font.letterSpacing: -0.17
          }
          Text {
            id: activeLink
            visible: root.reminders.length > 0
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.reminders.length + (root.reminders.length === 1 ? PebbleText.t("reminder.active", " active") : PebbleText.t(" active"))
            textFormat: Text.PlainText
            color: activeMouse.containsMouse ? Kit.SgTheme.text : Kit.SgTheme.faint
            font.family: Kit.SgTheme.mono
            font.pixelSize: 12
            MouseArea {
              id: activeMouse
              anchors.fill: parent
              anchors.margins: -6
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.showView("list")
            }
          }
        }

        Column {
          width: parent.width
          spacing: 8
          Text {
            text: PebbleText.t("Remind me in")
            textFormat: Text.PlainText
            color: Kit.SgTheme.faint
            font.family: Kit.SgTheme.font
            font.pixelSize: 12
            font.weight: Font.Medium
          }
          Item {
            width: parent.width
            height: 38
            Kit.SgTextField {
              id: minutesField
              width: 104
              mono: true
              maximumLength: 4
              validator: RegularExpressionValidator { regularExpression: /[0-9]{0,4}/ }
              error: root.minutesError
              onTextEdited: root.minutesError = ""
              onAccepted: root.submit()
              Text {
                text: "min"
                textFormat: Text.PlainText
                color: Kit.SgTheme.faint
                font.family: Kit.SgTheme.font
                font.pixelSize: 12
              }
              Keys.onEscapePressed: root.dismiss()
              Keys.onUpPressed: { minutesField.text = String(Math.min(9999, root.minutesValue + 1)); root.minutesError = "" }
              Keys.onDownPressed: { minutesField.text = String(Math.max(1, root.minutesValue - 1)); root.minutesError = "" }
            }
            Row {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: 6
              Repeater {
                model: root.quick
                Rectangle {
                  id: chip
                  required property int modelData
                  readonly property bool on: root.minutesValue === modelData
                  width: 44; height: 28; radius: 9
                  color: on ? Kit.SgTheme.ctlFill : chipMouse.containsMouse ? Kit.SgTheme.ctlHoverFill : Kit.SgTheme.ghostHover
                  border.width: on ? 1 : 0
                  border.color: Kit.SgTheme.ctlBorder
                  Kit.SolidEdge { force: true; shown: chip.on; edgeColor: "transparent"; rimColor: Kit.SgTheme.ctlTop }
                  Text {
                    anchors.centerIn: parent
                    text: chip.modelData
                    textFormat: Text.PlainText
                    color: chip.on ? Kit.SgTheme.text : Kit.SgTheme.muted
                    font.family: Kit.SgTheme.mono
                    font.pixelSize: 12
                  }
                  MouseArea {
                    id: chipMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      minutesField.text = String(chip.modelData)
                      root.minutesError = ""
                      messageField.focusField()
                    }
                  }
                }
              }
            }
          }
          // The field's own error line sits under it (in the column).
          Item { width: 1; height: root.minutesError !== "" ? 14 : 0 }
        }

        Column {
          width: parent.width
          spacing: 8
          Text {
            text: PebbleText.t("Message")
            textFormat: Text.PlainText
            color: Kit.SgTheme.faint
            font.family: Kit.SgTheme.font
            font.pixelSize: 12
            font.weight: Font.Medium
          }
          Kit.SgTextField {
            id: messageField
            width: parent.width
            placeholderText: PebbleText.t("Optional")
            maximumLength: 200
            onAccepted: root.submit()
            Keys.onEscapePressed: root.dismiss()
          }
        }

        Item {
          width: parent.width
          height: 34
          Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.minutesValue > 0 ? PebbleText.t("Fires at ") + root.fireTime(root.minutesValue) : PebbleText.t("Type the minutes")
            textFormat: Text.PlainText
            color: Kit.SgTheme.faint
            font.family: Kit.SgTheme.font
            font.pixelSize: 12
          }
          Row {
            anchors.right: parent.right
            spacing: 8
            Kit.SgButton { text: PebbleText.t("Cancel"); onClicked: root.dismiss() }
            Kit.SgButton { kind: "primary"; text: PebbleText.t("Set reminder"); enabled: root.minutesValue > 0; onClicked: root.submit() }
          }
        }
      }
    }

    // ---- Reminders (P10, right)
    Kit.SgOverlaySurface {
      id: listCard
      visible: root.view === "list"
      focus: root.view === "list"
      width: 380
      height: listCol.implicitHeight + 40
      x: Math.round((panel.width - width) / 2)
      y: Math.round(panel.height * 0.125)
      radius: Kit.SgTheme.radiusDialog
      MouseArea { anchors.fill: parent }

      Keys.onEscapePressed: root.dismiss()
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_N) { root.showView("new"); event.accepted = true }
      }

      Column {
        id: listCol
        x: 20; y: 20
        width: parent.width - 40
        spacing: 14

        Item {
          width: parent.width
          height: 22
          Text {
            text: PebbleText.t("Reminders")
            textFormat: Text.PlainText
            color: Kit.SgTheme.text
            font.family: Kit.SgTheme.font
            font.pixelSize: Kit.SgTheme.pebble ? 20 : 17
            font.weight: Kit.SgTheme.pebble ? Font.Light : Font.Medium
            font.letterSpacing: -0.17
          }
          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.reminders.length + (root.reminders.length === 1 ? PebbleText.t("reminder.active", " active") : PebbleText.t(" active"))
            textFormat: Text.PlainText
            color: Kit.SgTheme.faint
            font.family: Kit.SgTheme.mono
            font.pixelSize: 12
          }
        }

        Rectangle {
          width: parent.width
          height: root.reminders.length === 0 ? 72 : root.reminders.length * 48 + (root.reminders.length - 1)
          radius: Kit.SgTheme.radiusPane
          color: Kit.SgTheme.group
          border.width: 1
          border.color: Kit.SgTheme.groupBorder

          Text {
            visible: root.reminders.length === 0
            anchors.centerIn: parent
            text: PebbleText.t("Nothing coming up")
            textFormat: Text.PlainText
            color: Kit.SgTheme.muted
            font.family: Kit.SgTheme.font
            font.pixelSize: 13
          }

          Column {
            width: parent.width
            Repeater {
              model: root.reminders
              Item {
                id: rrow
                required property var modelData
                required property int index
                width: parent.width
                height: 48 + (index < root.reminders.length - 1 ? 1 : 0)
                readonly property bool hot: rowMouse.containsMouse || xMouse.containsMouse

                Row {
                  x: 14
                  width: parent.width - 14 - 8
                  height: 48
                  spacing: 10
                  Rectangle {
                    width: 6; height: 6; radius: 3
                    anchors.verticalCenter: parent.verticalCenter
                    color: root.soon(rrow.modelData) ? Kit.SgTheme.waiting : Kit.SgTheme.idle
                  }
                  Text {
                    width: parent.width - 6 - 64 - 28 - 30
                    anchors.verticalCenter: parent.verticalCenter
                    text: rrow.modelData.message || rrow.modelData.label || ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Kit.SgTheme.textSoft
                    font.family: Kit.SgTheme.font
                    font.pixelSize: 13
                    font.weight: Font.Medium
                  }
                  Text {
                    width: 64
                    anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    text: root.remaining(rrow.modelData)
                    textFormat: Text.PlainText
                    color: root.soon(rrow.modelData) ? Kit.SgTheme.text : Kit.SgTheme.muted
                    font.family: Kit.SgTheme.mono
                    font.pixelSize: 12
                  }
                  Rectangle {
                    width: 28; height: 28; radius: 9
                    anchors.verticalCenter: parent.verticalCenter
                    color: xMouse.containsMouse ? Kit.SgTheme.ctlFill : "transparent"
                    border.width: xMouse.containsMouse ? 1 : 0
                    border.color: Kit.SgTheme.ctlBorder
                    Kit.SgIcon {
                      anchors.centerIn: parent
                      size: 14
                      name: "close"
                      color: xMouse.containsMouse ? Kit.SgTheme.text : Kit.SgTheme.muted
                    }
                    MouseArea {
                      id: xMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: root.removeOne(rrow.modelData)
                    }
                    Kit.SgTooltip { text: PebbleText.t("Remove"); visible: xMouse.containsMouse }
                  }
                }
                MouseArea { id: rowMouse; anchors.fill: parent; hoverEnabled: true; z: -1 }
                Rectangle {
                  visible: rrow.index < root.reminders.length - 1
                  y: 48
                  width: parent.width
                  height: 1
                  color: Kit.SgTheme.groupDivider
                }
              }
            }
          }
        }

        Item {
          width: parent.width
          height: 28
          Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.reminders.length > 0
            text: PebbleText.t("Orange is under 5 minutes")
            textFormat: Text.PlainText
            color: Kit.SgTheme.faint
            font.family: Kit.SgTheme.font
            font.pixelSize: 12
          }
          Row {
            anchors.right: parent.right
            spacing: 8
            Kit.SgButton { kind: "ghost"; small: true; text: PebbleText.t("Clear all"); visible: root.reminders.length > 0; onClicked: root.clearAll() }
            Kit.SgButton { small: true; icon: "plus"; text: PebbleText.t("New"); onClicked: root.showView("new") }
          }
        }
      }
    }
  }
}
