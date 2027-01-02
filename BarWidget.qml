import QtQuick
import Quickshell.Io
import Quickshell.Networking
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Date/time label for the bar, and the host for the calendar popup.
//
// Shows two stacked times in the horizontal bar (matching the dual-agent
// stacked widget): the current network location's timezone on top, and the
// system timezone on the bottom. Left click reveals the calendar, right click
// walks the common label formats, and middle click opens the timezone picker.
BarWidget {
  id: root
  moduleName: "omarchy.clock"

  Commons.Translations {
    id: pluginStrings
    directory: Qt.resolvedUrl("i18n")
  }

  property date displayDate: clock.date

  // Live timezone state: location from https://geo.omarchy.org/ (or optional
  // `locationTimezone` setting), system timezone from `timedatectl`, and UTC
  // offsets from `date` so changes via `omarchy-menu-timezone` apply live
  // without restarting omarchy-shell.
  property string detectedLocationZone: ""
  property string detectedLocationName: ""
  property string systemZone: ""
  property var zoneOffsets: ({})
  property int geoRetries: 0

  readonly property string configuredLocationZone: {
    var candidate = String(setting("locationTimezone", "") || "").trim()
    return Model.isValidTimezone(candidate) ? candidate : ""
  }
  readonly property bool showTimezoneAbbr: setting("showTimezoneAbbr", true) !== false

  readonly property string effectiveLocationZone: configuredLocationZone !== ""
    ? configuredLocationZone
    : (detectedLocationZone !== "" ? detectedLocationZone : systemZone)
  readonly property string effectiveLocationName: configuredLocationZone !== ""
    ? ""
    : detectedLocationName
  readonly property var locationZoneInfo: effectiveLocationZone !== "" ? (zoneOffsets[effectiveLocationZone] || null) : null
  readonly property var systemZoneInfo: systemZone !== "" ? (zoneOffsets[systemZone] || null) : null
  readonly property var systemOffsetMinutes: systemZoneInfo ? systemZoneInfo.offsetMinutes : null

  readonly property string configuredFormat: vertical
    ? setting("verticalFormat", "HH\n—\nmm")
    : setting("format", "dddd HH:mm")
  readonly property string configuredAltFormat: vertical
    ? setting("verticalFormatAlt", "dd\nMMM\n'W'ww\n''yy")
    : setting("formatAlt", "d MMMM 'W'ww yyyy")

  readonly property var formatRing: Model.clockFormatRing(configuredFormat, configuredAltFormat, Model.clockFormats(vertical))

  // What the bar shows is what shell.json stores, so a cycled format is the
  // format from then on rather than something that reverts on restart.
  readonly property string activeFormat: configuredFormat

  // A seconds label needs the clock to tick sixty times as often, and a
  // repaint a second is a price only the formats that print seconds pay.
  readonly property bool showsSeconds: Model.clockNeedsSeconds(activeFormat)

  // Match the dual-agent stacked bar widget (0% over 0%) so both lines fit
  // cleanly inside the 26px bar at the same visual scale.
  readonly property int stackFontSize: Math.max(8, Math.round(Style.bar.iconFont * 0.7))

  readonly property var locationParts: Model.zoneWallParts(displayDate.getTime(), locationZoneInfo ? locationZoneInfo.offsetMinutes : null)
  readonly property var systemParts: Model.zoneWallParts(displayDate.getTime(), systemZoneInfo ? systemZoneInfo.offsetMinutes : null)
  readonly property var formatSplit: Model.splitClockFormat(activeFormat)
  readonly property bool shareDateInBar: !vertical
    && formatSplit.splittable
    && formatSplit.dateFormat !== ""
    && Model.sameCalendarDay(locationParts, systemParts)

  readonly property string locationDisplayText: formattedWithPattern(locationParts, locationZoneInfo, activeFormat, !vertical)
  readonly property string systemDisplayText: formattedWithPattern(systemParts, systemZoneInfo, activeFormat, !vertical)

  // When both zones are on the same calendar day, display the date once on the
  // left at normal bar size and stack only the two times on the right. When the
  // zones fall on different days, stack the full date+time on both lines.
  readonly property string sharedDateText: shareDateInBar
    ? formattedWithPattern(locationParts, locationZoneInfo, formatSplit.dateFormat, false)
    : ""
  readonly property string topStackText: shareDateInBar
    ? (formatSplit.timeFormat !== "" ? formattedWithPattern(locationParts, locationZoneInfo, formatSplit.timeFormat, true) : "")
    : locationDisplayText
  readonly property string bottomStackText: shareDateInBar
    ? (formatSplit.timeFormat !== "" ? formattedWithPattern(systemParts, systemZoneInfo, formatSplit.timeFormat, true) : "")
    : systemDisplayText
  readonly property bool hasStackedLines: topStackText !== "" || bottomStackText !== ""

  readonly property string stackedDisplayText: locationDisplayText + "\n" + systemDisplayText
  readonly property string displayText: vertical ? systemDisplayText : stackedDisplayText
  readonly property var verticalLines: systemDisplayText.split("\n")

  readonly property string barTooltip: Model.stackedClockTooltip(
    pluginStrings.t("locationLabel"),
    effectiveLocationName,
    effectiveLocationZone,
    locationDisplayText,
    pluginStrings.t("systemLabel"),
    systemZone,
    systemDisplayText,
    Commons.I18n.t("clock.toggleFormat")
  )

  function detectLocation() {
    if (configuredLocationZone !== "") {
      probeTimezones()
      return
    }
    if (tzupdateProc.running || geoProc.running) return
    tzupdateProc.running = true
  }

  function probeTimezones() {
    if (tzProbeProc.running) {
      tzProbePending = true
      return
    }
    tzProbePending = false
    tzProbeProc.command = Model.tzProbeCommand(root.effectiveLocationZone)
    tzProbeProc.running = true
  }

  property bool tzProbePending: false

  function refresh() {
    displayDate = new Date()
    probeTimezones()
    detectLocation()
    if (panelLoader.item && panelLoader.item.refresh) panelLoader.item.refresh()
  }

  // The timer stops during suspend, so after a wake the label kept the time
  // from before it for up to a minute. Resyncing re-reads the time and arms
  // its next tick from now, and onDateChanged below puts the result on the
  // label. Unlike refresh() this leaves a month the user is browsing in the
  // calendar where it is.
  function resync() {
    clock.resync()
    probeTimezones()
    detectLocation()
    if (panelLoader.item && panelLoader.item.resync) panelLoader.item.resync()
  }

  function cycleFormat() {
    var current = String(configuredFormat)
    var next = Model.nextClockFormat(formatRing, current)
    if (next === "" || next === current) return

    var entry = { id: root.moduleName }
    for (var key in root.settings) if (key !== "id") entry[key] = root.settings[key]
    entry[vertical ? "verticalFormat" : "format"] = next

    // Applied locally first so the label changes on the click itself; the
    // shell.json write comes back through the bar as the same value.
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  // Day and month names follow the Omarchy language, not the system locale,
  // which only catches up at the next login.
  readonly property var formatLocale: Qt.locale(Commons.I18n.formatLocale)

  // Format pre-shifted timezone wall parts using any Qt date/time format
  // string. The ISO week goes in as a literal, so its digits are localized
  // here the way Qt localizes the rest of the format.
  function formattedWithPattern(parts, zoneInfo, pattern, includeAbbr) {
    var rawPattern = String(pattern || "")
    if (rawPattern === "") return ""
    var week = Model.isoWeekLiteral(parts.year, parts.month, parts.day)
    week = week.split("").map(function(digit) { return Commons.I18n.formatNumber(digit) }).join("")
    var fmt = rawPattern.replace(/ww/g, week)

    var wall = Model.clockShowsTime(rawPattern)
      ? new Date(parts.year, parts.month, parts.day, parts.hour, parts.minute, parts.second)
      : new Date(parts.year, parts.month, parts.day, 12, 0, 0)
    var formattedText = ""
    if (!Model.clockShowsTime(rawPattern) || (wall.getHours() === parts.hour && wall.getDate() === parts.day)) {
      formattedText = wall.toLocaleString(root.formatLocale, fmt)
    } else {
      // Fallback for the single hour/year when the target wall time falls into
      // the local host's spring-forward DST gap.
      formattedText = Model.pad2(parts.hour) + ":" + Model.pad2(parts.minute)
    }
    return Model.formatLineWithAbbr(
      formattedText,
      zoneInfo ? zoneInfo.abbr : "",
      includeAbbr && root.showTimezoneAbbr,
      rawPattern
    )
  }

  // ---- Calendar popup. Shape contract for shell.summon/hide/toggle
  //      routing: Bar.findPanelWidget requires open/close/opened on the
  //      bar-widget root.
  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false

  function open() {
    if (panelLoader.item) panelLoader.item.open()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function togglePanel() {
    if (panelLoader.item) panelLoader.item.toggle()
  }

  function toggleWeekStart() {
    if (panelLoader.item) panelLoader.item.toggleWeekStart()
  }

  // The clock fills more slot than it paints a mark for, at both
  // orientations: horizontally it is a text label in a padded slot, so the
  // dot takes the label width; vertically it is a stack of icon-sized lines,
  // so the dot takes one line — the same mark every icon widget gets, rather
  // than a rule running the height of the whole stack.
  readonly property real openPanelIndicatorWidth: horizontalContent.implicitWidth
  readonly property real openPanelIndicatorHeight: Math.max(Style.space(10), Math.round(Style.bar.iconSlot * 0.55))

  // Forwarded so this widget can stand in for the panel as the bar's popout
  // identity: Bar.requestPopout prefers closeForPopoutSwitch over close, and
  // KeyboardPanel reads popoutSwitchClosing back off its owner.
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
    if ("systemOffsetMinutes" in target) target.systemOffsetMinutes = root.systemOffsetMinutes
    if ("moduleName" in target && root.moduleName !== "") target.moduleName = root.moduleName
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()
  onSystemOffsetMinutesChanged: injectPanel()
  onConfiguredLocationZoneChanged: {
    if (configuredLocationZone !== "") {
      geoRetryTimer.stop()
      if (tzupdateProc.running) tzupdateProc.running = false
      if (geoProc.running) geoProc.running = false
    }
    probeTimezones()
  }

  readonly property bool online: Networking.connectivity === NetworkConnectivity.Full
  onOnlineChanged: if (online) {
    geoRetries = 0
    detectLocation()
  }

  Component.onCompleted: {
    Qt.callLater(function() {
      probeTimezones()
      detectLocation()
    })
  }

  WallClock {
    id: clock
    step: root.showsSeconds ? 1000 : 60000
    onDateChanged: root.displayDate = date
  }

  // Periodic location & DST offset refresh (every 30 minutes).
  Timer {
    id: geoRefreshTimer
    interval: 30 * 60 * 1000
    running: true
    repeat: true
    onTriggered: {
      root.geoRetries = 0
      root.probeTimezones()
      root.detectLocation()
    }
  }

  Timer {
    id: geoRetryTimer
    interval: 3000
    onTriggered: root.detectLocation()
  }

  // React immediately when the user changes the system timezone via
  // `omarchy-menu-timezone` / `timedatectl` instead of waiting for the 30-min poll.
  Timer {
    id: localtimeDebounce
    interval: 250
    onTriggered: root.probeTimezones()
  }

  FileView {
    path: "/etc/localtime"
    watchChanges: true
    printErrors: false
    onFileChanged: localtimeDebounce.restart()
  }

  // Primary current-location timezone lookup: Omarchy's built-in `tzupdate -p`
  // queries multiple geolocation APIs by consensus (more accurate than single-CDN
  // IP headers). Falls back to https://geo.omarchy.org/ if tzupdate fails.
  Process {
    id: tzupdateProc
    property string buffer: ""
    command: ["tzupdate", "-p", "-s", "8"]
    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) { tzupdateProc.buffer += chunk }
    }
    onRunningChanged: if (running) buffer = ""
    onExited: function(exitCode) {
      var parsed = exitCode === 0 ? Model.parseGeoResponse(buffer) : { name: "", timezone: "" }
      if (parsed.timezone !== "") {
        root.geoRetries = 0
        root.detectedLocationName = parsed.name
        if (parsed.timezone !== root.detectedLocationZone) {
          root.detectedLocationZone = parsed.timezone
          root.probeTimezones()
        }
        return
      }
      if (!geoProc.running) geoProc.running = true
    }
  }

  Process {
    id: geoProc
    property string buffer: ""
    command: ["curl", "-fsS", "--max-time", "5", "--max-filesize", "16384", "https://geo.omarchy.org/"]
    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) { geoProc.buffer += chunk }
    }
    onRunningChanged: if (running) buffer = ""
    onExited: function(exitCode) {
      var parsed = exitCode === 0 ? Model.parseGeoResponse(buffer) : { name: "", timezone: "" }
      if (parsed.timezone !== "") {
        root.geoRetries = 0
        root.detectedLocationName = parsed.name
        if (parsed.timezone !== root.detectedLocationZone) {
          root.detectedLocationZone = parsed.timezone
          root.probeTimezones()
        }
        return
      }
      if (root.geoRetries < 3) {
        root.geoRetries++
        geoRetryTimer.restart()
      }
    }
  }

  Process {
    id: tzProbeProc
    property string buffer: ""
    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) { tzProbeProc.buffer += chunk }
    }
    onRunningChanged: if (running) buffer = ""
    onExited: function(exitCode) {
      if (exitCode === 0 && buffer !== "") {
        var parsed = Model.parseTzProbe(buffer)
        if (parsed.systemZone !== "") root.systemZone = parsed.systemZone
        var merged = Object.assign({}, root.zoneOffsets)
        for (var id in parsed.zones) merged[id] = parsed.zones[id]
        root.zoneOffsets = merged
      }
      if (root.tzProbePending) {
        root.tzProbePending = false
        Qt.callLater(root.probeTimezones)
      }
    }
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  ShellIpc {
    target: "omarchy.clock"

    function refresh(): void { root.broadcast("refresh") }
    function resync(): void { root.broadcast("resync") }
    function cycleFormat(): void { root.cycleFormat() }
    function toggleWeekStart(): void { root.toggleWeekStart() }
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.togglePanel() }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    labelVisible: false
    hasVisualContent: root.vertical ? root.verticalLines.length > 0 : (root.sharedDateText !== "" || root.hasStackedLines)
    fixedWidth: root.vertical ? -1 : Math.max(12, Math.ceil(horizontalContent.implicitWidth + button.scaledHorizontalMargin * 2))
    fixedHeight: root.vertical ? root.verticalLines.length * Style.bar.iconSlot : -1
    horizontalMargin: 8.75
    verticalPadding: 8.75
    tooltipText: root.barTooltip
    // The clock is text to read, not an icon to press, so a click never
    // shrinks it; the format it cycles to, or the panel it opens, is feedback.
    pressFeedbackButtons: Qt.NoButton

    onPressed: function(b) {
      if (b === Qt.RightButton) root.cycleFormat()
      else if (b === Qt.MiddleButton) { if (root.bar) root.bar.run("omarchy-menu-timezone") }
      else root.togglePanel()
    }

    FontMetrics {
      id: dateMetrics
      font: sharedDateLabel.font
    }

    Row {
      id: horizontalContent
      visible: !root.vertical
      anchors.centerIn: parent
      spacing: Style.space(8)

      Text {
        id: sharedDateLabel
        visible: root.sharedDateText !== ""
        textFormat: Text.PlainText
        text: root.sharedDateText
        color: button.foreground
        font.family: button.fontFamily
        font.pixelSize: button.fontSize
        renderType: Text.NativeRendering
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: (dateMetrics.descent - dateMetrics.ascent + dateMetrics.tightBoundingRect("0").height) / 2
      }

      Column {
        id: stackedTimesColumn
        visible: root.hasStackedLines
        width: Math.max(topTimeLabel.implicitWidth, bottomTimeLabel.implicitWidth)
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0

        Text {
          id: topTimeLabel
          width: parent.width
          horizontalAlignment: root.sharedDateText !== "" ? Text.AlignRight : Text.AlignHCenter
          textFormat: Text.PlainText
          text: root.topStackText
          color: button.foreground
          font.family: button.fontFamily
          font.pixelSize: root.stackFontSize
          renderType: Text.NativeRendering
        }

        Text {
          id: bottomTimeLabel
          width: parent.width
          horizontalAlignment: root.sharedDateText !== "" ? Text.AlignRight : Text.AlignHCenter
          textFormat: Text.PlainText
          text: root.bottomStackText
          color: button.foreground
          opacity: 0.72
          font.family: button.fontFamily
          font.pixelSize: root.stackFontSize
          renderType: Text.NativeRendering
        }
      }
    }

    Column {
      visible: root.vertical
      anchors.fill: parent

      Repeater {
        model: root.verticalLines

        OpticalGlyph {
          required property string modelData
          width: button.width
          height: Style.bar.iconSlot
          text: modelData
          fontFamily: button.fontFamily
          fontSize: modelData.length > 3
            ? button.fontSize * 0.9
            : button.fontSize
          color: button.foreground
        }
      }
    }
  }
}
