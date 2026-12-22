import "../i18n"
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

PanelWindow {
  id: host

  // A number that follows `to` on a spring instead of a timed tween (after
  // shoji-bar-4): a change of `to` mid-flight keeps the current velocity, so
  // interrupted motion never restarts or jumps. Integrated per real frame in
  // small substeps; idle once at rest. `active: false`, or animations turned
  // off, makes it follow `to` at once. Defined in this file (not as a shared
  // type) so a running shell never has to discover a new file to load it.
  component Spring: Item {
    id: spring
    visible: false

    property real to: 0
    property real value: 0
    property real velocity: 0
    property real stiffness: 420
    // Damping ratio: 1 settles without overshoot, below 1 overshoots a little.
    property real ratio: 1
    property bool active: true
    // Rest thresholds, in the value's own units (px by default).
    property real epsilon: 0.05

    readonly property real damping: 2 * ratio * Math.sqrt(stiffness)
    readonly property bool moving: value !== to || velocity !== 0

    function snap() { value = to; velocity = 0 }

    function step(dt) {
      var n = Math.max(1, Math.ceil(dt / 0.004)), h = dt / n
      var x = value, v = velocity, goal = to, k = stiffness, c = damping
      for (var i = 0; i < n; i++) {
        v += (k * (goal - x) - c * v) * h
        x += v * h
      }
      if (Math.abs(goal - x) < epsilon && Math.abs(v) < epsilon * 20) { x = goal; v = 0 }
      velocity = v
      value = x
    }

    onToChanged: if (!active || Style.duration(100) === 0) snap()
    onActiveChanged: if (!active) snap()
    Connections {
      target: Style
      function onReduceMotionChanged() { if (Style.reduceMotion) spring.snap() }
    }
    Component.onCompleted: snap()

    FrameAnimation {
      running: spring.active && spring.moving
      onTriggered: spring.step(Math.min(frameTime > 0 ? frameTime : 1 / 60, 1 / 30))
    }
  }

  property var panel: null
  property var outgoing: null
  property bool shown: false
  property bool ready: false
  property bool focusEnabled: false
  property bool focusPrimed: false
  // Where the reveal is heading (1 open, 0 closed); `reveal` springs after it.
  property real revealTarget: 0
  readonly property real reveal: revealSpring.value
  property real incomingAlpha: 1
  property real outgoingAlpha: 0
  readonly property bool cardHovered: cardHover.hovered
  readonly property rect cardGeometry: Qt.rect(card.x, card.y, card.width, card.height)
  // Pebble Shell drawers (see PopupPanel.attached): the card is drawn as part
  // of the shell, a flat rail side with concave necks into the rail.
  readonly property bool attached: !!(panel && panel.attached)
  readonly property bool railLeft: !panel || panel.barPos !== "right"
  readonly property bool railVertical: !panel || panel.railVertical
  // Rail edge the drawer grows from: +1 grows toward larger x / y (left or
  // top rail), -1 toward smaller (right or bottom rail).
  readonly property int growSign: !panel ? 1 : (panel.barPos === "right" || panel.barPos === "bottom") ? -1 : 1
  readonly property bool fan: attached && panel.shape === "fan"
  readonly property int fanSX: panel ? panel.fanSX : 1
  readonly property int fanSY: panel ? panel.fanSY : 1
  // A mirrored fan turns its arcs the other way round.
  readonly property bool fanFlip: fanSX * fanSY < 0
  readonly property color drawerColor: attached && panel.shellBar ? panel.shellBar.shellSurface : "transparent"
  screen: panel ? panel.popupScreen : null
  visible: shown || reveal > 0
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  anchors { top: true; bottom: true; left: true; right: true }
  WlrLayershell.namespace: "denon-bar-panel"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: shown && focusEnabled ? (focusPrimed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive) : WlrKeyboardFocus.None

  function primeFocus() {
    focusEnabled = true
    focusPrimed = false
    focusTimer.restart()
    Qt.callLater(function() { if (host.shown && host.panel && host.panel.focusTarget) host.panel.focusTarget.forceActiveFocus() })
  }
  function releaseOutgoing() {
    if (outgoing && outgoing !== panel) outgoing.park()
    outgoing = null
  }
  function present(next, hover) {
    var switching = shown && panel && panel !== next && screen === next.popupScreen
    contentFade.stop()
    releaseOutgoing()
    if (panel && panel !== next) {
      if (switching) {
        outgoing = panel
        outgoing.body.parent = oldContent
        outgoing.body.enabled = false
      } else panel.park()
    }
    if (!switching) ready = false
    panel = next
    next.body.parent = newContent
    next.body.visible = true
    next.body.enabled = true
    incomingAlpha = switching ? 0 : 1
    outgoingAlpha = switching ? 1 : 0
    if (switching) contentFade.start()
    shown = true
    revealTarget = 1
    Qt.callLater(function() { host.ready = true })
    if (!hover) primeFocus()
    else if (!switching) { focusEnabled = false; focusTimer.stop() }
    else if (focusEnabled) Qt.callLater(function() { if (host.panel && host.panel.focusTarget) host.panel.focusTarget.forceActiveFocus() })
  }
  function dismiss() {
    shown = false
    revealTarget = 0
    focusEnabled = false
    focusTimer.stop()
  }
  function forget(removed) {
    if (outgoing === removed) outgoing = null
    if (panel !== removed) return
    contentFade.stop()
    panel = null
    shown = false
    revealTarget = 0
  }
  onBackingWindowVisibleChanged: if (backingWindowVisible && shown && focusEnabled) primeFocus()
  // Open and close are springs, so a panel closed while still opening (or
  // reopened while closing) turns around from where it is, at the speed it
  // has, instead of restarting a tween. The drawer and rail move together.
  // Critical damping keeps text and the frame edge from bouncing past rest.
  Spring {
    id: revealSpring
    to: host.revealTarget
    active: !!host.panel
    epsilon: 0.002
    stiffness: host.shown ? 820 : 1550
    ratio: 1
  }
  FrameAnimation {
    running: PanelMotion.profiling
    onTriggered: if (frameTime > 0) PanelMotion.recordFrame(frameTime * 1000)
  }
  Timer { id: focusTimer; interval: 75; onTriggered: host.focusPrimed = true }
  ParallelAnimation {
    id: contentFade
    NumberAnimation { target: host; property: "incomingAlpha"; to: 1; duration: Style.duration(160); easing.type: Easing.OutCubic }
    NumberAnimation { target: host; property: "outgoingAlpha"; to: 0; duration: Style.duration(105); easing.type: Easing.OutCubic }
    onFinished: host.releaseOutgoing()
  }

  MouseArea {
    id: overlayPointer
    property bool overTarget: false
    anchors.fill: parent
    enabled: host.shown
    hoverEnabled: true
    acceptedButtons: Qt.AllButtons
    cursorShape: overTarget ? Qt.PointingHandCursor : Qt.ArrowCursor
    function track(px, py) {
      var name = host.screen ? host.screen.name : ""
      var slot = PanelMotion.slotAt(name, px, py)
      PanelMotion.pointerSlot = slot
      overTarget = !!slot || (host.panel && py <= host.panel.barY + host.panel.barH && !!PanelMotion.clickTargetAt(name, px, py))
      if (slot) { PanelMotion.queueHover(slot); return }
      // Tray icons and other in-module targets open their own drawer.
      var target = PanelMotion.hoverTargetAt(name, px, py)
      if (target) { overTarget = true; PanelMotion.cancelHover(); PanelMotion.queueTarget(target); return }
      PanelMotion.cancelTarget()
      PanelMotion.cancelHover()
      // The bridge between the bar and card is deliberately safe to cross.
      if (host.panel && host.panel.barPos === "top" && px >= card.x && px <= card.x + card.width && py >= host.panel.barY && py <= card.y + card.height) PanelMotion.stay()
      else PanelMotion.leave()
    }
    onPositionChanged: function(mouse) { track(mouse.x, mouse.y) }
    // On map Qt can report an initial (0, 0) before the first motion sample.
    // Keep the opening icon selected until actual pointer movement arrives.
    onEntered: PanelMotion.stay()
    onExited: {
      PanelMotion.pointerSlot = null
      overTarget = false
      if (!cardHover.hovered) PanelMotion.leave()
    }
    onClicked: function(mouse) {
      var target = PanelMotion.clickTargetAt(host.screen ? host.screen.name : "", mouse.x, mouse.y)
      // Clicking the icon of a panel that hover opened keeps it open
      // (hover previews, click commits) instead of toggling it shut.
      var slot = PanelMotion.slotAt(host.screen ? host.screen.name : "", mouse.x, mouse.y)
      if (slot && PanelMotion.commitHover(slot.activeItem)) return
      if (target && typeof target.triggerPress === "function") {
        if (!PanelMotion.slotAt(host.screen.name, mouse.x, mouse.y)) PanelMotion.close()
        target.triggerPress(mouse.button)
      }
      else PanelMotion.close()
    }
    onWheel: function(wheel) {
      var target = PanelMotion.clickTargetAt(host.screen ? host.screen.name : "", wheel.x, wheel.y)
      if (target && typeof target.wheelMoved === "function") target.wheelMoved(wheel.angleDelta.y)
    }
  }

  // Glass surfaces: soft analytic drop shadow under the frosted card (cheap,
  // no offscreen layer, so geometry morphs stay smooth). Kept below the
  // Hyprland blur ignore_alpha so only the card itself gets frosted.
  RectangularShadow {
    visible: !host.attached
    x: card.x; y: card.y + (SolidGlass.on ? 14 : 6) - (1 - host.reveal) * 6
    width: card.width; height: card.height
    radius: card.radius
    blur: SolidGlass.on ? 40 : 28
    spread: SolidGlass.on ? -12 : -4
    color: SolidGlass.on ? Qt.rgba(SolidGlass.shade.r, SolidGlass.shade.g, SolidGlass.shade.b, Math.min(0.48, SolidGlass.shade.a))
         : Qt.rgba(0, 0, 0, Commons.Color.background.hslLightness > 0.5 ? 0.14 : 0.34)
    opacity: host.reveal
  }

  // One path: neck, card with rounded outer corners, neck. Same fill as the
  // shell, so the drawer reads as the rail growing outward.
  // The control corner: a quarter circle out of the rail's bottom corner,
  // necks into the rail and into the bottom frame. Fans open with a turn.
  Shape {
    id: fanShape
    visible: host.fan
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer
    opacity: Math.min(1, host.reveal * 1.6)
    readonly property real fr: card.width
    readonly property real fn: host.panel ? host.panel.neck + 6 : 24
    // The quarter circle's corner (the screen corner it grows from) and the
    // directions it opens in. u runs away from the rail-side edge, v away
    // from the other edge; px/py map (u, v) to the screen.
    readonly property real cx: host.fanSX > 0 ? card.x : card.x + card.width
    readonly property real cy: host.fanSY > 0 ? card.y + card.height : card.y
    function px(u) { return cx + host.fanSX * u }
    function py(v) { return cy - host.fanSY * v }
    readonly property int neckTurn: host.fanFlip ? PathArc.Clockwise : PathArc.Counterclockwise
    readonly property int bodyTurn: host.fanFlip ? PathArc.Counterclockwise : PathArc.Clockwise
    transform: [
      Scale { origin.x: fanShape.cx; origin.y: fanShape.cy; xScale: 0.6 + 0.4 * host.reveal; yScale: 0.6 + 0.4 * host.reveal },
      Rotation { origin.x: fanShape.cx; origin.y: fanShape.cy; angle: -(1 - host.reveal) * 14 * host.fanSX * host.fanSY }
    ]
    ShapePath {
      fillColor: host.drawerColor
      strokeWidth: SolidGlass.on ? 1 : -1
      strokeColor: SolidGlass.on ? SolidGlass.edge : "transparent"
      startX: fanShape.px(0); startY: fanShape.py(fanShape.fr + fanShape.fn)
      PathArc { x: fanShape.px(fanShape.fn); y: fanShape.py(fanShape.fr); radiusX: fanShape.fn; radiusY: fanShape.fn; direction: fanShape.neckTurn }
      PathArc { x: fanShape.px(fanShape.fr); y: fanShape.py(fanShape.fn); radiusX: fanShape.fr; radiusY: fanShape.fr; direction: fanShape.bodyTurn }
      PathArc { x: fanShape.px(fanShape.fr + fanShape.fn); y: fanShape.py(0); radiusX: fanShape.fn; radiusY: fanShape.fn; direction: fanShape.neckTurn }
      PathLine { x: fanShape.px(0); y: fanShape.py(0) }
      PathLine { x: fanShape.px(0); y: fanShape.py(fanShape.fr + fanShape.fn) }
    }
  }

  Shape {
    id: drawerShape
    visible: host.attached && !host.fan && host.railVertical
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer
    opacity: Math.min(1, host.reveal * 1.6)
    readonly property real dx: card.x
    readonly property real dy: card.y
    readonly property real dw: card.width
    readonly property real dh: card.height
    readonly property real dr: Math.min(card.radius, card.width / 2, card.height / 2)
    readonly property real dn: DesktopShape.panel(host.panel ? host.panel.neck : 18)
    transform: [
      Scale { origin.x: host.railLeft ? card.x : card.x + card.width; origin.y: card.y + card.height / 2; xScale: 0.82 + 0.18 * host.reveal; yScale: 0.94 + 0.06 * host.reveal },
      Scale { origin.x: card.x + card.width / 2; xScale: host.railLeft ? 1 : -1 }
    ]
    ShapePath {
      // Side rail: necks above and below the card's rail side.
      fillColor: host.railVertical ? host.drawerColor : "transparent"
      strokeWidth: SolidGlass.on ? 1 : -1
      strokeColor: SolidGlass.on ? SolidGlass.edge : "transparent"
      startX: drawerShape.dx; startY: drawerShape.dy - drawerShape.dn
      PathArc { x: drawerShape.dx + drawerShape.dn; y: drawerShape.dy; radiusX: drawerShape.dn; radiusY: drawerShape.dn; direction: PathArc.Counterclockwise }
      PathLine { x: drawerShape.dx + drawerShape.dw - drawerShape.dr; y: drawerShape.dy }
      PathArc { x: drawerShape.dx + drawerShape.dw; y: drawerShape.dy + drawerShape.dr; radiusX: drawerShape.dr; radiusY: drawerShape.dr }
      PathLine { x: drawerShape.dx + drawerShape.dw; y: drawerShape.dy + drawerShape.dh - drawerShape.dr }
      PathArc { x: drawerShape.dx + drawerShape.dw - drawerShape.dr; y: drawerShape.dy + drawerShape.dh; radiusX: drawerShape.dr; radiusY: drawerShape.dr }
      PathLine { x: drawerShape.dx + drawerShape.dn; y: drawerShape.dy + drawerShape.dh }
      PathArc { x: drawerShape.dx; y: drawerShape.dy + drawerShape.dh + drawerShape.dn; radiusX: drawerShape.dn; radiusY: drawerShape.dn; direction: PathArc.Counterclockwise }
      PathLine { x: drawerShape.dx; y: drawerShape.dy - drawerShape.dn }
    }
  }

  // Top or bottom rail: the same drawer turned a quarter, necks left and
  // right of the card's rail side; a bottom rail mirrors it upward.
  Shape {
    id: hDrawerShape
    visible: host.attached && !host.fan && !host.railVertical
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer
    opacity: Math.min(1, host.reveal * 1.6)
    readonly property real dx: card.x
    readonly property real dy: card.y
    readonly property real dw: card.width
    readonly property real dh: card.height
    readonly property real dr: Math.min(card.radius, card.width / 2, card.height / 2)
    readonly property real dn: DesktopShape.panel(host.panel ? host.panel.neck : 18)
    transform: [
      Scale { origin.x: card.x + card.width / 2; origin.y: host.growSign > 0 ? card.y : card.y + card.height; xScale: 0.94 + 0.06 * host.reveal; yScale: 0.82 + 0.18 * host.reveal },
      Scale { origin.y: card.y + card.height / 2; yScale: host.growSign }
    ]
    ShapePath {
      fillColor: host.drawerColor
      strokeWidth: SolidGlass.on ? 1 : -1
      strokeColor: SolidGlass.on ? SolidGlass.edge : "transparent"
      startX: hDrawerShape.dx - hDrawerShape.dn; startY: hDrawerShape.dy
      PathArc { x: hDrawerShape.dx; y: hDrawerShape.dy + hDrawerShape.dn; radiusX: hDrawerShape.dn; radiusY: hDrawerShape.dn }
      PathLine { x: hDrawerShape.dx; y: hDrawerShape.dy + hDrawerShape.dh - hDrawerShape.dr }
      PathArc { x: hDrawerShape.dx + hDrawerShape.dr; y: hDrawerShape.dy + hDrawerShape.dh; radiusX: hDrawerShape.dr; radiusY: hDrawerShape.dr; direction: PathArc.Counterclockwise }
      PathLine { x: hDrawerShape.dx + hDrawerShape.dw - hDrawerShape.dr; y: hDrawerShape.dy + hDrawerShape.dh }
      PathArc { x: hDrawerShape.dx + hDrawerShape.dw; y: hDrawerShape.dy + hDrawerShape.dh - hDrawerShape.dr; radiusX: hDrawerShape.dr; radiusY: hDrawerShape.dr; direction: PathArc.Counterclockwise }
      PathLine { x: hDrawerShape.dx + hDrawerShape.dw; y: hDrawerShape.dy + hDrawerShape.dn }
      PathArc { x: hDrawerShape.dx + hDrawerShape.dw + hDrawerShape.dn; y: hDrawerShape.dy; radiusX: hDrawerShape.dn; radiusY: hDrawerShape.dn }
      PathLine { x: hDrawerShape.dx - hDrawerShape.dn; y: hDrawerShape.dy }
    }
  }

  // Preserve momentum across a switch and when late content changes size.
  Spring { id: cardX; to: host.panel ? host.panel.cardOrigin.x : 0; active: host.ready; stiffness: 720; ratio: 1 }
  Spring { id: cardY; to: host.panel ? host.panel.cardOrigin.y : 0; active: host.ready; stiffness: 720; ratio: 1 }
  Spring { id: cardW; to: host.panel ? host.panel.contentWidth : 1; active: host.ready; stiffness: 720; ratio: 1 }
  Spring { id: cardH; to: host.panel ? host.panel.contentHeight : 1; active: host.ready; stiffness: 720; ratio: 1 }

  BorderSurface {
    id: card
    x: cardX.value
    y: cardY.value
    width: Math.max(1, cardW.value)
    height: Math.max(1, cardH.value)
    color: host.attached ? "transparent" : Commons.Color.popups.background
    borderSpec: host.attached ? Border.none() : host.panel ? host.panel.borderSpec : Border.surfaceSpec("popups", "border", Commons.Color.popups.border, 2)
    padding: host.panel ? host.panel.padding : 14
    radius: DesktopShape.panel(Style.space(18))
    opacity: host.reveal
    clip: true
    // Grow out of the bar: scale from the top edge plus a short drop. As a
    // shell drawer: grow sideways out of the rail, same as drawerShape.
    transform: [
      Rotation {
        origin.x: host.fanSX > 0 ? 0 : card.width; origin.y: host.fanSY > 0 ? card.height : 0
        angle: host.fan ? -(1 - host.reveal) * 14 * host.fanSX * host.fanSY : 0
      }
      ,
      Scale {
        origin.x: host.fan ? (host.fanSX > 0 ? 0 : card.width)
          : host.attached ? (host.railVertical ? (host.railLeft ? 0 : card.width) : card.width / 2) : card.width / 2
        origin.y: host.fan ? (host.fanSY > 0 ? card.height : 0)
          : host.attached ? (host.railVertical ? card.height / 2 : (host.growSign > 0 ? 0 : card.height)) : 0
        xScale: host.fan ? 0.6 + 0.4 * host.reveal : host.attached ? (host.railVertical ? 0.82 + 0.18 * host.reveal : 0.94 + 0.06 * host.reveal) : 0.96 + 0.04 * host.reveal
        yScale: host.fan ? 0.6 + 0.4 * host.reveal : host.attached ? (host.railVertical ? 0.94 + 0.06 * host.reveal : 0.82 + 0.18 * host.reveal) : 0.96 + 0.04 * host.reveal
      },
      Translate { y: host.attached ? 0 : -(1 - host.reveal) * 6 }
    ]
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: function(mouse) { host.primeFocus(); mouse.accepted = false } }
    HoverHandler {
      id: cardHover
      onHoveredChanged: {
        if (hovered) { PanelMotion.pointerSlot = null; overlayPointer.overTarget = false; PanelMotion.cancelHover(); PanelMotion.stay(); if (!host.focusEnabled) host.primeFocus() }
        else PanelMotion.leave()
      }
    }
    Item {
      id: oldContent
      x: card.contentLeftInset
      y: card.contentTopInset + (host.outgoing ? host.outgoing.returnHeight : 0)
      width: host.outgoing ? host.outgoing.body.width : 0
      height: host.outgoing ? host.outgoing.body.height : 0
      opacity: host.outgoingAlpha
    }
    // Only drawers reached through Settings reserve this row. A regular
    // click, hover or keyboard opening keeps the original drawer geometry.
    Item {
      id: returnRow
      x: card.contentLeftInset
      y: card.contentTopInset
      width: card.width - card.contentLeftInset - card.contentRightInset
      height: host.panel ? host.panel.returnHeight : 0
      visible: height > 0
      enabled: host.shown && visible
      opacity: host.incomingAlpha
      function back() {
        if (!enabled) return
        PanelMotion.close()
        Quickshell.execDetached(["omarchy-shell", "denon.settings", "page", "controls"])
      }
      Shortcut {
        sequence: "Alt+Left"
        enabled: returnRow.enabled && host.focusEnabled
        onActivated: returnRow.back()
      }
      SgButton {
        x: -6
        text: PebbleText.t("Quick controls")
        icon: "arrowLeft"
        kind: "ghost"
        small: true
        tooltip: PebbleText.t("Back to Settings")
        tooltipShortcut: "Alt+Left"
        Accessible.name: PebbleText.t("Back to Quick controls")
        onClicked: returnRow.back()
      }
      Rectangle {
        width: parent.width
        y: parent.height - 6
        height: 1
        color: SgTheme.line
      }
    }
    Item {
      id: newContent
      readonly property real travel: (1 - host.incomingAlpha) * Style.space(8) * host.growSign
      x: card.contentLeftInset - (host.railVertical ? travel : 0)
      y: card.contentTopInset + returnRow.height - (host.railVertical ? 0 : travel)
      width: host.panel ? host.panel.body.width : 0
      height: host.panel ? host.panel.body.height : 0
      opacity: host.incomingAlpha
    }
  }

  Variants {
    model: host.shown ? Quickshell.screens : []
    delegate: Component {
      PanelWindow {
        required property var modelData
        screen: modelData
        visible: host.shown && !!host.screen && modelData.name !== host.screen.name
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        WlrLayershell.namespace: "denon-bar-panel-dismiss"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        MouseArea { anchors.fill: parent; onPressed: PanelMotion.close() }
      }
    }
  }
}
