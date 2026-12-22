import "../denon.bar/i18n"
import "../denon.bar/panels" as Motion
import "../denon.bar/panels" as Kit
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "omarchy.weather"
  ipcTarget: "omarchy.weather"
  manageIpc: false

  property var anchorItem: null
  property bool openedFromHotkey: false

  // The bar tracks the widget mounted in its slot — BarWidget.qml — not this
  // nested panel. Everything the bar identifies a panel by has to be that
  // widget: the popout coordinator (and with it the open-panel dot under the
  // pill) compares against `slot.activeItem`, and switchPanelFrom looks the
  // slot up the same way.
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  function open() {
    openedFromHotkey = false
    setCenterHoverRevealSuppressed(false)
    root.controller.show()
    locationFile.reload()
    root.refresh()
  }

  function openFromHotkey() {
    openedFromHotkey = true
    root.controller.show()
    locationFile.reload()
    root.refresh()
    // Set after showing, not before: showing hands the popout coordinator
    // over, which closes whichever panel was open, and that close clears the
    // shared flag. Deferring means the panel taking over always wins, while
    // a handoff to a panel that does not manage the flag still leaves it
    // cleared rather than stuck on.
    Qt.callLater(function() {
      if (root.opened) setCenterHoverRevealSuppressed(true)
    })
  }

  function close() {
    setCenterHoverRevealSuppressed(false)
    if (root.editingLocation) root.cancelEditingLocation()
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.openFromHotkey()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function setCenterHoverRevealSuppressed(value) {
    if (root.bar && typeof root.bar.pebbleSetRevealSuppressed === "function")
      root.bar.pebbleSetRevealSuppressed(value)
    else if (root.bar && typeof root.bar.setCenterHoverRevealSuppressed === "function")
      root.bar.setCenterHoverRevealSuppressed(value)
    else if (root.bar && "centerHoverRevealSuppressed" in root.bar)
      root.bar.centerHoverRevealSuppressed = value
  }

  // Parsed wttr.in j1 response. Kept on failure so stale data stays visible.
  property var report: null
  property var dailyForecastReport: null
  property string wttrLocation: ""

  // Configured location, read from the weather.json state file (owned by
  // omarchy-weather-location). The query is the wttr.in path segment
  // (coordinates when stored, else the encoded name); empty means IP
  // auto-detect. The watch makes hand edits take effect live.
  property var configuredLocationState: ({ name: "", latitude: null, longitude: null })
  readonly property string configuredLocation: configuredLocationState.name
  readonly property string locationQuery: Model.wttrLocationQuery(configuredLocationState.name, configuredLocationState.latitude, configuredLocationState.longitude)

  // Keep the previous report visible while the new location loads. The
  // editor remains open with a spinner, so stale data is never presented
  // under the newly configured location label.
  onLocationQueryChanged: {
    if (savingLocation) savingLocationQueryStarted = true
    forecastRetries = 0
    dailyForecastRetries = 0
    forecastProc.running = false
    dailyForecastProc.running = false
    Qt.callLater(refresh)
  }

  property FileView locationFile: FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/settings/weather.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.configuredLocationState = Model.parseLocationFile(text())
    onLoadFailed: root.configuredLocationState = Model.parseLocationFile("")
  }

  // The first read can race shell startup (observed sporadically), leaving a
  // stored location unhonored until the next file write. One delayed reload
  // self-corrects; if the first read was fine it's a no-op, since identical
  // state doesn't change locationQuery and so triggers no refetch.
  Timer {
    interval: 1500
    running: true
    onTriggered: locationFile.reload()
  }

  property int forecastRetries: 0
  property int dailyForecastRetries: 0

  // Click-to-edit state for the location label.
  property bool editingLocation: false
  property bool savingLocation: false
  property bool savingLocationQueryStarted: false
  property var locationSuggestions: []
  property int suggestionIndex: 0
  property string geocodePendingQuery: ""
  property string geocodeActiveQuery: ""

  // Shared hero/bar icon state, updated with each successful weather response.
  property string label: ""

  // wttr's current conditions when available; open-meteo's (bundled with the
  // much faster daily forecast fetch) fill the hero while wttr is in flight.
  readonly property bool hasConfiguredCoordinates: !isNaN(parseFloat(String(configuredLocationState.latitude))) && !isNaN(parseFloat(String(configuredLocationState.longitude)))
  readonly property var openMeteoCurrent: Model.openMeteoCurrentCondition(dailyForecastReport)
  readonly property var current: (hasConfiguredCoordinates && openMeteoCurrent) ? openMeteoCurrent : ((report && report.current_condition && report.current_condition[0]) ? report.current_condition[0] : openMeteoCurrent)
  readonly property var areaInfo: report && report.nearest_area && report.nearest_area[0] ? report.nearest_area[0] : null
  readonly property var forecastDays: buildForecastDays()
  readonly property string reportCountry: areaInfo && areaInfo.country && areaInfo.country[0] ? areaInfo.country[0].value : ""

  readonly property bool useImperial: Model.shouldUseImperial(setting("unit", ""), Qt.locale().name, reportCountry)

  // Auto-refresh interval in minutes; clamped to a sane minimum.
  readonly property int refreshMinutes: Math.max(1, parseInt(setting("refreshMinutes", 15), 10) || 15)

  readonly property string reportLocation:  configuredLocation || wttrLocation || (areaInfo && areaInfo.areaName && areaInfo.areaName[0] ? areaInfo.areaName[0].value : "")
  readonly property string reportTempNum:   current ? String(useImperial ? current.temp_F : current.temp_C) : ""
  readonly property string tempUnit:        "°" + (useImperial ? "F" : "C")
  readonly property string reportFeels:     current ? formatTemp(useImperial ? current.FeelsLikeF : current.FeelsLikeC) : ""
  readonly property string reportWind:      current ? (useImperial ? (current.windspeedMiles + " mph") : (current.windspeedKmph + " km/h")) : ""
  readonly property string reportHumidity:  current ? (current.humidity + "%") : ""

  // ---- Paper Q2 read-outs: a condition word and a line icon per weather
  //      code (Open-Meteo WMO codes, or wttr's), and the hourly strip.
  function omKind(code, night) {
    var c = parseInt(String(code === null || code === undefined ? "-1" : code), 10)
    if (c === 0) return night ? "night" : "sun"
    if (c === 1 || c === 2) return night ? "night" : "partly"
    if (c === 3) return "cloud"
    if (c === 45 || c === 48) return "fog"
    if (c >= 51 && c <= 57) return "drizzle"
    if ((c >= 61 && c <= 67) || (c >= 80 && c <= 82)) return "rain"
    if ((c >= 71 && c <= 77) || c === 85 || c === 86) return "snow"
    if (c >= 95) return "storm"
    return "cloud"
  }
  function wttrKind(code) {
    var c = parseInt(String(code || "0"), 10)
    if (c === 113) return "sun"
    if (c === 116) return "partly"
    if (c === 119 || c === 122) return "cloud"
    if (c === 143 || c === 248 || c === 260) return "fog"
    if ([176, 263, 266, 293, 353].indexOf(c) >= 0) return "drizzle"
    if ([200, 386, 389, 392, 395].indexOf(c) >= 0) return "storm"
    if ([179, 227, 230, 323, 326, 329, 332, 335, 338, 368, 371, 182, 185, 281, 284, 311, 314, 317, 320, 350, 362, 365, 374, 377].indexOf(c) >= 0) return "snow"
    return "rain"
  }
  readonly property var kindWords: ({ sun: PebbleText.t("Sunny"), night: PebbleText.t("weather.clear", "Clear"), partly: PebbleText.t("Partly cloudy"), cloud: PebbleText.t("Cloudy"), fog: PebbleText.t("Fog"), drizzle: PebbleText.t("Drizzle"), rain: PebbleText.t("Rain"), snow: PebbleText.t("Snow"), storm: PebbleText.t("Storm") })
  readonly property var kindPaths: ({
    sun: "M8,12a4,4 0 1 0 8,0a4,4 0 1 0 -8,0M12 3v2M12 19v2M3 12h2M19 12h2M5.6 5.6 7 7M17 17l1.4 1.4M18.4 5.6 17 7M7 17l-1.4 1.4",
    night: "M20 14.5A8 8 0 0 1 9.5 4a8 8 0 1 0 10.5 10.5z",
    partly: "M9 3v1.5M3.6 5.6l1 1M2 11h1.5M14.4 5.6l-1 1M5.6 11a3.5 3.5 0 0 1 6.6-1.6M9 20a4 4 0 0 1-.4-7.97A5 5 0 0 1 18 13.3a3.4 3.4 0 0 1-.4 6.7z",
    cloud: "M7 18.5a4.5 4.5 0 0 1-.6-8.96A6 6 0 0 1 18 10.8a3.9 3.9 0 0 1-.5 7.7z",
    fog: "M7 13a4 4 0 0 1-.5-7.97A5.5 5.5 0 0 1 17 6.5a3.25 3.25 0 0 1 0 6.5zM4 17h16M7 20.5h10",
    drizzle: "M7 15a4 4 0 0 1-.5-7.97A5.5 5.5 0 0 1 17 8.5 3.25 3.25 0 0 1 17 15zM8 19h.01M12 20h.01M16 19h.01",
    rain: "M7 15a4 4 0 0 1-.5-7.97A5.5 5.5 0 0 1 17 8.5 3.25 3.25 0 0 1 17 15zM8 18.5v2M12 18.5v2M16 18.5v2",
    snow: "M7 15a4 4 0 0 1-.5-7.97A5.5 5.5 0 0 1 17 8.5 3.25 3.25 0 0 1 17 15zM8 19h.01M12 21h.01M16 19h.01M10 20.5h.01M14 20.5h.01",
    storm: "M7 15a4 4 0 0 1-.5-7.97A5.5 5.5 0 0 1 17 8.5 3.25 3.25 0 0 1 17 15zM12.5 15l-2 3.5h3l-2 3.5"
  })
  readonly property string currentKind: {
    if (!current) return ""
    if (current.openMeteoWeatherCode !== undefined && current.openMeteoWeatherCode !== null)
      return omKind(current.openMeteoWeatherCode, Number(current.isDay) === 0)
    return current.weatherCode !== undefined ? wttrKind(current.weatherCode) : "cloud"
  }
  function dayKind(day) {
    if (!day) return "cloud"
    if (day.openMeteoWeatherCode !== undefined && day.openMeteoWeatherCode !== null) return omKind(day.openMeteoWeatherCode, false)
    if (!day.hourly || day.hourly.length === 0) return "cloud"
    var best = day.hourly[0], bestDist = 9999
    for (var i = 0; i < day.hourly.length; ++i) {
      var dist = Math.abs(parseInt(String(day.hourly[i].time || "0"), 10) - 1200)
      if (dist < bestDist) { bestDist = dist; best = day.hourly[i] }
    }
    return wttrKind(best.weatherCode)
  }
  // Now plus the next five hours, from Open-Meteo's hourly block.
  readonly property var hourlyStrip: {
    if (!current) return []
    var out = [{ label: PebbleText.t("Now"), kind: currentKind, temp: reportTempNum + "°", now: true }]
    var h = dailyForecastReport && dailyForecastReport.hourly ? dailyForecastReport.hourly : null
    if (!h || !h.time) {
      // No Open-Meteo hours (offline or slow): wttr's three-hourly steps.
      var days = report && report.weather ? report.weather : []
      var nowMs = Date.now()
      for (var d = 0; d < days.length && out.length < 6; d++) {
        var hrs = days[d].hourly || []
        for (var k = 0; k < hrs.length && out.length < 6; k++) {
          var hhmm = parseInt(String(hrs[k].time || "0"), 10)
          var at = new Date(String(days[d].date) + "T" + ("0" + Math.floor(hhmm / 100)).slice(-2) + ":00:00")
          if (isNaN(at.getTime()) || at.getTime() <= nowMs) continue
          out.push({
            label: Qt.formatTime(at, PebbleText.t("h AP")),
            kind: wttrKind(hrs[k].weatherCode),
            temp: String(useImperial ? hrs[k].tempF : hrs[k].tempC) + "°",
            now: false
          })
        }
      }
      return out.length > 1 ? out : []
    }
    for (var i = 1; i < h.time.length && out.length < 6; i++) {
      var c = h.temperature_2m ? h.temperature_2m[i] : null
      if (c === null || c === undefined) continue
      var t = new Date(String(h.time[i]))
      out.push({
        label: isNaN(t.getTime()) ? "" : Qt.formatTime(t, PebbleText.t("h AP")),
        kind: omKind(h.weather_code ? h.weather_code[i] : 3, h.is_day ? Number(h.is_day[i]) === 0 : false),
        temp: Model.roundedTemp(useImperial ? Model.celsiusToFahrenheit(c) : c) + "°",
        now: false
      })
    }
    return out
  }
  readonly property string currentWord: {
    if (!current) return ""
    if (!PebbleText.italian && current.weatherDesc && current.weatherDesc[0] && !(current.openMeteoWeatherCode !== undefined && current.openMeteoWeatherCode !== null))
    {
      var w = String(current.weatherDesc[0].value || "").trim().toLowerCase()
      return w.charAt(0).toUpperCase() + w.slice(1)
    }
    return kindWords[currentKind] || ""
  }

  function refresh() {
    // Each full refresh cycle gets a fresh retry budget, so an earlier
    // exhausted round (e.g. waking with the network still down) doesn't
    // starve retries for the rest of the session.
    forecastRetries = 0
    dailyForecastRetries = 0
    if (!forecastProc.running) forecastProc.running = true
    if (root.locationQuery === "" && !locationProc.running) locationProc.running = true
    // With stored coordinates this fetches open-meteo right away — no need
    // to wait for the slow wttr response. Without them it's a no-op until
    // wttr reports the detected area.
    refreshDailyForecast(null)
  }

  function refreshDailyForecast(sourceReport) {
    if (dailyForecastProc.running) return

    var lat = parseFloat(String(root.configuredLocationState.latitude))
    var lon = parseFloat(String(root.configuredLocationState.longitude))
    if (isNaN(lat) || isNaN(lon)) {
      var area = sourceReport && sourceReport.nearest_area && sourceReport.nearest_area[0] ? sourceReport.nearest_area[0] : root.areaInfo
      if (!area) return
      lat = parseFloat(String(area.latitude || ""))
      lon = parseFloat(String(area.longitude || ""))
    }
    if (isNaN(lat) || isNaN(lon)) return

    var url = "https://api.open-meteo.com/v1/forecast"
      + "?latitude=" + encodeURIComponent(String(lat))
      + "&longitude=" + encodeURIComponent(String(lon))
      + "&daily=weather_code,temperature_2m_max,temperature_2m_min"
      + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"
      + "&hourly=temperature_2m,weather_code,is_day"
      + "&forecast_hours=6"
      + "&forecast_days=4"
      + "&timezone=auto"
    dailyForecastProc.command = ["curl", "-fsS", "--max-time", "5", url]
    dailyForecastProc.running = true
  }

  // ---- Location editing. Clicking the location label swaps it for a search
  //      field; picking a geocoded suggestion persists name + coordinates to
  //      the module's shell.json entry. An empty commit returns to auto.
  function startEditingLocation() {
    editingLocation = true
    savingLocation = false
    savingLocationQueryStarted = false
    locationSuggestions = []
    suggestionIndex = 0
    Qt.callLater(function() {
      locationBox.text = root.configuredLocation
      locationBox.input.selectAll()
      locationBox.focusField()
    })
  }

  function cancelEditingLocation() {
    editingLocation = false
    savingLocation = false
    savingLocationQueryStarted = false
    locationSuggestions = []
    geocodeDebounce.stop()
    Qt.callLater(function() { if (keyCatcher) keyCatcher.forceActiveFocus() })
  }

  function commitLocation() {
    var location = Model.locationCommit(locationBox.text, locationSuggestions, suggestionIndex)
    if (location.name === "") {
      clearLocation()
      return
    }
    savingLocation = true
    savingLocationQueryStarted = false
    configuredLocationState = {
      name: location.name,
      latitude: location.latitude,
      longitude: location.longitude
    }
    persistLocation(location.name, location.latitude, location.longitude)
  }

  function clearLocation() {
    persistLocation("", null, null)
    wttrLocation = ""
    cancelEditingLocation()
  }

  function pickSuggestion(suggestion) {
    if (!suggestion) return
    savingLocation = true
    savingLocationQueryStarted = false
    configuredLocationState = {
      name: suggestion.name,
      latitude: suggestion.latitude,
      longitude: suggestion.longitude
    }
    persistLocation(suggestion.name, suggestion.latitude, suggestion.longitude)
  }

  function finishSavingLocation() {
    if (savingLocation && savingLocationQueryStarted) cancelEditingLocation()
  }

  function persistLocation(name, latitude, longitude) {
    if (name && latitude !== null && longitude !== null)
      locationSaveProc.command = ["omarchy-weather-location", "--set", name, latitude + "," + longitude]
    else if (name)
      locationSaveProc.command = ["omarchy-weather-location", "--set", name]
    else
      locationSaveProc.command = ["omarchy-weather-location", "--clear"]
    locationSaveProc.running = true
  }

  // Debounced geocoding. Only one curl runs at a time; if the query moved on
  // while a fetch was in flight, the latest query is fetched right after.
  function requestGeocode() {
    var query = locationBox.text.trim()
    if (query.length < 2) {
      locationSuggestions = []
      return
    }
    geocodePendingQuery = query
    if (!geocodeProc.running) startGeocode()
  }

  function startGeocode() {
    geocodeActiveQuery = geocodePendingQuery
    geocodeProc.command = ["curl", "-fsS", "--max-time", "5",
      "https://geocoding-api.open-meteo.com/v1/search?name=" + encodeURIComponent(geocodeActiveQuery) + (PebbleText.italian ? "&count=5&language=it&format=json" : "&count=5&language=en&format=json")]
    geocodeProc.running = true
  }

  function buildForecastDays() {
    return Model.buildForecastDays(report, dailyForecastReport, Qt.formatDate(new Date(), "yyyy-MM-dd"))
  }

  function openMeteoForecastDays() {
    return Model.openMeteoForecastDays(dailyForecastReport, Qt.formatDate(new Date(), "yyyy-MM-dd"))
  }

  function wttrNextForecastDays() {
    return Model.wttrNextForecastDays(report, Qt.formatDate(new Date(), "yyyy-MM-dd"))
  }

  function isFutureForecastDate(dateString) {
    return Model.isFutureForecastDate(dateString, Qt.formatDate(new Date(), "yyyy-MM-dd"))
  }

  function roundedTemp(value) {
    return Model.roundedTemp(value)
  }

  function celsiusToFahrenheit(value) {
    return Model.celsiusToFahrenheit(value)
  }

  function formatTemp(value) {
    return Model.formatTemp(value, useImperial)
  }

  function dayName(dateString) {
    return Model.dayName(dateString, function(date) { return date.toLocaleDateString(PebbleText.locale, "dddd") })
  }

  // Bare degree value (no unit letter), used in the forecast row.
  function bareTempForDay(day, kind) {
    return Model.bareTempForDay(day, kind, useImperial)
  }

  // Representative icon for a forecast day: the hourly entry nearest noon.
  function dayIcon(day) {
    return Model.dayIcon(day)
  }

  function iconForOpenMeteoCode(code) {
    return Model.iconForOpenMeteoCode(code)
  }

  // Mirrors omarchy-weather-icon's wttr.in code → nerd-font glyph mapping.
  function iconForCode(code, night) {
    return Model.iconForCode(code, night)
  }

  Process {
    id: forecastProc
    command: ["curl", "-fsS", "--max-time", "10", "https://wttr.in/" + root.locationQuery + "?format=j1"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "").trim()
        if (!raw) {
          root.scheduleForecastRetry()
          return
        }
        try {
          var parsed = JSON.parse(raw)
          root.report = parsed
          if (!root.hasConfiguredCoordinates)
            root.label = Model.provisionalCurrentIcon(parsed.current_condition && parsed.current_condition[0], root.label)
          root.forecastRetries = 0
          if (Model.weatherResponseCompletesSave(root.hasConfiguredCoordinates, "wttr"))
            root.finishSavingLocation()
          // Stored coordinates already drove the fast open-meteo fetch from
          // refresh(); only auto-detect needs the area wttr reported.
          if (isNaN(parseFloat(String(root.configuredLocationState.latitude))))
            root.refreshDailyForecast(parsed)
        } catch (e) {
          // Keep last-good report visible, but try again shortly.
          root.scheduleForecastRetry()
        }
      }
    }
  }

  // wttr.in can be slow or flaky, especially for a location it hasn't
  // cached yet. Retry a few times before leaving it to the refresh timer.
  function scheduleForecastRetry() {
    if (forecastRetries >= 3) return
    forecastRetries++
    forecastRetryTimer.restart()
  }

  Timer {
    id: forecastRetryTimer
    interval: 2500
    onTriggered: if (!forecastProc.running) forecastProc.running = true
  }

  // With configured coordinates this fetch is the only thing that updates the
  // bar icon, so a dropped response (e.g. waking before the network is back)
  // must retry rather than wait out the refresh timer with a stale icon.
  function scheduleDailyForecastRetry() {
    if (dailyForecastRetries >= 3) return
    dailyForecastRetries++
    dailyForecastRetryTimer.restart()
  }

  Timer {
    id: dailyForecastRetryTimer
    interval: 2500
    onTriggered: root.refreshDailyForecast(null)
  }

  Process {
    id: dailyForecastProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "").trim()
        if (!raw) {
          root.scheduleDailyForecastRetry()
          return
        }
        try {
          var parsed = JSON.parse(raw)
          var parsedCurrent = Model.openMeteoCurrentCondition(parsed)
          root.dailyForecastReport = parsed
          root.label = Model.currentIcon(parsedCurrent, root.label)
          root.dailyForecastRetries = 0
          if (Model.weatherResponseCompletesSave(root.hasConfiguredCoordinates, "open-meteo"))
            root.finishSavingLocation()
        } catch (e) {
          // Keep last-good daily forecast visible, but try again shortly.
          root.scheduleDailyForecastRetry()
        }
      }
    }
  }

  Process {
    id: geocodeProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.locationSuggestions = root.editingLocation ? Model.parseGeocodingResults(text) : []
        root.suggestionIndex = 0
        if (root.geocodePendingQuery !== root.geocodeActiveQuery) Qt.callLater(root.startGeocode)
      }
    }
  }

  Timer {
    id: geocodeDebounce
    interval: 300
    onTriggered: root.requestGeocode()
  }

  Process {
    id: locationSaveProc
    onExited: function(exitCode) {
      if (exitCode !== 0 || !root.savingLocation) return

      // FileView handles changed locations. Explicitly refresh here too so
      // saving the already-active location cannot strand the spinner.
      locationFile.reload()
      if (!root.savingLocationQueryStarted) {
        root.savingLocationQueryStarted = true
        root.forecastRetries = 0
        root.dailyForecastRetries = 0
        forecastProc.running = false
        dailyForecastProc.running = false
        Qt.callLater(root.refresh)
      }
    }
  }

  Process {
    id: locationProc
    command: ["curl", "-fsS", "--max-time", "4", "https://wttr.in/?format=%l"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "").trim()
        if (!raw) return
        root.wttrLocation = raw.split(",")[0]
      }
    }
  }

  Timer {
    id: refreshTimer
    interval: root.refreshMinutes * 60 * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  IpcHandler {
    target: root.ipcTarget

    function open(): void { root.openFromHotkey() }
    function close(): void { root.close() }
    function show(): void { root.openFromHotkey() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function edit(): void { root.openFromHotkey(); root.startEditingLocation() }
  }

  // ---- The card (Paper Q2 "Weather"): header with the place (click to
  //      change it), the temperature big, an hourly strip, three days.
  Motion.PopupPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: true
    focusTarget: keyCatcher
    padding: 18
    contentWidth: panel.fittedContentWidth(340)
    contentHeight: panel.fittedContentHeight(weatherColumn.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: root.editingLocation
      onReturnRequested: root.startEditingLocation()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: weatherColumn
        width: parent.width
        spacing: 16

        Kit.SgCardHeader {
          id: header
          width: parent.width
          title: PebbleText.t("Weather")
          meta: root.editingLocation ? "" : (root.reportLocation || PebbleText.t("Set a place"))
        }

        // ---- Place editor: a search field and geocoded suggestions.
        Column {
          visible: root.editingLocation
          width: parent.width
          spacing: 6
          Kit.SgTextField {
            id: locationBox
            width: parent.width
            small: true
            icon: "search"
            enabled: !root.savingLocation
            placeholderText: root.savingLocation ? PebbleText.t("Loading…") : PebbleText.t("Search city, empty for automatic")
            onTextEdited: if (root.editingLocation && !root.savingLocation) geocodeDebounce.restart()
            onAccepted: root.commitLocation()
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) {
                root.cancelEditingLocation()
                event.accepted = true
              } else if (event.key === Qt.Key_Down) {
                if (root.suggestionIndex < root.locationSuggestions.length - 1) root.suggestionIndex++
                event.accepted = true
              } else if (event.key === Qt.Key_Up) {
                if (root.suggestionIndex > 0) root.suggestionIndex--
                event.accepted = true
              }
            }
          }
          Repeater {
            model: root.editingLocation && !root.savingLocation ? root.locationSuggestions : []
            Kit.SgListRow {
              required property var modelData
              required property int index
              width: parent.width
              compact: true
              label: modelData.name
              value: modelData.description || ""
              armed: index === root.suggestionIndex
              onClicked: root.pickSuggestion(modelData)
            }
          }
          Row {
            spacing: 8
            Kit.SgButton { small: true; kind: "ghost"; text: PebbleText.t("Automatic"); enabled: !root.savingLocation; onClicked: root.clearLocation() }
            Kit.SgButton { small: true; kind: "ghost"; text: PebbleText.t("Cancel"); onClicked: root.cancelEditingLocation() }
          }
        }

        // ---- Now
        Item {
          width: parent.width
          height: 58
          Kit.SgBigValue {
            width: parent.width - 58
            anchors.verticalCenter: parent.verticalCenter
            value: root.current ? root.reportTempNum + "°" : "—"
            caption: root.current
              ? (root.currentWord + (root.reportFeels ? PebbleText.t(" · feels like ") + String(root.reportFeels).replace(/[CF]$/, "") : ""))
              : PebbleText.t("Fetching forecast…")
          }
          Kit.SgIcon {
            visible: root.currentKind !== ""
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            path: root.kindPaths[root.currentKind] || ""
            size: 44
            stroke: 1.3
            color: Kit.SgTheme.textSoft
          }
        }

        Kit.SgSeparator { visible: root.hourlyStrip.length > 0; width: parent.width }

        // ---- Hourly strip
        Row {
          id: hourly
          visible: root.hourlyStrip.length > 0
          width: parent.width
          Repeater {
            model: root.hourlyStrip
            Column {
              required property var modelData
              width: hourly.width / Math.max(1, root.hourlyStrip.length)
              spacing: 8
              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: modelData.label
                color: modelData.now ? Kit.SgTheme.text : Kit.SgTheme.faint
                font.family: Kit.SgTheme.mono
                font.pixelSize: 11
              }
              Kit.SgIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                path: root.kindPaths[modelData.kind] || ""
                color: modelData.now ? Kit.SgTheme.text : Kit.SgTheme.muted
              }
              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: modelData.temp
                color: modelData.now ? Kit.SgTheme.text : Kit.SgTheme.textSoft
                font.family: Kit.SgTheme.font
                font.pixelSize: 13
                font.weight: Font.Medium
              }
            }
          }
        }

        Kit.SgSeparator { visible: root.forecastDays.length > 0; width: parent.width }

        // ---- Next days
        Column {
          visible: root.forecastDays.length > 0
          width: parent.width
          spacing: 2
          Repeater {
            model: root.forecastDays
            Row {
              required property var modelData
              readonly property string kind: root.dayKind(modelData)
              x: 9
              width: parent.width - 18
              height: 34
              spacing: 10
              Text {
                width: 34
                anchors.verticalCenter: parent.verticalCenter
                text: String(root.dayName(modelData.date)).slice(0, 3)
                color: Kit.SgTheme.textSoft
                font.family: Kit.SgTheme.font
                font.pixelSize: 13
                font.weight: Font.Medium
              }
              Kit.SgIcon {
                anchors.verticalCenter: parent.verticalCenter
                path: root.kindPaths[parent.kind] || ""
              }
              Text {
                width: parent.width - 34 - 16 - 28 - 28 - 40
                anchors.verticalCenter: parent.verticalCenter
                text: root.kindWords[parent.kind] || ""
                elide: Text.ElideRight
                color: Kit.SgTheme.muted
                font.family: Kit.SgTheme.font
                font.pixelSize: 13
              }
              Text {
                width: 28
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignRight
                text: root.bareTempForDay(modelData, "min")
                color: Kit.SgTheme.faint
                font.family: Kit.SgTheme.mono
                font.pixelSize: 12
              }
              Text {
                width: 28
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignRight
                text: root.bareTempForDay(modelData, "max")
                color: Kit.SgTheme.text
                font.family: Kit.SgTheme.mono
                font.pixelSize: 12
              }
            }
          }
        }
      }

      // The place in the header is the button that changes it.
      MouseArea {
        visible: !root.editingLocation
        x: weatherColumn.width / 2
        y: 0
        width: weatherColumn.width / 2
        height: header.height
        cursorShape: Qt.PointingHandCursor
        onClicked: root.startEditingLocation()
      }
    }
  }
}
