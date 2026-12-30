// settings-page
// title: Quick controls
// icon: settings
// group: Machine
// order: 5
// subtitle: Sound, brightness, connections and power.
// keywords: quick controls, sound, audio, volume, mute, speakers, microphone, mixer, brightness, screen, display, connections, network, wifi, wi-fi, wi‑fi, ethernet, bluetooth, devices, battery, power, profile, system, processor, cpu, memory, ram, traffic
import "../../denon.bar/i18n"
import QtQuick
import Quickshell
import Quickshell.Io
import "../../denon.bar/panels" as Kit
import ".." as Settings

Column {
  id: page
  property var host: null
  spacing: 26

  // Use the rail's own controls. They already select the physical output
  // behind virtual audio sinks and coalesce brightness writes. No device
  // lists, scans, status commands or timers are started by this page.
  function panel(id) {
    var bar = Kit.PanelMotion.bar
    return bar && typeof bar.findPanelWidget === "function" ? bar.findPanelWidget(id) : null
  }
  readonly property var audio: panel("denon.audio")
  readonly property var display: panel("denon.monitor")
  readonly property var network: panel("denon.network")
  readonly property var bluetooth: panel("denon.bluetooth")
  readonly property var power: panel("denon.power")
  readonly property bool hasVolume: !!audio && !!audio.hasOutput && isFinite(audio.outputVolume)
      && typeof audio.setOutputVolume === "function"
  readonly property bool hasLight: !!display && !!display.brightnessAvailable && isFinite(display.brightnessPercent)
      && typeof display.previewBrightness === "function"
  readonly property bool noBattery: !!power && power.batteryPresent === false
  property string error: ""

  // Leave Settings open if the drawer isn't installed. Do not relay IPC
  // output to a visible error or log, even if a third-party bar owns it.
  function drawer(target, method) {
    if (launch.running) return
    error = ""
    launch.command = ["omarchy-shell", target, method || "open"]
    if (typeof Kit.PanelMotion.expectControls === "function") Kit.PanelMotion.expectControls(target)
    launch.running = true
  }
  Process {
    id: launch
    stdout: StdioCollector {}
    stderr: StdioCollector {}
    onExited: (code) => {
      if (code === 0 && page.host) page.host.close()
      else page.error = PebbleText.t("This drawer is unavailable in the current bar.")
    }
  }

  Settings.PageHeader {
    title: PebbleText.t("Quick controls")
    subtitle: PebbleText.t("Sound, brightness, connections and power.")
  }

  Kit.SgGroup {
    visible: PebbleText.canSwitch
    width: parent.width
    Kit.SgGroupRow {
      title: PebbleText.t("Language")
      subtitle: PebbleText.t("Desktop and new apps")
      Kit.SgSegmented {
        model: ["Italiano", "English"]
        autoSelect: false
        currentIndex: ["it", "en"].indexOf(PebbleText.language)
        segmentWidth: 86
        onActivated: (i) => {
          if (i !== 0 && i !== 1) return
          // The language command restarts the shell. Its process must outlive the panel.
          Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/pebble-language", i === 0 ? "it" : "en"])
        }
      }
    }
  }

  // The slider only emits moved for pointer or keyboard input. A new
  // reading, including one from another app, can never cause a write.
  component Level: Item {
    id: level
    required property string title
    required property string icon
    required property string action
    required property bool adjustable
    required property real reading
    property int minimum: 0
    property bool muted: false
    property string tool: ""
    property string toolLabel: ""
    signal adjust(real amount)
    signal toolClicked()
    signal openDrawer()

    Kit.SgCard {
      // Size from the slot, since the slider itself follows the available width.
      implicitWidth: level.width
      implicitHeight: level.height
      visible: level.adjustable
      anchors.fill: parent
      padding: 18
      Item {
        width: parent.width
        height: 28
        Kit.SgIcon {
          id: symbol
          anchors.verticalCenter: parent.verticalCenter
          name: level.icon
          size: 18
          color: Kit.SgTheme.ink
        }
        Text {
          anchors.left: symbol.right
          anchors.leftMargin: 10
          anchors.verticalCenter: parent.verticalCenter
          text: level.title
          color: Kit.SgTheme.text
          font.family: Kit.SgTheme.font
          font.pixelSize: 15
          font.weight: Font.Medium
        }
        Kit.SgButton {
          visible: level.tool !== ""
          anchors.right: parent.right
          icon: level.tool
          small: true
          kind: "ghost"
          tooltip: level.toolLabel
          Accessible.name: level.toolLabel
          onClicked: level.toolClicked()
        }
      }
      Text {
        y: 34
        text: Math.round(slide.dragging ? slide.value : level.reading) + "%"
        color: level.muted ? Kit.SgTheme.muted : Kit.SgTheme.text
        font.family: Kit.SgTheme.font
        font.pixelSize: 34
        font.weight: Kit.SgTheme.pebble ? Font.ExtraLight : Font.Medium
        font.letterSpacing: -0.8
      }
      Kit.SgButton {
        y: 42
        anchors.right: parent.right
        text: level.action
        small: true
        onClicked: level.openDrawer()
      }
      Kit.SgSlider {
        id: slide
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width - 18
        from: level.minimum
        to: 100
        stepSize: 1
        showValue: false
        Accessible.role: Accessible.Slider
        Accessible.name: level.title
        Binding on value { value: level.reading; when: !slide.dragging; restoreMode: Binding.RestoreNone }
        onMoved: (v) => { if (level.adjustable) level.adjust(v) }
      }
    }
    Kit.SgButton {
      visible: !level.adjustable
      anchors.centerIn: parent
      width: parent.width
      icon: level.icon
      text: level.action
      onClicked: level.openDrawer()
    }
  }

  Row {
    width: parent.width
    spacing: 14
    height: page.hasVolume || page.hasLight ? 146 : 34
    Level {
      width: (parent.width - parent.spacing) / 2
      height: parent.height
      title: muted ? PebbleText.t("Sound muted") : PebbleText.t("Sound")
      icon: muted ? "mute" : "sound"
      action: PebbleText.t("Sound mixer")
      adjustable: page.hasVolume
      reading: adjustable ? page.audio.outputVolume * 100 : 0
      muted: adjustable && !!page.audio.outputMuted
      tool: adjustable && typeof page.audio.toggleOutputMute === "function" ? (muted ? "sound" : "mute") : ""
      toolLabel: muted ? PebbleText.t("Unmute output") : PebbleText.t("Mute output")
      onToolClicked: if (page.hasVolume) page.audio.toggleOutputMute()
      onAdjust: (amount) => { if (page.hasVolume) page.audio.setOutputVolume(amount / 100) }
      onOpenDrawer: page.drawer("omarchy.audio")
    }
    Level {
      width: (parent.width - parent.spacing) / 2
      height: parent.height
      title: PebbleText.t("Brightness")
      icon: "sun"
      action: PebbleText.t("Display controls")
      adjustable: page.hasLight
      minimum: 1
      reading: adjustable ? page.display.brightnessPercent : 0
      tool: adjustable && typeof page.display.refresh === "function" ? "refresh" : ""
      toolLabel: PebbleText.t("Refresh brightness")
      onToolClicked: if (page.hasLight) page.display.refresh()
      onAdjust: (amount) => { if (page.hasLight) page.display.previewBrightness(amount) }
      onOpenDrawer: page.drawer("omarchy.monitor")
    }
  }

  component DrawerLink: Kit.SgListRow {
    width: parent.width
    height: 52
    chevron: true
    hoverLook: activeFocus
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.description: value
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()
    Keys.onSpacePressed: clicked()
  }

  Column {
    width: parent.width
    spacing: 10
    Kit.SgSectionHeader { width: parent.width; text: PebbleText.t("Connections") }
    Kit.SgGroup {
      width: parent.width
      DrawerLink {
        icon: "wifi"
        label: PebbleText.t("Network")
        value: !page.network ? PebbleText.t("Wi-Fi and Ethernet") : page.network.kind === "wifi" ? PebbleText.t("Wi-Fi connected")
             : page.network.kind === "ethernet" ? PebbleText.t("Ethernet connected") : PebbleText.t("Disconnected")
        onClicked: page.drawer("omarchy.network")
      }
      Kit.SgSeparator { kind: "row" }
      DrawerLink {
        icon: "bluetooth"
        label: "Bluetooth"
        value: !page.bluetooth ? PebbleText.t("Pair devices") : !page.bluetooth.adapter ? PebbleText.t("No adapter")
             : page.bluetooth.adapter.enabled ? PebbleText.t("On") : PebbleText.t("Off")
        onClicked: page.drawer("omarchy.bluetooth")
      }
    }
  }

  Column {
    width: parent.width
    spacing: 10
    Kit.SgSectionHeader { width: parent.width; text: page.noBattery ? PebbleText.t("System") : PebbleText.t("Power and system") }
    Kit.SgGroup {
      width: parent.width
      DrawerLink {
        visible: !page.noBattery
        icon: "battery"
        label: PebbleText.t("Battery")
        value: page.power && page.power.batteryPresent
             ? Math.round(page.power.batteryFraction * 100) + "% · " + (page.power.chargingNow ? PebbleText.t("Charging") : page.power.pluggedIn ? PebbleText.t("Plugged in") : PebbleText.t("On battery"))
             : PebbleText.t("Power profiles")
        onClicked: page.drawer("omarchy.power", "battery")
      }
      Kit.SgSeparator { visible: !page.noBattery; kind: "row" }
      DrawerLink {
        visible: !page.noBattery
        icon: "monitor"
        label: PebbleText.t("System activity")
        value: PebbleText.t("Processor, memory and traffic")
        onClicked: page.drawer("omarchy.power", "system")
      }
      Kit.SgSeparator { visible: !page.noBattery; kind: "row" }
      DrawerLink {
        icon: "info"
        label: PebbleText.t("About")
        value: PebbleText.t("Hardware and updates")
        onClicked: if (page.host) page.host.open("about")
      }
    }
  }

  Text {
    visible: page.error !== ""
    width: parent.width
    text: page.error
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: Kit.SgTheme.error
    font.family: Kit.SgTheme.font
    font.pixelSize: 13
  }
}
