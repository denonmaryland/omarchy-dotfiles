// settings-page
// title: Motion
// icon: refresh
// group: Look
// order: 50
// subtitle: How windows and workspaces move. Springs start from rest and settle.
// keywords: animation, animations, spring, springs, bounce, duration, preset, glide, snappy, lively, reduced, focus fade, workspace slide, swipe, swipes, trackpad, gestures, fingers, power saver, tricky tiles
import "../../denon.bar/i18n"
import QtQuick
import Quickshell
import Quickshell.Io
import "../../denon.bar/panels" as Kit
import ".." as Settings

// Only load the optional Tricky Tiles component when its helper and spring
// library are both available beside the installed settings plugin.
Column {
  id: page
  property var host: null
  spacing: 28

  readonly property string pluginDir: Quickshell.env("HOME") + "/.config/omarchy/plugins/io.github.denonmaryland.tricky-tiles"
  property int helperFound: -1
  property int springFound: -1
  readonly property int found: Math.min(helperFound, springFound)

  FileView {
    path: page.pluginDir + "/helpers/control.py"
    printErrors: false
    blockLoading: true
    onLoaded: page.helperFound = 1
    onLoadFailed: page.helperFound = 0
  }

  FileView {
    path: page.pluginDir + "/lib/spring.js"
    printErrors: false
    blockLoading: true
    onLoaded: page.springFound = 1
    onLoadFailed: page.springFound = 0
  }

  Loader {
    id: body
    width: parent.width
    active: page.found === 1
    source: "motion-body.qml"
    onLoaded: item.host = page.host
  }
  Binding { target: body.item; property: "host"; value: page.host; when: body.item !== null }

  Column {
    visible: page.found === 0 || body.status === Loader.Error
    width: parent.width
    spacing: 28
    Settings.PageHeader { title: PebbleText.t("Motion"); subtitle: PebbleText.t("How windows and workspaces move. Springs start from rest and settle.") }
    Kit.SgGroup {
      width: parent.width
      Kit.SgGroupRow {
        title: PebbleText.t("Tricky Tiles is not installed")
        subtitle: PebbleText.t("Motion and swipes come from the Tricky Tiles plugin. Install it from the Omarchy plugin list, then open this page again.")
      }
    }
  }
}
