import "../denon.bar/i18n"
import "../denon.bar/panels" as Geometry
import "../denon.bar/panels" as Motion
import "../denon.bar/panels" as Kit
import Quickshell.Io
import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// The clock's calendar popup: a month grid with ISO week numbers, built to
// sit beside the weather panel — same hero-over-detail composition, same
// spacing scale, same small-caps labels.
//
// The grid is a read-out rather than a picker: today is the only marked
// day, and the only thing that moves is which month is on screen —
// chevrons, the scroll wheel, and the arrow keys all step it.
//
// BarWidget.qml owns the bar label and hands this panel the button to
// anchor against.
Panel {
  id: root
  moduleName: "omarchy.clock"
  ipcTarget: "omarchy.clock"
  manageIpc: false

  property var anchorItem: null

  // The bar tracks the widget mounted in its slot — BarWidget.qml — not this
  // nested panel. Everything the bar identifies a panel by has to be that
  // widget: the popout coordinator (and with it the open-panel dot under the
  // pill) compares against `slot.activeItem`, and switchPanelFrom looks the
  // slot up the same way.
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  // ---- Today. SystemClock keeps this honest across midnight so the
  //      highlight rolls over without the panel being reopened.
  property date today: new Date()
  readonly property string todayKey: Model.keyForDate(today)

  // The month on screen. Stepping moves this and nothing else: the grid is
  // a read-out, not a picker, so there is no per-day cursor to keep in sync.
  property int viewYear: today.getFullYear()
  property int viewMonth: today.getMonth()

  // Local noon, so a first of the month with no midnight (Havana, April 2012)
  // still names its own month; UTC would name the previous one west of Greenwich.
  readonly property date viewDate: new Date(viewYear, viewMonth, 1, 12)
  readonly property bool viewingCurrentMonth: viewYear === today.getFullYear() && viewMonth === today.getMonth()

  // Pinned to today, not to the month being browsed — stepping through the
  // calendar does not change how much of the year is gone.
  readonly property real yearDone: Model.yearProgress(today.getFullYear(), today.getMonth(), today.getDate())
  readonly property int yearDonePercent: Model.yearProgressPercent(today.getFullYear(), today.getMonth(), today.getDate())

  readonly property bool solid: Kit.SolidGlass.on

  // Unset falls through to the locale's own first day, so a fresh install
  // starts out matching the rest of the desktop rather than a hardcoded
  // convention. Clicking the grid's "W" heading writes the choice back to
  // shell.json.
  readonly property int weekStart: Model.normalizedWeekStart(setting("weekStartDay", null), Qt.locale().firstDayOfWeek)
  readonly property var labelLocale: PebbleText.locale
  readonly property string nextWeekStartLabel: labelLocale.dayName(Model.toggledWeekStart(weekStart), Locale.LongFormat)
  readonly property var weekdays: Model.weekdayOrder(weekStart)
  readonly property var weeks: Model.monthGrid(viewYear, viewMonth, weekStart, todayKey)


  // Guarded so the widget renders before the bar is injected (the bar-widget
  // contract instantiates it bare).
  readonly property color contentForeground: bar ? bar.foreground : Commons.Color.foreground
  readonly property string contentFontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property int cellHeight: solid ? 30 : Style.space(34)
  readonly property int weekColumnWidth: solid ? 0 : Style.space(32)
  readonly property int gutterWidth: solid ? 0 : Style.space(16)
  readonly property int gridWidth: Style.space(426)

  function open() {
    refresh()
    root.controller.show()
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
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  // Summoning by hotkey moves no pointer, so a hover the bar was still
  // holding must not keep the center indicators revealed behind the panel.
  function setCenterHoverRevealSuppressed(value) {
    if (root.bar && typeof root.bar.pebbleSetRevealSuppressed === "function")
      root.bar.pebbleSetRevealSuppressed(value)
    else if (root.bar && typeof root.bar.setCenterHoverRevealSuppressed === "function")
      root.bar.setCenterHoverRevealSuppressed(value)
    else if (root.bar && "centerHoverRevealSuppressed" in root.bar)
      root.bar.centerHoverRevealSuppressed = value
  }

  function refresh() {
    calendarScroll.contentY = 0
    root.today = new Date()
    root.goToToday()
    if (!reminderProc.running) reminderProc.running = true
  }

  // ---- Next reminder (Paper Q2). Read once per open from
  //      `omarchy-reminder show --json`; never written from here. Setting
  //      one opens the stock reminder flow.
  property var nextReminder: null
  function updateReminders(raw) {
    var next = null
    try {
      var list = JSON.parse(String(raw || "{}")).reminders || []
      for (var i = 0; i < list.length; i++)
        if (!next || Number(list[i].at) < Number(next.at)) next = list[i]
    } catch (e) {}
    root.nextReminder = next
  }
  Process {
    id: reminderProc
    command: ["omarchy-reminder", "show", "--json"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateReminders(text) }
  }
  Process { id: reminderFlowProc; command: ["omarchy-reminder", "-i"] }
  function setReminder() {
    root.close()
    if (!reminderFlowProc.running) reminderFlowProc.running = true
  }

  function goToToday() {
    root.viewYear = today.getFullYear()
    root.viewMonth = today.getMonth()
  }

  function moveMonth(delta) {
    var next = Model.stepMonth(viewYear, viewMonth, delta)
    root.viewYear = next.year
    root.viewMonth = next.month
  }

  function moveYear(delta) {
    moveMonth(delta * 12)
  }

  // Applied locally first so the panel redraws on the click itself; the
  // shell.json write comes back through the bar as the same value. With no
  // writable entry (the widget is not in the layout) it stays a session-only
  // preference rather than doing nothing. The host widget builds its own
  // entry when the label format is cycled, so it has to be kept in step or
  // it would write this key straight back out from a stale copy.
  function persistSettings(values) {
    var entry = { id: root.moduleName }
    for (var existing in root.settings) if (existing !== "id") entry[existing] = root.settings[existing]
    for (var key in values) entry[key] = values[key]

    root.settings = entry
    if (root.hostWidget && "settings" in root.hostWidget) root.hostWidget.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  function setWeekStart(day) {
    var next = Model.normalizedWeekStart(day, root.weekStart)
    if (next === root.weekStart) return
    persistSettings({ weekStartDay: Model.weekStartSettingName(next) })
  }

  function toggleWeekStart() {
    setWeekStart(Model.toggledWeekStart(root.weekStart))
  }

  function weekdayLabel(weekday) {
    var label = String(labelLocale.dayName(weekday, Locale.ShortFormat)).toUpperCase()
    return solid ? label.charAt(0) : label
  }

  SystemClock {
    id: clock
    precision: SystemClock.Minutes
    // Zero idle cost: the card's clock only ticks while it is open; open()
    // re-reads today, so a midnight passed while closed is caught there.
    enabled: root.opened
    onDateChanged: {
      if (Model.keyForDate(clock.date) === String(root.todayKey)) return
      var followToday = root.viewingCurrentMonth
      root.today = clock.date
      if (followToday) root.goToToday()
    }
  }

  // Pebble keeps the calendar steady across months. Both layouts share
  // navigation, today's clock, the month model, and reminder actions.
  Motion.PopupPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: true
    focusTarget: keyCatcher
    padding: root.solid ? 18 : Style.spacing.popupPadding
    contentWidth: panel.fittedContentWidth(root.solid ? 340 : Style.space(560))
    contentHeight: panel.fittedContentHeight(card.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (dx !== 0) root.moveMonth(dx)
        if (dy !== 0) root.moveYear(dy)
      }
      onActivateRequested: root.goToToday()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "[") root.moveMonth(-1)
        else if (t === "]") root.moveMonth(1)
        else if (t === "{") root.moveYear(-1)
        else if (t === "}") root.moveYear(1)
        else if (t === "t" || t === "T") root.goToToday()
        else if (t === "w" || t === "W") root.toggleWeekStart()
      }

      Flickable {
        id: calendarScroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: card.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: card
          width: root.solid ? calendarScroll.width : Math.min(calendarScroll.width, root.gridWidth)
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: root.solid ? 16 : Style.space(8)

          Item {
            visible: !root.solid
            width: parent.width
            height: hero.implicitHeight
            Column {
              id: hero
              x: Style.space(4)
              spacing: Style.space(1)
              Text {
                text: root.today.toLocaleDateString(PebbleText.locale, "dddd")
                textFormat: Text.PlainText
                color: Commons.Color.accent
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.bodySmall + 1
                font.weight: Font.Medium
              }
              Row {
                spacing: Style.space(7)
                Text {
                  id: heroDate
                  text: root.today.toLocaleDateString(PebbleText.locale, PebbleText.t("MMMM d"))
                  textFormat: Text.PlainText
                  color: heroMouse.containsMouse ? Commons.Color.accent : root.contentForeground
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.display - 1
                  font.weight: Font.DemiBold
                  font.letterSpacing: -0.4
                }
                Text {
                  anchors.baseline: heroDate.baseline
                  text: root.today.getFullYear()
                  textFormat: Text.PlainText
                  color: Util.alpha(root.contentForeground, 0.5)
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.title + 1
                }
              }
            }
            Text {
              anchors.right: parent.right
              anchors.rightMargin: Style.space(4)
              anchors.bottom: parent.bottom
              anchors.bottomMargin: Style.space(2)
              visible: parent.width > hero.width + implicitWidth + Style.space(20)
              text: Qt.formatTime(clock.enabled ? clock.date : root.today, PebbleText.t("h:mm AP"))
              textFormat: Text.PlainText
              color: Util.alpha(root.contentForeground, 0.7)
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.title + 1
            }
            MouseArea {
              id: heroMouse
              anchors.fill: hero
              enabled: !root.viewingCurrentMonth
              hoverEnabled: enabled
              cursorShape: Qt.PointingHandCursor
              onClicked: root.goToToday()
              PanelToolTip {
                visible: heroMouse.containsMouse
                text: PebbleText.t("Back to today")
                fontFamily: root.contentFontFamily
              }
            }
          }

          Kit.SgCardHeader {
            visible: root.solid
            width: parent.width
            title: PebbleText.t("Clock")
            meta: PebbleText.t("Week ") + Model.isoWeek(root.today.getFullYear(), root.today.getMonth(), root.today.getDate())
          }

          Kit.SgBigValue {
            visible: root.solid
            width: parent.width
            readonly property date now: clock.enabled ? clock.date : root.today
            // One format string, so "h" stays 12-hour next to "AP".
            readonly property var parts: Qt.formatTime(now, PebbleText.t("h:mm AP")).split(" ")
            value: parts[0]
            suffix: parts.length > 1 ? parts[1] : ""
            suffixStrong: true
            caption: root.today.toLocaleDateString(PebbleText.locale, PebbleText.t("dddd, MMMM d"))
          }

          Kit.SgSeparator { visible: root.solid; width: parent.width }

          Item {
            width: parent.width
            height: root.solid ? 28 : Style.space(28)
            Text {
              x: root.solid ? 8 : Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              text: root.viewDate.toLocaleDateString(PebbleText.locale, "MMMM yyyy")
              textFormat: Text.PlainText
              color: root.solid ? Kit.SgTheme.text : Util.alpha(root.contentForeground, root.viewingCurrentMonth ? 0.6 : 1)
              font.family: root.solid ? Kit.SgTheme.font : root.contentFontFamily
              font.pixelSize: root.solid ? 13 : Style.font.body + 1
              font.weight: root.solid ? Font.Medium : Font.DemiBold
            }
            Row {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: root.solid ? 4 : 0
              MonthStep { icon: "chevronLeft"; step: -1 }
              MonthStep { icon: "chevron"; step: 1 }
            }
          }

          Item {
            width: parent.width
            height: grid.implicitHeight
            WheelHandler {
              enabled: !calendarScroll.interactive
              onWheel: function(event) {
                if (event.angleDelta.y !== 0) root.moveMonth(event.angleDelta.y > 0 ? -1 : 1)
              }
            }
            Column {
              id: grid
              width: parent.width
              spacing: root.solid ? 6 : Style.space(3)
              readonly property real cell: (width - root.weekColumnWidth - root.gutterWidth) / 7

              Item {
                id: weekdayRow
                width: parent.width
                height: root.solid ? 20 : Style.space(16)
                Row {
                  Text {
                    visible: !root.solid
                    width: root.weekColumnWidth
                    height: weekdayRow.height
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: PebbleText.t("W")
                    color: weekStartMouse.containsMouse ? Commons.Color.accent : Util.alpha(root.contentForeground, 0.36)
                    font.family: root.contentFontFamily
                    font.pixelSize: Style.font.caption
                    font.weight: Font.DemiBold
                  }
                  Item { width: root.gutterWidth; height: weekdayRow.height }
                  Repeater {
                    model: root.weekdays
                    Text {
                      required property var modelData
                      width: grid.cell
                      height: weekdayRow.height
                      horizontalAlignment: Text.AlignHCenter
                      verticalAlignment: Text.AlignVCenter
                      text: root.weekdayLabel(modelData)
                      textFormat: Text.PlainText
                      color: root.solid ? Kit.SgTheme.faint : Util.alpha(root.contentForeground, 0.52)
                      font.family: root.solid ? Kit.SgTheme.mono : root.contentFontFamily
                      font.pixelSize: root.solid ? 11 : Style.font.caption
                      font.weight: root.solid ? Font.Normal : Font.DemiBold
                      font.letterSpacing: root.solid ? 0 : 0.5
                    }
                  }
                }
                MouseArea {
                  id: weekStartMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.toggleWeekStart()
                  Kit.SgTooltip {
                    visible: weekStartMouse.containsMouse
                    text: PebbleText.t("Start weeks on ") + root.nextWeekStartLabel
                  }
                }
              }

              Repeater {
                model: root.weeks
                Row {
                  id: weekRow
                  required property var modelData
                  visible: !root.solid || modelData.days.some(function(d) { return d.inMonth })
                  width: grid.width
                  height: root.cellHeight
                  Text {
                    visible: !root.solid
                    width: root.weekColumnWidth
                    height: root.cellHeight
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: weekRow.modelData.week
                    textFormat: Text.PlainText
                    color: Util.alpha(root.contentForeground, 0.34)
                    font.family: root.contentFontFamily
                    font.pixelSize: Style.font.caption
                  }
                  Item { width: root.gutterWidth; height: root.cellHeight }
                  Repeater {
                    model: weekRow.modelData.days
                    Item {
                      required property var modelData
                      width: grid.cell
                      height: root.cellHeight
                      Rectangle {
                        visible: modelData.today
                        anchors.centerIn: parent
                        width: root.solid ? 30 : Math.max(0, Math.min(parent.width, parent.height) - Style.space(2))
                        height: width
                        radius: root.solid ? 9 : width / 2
                        color: root.solid ? Kit.SgTheme.ink : Commons.Color.accent
                        Kit.SolidEdge { edgeColor: "transparent"; rimColor: Kit.SgTheme.inkTop }
                      }
                      Text {
                        anchors.centerIn: parent
                        text: modelData.day
                        textFormat: Text.PlainText
                        color: root.solid
                          ? (modelData.today ? Kit.SgTheme.inkFg : modelData.inMonth ? Kit.SgTheme.textSoft : Kit.SgTheme.disabled)
                          : modelData.today ? Kit.SgTheme.inkFg : Util.alpha(root.contentForeground, !modelData.inMonth ? 0.22 : modelData.weekend ? 0.55 : 1)
                        font.family: root.solid ? Kit.SgTheme.font : root.contentFontFamily
                        font.pixelSize: root.solid ? 13 : Style.font.body
                        font.weight: modelData.today ? Font.Bold : root.solid ? Font.Normal : Font.Medium
                      }
                    }
                  }
                }
              }
            }

            Rectangle {
              visible: !root.solid
              x: root.weekColumnWidth + Math.round((root.gutterWidth - width) / 2)
              y: weekdayRow.height + grid.spacing
              width: Style.spacing.hairline
              height: parent.height - y
              color: Util.alpha(root.contentForeground, 0.1)
            }
          }

          Kit.SgSeparator { width: parent.width }

          Item {
            visible: !root.solid
            width: parent.width
            height: Math.max(yearLabel.implicitHeight, Style.space(20))
            Text {
              id: yearLabel
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              text: PebbleText.t("Year")
              color: Util.alpha(root.contentForeground, 0.55)
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
              font.weight: Font.Medium
            }
            Text {
              id: yearPercent
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              text: root.yearDonePercent + "%"
              color: yearLabel.color
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
            }
            Rectangle {
              anchors.left: yearLabel.right
              anchors.right: yearPercent.left
              anchors.leftMargin: Style.space(12)
              anchors.rightMargin: Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              height: Style.space(3)
              radius: height / 2
              color: Util.alpha(root.contentForeground, 0.1)
              Rectangle {
                width: Math.round(parent.width * root.yearDone)
                height: parent.height
                radius: parent.radius
                color: Util.alpha(root.contentForeground, 0.5)
              }
            }
          }

          // ---- Next reminder
          Column {
            width: parent.width
            spacing: 2
            Text {
              visible: root.solid
              x: 8
              height: 22
              text: PebbleText.t("Next reminder")
              textFormat: Text.PlainText
              color: Kit.SgTheme.faint
              font.family: Kit.SgTheme.font
              font.pixelSize: 12
              font.weight: Font.Medium
            }
            Item {
              width: parent.width
              height: 34
              readonly property bool has: !!root.nextReminder
              Rectangle {
                anchors.fill: parent
                radius: Kit.SgTheme.radius
                visible: (root.solid && parent.has) || reminderMouse.containsMouse
                color: parent.has ? Kit.SgTheme.ctlFill : Kit.SgTheme.ghostHover
                border.width: parent.has ? 1 : 0
                border.color: Kit.SgTheme.ctlBorder
                Kit.SolidEdge { shown: parent.visible && parent.border.width > 0; edgeColor: "transparent"; rimColor: Kit.SgTheme.ctlTop }
              }
              Row {
                x: root.solid ? 8 : Style.space(3)
                width: parent.width - 2 * x
                height: parent.height
                spacing: 10
                Kit.SgIcon {
                  anchors.verticalCenter: parent.verticalCenter
                  name: root.nextReminder ? "bell" : "plus"
                  color: root.solid ? (root.nextReminder ? Kit.SgTheme.text : Kit.SgTheme.muted) : Commons.Color.accent
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width - 26 - (reminderTime.visible ? reminderTime.width + 10 : 0)
                  text: root.nextReminder ? String(root.nextReminder.label || PebbleText.t("Reminder")) : PebbleText.t("Set a reminder")
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  color: root.nextReminder ? Kit.SgTheme.text : Kit.SgTheme.textSoft
                  font.family: Kit.SgTheme.font
                  font.pixelSize: 13
                  font.weight: Font.Medium
                }
                Text {
                  id: reminderTime
                  visible: !!root.nextReminder
                  anchors.verticalCenter: parent.verticalCenter
                  readonly property date due: root.nextReminder ? new Date(Number(root.nextReminder.at) * 1000) : root.today
                  text: root.nextReminder ? due.toLocaleString(PebbleText.locale, Model.keyForDate(due) === root.todayKey ? PebbleText.t("h:mm AP") : PebbleText.t("MMM d  h:mm AP")) : ""
                  textFormat: Text.PlainText
                  color: Kit.SgTheme.muted
                  font.family: Kit.SgTheme.mono
                  font.pixelSize: 11
                }
              }
              MouseArea {
                id: reminderMouse
                anchors.fill: parent
                enabled: !parent.has
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.setReminder()
              }
            }
          }
        }
      }
    }
  }

  // Small month steps stay aligned to the right edge of the day grid.
  component MonthStep: Item {
    id: stepBtn
    property string icon: ""
    property int step: 1
    width: 24
    height: 24
    Rectangle {
      anchors.fill: parent
      radius: root.solid ? 7 : Kit.SgTheme.radiusSmall
      color: stepMouse.containsMouse ? Kit.SgTheme.ghostHover : "transparent"
    }
    Kit.SgIcon {
      anchors.centerIn: parent
      name: stepBtn.icon
      size: 14
      color: stepMouse.containsMouse ? Kit.SgTheme.text : Kit.SgTheme.muted
    }
    MouseArea {
      id: stepMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.moveMonth(stepBtn.step)
    }
  }
}
