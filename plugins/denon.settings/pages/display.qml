// settings-page
// title: Display
// icon: monitor
// group: Machine
// order: 10
// subtitle: Brightness, night light and connected displays.
// keywords: brightness, night light, warmth, temperature, monitor, screens, resolution, refresh, scale, layout, arrangement
import "../../denon.bar/i18n"
import QtQuick
import Quickshell
import Quickshell.Io
import "../../denon.bar/panels" as Kit
import ".." as Settings

Column {
  id: page
  property var host: null
  spacing: 28
  readonly property var monitor: Kit.PanelMotion.bar && typeof Kit.PanelMotion.bar.findPanelWidget === "function"
      ? Kit.PanelMotion.bar.findPanelWidget("denon.monitor") : null
  readonly property int brightness: monitor && monitor.brightnessAvailable ? monitor.brightnessPercent : -1
  readonly property bool nightOn: !!monitor && monitor.nightLightOn
  readonly property int nightTemp: monitor ? monitor.nightLightTemp : 0
  readonly property int warmth: nightOn ? Math.max(2500, Math.min(5900, nightTemp)) : 4000
  property var monitors: []
  property string selected: ""
  property string error: ""
  readonly property var chosen: {
    return monitors.find(function(m) { return m.name === selected })
      || monitors.find(function(m) { return m.focused }) || monitors[0] || null
  }

  function label(m) { return m ? (/^(eDP|LVDS|DSI)-/.test(m.name) ? PebbleText.t("Built-in") : m.name) : "" }
  function refresh() {
    if (monitor) monitor.refresh()
    if (!monProc.running) monProc.running = true
  }
  function setWarmth(k) {
    if (!nightOn || runner.running || !isFinite(k)) return
    runner.command = ["hyprctl", "hyprsunset", "temperature", String(Math.max(2500, Math.min(5900, Math.round(k))))]
    runner.running = true
  }
  Process {
    id: runner
    stdout: StdioCollector {}
    stderr: StdioCollector {}
    onExited: (code) => {
      page.error = code ? PebbleText.t("Could not set the night light temperature.") : ""
      if (page.monitor) page.monitor.refresh()
    }
  }
  Process {
    id: monProc
    command: ["hyprctl", "monitors", "-j"]
    stderr: StdioCollector {}
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          page.monitors = JSON.parse(text).filter(function(m) { return m.width > 0 && m.height > 0 }).map(function(m) {
            var rotated = (m.transform || 0) % 2 === 1
            return { name: m.name, focused: !!m.focused, x: m.x, y: m.y, scale: m.scale || 1,
                     width: rotated ? m.height : m.width, height: rotated ? m.width : m.height,
                     refresh: Math.round(m.refreshRate) }
          })
        } catch (e) { page.monitors = [] }
      }
    }
  }
  Component.onCompleted: refresh()

  Settings.PageHeader {
    title: PebbleText.t("Display")
    subtitle: PebbleText.t("Adjust the focused screen and inspect your layout.")
  }

  Kit.SgGroup {
    visible: !!page.monitor
    width: parent.width
    Item {
      property bool divider: false
      enabled: page.brightness >= 0
      width: parent.width
      height: 48
      Text {
        x: 16
        anchors.verticalCenter: parent.verticalCenter
        text: PebbleText.t("Brightness")
        color: parent.enabled ? Kit.SgTheme.text : Kit.SgTheme.disabled
        font.family: Kit.SgTheme.font
        font.pixelSize: 13
        font.weight: Font.Medium
      }
      Kit.SgSlider {
        id: brightSlider
        x: 152
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - 152 - 16 - 48 - 16
        height: 18
        showValue: false
        from: 1; to: 100; stepSize: 1
        Binding on value { value: Math.max(1, page.brightness); when: !brightSlider.dragging; restoreMode: Binding.RestoreNone }
        onMoved: (v) => { if (page.monitor && page.brightness >= 0) page.monitor.previewBrightness(v) }
      }
      Text {
        anchors.right: parent.right
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        width: 48
        horizontalAlignment: Text.AlignRight
        text: page.brightness >= 0 ? Math.round(brightSlider.value) + "%" : PebbleText.t("N/A")
        color: Kit.SgTheme.muted
        font.family: Kit.SgTheme.mono
        font.pixelSize: 12
      }
      Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Kit.SgTheme.groupDivider; visible: parent.divider }
    }
    Kit.SgGroupRow {
      title: PebbleText.t("Night light")
      subtitle: page.nightOn ? PebbleText.t("Warms the screen · on at ") + page.nightTemp + " K" : PebbleText.t("Warms the screen to 4000 K when on")
      Kit.SgSwitch {
        checked: page.nightOn
        autoToggle: false
        enabled: !runner.running
        onToggled: if (page.monitor) page.monitor.toggleNightLight()
      }
    }
    Item {
      property bool divider: false
      width: parent.width
      height: 48
      enabled: page.nightOn
      Column {
        x: 16
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        Text { text: PebbleText.t("Warmth"); color: parent.parent.enabled ? Kit.SgTheme.text : Kit.SgTheme.disabled; font.family: Kit.SgTheme.font; font.pixelSize: 13; font.weight: Font.Medium }
      }
      Text {
        x: 84
        anchors.verticalCenter: parent.verticalCenter
        text: page.nightOn ? PebbleText.t("Until night light is turned off") : PebbleText.t("While night light is on")
        color: Kit.SgTheme.faint
        font.family: Kit.SgTheme.font
        font.pixelSize: 12
      }
      Kit.SgSlider {
        id: warmSlider
        anchors.right: warmText.left
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        width: 180
        height: 18
        showValue: false
        // The slider runs from 5900 K down to 2500 K.
        from: 0; to: 34; stepSize: 1
        Binding on value { value: (5900 - page.warmth) / 100; when: !warmSlider.dragging && !warmSettle.running; restoreMode: Binding.RestoreNone }
        property real live: value
        onMoved: (v) => { live = v; if (!dragging) warmSettle.restart() }
        onDraggingChanged: if (dragging) { warmSettle.stop(); live = value } else page.setWarmth(5900 - Math.round(live) * 100)
      }
      Timer { id: warmSettle; interval: 450; onTriggered: page.setWarmth(5900 - Math.round(warmSlider.live) * 100) }
      Text {
        id: warmText
        anchors.right: parent.right
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        width: 48
        horizontalAlignment: Text.AlignRight
        text: (5900 - Math.round(warmSlider.value) * 100) + " K"
        color: parent.enabled ? Kit.SgTheme.muted : Kit.SgTheme.disabled
        font.family: Kit.SgTheme.mono
        font.pixelSize: 12
      }
      Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Kit.SgTheme.groupDivider; visible: parent.divider }
    }
  }

  Item {
    width: parent.width
    height: 32
    Kit.SgSectionHeader { text: PebbleText.t("Screen layout"); anchors.verticalCenter: parent.verticalCenter }
    Kit.SgButton {
      anchors.right: parent.right
      icon: "refresh"
      text: PebbleText.t("Refresh")
      small: true
      enabled: !monProc.running
      onClicked: page.refresh()
    }
  }
  Kit.SgCard {
    width: parent.width
    kind: "group"
    padding: 12
    Column {
      width: parent.width
      spacing: 12
        // The screens at their real positions, scaled to fit.
        Rectangle {
          id: map
          width: parent.width
          height: 110
          radius: Kit.SgTheme.radius
          color: Kit.SgTheme.page
          border.width: 1
          border.color: Kit.SgTheme.wellRing
          readonly property var shown: page.monitors
          readonly property var box: {
            var x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9
            for (var i = 0; i < shown.length; i++) {
              var m = shown[i], s = m.scale || 1
              x0 = Math.min(x0, m.x); y0 = Math.min(y0, m.y)
              x1 = Math.max(x1, m.x + m.width / s); y1 = Math.max(y1, m.y + m.height / s)
            }
            if (!shown.length) return { x: 0, y: 0, w: 1, h: 1, k: 1 }
            var w = x1 - x0, h = y1 - y0
            return { x: x0, y: y0, w: w, h: h, k: Math.min((width - 40) / w, (height - 24) / h, 0.1) }
          }
          Repeater {
            model: map.shown
            Rectangle {
              required property var modelData
              required property int index
              readonly property real s: modelData.scale || 1
              readonly property bool picked: page.chosen && page.chosen.name === modelData.name
              x: (map.width - map.box.w * map.box.k) / 2 + (modelData.x - map.box.x) * map.box.k
              y: (map.height - map.box.h * map.box.k) / 2 + (modelData.y - map.box.y) * map.box.k
              width: modelData.width / s * map.box.k
              height: modelData.height / s * map.box.k
              radius: 7
              color: picked ? Kit.SgTheme.ctlFill : Kit.SgTheme.pane
              border.width: 1
              border.color: picked ? Kit.SgTheme.focus : Kit.SgTheme.wellRing
              Text {
                x: 8; y: 6
                width: parent.width - 16
                elide: Text.ElideRight
                text: page.label(modelData)
                textFormat: Text.PlainText
                color: Kit.SgTheme.text
                font.family: Kit.SgTheme.font
                font.pixelSize: 12
                font.weight: Font.Medium
              }
              Text {
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 6
                text: String(index + 1)
                color: Kit.SgTheme.faint
                font.family: Kit.SgTheme.mono
                font.pixelSize: 11
              }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: page.selected = modelData.name
              }
            }
          }
        }
      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: page.chosen ? page.label(page.chosen) + "  ·  " + page.chosen.width + " × " + page.chosen.height
          + "  ·  " + page.chosen.refresh + " Hz  ·  " + Math.round(page.chosen.scale * 100) + "%" : PebbleText.t("No active displays found")
        textFormat: Text.PlainText
        color: Kit.SgTheme.muted
        font.family: Kit.SgTheme.font
        font.pixelSize: 13
      }
    }
  }
  Text {
    visible: page.error !== ""
    text: page.error
    color: Kit.SgTheme.error
    font.family: Kit.SgTheme.font
    font.pixelSize: 13
  }
}
