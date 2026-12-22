import "../denon.bar/i18n"
import "../denon.bar/panels" as Geometry
import "../denon.bar/panels" as Motion
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model
import "QrModel.js" as QrModel
import "../denon.bar/panels" as Kit

Panel {
  id: root
  // Glass surfaces: calm sentence-case taglines instead of tracked capitals.
  function glassSentence(v) { var t = String(v || ""); return t.length ? t.charAt(0).toUpperCase() + t.slice(1).toLowerCase() : t }

  moduleName: "omarchy.network"
  ipcTarget: "omarchy.network"
  // manageIpc: false so this panel can own the single IpcHandler the target
  // permits — needed for the toggleNetwork method below.
  manageIpc: false

  // Centralized close so callers can't forget to drop the passphrase prompt.
  function close() {
    root.controller.hide()
    cancelPasswordPrompt()
    closeQr()
  }

  function cancelPasswordPrompt() {
    passwordSsid = ""
    passwordText = ""
    identityText = ""
  }

  // ---------- Solid Glass card (Package 4): Share with QR sub-view ----------
  // The code is made by omarchy-network-qr when the sub-view opens and dropped
  // when it closes. The password only enters shell memory when revealed with
  // the eye; Copy pipes it from omarchy-network-password to the clipboard.
  property bool qrOpen: false
  property var qrRows: []
  property int qrSize: 0
  property bool qrLoading: false
  property string qrError: ""
  property string qrIface: ""
  property string qrSsid: ""
  property string qrSecurity: ""
  readonly property bool qrSecured: qrSecurity !== "" && qrSecurity !== "nopass"
  property string qrPassword: ""
  property bool qrPasswordVisible: false
  property string qrPasswordError: ""
  property bool qrCopied: false
  readonly property string lockPath: "M7,11h10a2,2 0 0 1 2,2v5a2,2 0 0 1 -2,2h-10a2,2 0 0 1 -2,-2v-5a2,2 0 0 1 2,-2zM8 11V8a4 4 0 0 1 8 0v3"
  readonly property string qrPath: "M5,4h4a1,1 0 0 1 1,1v4a1,1 0 0 1 -1,1h-4a1,1 0 0 1 -1,-1v-4a1,1 0 0 1 1,-1zM15,4h4a1,1 0 0 1 1,1v4a1,1 0 0 1 -1,1h-4a1,1 0 0 1 -1,-1v-4a1,1 0 0 1 1,-1zM5,14h4a1,1 0 0 1 1,1v4a1,1 0 0 1 -1,1h-4a1,1 0 0 1 -1,-1v-4a1,1 0 0 1 1,-1zM14 14h2.5v2.5M20 14v6h-6v-1.5"
  // "288.2 MBit/s" (Wi-Fi) or "1000" (Ethernet, Mb/s) as "288 Mbps".
  readonly property string linkRateText: {
    var raw = info.type === "ethernet" ? info.speed : info.bitrate
    var v = parseFloat(raw)
    if (!v || v <= 0) return ""
    return v >= 1000 ? (v / 1000).toFixed(v % 1000 === 0 ? 0 : 1) + " Gbps" : Math.round(v) + " Mbps"
  }
  readonly property string qrSecurityLabel: {
    var net = connectedWifiNetwork
    if (net) {
      var s = net.security
      if (s === WifiSecurityType.Sae || s === WifiSecurityType.Wpa3SuiteB192) return "WPA3"
      if (s === WifiSecurityType.Wpa2Psk) return "WPA2"
      if (s === WifiSecurityType.WpaPsk) return "WPA"
      if (s === WifiSecurityType.Owe) return "OWE"
      if (s === WifiSecurityType.Open) return PebbleText.t("network.open", "Open")
      if (s === WifiSecurityType.StaticWep || s === WifiSecurityType.DynamicWep) return "WEP"
    }
    return qrSecurity === "nopass" ? PebbleText.t("network.open", "Open") : qrSecurity
  }

  function openQr() {
    if (!opened) open()
    cancelPasswordPrompt()
    detailsOpen = false
    qrOpen = true
    qrRows = []
    qrSize = 0
    qrError = ""
    qrSsid = ""
    qrSecurity = ""
    dropQrPassword()
    qrLoading = true
    qrProc.command = info.type === "wifi" && info.iface
      ? ["omarchy-network-qr", "--meta", info.iface]
      : ["omarchy-network-qr", "--meta"]
    if (qrProc.running) qrProc.running = false
    qrProc.running = true
  }
  function closeQr() {
    qrOpen = false
    if (qrProc.running) qrProc.running = false
    qrRows = []
    qrSize = 0
    qrLoading = false
    dropQrPassword()
  }
  function dropQrPassword() {
    if (qrPwProc.running) qrPwProc.running = false
    qrPassword = ""
    qrPasswordVisible = false
    qrPasswordError = ""
    qrCopied = false
  }
  function toggleQrPassword() {
    if (qrPasswordVisible) { qrPasswordVisible = false; qrPassword = ""; return }
    if (qrPwProc.running || !qrIface) return
    qrPasswordError = ""
    qrPwProc.command = ["omarchy-network-password", qrIface]
    qrPwProc.running = true
  }
  function copyQrPassword() {
    if (!qrIface) return
    Quickshell.execDetached(["bash", "-c", "omarchy-network-password \"$1\" | tr -d '\\n' | wl-copy --sensitive", "_", qrIface])
    qrCopied = true
  }

  Process {
    id: qrProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (!root.qrOpen) return
        var parsed = QrModel.parseQrOutput(text)
        root.qrRows = parsed.matrix.rows
        root.qrSize = parsed.matrix.size
        root.qrSsid = parsed.meta.ssid
        root.qrIface = parsed.meta.iface
        root.qrSecurity = parsed.meta.security
        if (root.qrSize > 0) root.qrError = ""
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (root.qrOpen && String(text || "").trim() !== "") root.qrError = PebbleText.t("Could not make the code")
    }
    onExited: function(exitCode) {
      root.qrLoading = false
      if (root.qrOpen && (exitCode !== 0 || root.qrSize === 0) && root.qrError === "") root.qrError = PebbleText.t("Could not make the code")
    }
  }

  Process {
    id: qrPwProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (root.qrOpen) root.qrPassword = String(text || "").trim()
    }
    onExited: function(exitCode) {
      if (!root.qrOpen) { root.qrPassword = ""; return }
      if (exitCode === 0 && root.qrPassword !== "") root.qrPasswordVisible = true
      else root.qrPasswordError = PebbleText.t("Password not available")
    }
  }

  // Live connection details from `ip` / /sys / iw.
  property var info: ({})  // { iface, type, ip, prefix, gateway, speed, duplex, ssid, signal, freq, bitrate, rx_bytes, tx_bytes, router_ping_ms, internet_ping_ms }

  // Throughput tracking. Rates are computed as deltas between successive
  // `omarchy-network-status --verbose` samples (~1.5s apart via detailsPoll).
  // We hold "prev" alongside a timestamp so the first sample after open or
  // after an interface switch doesn't manufacture a spike.
  property real prevRxBytes: 0
  property real prevTxBytes: 0
  property real prevSampleTime: 0
  property string prevIface: ""
  property real downloadRate: 0  // bytes/sec
  property real uploadRate: 0    // bytes/sec
  property string pingIface: ""
  property var routerPingSamples: []
  property var internetPingSamples: []
  property real routerPingLatency: -1
  property real internetPingLatency: -1
  property int internetPingPacketLoss: 0
  readonly property int pingHistoryWindow: 24
  readonly property int pingAverageWindow: 5
  readonly property bool hasInternetPing: internetPingSamples.length > 0
  // Every stat row stays mounted whether or not there is data behind it, so a
  // sample arriving late never reflows the grid. This says whether the numbers
  // are real yet or the row should read "--".
  readonly property bool hasTransferStats: info.rx_bytes !== undefined
  property int connectionPhraseIndex: 0
  readonly property var connectionPhrases: [
    PebbleText.t("Wiring bits"),
    PebbleText.t("Handling packets"),
    PebbleText.t("Sorting frames"),
    PebbleText.t("Hauling bytes"),
    PebbleText.t("Routing crumbs"),
    PebbleText.t("Counting collisions"),
    PebbleText.t("Bending light"),
  ]
  readonly property string connectionPhrase: connectionPhrases[connectionPhraseIndex % connectionPhrases.length]
  readonly property bool networkManagerAvailable: Networking.backend === NetworkBackendType.NetworkManager
  readonly property var networkDevices: Networking.devices ? Networking.devices.values : []
  readonly property var wifiDevice: findDevice(DeviceType.Wifi)
  readonly property var wifiNetworkObjects: wifiDevice && wifiDevice.networks ? wifiDevice.networks.values : []
  readonly property var connectedWifiNetwork: findConnectedWifiNetwork()
  property var wifiNetworks: []
  // Glass surfaces (direction C): a calm list first; the connected network's
  // stats, band, DNS and actions live on a details screen behind its card.
  property bool detailsOpen: false
  readonly property var connectedNet: {
    for (var i = 0; i < wifiNetworks.length; i++) if (wifiNetworks[i] && wifiNetworks[i].connected) return wifiNetworks[i]
    return null
  }
  function listTitle(index) {
    var nets = wifiNetworks
    var net = nets[index]
    if (!net || net.connected) return ""
    for (var i = 0; i < index; i++) {
      var prev = nets[i]
      if (prev && !prev.connected && !!prev.known === !!net.known) return ""
    }
    if (Motion.PanelMotion.tide) return net.known ? PebbleText.t("Saved networks") : PebbleText.t("Nearby")
    return net.known ? PebbleText.t("SAVED NETWORKS") : PebbleText.t("NEARBY")
  }
  property bool scanning: false
  property bool wifiStationAvailable: false
  property string dnsProvider: ""
  property string pendingDnsProvider: ""
  // Wi-Fi band state from `omarchy-network-band`. `bandCurrent` is the band
  // the radio is actually on; `bandSelected` is the pinned choice ("auto" when
  // nothing is pinned), and the two differ whenever Auto is in effect.
  property string bandCurrent: ""
  property string bandSelected: "auto"
  property var bandAvailable: []
  property string pendingBand: ""

  // Per-row in-flight state. `actionSsid` flips on for the row whose action
  // is currently running so it can render "Connecting…" / "Disconnecting…" /
  // "Forgetting…". `passwordSsid` is the row currently expanded into
  // password-entry mode; we keep it open across refresh cycles so a slow scan
  // doesn't collapse the input the user is typing into. Rows must gate
  // comparisons on the matching `*Kind`/`*Reason` being non-empty so a
  // hidden-SSID row (ssid == "") doesn't collide with the "" defaults.
  property string actionSsid: ""
  property string actionKind: ""  // "connect" | "disconnect" | "forget"
  property string failureSsid: ""
  property string failureReason: ""
  property string passwordSsid: ""
  property string passwordText: ""
  property string identityText: ""

  // ConnectionFailReason values as a plain object, so Model.js helpers stay
  // pure JS and Node-testable.
  readonly property var connectionFailReasons: ({
    NoSecrets: ConnectionFailReason.NoSecrets,
    WifiAuthTimeout: ConnectionFailReason.WifiAuthTimeout,
    WifiNetworkLost: ConnectionFailReason.WifiNetworkLost,
    WifiClientDisconnected: ConnectionFailReason.WifiClientDisconnected,
    WifiClientFailed: ConnectionFailReason.WifiClientFailed
  })

  // True while any wifi action is mid-flight. Rows
  // disable themselves on this so clicks on the other rows don't silently
  // no-op against runNetworkAction's serialized guard.
  readonly property bool busy: actionKind !== ""

  // Index into `wifiNetworks` for keyboard navigation. -1 = no selection.
  property int selectedIndex: -1
  property bool wifiActionFocused: false
  property bool cursorActive: false

  // Keyboard focus zone for the panel. j/k crosses row boundaries:
  // header actions ⇄ band ⇄ DNS row ⇄ Wi-Fi networks. h/l move
  // within header actions, band pills, or DNS providers.
  property string focusSection: "dns"  // "header" | "band" | "dns" | "wifi"
  property int headerIndex: 0
  readonly property bool canDisconnect: !!connectedWifiNetwork
  readonly property bool headerHasDisconnect: false
  readonly property bool canShareWifi: info.type === "wifi" && canShareNetwork(connectedWifiNetwork)
  // The hero switch is the Wi-Fi radio, so it only exists when there is a
  // radio to switch. On a wired box it would otherwise sit there reading
  // "off" beside a perfectly live Ethernet connection.
  readonly property bool canToggleWifi: networkManagerAvailable && wifiStationAvailable
  readonly property int qrHeaderIndex: canShareWifi ? 0 : -1
  readonly property int speedHeaderIndex: canRunSpeedTest ? (canShareWifi ? 1 : 0) : -1
  readonly property int toggleHeaderIndex: canToggleWifi ? (canShareWifi ? 1 : 0) + (canRunSpeedTest ? 1 : 0) : -1
  readonly property int headerActionCount: (canShareWifi ? 1 : 0) + (canRunSpeedTest ? 1 : 0) + (canToggleWifi ? 1 : 0)
  readonly property bool qrHeaderHasCursor: cursorActive && focusSection === "header" && headerIndex === qrHeaderIndex
  readonly property bool speedHeaderHasCursor: cursorActive && focusSection === "header" && headerIndex === speedHeaderIndex
  readonly property bool toggleHeaderHasCursor: cursorActive && focusSection === "header" && headerIndex === toggleHeaderIndex
  readonly property string toggleHint: Networking.wifiEnabled ? PebbleText.t("Turn Wi-Fi off") : PebbleText.t("Turn Wi-Fi on")
  readonly property var dnsProviders: ["DHCP", "Cloudflare", "Google", "Custom"]
  property int dnsIndex: 0
  // ["2.4", "5", ...], or empty when there is nothing to choose between.
  // Wi-Fi only: on Ethernet the band of a secondary radio is not what the
  // panel is describing.
  // `bandBusy` keeps the section mounted across the reconnect a band change
  // causes: `kind` stops being "wifi" for a second or two in the middle of it,
  // and without this the whole segment would vanish and rebuild itself.
  // Worth showing when there is a real choice, or when a pin is in force even
  // though only one band answers right now -- otherwise the Automatic switch
  // vanishes and the pin becomes unclearable from the panel.
  readonly property bool canSelectBand: (kind === "wifi" || bandBusy)
    && (bandAvailable.length > 1 || bandPinned)
  // While a change is in flight, show the state that was asked for rather than
  // the one still in force, so the row answers the click immediately instead of
  // after the reconnect. actionProc puts it back if the change failed.
  readonly property string bandEffective: pendingBand !== "" ? pendingBand : bandSelected
  readonly property bool bandPinned: bandEffective !== "auto"
  // Under Automatic there is nothing to pick, so the pills collapse away and
  // the header states the live band instead.
  readonly property bool bandPillsVisible: canSelectBand && bandPinned
  readonly property string bandSectionTitle: Model.bandSectionTitle(bandEffective, bandCurrent, PebbleText.t)
  readonly property bool bandBusy: pendingBand !== ""
  // The speed test needs an interface to test, so its hero action only
  // appears once there is one.
  readonly property bool canRunSpeedTest: !!info.iface
  property int bandIndex: 0
  // The band section has up to two cursor rows: the Automatic switch on the
  // header line, then the pills. Same shape as wifiActionFocused.
  property bool bandAutoFocused: true

  onHeaderActionCountChanged: clampHeaderIndex()

  // Availability shifts as scans land, so the option list can shrink out from
  // under the cursor. Clamp the index and evacuate the section before it
  // disappears, or the panel is left highlighting nothing.
  onBandAvailableChanged: {
    if (bandIndex > bandAvailable.length - 1) bandIndex = Math.max(0, bandAvailable.length - 1)
  }

  onCanSelectBandChanged: {
    if (!canSelectBand && focusSection === "band") {
      focusSection = "dns"
      bandAutoFocused = true
    }
  }

  // Collapsing the pills out from under the cursor would leave it pointing at
  // nothing, so send it up to the switch that is still on screen.
  onBandPillsVisibleChanged: {
    if (!bandPillsVisible) bandAutoFocused = true
  }

  function clampHeaderIndex() {
    var max = Math.max(0, headerActionCount - 1)
    if (headerIndex > max) headerIndex = max
    if (headerIndex < 0) headerIndex = 0
  }

  function selectHeaderByDelta(delta) {
    headerIndex = Math.max(0, Math.min(headerActionCount - 1, headerIndex + delta))
  }

  function toggleNetwork() {
    if (!networkManagerAvailable) return
    Networking.wifiEnabled = !Networking.wifiEnabled
    Qt.callLater(function() { root.refresh(true) })
  }

  IpcHandler {
    target: "omarchy.network"

    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
    function toggleNetwork() { root.toggleNetwork() }
    // Compat routes for configs that summon the centered cards through the
    // network target; both cards are their own plugins now.
    function showQr() { root.openQr() }
    function speedTest() { root.summonSpeedTest() }
    function details() { root.open(); root.detailsOpen = !root.detailsOpen }
  }

  function activateHeader() {
    if (headerIndex === qrHeaderIndex) openQr()
    else if (headerIndex === speedHeaderIndex) summonSpeedTest()
    else if (headerIndex === toggleHeaderIndex) toggleNetwork()
  }

  function setHeaderCursor(index) {
    cursorActive = true
    focusSection = "header"
    headerIndex = index
  }

  function selectDnsByDelta(delta) {
    dnsIndex = Math.max(0, Math.min(dnsProviders.length - 1, dnsIndex + delta))
  }

  function activateDns() {
    if (dnsIndex < 0 || dnsIndex >= dnsProviders.length) return
    setDns(dnsProviders[dnsIndex])
  }

  function selectBandByDelta(delta) {
    bandIndex = Math.max(0, Math.min(bandAvailable.length - 1, bandIndex + delta))
  }

  function activateBand() {
    if (bandAutoFocused) {
      toggleBandAuto()
      return
    }
    if (bandIndex < 0 || bandIndex >= bandAvailable.length) return
    setBand(bandAvailable[bandIndex])
  }

  // Switching Automatic off has to commit to something, so it pins whatever
  // band the radio already landed on -- the reading the pills are showing.
  function toggleBandAuto() {
    if (bandSelected !== "auto") {
      setBand("auto")
      return
    }
    if (bandCurrent === "") return
    setBand(bandCurrent)
  }

  // Park the cursor on the pinned band, so opening the panel highlights the
  // pill the user would expect. Under Automatic there are no pills, so the
  // cursor belongs on the switch.
  function syncBandIndex() {
    var idx = bandAvailable.indexOf(bandSelected)
    bandIndex = idx >= 0 ? idx : 0
    bandAutoFocused = !bandPillsVisible
  }

  function bandLabel(band) {
    return Model.bandLabel(band)
  }

  function bandTooltip(band) {
    return Model.bandTooltip(band, PebbleText.t)
  }

  // Single cursor model: exactly one highlighted spot across the whole
  // panel, located via `focusSection` + (`headerIndex` | `dnsIndex` |
  // `selectedIndex`). Mouse hover and keyboard nav both mutate this state
  // at the root; items never read containsMouse for visuals. See
  // CursorSurface for the shared chrome shared by rows and pills.
  readonly property color hoverFill: bar ? Style.hoverFillFor(bar.foreground, Commons.Color.accent) : "transparent"
  readonly property color selectedFill: bar ? Style.selectedFillFor(bar.foreground, Commons.Color.accent) : "transparent"

  // scannerEnabled lives on the shared WifiDevice, which has no reference
  // counting, and a bar widget is instantiated once per monitor. Tracking the
  // device this instance turned scanning on for keeps the release correct when
  // the panel closes, the device is replaced, or the widget is destroyed —
  // without a closed instance ever claiming the scanner.
  property var scannerDevice: null

  // Toggling WifiDevice.scannerEnabled is a synchronous D-Bus round trip
  // (~70-150 ms) that freezes every shell animation, so the toggle is gated to
  // quiet moments: on once the pointer settles in this card (or shortly after
  // a click/keyboard open), off a while after every panel has closed and the
  // pointer has left the bar. Fresh results come from an async nmcli rescan.
  property bool scannerWanted: false
  readonly property bool scannerSettled: scannerWanted && (!Motion.PanelMotion.hoverSession
    || (!!Motion.PanelMotion.host && Motion.PanelMotion.host.cardHovered))
  onScannerSettledChanged: if (scannerSettled) scannerStart.restart()

  function setScannerEnabled(enabled) {
    var nextDevice = opened ? wifiDevice : null
    if (scannerDevice && scannerDevice !== nextDevice && nextDevice) scannerStop.stopNow()
    if (!nextDevice) { scannerWanted = false; scannerStart.stop(); if (scannerDevice) scannerStop.restart(); return }
    scannerWanted = true
    // enabled=false while open is refresh(true) forcing a fresh scan.
    if (!enabled && scannerDevice && !rescanProc.running) rescanProc.running = true
    if (scannerSettled) scannerStart.restart()
  }

  Process {
    id: rescanProc
    command: ["nmcli", "device", "wifi", "rescan"]
  }

  Timer {
    id: scannerStart
    interval: 260 // let the open/switch animation finish first
    onTriggered: {
      if (!root.scannerSettled || !root.wifiDevice) return
      scannerStop.stop()
      if (root.scannerDevice === root.wifiDevice) return
      root.scannerDevice = root.wifiDevice
      root.scannerDevice.scannerEnabled = true
      scanDone.restart()
    }
  }

  Timer {
    id: scannerStop
    interval: 2500
    function stopNow() {
      stop()
      if (root.scannerDevice) root.scannerDevice.scannerEnabled = false
      root.scannerDevice = null
    }
    onTriggered: {
      if (root.scannerWanted || !root.scannerDevice) return
      // Still browsing the bar or another card is up: try again later.
      if (Motion.PanelMotion.active || (Motion.PanelMotion.bar && Motion.PanelMotion.bar.barHovered)) { restart(); return }
      stopNow()
    }
  }

  Component.onDestruction: {
    if (scannerDevice) scannerDevice.scannerEnabled = false
  }

  // KeyboardPanel primes layer-shell focus whenever the panel opens. That's
  // what makes the SUPER+CTRL+W keybind land here with navigation ready.
  onOpenedChanged: {
    if (opened) {
      refresh(true)
      selectedIndex = wifiNetworks.length > 0 ? 0 : -1
      wifiActionFocused = false
      focusSection = wifiNetworks.length > 0 ? "wifi" : "dns"
      var idx = dnsProviders.indexOf(dnsProvider)
      dnsIndex = idx >= 0 ? idx : 0
      syncBandIndex()
      cursorActive = false
    } else {
      // Drop a restart armed by this open: without it a close/reopen inside
      // the 100ms window reuses the running timer and re-enables the scanner
      // almost immediately, undoing the deferral #6605 restored.
      scanRestart.stop()
      // Reset throughput tracking so the next open doesn't compute a fake
      // rate from a sample taken minutes ago.
      prevSampleTime = 0
      downloadRate = 0
      uploadRate = 0
      pingIface = ""
      routerPingSamples = []
      internetPingSamples = []
      routerPingLatency = -1
      internetPingLatency = -1
      internetPingPacketLoss = 0
      setScannerEnabled(false)
    }
  }

  // When the passphrase prompt closes (Esc / Cancel / success) restore
  // focus to the keyCatcher so j/k/Enter resume working without a click.
  // The KeyboardPanel's focusTarget covers initial popup-open; this handles
  // the inline-editor case where focus was handed off to a child.
  onPasswordSsidChanged: {
    if (passwordSsid === "" && opened) {
      passwordText = ""
      Qt.callLater(function() { if (keyCatcher) keyCatcher.forceActiveFocus() })
    }
  }

  // Keep selectedIndex valid as scans refresh the network list.
  // If the list empties (station gone, e.g. wifi off), bounce the cursor
  // back to the DNS row so the panel doesn't end up with no cursor at all.
  onWifiNetworksChanged: {
    if (wifiNetworks.length === 0) {
      selectedIndex = -1
      wifiActionFocused = false
      if (focusSection === "wifi") focusSection = "dns"
    } else if (passwordSsid !== "") {
      var passwordIndex = wifiIndexForSsid(passwordSsid)
      if (passwordIndex >= 0) {
        selectedIndex = passwordIndex
        focusSection = "wifi"
      }
    } else if (selectedIndex >= wifiNetworks.length) {
      selectedIndex = wifiNetworks.length - 1
    } else if (selectedIndex < 0 && opened) {
      selectedIndex = 0
    }

    if (selectedIndex < 0 || selectedIndex >= wifiNetworks.length || !canForgetNetwork(wifiNetworks[selectedIndex])) {
      wifiActionFocused = false
    }
  }

  onWifiDeviceChanged: {
    setScannerEnabled(true)
    syncWifiNetworks()
  }

  onWifiNetworkObjectsChanged: syncWifiNetworks()

  function selectByDelta(delta) {
    if (wifiNetworks.length === 0) { selectedIndex = -1; return }
    if (selectedIndex < 0) selectedIndex = delta > 0 ? 0 : wifiNetworks.length - 1
    else selectedIndex = Math.max(0, Math.min(wifiNetworks.length - 1, selectedIndex + delta))
    wifiActionFocused = false
  }

  function canForgetNetwork(net) {
    return Model.canForgetNetwork(net)
  }

  function canShareNetwork(net) {
    if (!net || !net.connected) return false
    return net.security !== WifiSecurityType.Wpa2Eap && net.security !== WifiSecurityType.WpaEap
  }

  function selectWifiActionByDelta(delta) {
    if (selectedIndex < 0 || selectedIndex >= wifiNetworks.length) return
    if (!canForgetNetwork(wifiNetworks[selectedIndex])) {
      wifiActionFocused = false
      return
    }
    if (delta > 0) wifiActionFocused = true
    else if (delta < 0) wifiActionFocused = false
  }

  // Enter/Space on the highlighted row. Mirrors row-click semantics:
  // connected → disconnect, credentials-required/unknown → prompt,
  // passwordless/known → connect.
  function activateSelected() {
    if (busy || selectedIndex < 0 || selectedIndex >= wifiNetworks.length) return
    var net = wifiNetworks[selectedIndex]
    if (!net) return
    if (wifiActionFocused && canForgetNetwork(net)) { forget(net); return }
    // Only act on a row that still resolves. disconnect() falls back to
    // connectedWifiNetwork when handed null, so a row left stale by scan churn
    // would otherwise tear down whatever is connected now instead.
    if (net.connected) { disconnectRow(net.ssid); return }
    if (requiresCredentials(net.security) && !net.known) { openPasswordPrompt(net.ssid); return }
    connectDirectly(net.ssid)
  }

  // Bar pill state, derived from the native NetworkManager service so the
  // icon reflects connection changes without polling. Wired is preferred
  // when both are up, matching the default-route device.
  readonly property var wiredDevice: findDevice(DeviceType.Wired)
  readonly property string kind: {
    if (wiredDevice && wiredDevice.connected) return "ethernet"
    if (connectedWifiNetwork) return "wifi"
    return "disconnected"
  }
  readonly property int signalStrength: connectedWifiNetwork
    ? Math.round((connectedWifiNetwork.signalStrength || 0) * 100)
    : -1

  function copyToClipboard(value) {
    if (!value || !root.bar) return
    Quickshell.execDetached(["bash", "-c", "printf %s " + Util.shellQuote(value) + " | wl-copy"])
  }

  readonly property string icon: Model.connectionIcon(kind, signalStrength)

  // The share card is its own panel plugin (omarchy.wifiqr) so a replacement
  // design can take it over; summon() routes to whichever implementation is
  // enabled. The panel's own button pins the interface it is showing. The
  // IPC route forces self-detection instead: details polling stops while the
  // panel is closed, so its cached interface can be stale.
  function summonWifiQr(forceDetect) {
    controller.hide()
    cancelPasswordPrompt()
    var payload = {}
    if (!forceDetect && info.type === "wifi" && info.iface) {
      payload.iface = info.iface
      if (info.ssid) payload.ssid = info.ssid
    }
    bar.shell.summon("omarchy.wifiqr", JSON.stringify(payload))
  }

  function refresh(scanWifi) {
    if (scanWifi === undefined) scanWifi = false
    if (!detailsProc.running) detailsProc.running = true
    if (!dnsProc.running) {
      dnsProc.command = ["bash", "-c", root.dnsCommand("")]
      dnsProc.running = true
    }
    if (!bandProc.running) {
      bandProc.command = ["omarchy-network-band"]
      bandProc.running = true
    }
    // A closed panel has no nearby-network list to fill, and bare refresh()
    // reaches here from action completion, timeouts and construction.
    if (opened && wifiDevice) {
      if (scanWifi) {
        scanning = true
        setScannerEnabled(false)
        scanRestart.start()
      } else {
        setScannerEnabled(true)
      }
    }
    syncWifiNetworks()
  }

  function formatHeaderSpeed(mbps) {
    return Model.formatHeaderSpeed(mbps)
  }

  function formatHeaderFreq(mhz) {
    return Model.formatHeaderFreq(mhz)
  }

  function headerDetail() {
    return Model.headerDetail(info)
  }

  function updateDetails(raw) {
    var next = Model.parseKeyValue(raw)

    // A band change tears the link down and brings it back, and the status
    // command reports nothing at all while there is no route. Publishing that
    // would blank every stat and unmount the whole section mid-toggle, so the
    // last good sample stands until the reconnect settles. A real disconnect is
    // still reported, because nothing is in flight then.
    if (bandBusy && !next.iface) return

    info = next
    updateThroughput(next)
    updatePingLatency(next)
  }

  function updateThroughput(next) {
    var state = Model.throughputState({
      prevIface: prevIface,
      prevRxBytes: prevRxBytes,
      prevTxBytes: prevTxBytes,
      prevSampleTime: prevSampleTime,
      downloadRate: downloadRate,
      uploadRate: uploadRate
    }, next, Date.now() / 1000)

    prevIface = state.prevIface
    prevRxBytes = state.prevRxBytes
    prevTxBytes = state.prevTxBytes
    prevSampleTime = state.prevSampleTime
    downloadRate = state.downloadRate
    uploadRate = state.uploadRate
  }

  function updatePingLatency(next) {
    var state = Model.pingLatencyState({
      pingIface: pingIface,
      routerPingSamples: routerPingSamples,
      internetPingSamples: internetPingSamples
    }, next, pingHistoryWindow, pingAverageWindow)

    pingIface = state.pingIface
    routerPingSamples = state.routerPingSamples
    internetPingSamples = state.internetPingSamples
    routerPingLatency = state.routerPingLatency
    internetPingLatency = state.internetPingLatency
    internetPingPacketLoss = state.internetPingPacketLoss
  }

  function formatBytes(bytes) {
    return Model.formatBytes(bytes)
  }

  function formatRate(bytesPerSec) {
    return Model.formatRate(bytesPerSec)
  }

  function formatPingLatency(ms) {
    return PebbleText.t(Model.formatPingLatency(ms, hasInternetPing))
  }

  function formatPacketLoss(percent) {
    return Model.formatPacketLoss(percent, hasInternetPing)
  }

  // Prefer a connected device: a machine can expose several NICs of the
  // same type (e.g. an idle onboard port alongside the active adapter),
  // and the first-enumerated one may be carrierless.
  function findDevice(type) {
    var devices = networkDevices || []
    var fallback = null
    for (var i = 0; i < devices.length; i++) {
      var device = devices[i]
      if (!device || device.type !== type) continue
      if (device.connected) return device
      if (!fallback) fallback = device
    }
    return fallback
  }

  function findConnectedWifiNetwork() {
    var networks = wifiNetworkObjects || []
    for (var i = 0; i < networks.length; i++) {
      if (networks[i] && networks[i].connected) return networks[i]
    }
    return null
  }

  function syncWifiNetworks() {
    var nets = []
    var networks = wifiNetworkObjects || []

    for (var i = 0; i < networks.length; i++) {
      var network = networks[i]
      if (!network) continue
      checkActionCompletion(network)
      var row = Model.wifiRow(network)
      if (row) nets.push(row)
    }
    wifiNetworks = Model.sortWifiRows(nets)
    wifiStationAvailable = !!wifiDevice
    scanning = false
  }

  function wifiSectionTitle(index) {
    return PebbleText.t(Model.wifiSectionTitle(wifiNetworks, index))
  }

  function wifiIconFor(strength) {
    return Model.wifiIconFor(strength)
  }

  function updateDns(raw) {
    var value = String(raw || "").trim()
    dnsProvider = value || "DHCP"
  }

  function updateBand(raw) {
    var status = Model.parseBandStatus(raw)

    // Mid-reconnect there is no connected station, so the command reports
    // nothing. Publishing that would empty the option list and unmount the
    // section on every toggle -- same guard as updateDetails.
    if (bandBusy && status.available.length === 0) return

    bandCurrent = status.band
    bandSelected = status.selected
    bandAvailable = status.available
  }

  // Pinning a band reassociates, but the panel deliberately stays open: the
  // reconnect is the thing you want to watch, and the details rows above
  // report it as it happens.
  function setBand(band) {
    if (!band || actionProc.running) return

    root.pendingBand = band
    actionProc.command = ["omarchy-network-band", band]
    actionProc.running = true
  }

  // The speed test is its own panel plugin (omarchy.speedtest) so a
  // replacement design can take it over; summon() routes to whichever
  // implementation is enabled. The payload names the connection when this
  // panel knows it; the plugin looks it up itself otherwise.
  function summonSpeedTest() {
    controller.hide()
    cancelPasswordPrompt()
    var connection = ""
    if (info.type === "wifi") connection = info.ssid || "Wi-Fi"
    else if (info.type === "ethernet") connection = "Ethernet"
    bar.shell.summon("omarchy.speedtest", connection ? JSON.stringify({ connection: connection }) : "{}")
  }

  function dnsCommand(provider) {
    var command = "omarchy-dns"
    if (provider) command += " " + Util.shellQuote(provider)
    return command
  }

  function setDns(provider) {
    if (!root.bar || !provider || actionProc.running) return

    if (provider === "Custom") {
      var launcher = "omarchy-launch-floating-terminal-with-presentation"
      root.bar.run(launcher + " " + Util.shellQuote(root.dnsCommand(provider)))
      root.close()
      return
    }

    root.pendingDnsProvider = provider
    actionProc.command = ["bash", "-c", root.dnsCommand(provider)]
    actionProc.running = true
    root.close()
  }

  function requiresCredentials(security) {
    return Model.requiresCredentials(security, WifiSecurityType.Open, WifiSecurityType.Owe)
  }

  function openPasswordPrompt(ssid) {
    if (passwordSsid !== ssid) {
      passwordText = ""
      identityText = ""
    }
    passwordSsid = ssid
  }

  function networkForSsid(ssid) {
    var networks = wifiNetworkObjects || []
    for (var i = 0; i < networks.length; i++) {
      if (networks[i] && networks[i].name === ssid) return networks[i]
    }
    return null
  }

  function wifiIndexForSsid(ssid) {
    for (var i = 0; i < wifiNetworks.length; i++) {
      if (wifiNetworks[i] && wifiNetworks[i].ssid === ssid) return i
    }
    return -1
  }

  function runNetworkAction(kind, network, callback) {
    if (actionKind !== "" || !network) return
    var ssid = network.name || ""
    actionSsid = ssid
    actionKind = kind
    failureSsid = ""
    failureReason = ""
    callback(network)
    // Safety net: if onExited never fires (process death, signal handler
    // throws, etc.), clear the busy state so the row doesn't get stuck on
    // "Connecting…" / "Disconnecting…" forever.
    actionTimeout.restart()
  }

  function clearNetworkAction() {
    actionTimeout.stop()
    if (actionKind === "connect") passwordSsid = ""
    failureSsid = ""
    failureReason = ""
    actionSsid = ""
    actionKind = ""
    refresh()
  }

  function failNetworkAction(network, reason) {
    if (!network || actionKind === "" || actionSsid !== (network.name || "")) return
    actionTimeout.stop()
    failureSsid = actionSsid
    failureReason = networkFailureReason(reason, requiresCredentials(network.security))
    actionSsid = ""
    actionKind = ""
    refresh()
  }

  function networkFailureReason(reason, needsCredentials) {
    return PebbleText.t(Model.networkFailureReason(reason, needsCredentials, connectionFailReasons))
  }

  function shouldRepromptPassphrase(reason, needsCredentials) {
    return Model.shouldRepromptPassphrase(reason, needsCredentials, connectionFailReasons)
  }

  function checkActionCompletion(network) {
    if (!network || actionKind === "" || actionSsid !== (network.name || "")) return
    if (actionKind === "connect" && network.connected) clearNetworkAction()
    else if (actionKind === "disconnect" && !network.connected && !network.stateChanging) clearNetworkAction()
    else if (actionKind === "forget" && !network.known && !network.stateChanging) clearNetworkAction()
  }

  function connectDirectly(ssid) {
    runNetworkAction("connect", networkForSsid(ssid), function(network) { network.connect() })
  }

  function connectWithPassphrase(ssid, passphrase) {
    runNetworkAction("connect", networkForSsid(ssid), function(network) { network.connectWithPsk(passphrase) })
  }

  function connectEnterprise(ssid, identity, passphrase) {
    runNetworkAction("connect", networkForSsid(ssid), function(network) {
      enterpriseConnect.secret = passphrase
      enterpriseConnect.command = ["bash", "-c", Model.enterpriseConnectScript, "nmcli-eap", ssid, identity]
      enterpriseConnect.running = true
    })
  }

  // Creates and activates the 802.1X profile (see Model.enterpriseConnectScript).
  // The password goes over stdin, never argv.
  Process {
    id: enterpriseConnect
    property string secret: ""
    stdinEnabled: true
    onStarted: {
      write(secret + "\n")
      secret = ""
    }
  }

  function disconnect(network) {
    runNetworkAction("disconnect", network || connectedWifiNetwork, function(net) { net.disconnect() })
  }

  // Disconnect from a row's SSID. Rows are primitive snapshots that can outlive
  // their WifiNetwork, and disconnect()'s null fallback targets whatever is
  // connected now, so a stale row must do nothing rather than hit an unrelated
  // network. Callers that mean "drop the current connection" call disconnect().
  function disconnectRow(ssid) {
    var network = networkForSsid(ssid)
    if (network) disconnect(network)
  }

  function forget(net) {
    runNetworkAction("forget", net ? networkForSsid(net.ssid) : null, function(network) { network.forget() })
  }

  Connections { target: root; function onOpenedChanged() { if (!root.opened) { root.detailsOpen = false; root.closeQr() } } }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Component.onCompleted: refresh()

  // Pulls everything we want about the active route's interface in one shot.
  Process {
    id: detailsProc
    command: ["omarchy-network-status", "--verbose"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.updateDetails(text)
    }
  }

  Timer {
    id: scanRestart
    interval: 100
    repeat: false
    onTriggered: {
      if (root.opened && root.wifiDevice) {
        root.setScannerEnabled(true)
        scanDone.start()
      }
    }
  }

  Timer {
    id: scanDone
    interval: 1500
    repeat: false
    onTriggered: root.syncWifiNetworks()
  }

  Process {
    id: dnsProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.updateDns(text)
    }
  }

  Process {
    id: bandProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.updateBand(text)
    }
  }

  // Slower than detailsPoll on purpose: this shells out to nmcli several times,
  // and band availability only moves when a scan turns up a new BSSID.
  Timer {
    id: bandPoll
    interval: 4000
    repeat: true
    running: root.opened
    onTriggered: {
      if (bandProc.running) return
      bandProc.command = ["omarchy-network-band"]
      bandProc.running = true
    }
  }

  // Action runner for DNS provider changes. Wi-Fi actions use the
  // Quickshell.Networking NetworkManager backend directly.
  Process {
    id: actionProc
    stdout: StdioCollector { id: actionStdout; waitForEnd: true }
    stderr: StdioCollector { id: actionStderr; waitForEnd: true }
    onExited: function(exitCode) {
      if (root.pendingDnsProvider !== "") {
        if (exitCode === 0) root.dnsProvider = root.pendingDnsProvider
        root.pendingDnsProvider = ""
      }
      if (root.pendingBand !== "") {
        // A refused or reverted pin leaves bandSelected alone, so the pills
        // keep showing what is actually in force rather than what was asked.
        if (exitCode === 0) root.bandSelected = root.pendingBand
        root.pendingBand = ""
        // The panel stayed open through the reconnect, so pull fresh state now
        // instead of leaving stale readings until the next poll tick.
        root.refresh()
      }
    }
  }

  // Poll details while the panel is open so the IP/route header catches up
  // as soon as NetworkManager finishes activating a connection.
  Timer {
    id: detailsPoll
    interval: 1500
    repeat: true
    running: root.opened
    onTriggered: if (!detailsProc.running) detailsProc.running = true
  }

  Timer {
    id: actionTimeout
    // Must outlast NetworkManager's 25s supplicant timeout: a wrong saved
    // PSK fails with WifiAuthTimeout at ~25s, and that failure has to land
    // while the action is still tracked to show "Wrong password" and reopen
    // the passphrase prompt.
    interval: 30000
    repeat: false
    onTriggered: {
      if (!root.actionKind) return
      var reason
      if (root.actionKind === "connect") reason = PebbleText.t("Timed out connecting")
      else if (root.actionKind === "disconnect") reason = PebbleText.t("Timed out disconnecting")
      else reason = PebbleText.t("Timed out forgetting")
      root.failureSsid = root.actionSsid
      root.failureReason = reason
      root.actionSsid = ""
      root.actionKind = ""
      root.refresh()
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.icon

    onPressed: function(b) {
      if (Motion.PanelMotion.commitHover(root)) return
      if (root.opened) root.close()
      // open() is enough: onOpenedChanged runs refresh(true), which defers the
      // PHY scan past the first frame. The bare refresh() that used to follow
      // took the no-scan branch and set scannerEnabled synchronously, undoing
      // that deferral and stalling the open on NetworkManager's AP flood.
      else root.open()
    }
  }

  // Keyboard-driven popup anchored to the bar widget icon. The shared
  // KeyboardPanel handles the layer-shell PanelWindow scaffolding
  // (focus priming on open, screen binding, anchored-to-icon positioning,
  // outside-click via an overlay MouseArea + Region mask that lets the bar
  // remain clickable, fade animation, popout coordination). What stays
  // here is the wifi-specific UI inside.
  Motion.PopupPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    padding: 18
    contentWidth: panel.fittedContentWidth(340)
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    // Catches all unhandled keys for keyboard navigation. AfterItem priority
    // lets the passphrase TextField (a child via focus chain) get its keys
    // first; only events the focused subtree ignores bubble back here.
    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      // Freeze the cursor model while the inline password prompt is open;
      // the TextField inside owns input until Esc/Enter/Cancel.
      blocked: root.passwordSsid !== ""

      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) {
          root.cursorActive = true
          if (dy >= 0) return
        }
        if (dy !== 0) {
          // Vertical order is header ⇄ band ⇄ DNS ⇄ wifi, with the band section
          // dropping out of the chain entirely when it isn't on screen.
          if (root.focusSection === "header") {
            if (dy > 0) {
              if (root.canSelectBand) {
                root.focusSection = "band"
                root.bandAutoFocused = true
              } else {
                root.focusSection = "dns"
              }
            }
          } else if (root.focusSection === "band") {
            // Automatic on the header line, then the pills -- which collapse
            // away under Automatic, leaving a single row to walk.
            if (dy < 0) {
              if (!root.bandAutoFocused) {
                root.bandAutoFocused = true
              } else if (root.headerActionCount > 0) {
                root.focusSection = "header"
                root.headerIndex = 0
              }
            } else if (root.bandAutoFocused && root.bandPillsVisible) {
              root.bandAutoFocused = false
            } else {
              root.focusSection = "dns"
            }
          } else if (root.focusSection === "dns") {
            // k from DNS moves up into the band section when it's on screen,
            // then the disconnect button; otherwise stays put. j drops into the
            // wifi list if there's anywhere to land.
            if (dy < 0) {
              if (root.canSelectBand) {
                root.focusSection = "band"
                root.bandAutoFocused = !root.bandPillsVisible
              } else if (root.headerActionCount > 0) {
                root.focusSection = "header"
                root.headerIndex = 0
              }
            } else if (root.wifiNetworks.length > 0) {
              root.focusSection = "wifi"
              if (root.selectedIndex < 0) root.selectedIndex = 0
            }
          } else {  // wifi
            // k from the top row escapes back up to the DNS row rather than
            // wrapping around to the bottom of the list.
            if (dy < 0 && root.selectedIndex <= 0) {
              root.focusSection = "dns"
              root.wifiActionFocused = false
            }
            else root.selectByDelta(dy)
          }
        }
        if (dx !== 0) {
          if (root.focusSection === "header") root.selectHeaderByDelta(dx)
          else if (root.focusSection === "band") { if (!root.bandAutoFocused) root.selectBandByDelta(dx) }
          else if (root.focusSection === "dns") root.selectDnsByDelta(dx)
          else if (root.focusSection === "wifi") root.selectWifiActionByDelta(dx)
        }
      }
      onActivateRequested: {
        if (root.cursorActive) {
          if (root.focusSection === "header") root.activateHeader()
          else if (root.focusSection === "band") root.activateBand()
          else if (root.focusSection === "dns") root.activateDns()
          else root.activateSelected()
        }
      }
      onCloseRequested: { if (root.qrOpen) root.closeQr(); else if (root.detailsOpen) root.detailsOpen = false; else root.close() }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "r" || t === "R") root.refresh()
        else if (t === "w" || t === "W") root.toggleNetwork()
      }

    Column {
      id: column
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      spacing: 16

      // ---------- Solid Glass card (Paper Q1 / Q4): header ----------
      Kit.SgCardHeader {
        visible: !root.detailsOpen && !root.qrOpen
        width: parent.width
        title: root.info.type === "ethernet" && !root.wifiStationAvailable ? PebbleText.t("Network") : "Wi-Fi"
        meta: root.canToggleWifi ? (Networking.wifiEnabled ? PebbleText.t("On") : PebbleText.t("Off")) : ""
        Kit.SgSwitch {
          id: listSwitch
          visible: root.canToggleWifi
          checked: Networking.wifiEnabled
          autoToggle: false
          onToggled: root.toggleNetwork()
          Kit.SgTooltip { visible: listSwitch.hovered; text: root.toggleHint }
        }
      }

      // ---------- Details screen: back header ----------
      Kit.SgCardHeader {
        visible: root.detailsOpen && !root.qrOpen
        width: parent.width
        title: PebbleText.t("Connection")
        meta: root.info.type === "ethernet" ? "Ethernet" : "Wi-Fi"
        leading: BackButton { onClicked: root.detailsOpen = false }
      }

      Kit.SgSeparator { visible: !root.qrOpen; width: parent.width }

      // ---------- List screen: the connected network ----------
      Column {
        visible: !root.detailsOpen && !root.qrOpen && (!!root.info.iface || root.canDisconnect)
        width: parent.width
        spacing: 2
        SectionLabel { text: PebbleText.t("Connected") }
        CardRow {
          id: connectedRow
          width: parent.width
          armed: true
          label: root.info.type === "wifi" ? (root.info.ssid || "Wi-Fi") : root.info.type === "ethernet" ? "Ethernet" : (root.info.iface || PebbleText.t("Connected"))
          tooltip: PebbleText.t("Connection details")
          onClicked: root.detailsOpen = true
          wifiLevel: root.connectedNet ? root.connectedNet.signal : 100
          ethernet: root.info.type === "ethernet"
          Text {
            visible: text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.linkRateText
            textFormat: Text.PlainText
            color: Kit.SgTheme.faint
            font.family: Kit.SgTheme.mono
            font.pixelSize: 11
          }
          Kit.SgIcon {
            visible: !!root.connectedNet && root.requiresCredentials(root.connectedNet.security)
            anchors.verticalCenter: parent.verticalCenter
            size: 14
            path: root.lockPath
            color: Kit.SgTheme.muted
          }
          Kit.SgIcon {
            anchors.verticalCenter: parent.verticalCenter
            size: 14
            stroke: 2.2
            path: "M5 12.5l4.5 4.5L19 7.5"
            color: Kit.SgTheme.text
          }
        }
      }
      // ---------- Hero: network icon · SSID + state · actions ----------
      Item {
        visible: root.detailsOpen
        width: parent.width
        implicitHeight: Math.max(heroTile.height, heroLabels.implicitHeight, heroActions.implicitHeight)

        // Status only — the switch owns toggling, mouse and keyboard alike.
        Rectangle {
          id: heroTile
          width: Style.space(36)
          height: width
          radius: Geometry.DesktopShape.control(Style.space(10))
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
        }

        Text {
          id: heroIcon
          textFormat: Text.PlainText
          text: root.icon
          color: Commons.Color.accent
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.iconLarge
          opacity: root.networkManagerAvailable ? 1.0 : 0.5
          anchors.horizontalCenter: heroTile.horizontalCenter
          anchors.verticalCenter: parent.verticalCenter
        }

        // Sharing belongs to the connected-network hero rather than the scan
        // result row. The radio switch remains beside it as the other hero action.
        RowLayout {
          id: heroActions
          visible: false
          spacing: Style.space(8)
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter

          Button {
            id: qrAction
            visible: root.canShareWifi
            iconText: "󰐲"
            tooltipText: PebbleText.t("Show QR code")
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
            iconSize: Style.font.subtitle * 1.5
            horizontalPadding: Style.space(5)
            verticalPadding: Style.space(2)
            hasCursor: root.qrHeaderHasCursor
            Layout.alignment: Qt.AlignVCenter
            onHovered: function(on) { if (on) root.setHeaderCursor(root.qrHeaderIndex) }
            onClicked: root.openQr()
          }

          Button {
            id: speedAction
            visible: root.canRunSpeedTest
            iconText: "󰓅"
            tooltipText: PebbleText.t("Run a speed test")
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
            iconSize: Style.font.subtitle * 1.5
            horizontalPadding: Style.space(5)
            verticalPadding: Style.space(2)
            hasCursor: root.speedHeaderHasCursor
            Layout.alignment: Qt.AlignVCenter
            onHovered: function(on) { if (on) root.setHeaderCursor(root.speedHeaderIndex) }
            onClicked: root.summonSpeedTest()
          }

          ToggleSwitch {
            id: powerSwitch
            visible: root.canToggleWifi
            checked: Networking.wifiEnabled
            hasCursor: root.toggleHeaderHasCursor
            foreground: root.bar.foreground
            Layout.alignment: Qt.AlignVCenter
            onHovered: function(on) { if (on) root.setHeaderCursor(root.toggleHeaderIndex) }
            onToggled: root.toggleNetwork()

            PanelToolTip {
              visible: powerSwitch.containsMouse
              text: root.toggleHint
              fontFamily: root.bar.fontFamily
            }
          }
        }

        Column {
          id: heroLabels
          anchors.left: heroTile.right
          anchors.leftMargin: Style.space(12)
          anchors.right: parent.right
          anchors.rightMargin: heroActions.width > 0 ? heroActions.width + Style.space(12) : 0
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(2)

          // Link detail rides inline after the name — "Ethernet (2.5gbit)" —
          // rather than in a pill, which crowded the on/off switch.
          Text {
            id: heroSsid
            textFormat: Text.PlainText
            width: parent.width

            readonly property string title: {
              if (root.info.type === "wifi") return root.info.ssid || "Wi-Fi"
              if (root.info.type === "ethernet") return "Ethernet"
              return root.info.iface || (root.kind === "disconnected" ? PebbleText.t("Disconnected") : PebbleText.t("No connection"))
            }
            readonly property string detail: root.headerDetail()

            text: heroSsid.detail !== "" ? heroSsid.title + " (" + heroSsid.detail + ")" : heroSsid.title
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Motion.SolidGlass.on ? Style.space(17) : Motion.PanelMotion.tide ? Style.space(20) : Style.font.title + 1
            font.weight: Motion.SolidGlass.on ? Font.Medium : Motion.PanelMotion.tide ? Font.Light : Font.DemiBold
            elide: Text.ElideRight
          }

          Text {
            id: heroMeta
            textFormat: Text.PlainText
            width: parent.width
            text: root.glassSentence((function() {
              if (root.info.type === "wifi") {
                if (root.canDisconnect) return PebbleText.t("Connected")
                if (root.kind === "disconnected") return PebbleText.t("NOT CONNECTED")
                return ""
              }
              if (root.info.type === "ethernet") return PebbleText.t("Connected")
              if (root.kind === "disconnected") return PebbleText.t("NOT CONNECTED")
              return ""
            })())
            visible: text !== ""
            color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.6)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.bodySmall + 1
            elide: Text.ElideRight
          }
        }

      }

      // Connection details: transfer metrics first, then IP/Gateway.
      Motion.GlassTile {
        visible: !!root.info.iface && root.detailsOpen
        width: parent.width
        foreground: root.bar.foreground
        implicitHeight: statsGrid.implicitHeight + Style.space(20)

        GridLayout {
          id: statsGrid
          x: Style.space(12)
          y: Style.space(10)
          width: parent.width - Style.space(24)
          columns: 4
          columnSpacing: Style.space(20)
          rowSpacing: Style.spacing.labelGap

          // Always mounted: these two used to appear a beat after the panel
          // opened, once the first probe returned, shoving everything below
          // them down. They now hold their place and read "--" until there is
          // a sample.
          InfoLabel { text: "Ping" }
          DetailValue {
            text: root.formatPingLatency(root.internetPingLatency)
            color: root.internetPingPacketLoss > 0 ? root.bar.urgent : root.bar.foreground
          }
          InfoLabel { text: PebbleText.t("Packet Loss") }
          DetailValue {
            text: root.formatPacketLoss(root.internetPingPacketLoss)
            color: root.internetPingPacketLoss > 0 ? root.bar.urgent : root.bar.foreground
          }

          InfoLabel { text: PebbleText.t("Receiving") }
          DetailValue { text: root.hasTransferStats ? root.formatRate(root.downloadRate) : "--" }
          InfoLabel { text: PebbleText.t("Sending") }
          DetailValue { text: root.hasTransferStats ? root.formatRate(root.uploadRate) : "--" }

          InfoLabel { text: PebbleText.t("Downloaded") }
          DetailValue { text: root.hasTransferStats ? root.formatBytes(parseFloat(root.info.rx_bytes || "0")) : "--" }
          InfoLabel { text: PebbleText.t("Uploaded") }
          DetailValue { text: root.hasTransferStats ? root.formatBytes(parseFloat(root.info.tx_bytes || "0")) : "--" }

          InfoLabel { text: PebbleText.t("IP Address") }
          DetailValue {
            text: root.info.ip || "--"
            copyable: !!root.info.ip
            tooltipText: PebbleText.t("Copy IP")
          }
          InfoLabel { text: "Gateway" }
          DetailValue {
            text: root.info.gateway || "--"
            copyable: !!root.info.gateway
            tooltipText: PebbleText.t("Copy gateway")
          }
        }
      }

      // Wi-Fi band selection. Only on Wi-Fi, and only when the network answers
      // on more than one band -- a single-band AP has nothing to toggle.
      Motion.GlassSeparator {
        visible: false
        foreground: root.bar.foreground
      }

      Column {
        visible: root.canSelectBand && root.detailsOpen
        width: parent.width
        spacing: Style.space(10)

        // "Automatic" rides on the header line rather than under the pills: it
        // qualifies the whole row, and at header scale it reads as a modifier
        // instead of competing with the band choices for attention.
        Item {
          width: parent.width
          implicitHeight: Math.max(bandHeader.implicitHeight, bandAutoRow.implicitHeight)

          Motion.GlassSection {
            id: bandHeader
            text: root.bandSectionTitle
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
          }

          Row {
            id: bandAutoRow
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)

            Motion.GlassSection {
              id: bandAutoLabel
              text: PebbleText.t("AUTOMATIC")
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              anchors.verticalCenter: parent.verticalCenter
            }

            // Sized off the label rather than the theme's control height so it
            // reads as part of the header, and centred on the label's *glyphs*:
            // PanelSectionHeader carries topPadding to protect Nerd Font
            // overshoot, which pushes its text below its own box centre, so a
            // plain verticalCenter would sit the switch visibly high.
            ToggleSwitch {
              id: bandAutoSwitch
              trackHeight: Math.round(bandAutoLabel.font.pixelSize * 1.2)
              cursorPad: Style.space(3)
              anchors.verticalCenter: bandAutoLabel.verticalCenter
              anchors.verticalCenterOffset: Math.round(bandAutoLabel.topPadding / 2)
              checked: !root.bandPinned
              busy: root.bandBusy
              hasCursor: root.cursorActive && root.focusSection === "band" && root.bandAutoFocused
              foreground: root.bar.foreground
              onToggled: root.toggleBandAuto()

              onHovered: function(isHovered) {
                if (!isHovered) return
                root.cursorActive = true
                root.focusSection = "band"
                root.bandAutoFocused = true
              }

              PanelToolTip {
                visible: bandAutoSwitch.containsMouse
                text: root.bandPinned
                  ? PebbleText.t("Let Wi-Fi pick the band")
                  : PebbleText.t("Stay on ") + root.bandLabel(root.bandCurrent)
                fontFamily: root.bar.fontFamily
              }
            }
          }
        }

        // Collapsing container: the pills animate their height so toggling
        // Automatic slides the sections below into place instead of snapping.
        // `visible` only drops at a real zero, which keeps the row rendered for
        // the whole animation and takes it out of the Column's spacing once
        // it's actually gone.
        Item {
          id: bandPillsClip
          width: parent.width
          clip: true
          visible: height > 0
          height: root.bandPillsVisible ? bandTrack.implicitHeight : 0
          opacity: root.bandPillsVisible ? 1 : 0

          Behavior on height {
            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
          }
          Behavior on opacity {
            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
          }

          Motion.GlassTrack {
            id: bandTrack
            width: parent.width
            foreground: root.bar.foreground

          Row {
            id: bandRow
            width: parent.width
            spacing: Style.space(2)

            readonly property int count: Math.max(1, root.bandAvailable.length)
            readonly property real cellWidth: (width - spacing * (count - 1)) / count

            // Wrapper takes modelData/index from the Repeater's delegate
            // context, which doesn't bind into nested `component` declarations,
            // and passes them down explicitly -- same shape as the network
            // list delegate.
            Repeater {
              model: root.bandAvailable

              delegate: Item {
                required property var modelData
                required property int index
                width: bandRow.cellWidth
                height: bandPill.implicitHeight

                BandPill {
                  id: bandPill
                  band: modelData
                  slot: index
                  width: parent.width
                }
              }
            }
          }
          }
        }

      }

      // DNS provider selection.
      Column {
        visible: root.detailsOpen
        width: parent.width
        spacing: Style.space(10)

        Motion.GlassSection {
          text: PebbleText.t("DNS PROVIDER")
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
        }

        Motion.GlassTrack {
          width: parent.width
          foreground: root.bar.foreground

        Row {
          id: dnsRow
          width: parent.width
          spacing: Style.space(2)

          readonly property int count: 4
          readonly property real cellWidth: (width - spacing * (count - 1)) / count

          DnsProviderPill {
            provider: "DHCP"
            index: 0
            tooltipText: PebbleText.t("Use DNS from DHCP")
            width: dnsRow.cellWidth
            onClicked: root.setDns(provider)
          }

          DnsProviderPill {
            provider: "Cloudflare"
            index: 1
            tooltipText: PebbleText.t("Set DNS to Cloudflare")
            width: dnsRow.cellWidth
            onClicked: root.setDns(provider)
          }

          DnsProviderPill {
            provider: "Google"
            index: 2
            tooltipText: PebbleText.t("Set DNS to Google")
            width: dnsRow.cellWidth
            onClicked: root.setDns(provider)
          }

          DnsProviderPill {
            provider: "Custom"
            index: 3
            tooltipText: PebbleText.t("Set custom DNS servers")
            width: dnsRow.cellWidth
            onClicked: root.setDns(provider)
          }
        }
        }
      }


      // ---------- Details screen: actions ----------
      Row {
        visible: root.detailsOpen
        width: parent.width
        spacing: Style.space(8)
        readonly property int count: (root.canShareWifi ? 1 : 0) + (root.canRunSpeedTest ? 1 : 0) + (root.connectedNet ? 1 : 0)
        readonly property real cell: count > 0 ? (width - spacing * (count - 1)) / count : width

        DetailAction { visible: root.canShareWifi; width: parent.cell; glyph: "󰐲"; label: PebbleText.t("Share"); onClicked: root.openQr() }
        DetailAction { visible: root.canRunSpeedTest; width: parent.cell; glyph: "󰓅"; label: PebbleText.t("Speed test"); onClicked: root.summonSpeedTest() }
        DetailAction {
          id: forgetAction
          property bool armed: false
          visible: !!root.connectedNet
          width: parent.cell
          danger: true
          label: armed ? PebbleText.t("Confirm forget") : PebbleText.t("Forget")
          onClicked: {
            if (!armed) { armed = true; disarm.restart(); return }
            armed = false
            root.forget(root.connectedNet)
            root.detailsOpen = false
          }
          Timer { id: disarm; interval: 3000; onTriggered: forgetAction.armed = false }
        }
      }

      // ---------- List screen: other networks ----------
      Column {
        visible: root.wifiStationAvailable && !root.detailsOpen && !root.qrOpen && Networking.wifiEnabled
        width: parent.width
        spacing: 2
        SectionLabel { text: root.scanning && root.wifiNetworks.length === 0 ? PebbleText.t("Scanning…") : PebbleText.t("Other networks") }

        // Scrollable network list, capped so a busy neighbourhood doesn't push
        // the card off-screen. ListView keeps the keyboard row in view.
        ListView {
          id: networkList
          width: parent.width
          height: Math.min(contentHeight, 36 * 6)
          spacing: 0
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          model: root.wifiStationAvailable ? root.wifiNetworks : []
          currentIndex: root.selectedIndex
          onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)

          // Wrapper passes ListView's delegate context down explicitly.
          delegate: Item {
            required property var modelData
            required property int index
            width: ListView.view.width
            // The connected network has its own row above.
            visible: !modelData.connected
            height: visible ? row.implicitHeight + 2 : 0
            NetworkRow {
              id: row
              width: parent.width
              net: modelData
              index: parent.index
            }
          }
        }
      }

      Kit.SgSeparator { visible: root.wifiStationAvailable && !root.detailsOpen && !root.qrOpen; width: parent.width }

      // ---------- List screen: footer ----------
      Column {
        visible: root.wifiStationAvailable && !root.detailsOpen && !root.qrOpen
        width: parent.width
        spacing: 2
        CardRow {
          width: parent.width
          iconPath: "M12 5v14M5 12h14"
          label: PebbleText.t("Other network…")
          onClicked: {
            root.close()
            Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", "denon-wifi-other"])
          }
        }
        CardRow {
          visible: root.canShareWifi
          width: parent.width
          iconPath: root.qrPath
          label: PebbleText.t("Share with QR")
          chevron: true
          onClicked: root.openQr()
        }
      }

      // ---------- Share with QR (Paper Q1 "Wi-Fi · Share with QR") ----------
      Kit.SgCardHeader {
        visible: root.qrOpen
        width: parent.width
        title: PebbleText.t("Share Wi-Fi")
        meta: root.qrSecurityLabel
        leading: BackButton { onClicked: root.closeQr() }
      }
      Kit.SgSeparator { visible: root.qrOpen; width: parent.width }
      Column {
        visible: root.qrOpen
        width: parent.width
        topPadding: 8
        bottomPadding: 4
        spacing: 14
        // The code itself: dark modules on a light tile in both modes, so it
        // scans. Every module is an integer-sized rectangle (crisp, no files).
        Rectangle {
          id: qrTile
          anchors.horizontalCenter: parent.horizontalCenter
          readonly property int moduleSize: root.qrSize > 0 ? Math.max(3, Math.floor(150 / root.qrSize)) : 0
          width: (root.qrSize > 0 ? root.qrSize * moduleSize : 150) + 30
          height: width
          radius: Kit.SgTheme.radiusPane
          color: Kit.SgTheme.light ? "#ffffff" : "#ebebeb"
          border.width: Kit.SgTheme.light ? 1 : 0
          border.color: Kit.SgTheme.tileBorder
          Grid {
            visible: root.qrSize > 0
            anchors.centerIn: parent
            columns: Math.max(1, root.qrSize)
            LayoutMirroring.enabled: false
            Repeater {
              model: root.qrOpen ? root.qrSize * root.qrSize : 0
              Rectangle {
                required property int index
                width: qrTile.moduleSize
                height: qrTile.moduleSize
                color: root.qrRows[Math.floor(index / root.qrSize)].charAt(index % root.qrSize) === "1" ? "#121212" : "transparent"
              }
            }
          }
          Text {
            visible: root.qrSize === 0
            anchors.centerIn: parent
            width: parent.width - 30
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: root.qrLoading ? PebbleText.t("Making the code…") : (root.qrError || PebbleText.t("No code"))
            textFormat: Text.PlainText
            color: "#5b5b5b"
            font.family: Kit.SgTheme.font
            font.pixelSize: 12
          }
        }
        Column {
          width: parent.width
          spacing: 2
          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.qrSsid || root.info.ssid || "Wi-Fi"
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Kit.SgTheme.text
            font.family: Kit.SgTheme.font
            font.pixelSize: 15
            font.weight: Font.Medium
          }
          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: PebbleText.t("Scan with a phone camera to join")
            textFormat: Text.PlainText
            color: Kit.SgTheme.muted
            font.family: Kit.SgTheme.font
            font.pixelSize: 13
          }
        }
      }
      Kit.SgSeparator { visible: root.qrOpen && root.qrSecured; width: parent.width }
      Row {
        visible: root.qrOpen && root.qrSecured
        width: parent.width
        spacing: 8
        // The password only enters shell memory when revealed; Copy pipes it
        // straight to the clipboard without passing through the shell.
        Rectangle {
          width: parent.width - copyBtn.width - parent.spacing
          height: 34
          radius: Kit.SgTheme.radius
          color: Kit.SgTheme.field
          border.width: 1
          border.color: Kit.SgTheme.fieldBorder
          Text {
            x: 10
            width: parent.width - x - eye.width - 18
            anchors.verticalCenter: parent.verticalCenter
            text: root.qrPasswordVisible ? root.qrPassword : (root.qrPasswordError !== "" ? root.qrPasswordError : "••••••••••")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: root.qrPasswordError !== "" && !root.qrPasswordVisible ? Kit.SgTheme.faint : Kit.SgTheme.textSoft
            font.family: Kit.SgTheme.mono
            font.pixelSize: root.qrPasswordVisible || root.qrPasswordError !== "" ? 13 : 16
            font.letterSpacing: root.qrPasswordVisible ? 0 : 0.64
          }
          Item {
            id: eye
            width: 26
            height: 26
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            Kit.SgIcon {
              anchors.centerIn: parent
              size: 14
              name: root.qrPasswordVisible ? "eyeOff" : "eye"
              color: eyeMouse.containsMouse ? Kit.SgTheme.text : Kit.SgTheme.faint
            }
            MouseArea {
              id: eyeMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.toggleQrPassword()
            }
            Kit.SgTooltip { visible: eyeMouse.containsMouse; text: root.qrPasswordVisible ? PebbleText.t("Hide password") : PebbleText.t("Show password") }
          }
        }
        Kit.SgButton {
          id: copyBtn
          text: root.qrCopied ? PebbleText.t("Copied") : PebbleText.t("Copy password")
          onClicked: root.copyQrPassword()
        }
      }
    }
    }
  }

  component DetailAction: Rectangle {
    id: da
    property string glyph: ""
    property string label: ""
    property bool danger: false
    signal clicked()
    height: Style.space(34)
    radius: Geometry.DesktopShape.control(Style.space(10))
    color: danger ? Qt.rgba(root.bar.urgent.r, root.bar.urgent.g, root.bar.urgent.b, daMouse.containsMouse ? 0.2 : 0.12)
                  : Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, daMouse.containsMouse ? 0.1 : 0.06)
    Row {
      anchors.centerIn: parent
      spacing: Style.space(7)
      Text { visible: da.glyph !== ""; text: da.glyph; color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.75); font.family: Style.font.family; font.pixelSize: Style.font.body; anchors.verticalCenter: parent.verticalCenter }
      Text { text: da.label; color: da.danger ? root.bar.urgent : Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.85); font.family: root.bar.fontFamily; font.pixelSize: Style.font.body; font.weight: da.danger ? Font.DemiBold : Font.Medium }
    }
    MouseArea { id: daMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: da.clicked() }
  }

  // One Wi-Fi band pill. `active` (fill) is the band actually in use and
  // `selected` (bold) is the pinned choice; with Automatic on nothing is
  // pinned, so only the live band lights up and the two can no longer read as
  // a contradiction. They land on the same pill once a band is pinned.
  component BandPill: Button {
    id: pill
    required property string band
    required property int slot

    text: root.bandLabel(band)
    tooltipText: root.bandTooltip(band)
    fontSize: Style.font.bodySmall
    foreground: root.bar.foreground
    fontFamily: root.bar.fontFamily
    horizontalPadding: Style.spacing.controlPaddingX
    verticalPadding: Style.spacing.controlPaddingY + Style.space(2)
    bordered: false

    active: root.bandCurrent === band
    selected: root.bandEffective === band
    hasCursor: root.cursorActive && root.focusSection === "band"
      && !root.bandAutoFocused && root.bandIndex === slot

    onClicked: root.setBand(band)

    onHovered: function(isHovered) {
      if (!isHovered) return
      root.cursorActive = true
      root.focusSection = "band"
      root.bandIndex = pill.slot
    }
  }

  // One DNS provider pill. The cursor + current visuals come entirely from
  // CursorSurface; this component just binds them to the panel's cursor
  // state and renders the label/tooltip/click target.
  component DnsProviderPill: Button {
    id: pill
    required property string provider
    required property int index

    text: provider === "Custom" ? PebbleText.t("Custom") : provider
    fontSize: Style.font.bodySmall
    foreground: root.bar.foreground
    fontFamily: root.bar.fontFamily
    horizontalPadding: Style.spacing.controlPaddingX
    verticalPadding: Style.spacing.controlPaddingY + Style.space(1)
    bordered: false

    // Map the panel's domain semantics onto Button's structural props:
    // `current DNS` is the pill's `active` fill; the keyboard cursor lights
    // up `hasCursor`.
    active: root.dnsProvider === provider
    hasCursor: root.cursorActive && root.focusSection === "dns" && root.dnsIndex === index

    onHovered: function(isHovered) {
      if (!isHovered) return
      root.cursorActive = true
      root.focusSection = "dns"
      root.dnsIndex = pill.index
    }
  }

  // A single Wi-Fi network entry. Collapses to a one-line pill normally;
  // expands inline to a passphrase prompt when the user picks a network that
  // requires credentials we do not have. Clicking a connected row
  // disconnects.
  // A Wi-Fi network row (Paper Q1): 34 tall, radius 11, signal glyph, name,
  // status, lock; hovering a saved network shows Forget at the right. A
  // protected network you have not joined opens a password field under it.
  component NetworkRow: Item {
    id: row
    required property var net
    required property int index

    readonly property bool isConnected: net && net.connected
    readonly property bool isKnown: !!(net && net.known)
    readonly property bool requiresCredentials: net ? root.requiresCredentials(net.security) : false
    readonly property bool isEnterprise: net
      ? (net.security === WifiSecurityType.Wpa2Eap || net.security === WifiSecurityType.WpaEap)
      : false
    readonly property bool canForget: root.canForgetNetwork(net)
    readonly property bool isSelected: root.focusSection === "wifi" && root.selectedIndex === index
    readonly property bool hasCursor: root.cursorActive && isSelected && !root.wifiActionFocused
    readonly property bool forgetFocused: isSelected && root.wifiActionFocused && canForget
    readonly property bool forgetVisible: canForget && (forgetFocused || rowMouse.containsMouse || rightMouse.containsMouse)
    // Gate on the matching *Kind/*Reason being non-empty so a hidden-SSID
    // row (ssid == "") doesn't match the "" defaults of actionSsid etc.
    readonly property bool isBusy: root.actionKind !== "" && root.actionSsid === (net ? net.ssid : "")
    readonly property bool isFailed: root.failureReason !== "" && root.failureSsid === (net ? net.ssid : "")
    readonly property bool isPasswordOpen: root.passwordSsid !== "" && root.passwordSsid === (net ? net.ssid : "")
    readonly property bool lifted: rowMouse.containsMouse || hasCursor || isPasswordOpen

    function submitCredentials() {
      if (!net || root.busy || root.passwordText.length === 0) return
      if (!isEnterprise) return root.connectWithPassphrase(net.ssid, root.passwordText)
      if (root.identityText.length > 0) root.connectEnterprise(net.ssid, root.identityText, root.passwordText)
    }

    Connections {
      target: row.net ? root.networkForSsid(row.net.ssid) : null
      function onConnectionFailed(reason) {
        // Background auto-connect retries fire this too; only reprompt for
        // the connect started from this panel. Checked before
        // failNetworkAction, which clears the action state.
        var ours = root.actionKind === "connect" && root.actionSsid === (row.net.ssid || "")
        root.failNetworkAction(root.networkForSsid(row.net.ssid), reason)
        if (ours && root.shouldRepromptPassphrase(reason, row.requiresCredentials)) root.openPasswordPrompt(row.net.ssid)
      }
      function onConnectedChanged() {
        if (row.net) root.checkActionCompletion(root.networkForSsid(row.net.ssid))
      }
      function onKnownChanged() {
        if (row.net) root.checkActionCompletion(root.networkForSsid(row.net.ssid))
      }
      function onStateChangingChanged() {
        if (row.net) root.checkActionCompletion(root.networkForSsid(row.net.ssid))
      }
    }

    readonly property string statusText: {
      if (!net) return ""
      if (isBusy && root.actionKind === "connect") return PebbleText.t("Joining…")
      if (isBusy && root.actionKind === "disconnect") return PebbleText.t("Leaving…")
      if (isBusy && root.actionKind === "forget") return PebbleText.t("Forgetting…")
      if (isFailed) return root.failureReason || PebbleText.t("Failed")
      if (isKnown) return PebbleText.t("Saved")
      return ""
    }

    implicitHeight: 34 + (isPasswordOpen ? passwordPanel.height + 6 : 0)

    Rectangle {
      width: parent.width
      height: 34
      radius: Kit.SgTheme.radius
      color: row.lifted ? Kit.SgTheme.ghostHover : "transparent"
      border.width: row.hasCursor ? 1 : 0
      border.color: Kit.SgTheme.focus
    }

    MouseArea {
      id: rowMouse
      width: parent.width
      height: 34
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton
      cursorShape: Qt.PointingHandCursor
      enabled: !root.busy
      // Move the cursor here when the mouse enters; leaving keeps it, so j/k
      // pick up from this row.
      onContainsMouseChanged: if (containsMouse) { root.focusSection = "wifi"; root.selectedIndex = row.index; root.wifiActionFocused = false }
      onClicked: {
        if (!row.net) return
        root.focusSection = "wifi"
        root.selectedIndex = row.index
        root.wifiActionFocused = false
        if (row.isConnected) { root.disconnectRow(row.net.ssid); return }
        if (row.requiresCredentials && !row.isKnown) { root.openPasswordPrompt(row.net.ssid); return }
        root.connectDirectly(row.net.ssid)
      }
    }

    Row {
      x: 9
      width: parent.width - 18
      height: 34
      spacing: 10
      WifiGlyph {
        anchors.verticalCenter: parent.verticalCenter
        level: row.net ? row.net.signal : 0
        lit: row.lifted ? Kit.SgTheme.text : Kit.SgTheme.muted
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - 16 - 10 - tail.width - 10
        text: row.net ? (row.net.ssid || PebbleText.t("Hidden network")) : ""
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: row.lifted ? Kit.SgTheme.text : Kit.SgTheme.textSoft
        font.family: Kit.SgTheme.font
        font.pixelSize: 13
        font.weight: Font.Medium
      }
      Row {
        id: tail
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10
        Text {
          visible: text !== "" && !row.forgetVisible
          anchors.verticalCenter: parent.verticalCenter
          text: row.statusText
          textFormat: Text.PlainText
          color: row.isFailed ? Kit.SgTheme.danger : Kit.SgTheme.faint
          font.family: Kit.SgTheme.font
          font.pixelSize: 12
        }
        Item {
          width: 14
          height: 14
          anchors.verticalCenter: parent.verticalCenter
          Kit.SgIcon {
            visible: row.requiresCredentials
            size: 14
            path: root.lockPath
            color: Kit.SgTheme.faint
          }
        }
        // The right slot: Forget (saved networks, on hover), else empty.
        Item {
          width: 14
          height: 14
          anchors.verticalCenter: parent.verticalCenter
          Kit.SgIcon {
            visible: row.forgetVisible
            size: 14
            name: "close"
            color: rightMouse.containsMouse || row.forgetFocused ? Kit.SgTheme.danger : Kit.SgTheme.faint
          }
          MouseArea {
            id: rightMouse
            anchors.fill: parent
            anchors.margins: -6
            hoverEnabled: true
            enabled: row.canForget && !root.busy
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onContainsMouseChanged: if (containsMouse) { root.focusSection = "wifi"; root.selectedIndex = row.index; root.wifiActionFocused = true }
            onClicked: if (row.net) root.forget(row.net)
          }
          Kit.SgTooltip { visible: rightMouse.containsMouse; text: PebbleText.t("Forget network") }
        }
      }
    }

    Timer {
      id: failureTimer
      interval: 2000
      running: row.isFailed && row.isPasswordOpen
      onTriggered: {
        root.failureSsid = ""
        root.failureReason = ""
        pwField.focusField()
      }
    }

    // Inline passphrase prompt: Enter or Join connects, Esc cancels.
    Column {
      id: passwordPanel
      visible: row.isPasswordOpen
      y: 40
      x: 9
      width: parent.width - 9
      spacing: 6
      Kit.SgTextField {
        id: idField
        visible: row.isEnterprise && !row.isBusy && !row.isFailed
        width: parent.width
        small: true
        placeholderText: PebbleText.t("Identity (user@domain)")
        text: row.isPasswordOpen ? root.identityText : ""
        onAccepted: pwField.focusField()
        onTextEdited: if (row.isPasswordOpen && text !== root.identityText) root.identityText = text
        Keys.onEscapePressed: root.cancelPasswordPrompt()
        onVisibleChanged: if (visible) Qt.callLater(focusField)
        Component.onCompleted: if (visible) Qt.callLater(focusField)
      }
      Row {
        width: parent.width
        spacing: 8
        visible: !row.isBusy && !row.isFailed
        Kit.SgTextField {
          id: pwField
          width: parent.width - joinBtn.width - parent.spacing
          small: true
          echoMode: TextInput.Password
          placeholderText: "Password"
          text: row.isPasswordOpen ? root.passwordText : ""
          onAccepted: row.submitCredentials()
          onTextEdited: if (row.isPasswordOpen && text !== root.passwordText) root.passwordText = text
          Keys.onEscapePressed: root.cancelPasswordPrompt()
          onVisibleChanged: if (visible && !row.isEnterprise) Qt.callLater(focusField)
          Component.onCompleted: if (visible && !row.isEnterprise) Qt.callLater(focusField)
        }
        Kit.SgButton {
          id: joinBtn
          kind: "primary"
          small: true
          text: PebbleText.t("Join")
          enabled: !!row.net && pwField.text.length > 0 && (!row.isEnterprise || idField.text.length > 0)
          onClicked: row.submitCredentials()
        }
      }
      Text {
        visible: row.isBusy || row.isFailed
        height: 30
        verticalAlignment: Text.AlignVCenter
        text: row.isFailed ? PebbleText.t("Wrong password") : PebbleText.t("Joining…")
        textFormat: Text.PlainText
        color: row.isFailed ? Kit.SgTheme.danger : Kit.SgTheme.muted
        font.family: Kit.SgTheme.font
        font.pixelSize: 12
      }
    }
  }

  // Wi-Fi signal glyph (Paper Q1): three arcs and a dot; arcs above the
  // signal level are drawn faint.
  component WifiGlyph: Item {
    property int level: 100
    property color lit: Kit.SgTheme.muted
    readonly property int bars: level >= 67 ? 3 : level >= 34 ? 2 : 1
    readonly property color dim: Kit.SgTheme.light ? Qt.rgba(0.16, 0.18, 0.22, 0.22) : "#555555"
    width: 16
    height: 16
    Kit.SgIcon { anchors.fill: parent; size: 16; path: "M2.5 9a14 14 0 0 1 19 0"; color: parent.bars >= 3 ? parent.lit : parent.dim }
    Kit.SgIcon { anchors.fill: parent; size: 16; path: "M5.8 12.6a9.5 9.5 0 0 1 12.4 0"; color: parent.bars >= 2 ? parent.lit : parent.dim }
    Kit.SgIcon { anchors.fill: parent; size: 16; path: "M9 16.2a5 5 0 0 1 6 0M11.2,19.5a0.8,0.8 0 1 0 1.6,0a0.8,0.8 0 1 0 -1.6,0"; color: parent.lit }
  }

  // A 34px card row (Paper Q1 footer and connected row): icon, label,
  // trailing children, optional chevron. `armed` is the one chosen state.
  component CardRow: Item {
    id: cr
    property string iconName: ""
    property string iconPath: ""
    property int wifiLevel: -1           // >= 0 draws the Wi-Fi signal glyph
    property bool ethernet: false
    property string label: ""
    property bool armed: false
    property bool chevron: false
    property string tooltip: ""
    default property alias trailing: crTail.data
    signal clicked()
    readonly property bool hot: crMouse.containsMouse
    height: 34
    Rectangle {
      anchors.fill: parent
      radius: Kit.SgTheme.radius
      color: cr.armed ? (cr.hot ? Kit.SgTheme.ctlHoverFill : Kit.SgTheme.ctlFill) : cr.hot ? Kit.SgTheme.ghostHover : "transparent"
      border.width: cr.armed ? 1 : 0
      border.color: cr.hot ? Kit.SgTheme.ctlHoverBorder : Kit.SgTheme.ctlBorder
      Kit.SolidEdge { force: true; shown: cr.armed; edgeColor: "transparent"; rimColor: Kit.SgTheme.ctlTop }
    }
    Row {
      x: cr.armed ? 8 : 9
      width: parent.width - 2 * x
      height: parent.height
      spacing: 10
      Item {
        id: crIcon
        width: 16
        height: 16
        anchors.verticalCenter: parent.verticalCenter
        WifiGlyph {
          visible: cr.wifiLevel >= 0 && !cr.ethernet
          level: Math.max(0, cr.wifiLevel)
          lit: cr.armed || cr.hot ? Kit.SgTheme.text : Kit.SgTheme.muted
        }
        Kit.SgIcon {
          visible: cr.wifiLevel < 0 || cr.ethernet
          size: 16
          name: cr.ethernet ? "" : cr.iconName
          path: cr.ethernet ? "M5 4h14v11H5zM8 15v5h8v-5M9 8v3M12 8v3M15 8v3" : cr.iconPath
          color: cr.armed || cr.hot ? Kit.SgTheme.text : Kit.SgTheme.muted
        }
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - 16 - 10 - (crTail.width > 0 ? crTail.width + 10 : 0) - (cr.chevron ? 24 : 0)
        text: cr.label
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: cr.armed || cr.hot ? Kit.SgTheme.text : Kit.SgTheme.textSoft
        font.family: Kit.SgTheme.font
        font.pixelSize: 13
        font.weight: Font.Medium
      }
      Row {
        id: crTail
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10
      }
      Kit.SgIcon {
        visible: cr.chevron
        anchors.verticalCenter: parent.verticalCenter
        size: 14
        name: "chevron"
        color: Kit.SgTheme.faint
      }
    }
    MouseArea {
      id: crMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: cr.clicked()
    }
    Kit.SgTooltip { visible: cr.tooltip !== "" && crMouse.containsMouse; text: cr.tooltip }
  }

  // A section label over a list (Paper Q1): 12 medium, 8 in, 6 below.
  component SectionLabel: Item {
    property alias text: sl.text
    width: parent ? parent.width : 0
    height: 22
    Text {
      id: sl
      x: 8
      textFormat: Text.PlainText
      color: Kit.SgTheme.faint
      font.family: Kit.SgTheme.font
      font.pixelSize: 12
      font.weight: Font.Medium
    }
  }

  // The back chevron in a sub-view header (Paper Q1 "Share Wi-Fi").
  component BackButton: Item {
    signal clicked()
    width: 16
    height: 22
    Kit.SgIcon {
      anchors.verticalCenter: parent.verticalCenter
      size: 16
      name: "chevronLeft"
      color: backMouse.containsMouse ? Kit.SgTheme.text : Kit.SgTheme.muted
    }
    MouseArea {
      id: backMouse
      anchors.fill: parent
      anchors.margins: -6
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: parent.clicked()
    }
  }
  component DetailValue: InfoValue {
    property bool copyable: false
    property string tooltipText: PebbleText.t("Copy to clipboard")

    Layout.fillWidth: true
    horizontalAlignment: Text.AlignRight

    MouseArea {
      id: valueMouse
      anchors.fill: parent
      enabled: copyable && parent.text !== ""
      hoverEnabled: enabled
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: root.copyToClipboard(parent.text)
    }

    PanelToolTip {
      visible: valueMouse.enabled && valueMouse.containsMouse
      text: tooltipText
      fontFamily: root.bar.fontFamily
    }
  }

  component InfoLabel: Text {
    textFormat: Text.PlainText
    color: root.bar.foreground
    opacity: 0.6
    font.family: root.bar.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  component InfoValue: Text {
    textFormat: Text.PlainText
    color: root.bar.foreground
    font.family: root.bar.fontFamily
    font.pixelSize: Style.font.bodySmall
  }
}
