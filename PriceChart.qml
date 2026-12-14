import QtQuick
import qs.Commons
import qs.Commons as Commons
import "MempoolModel.js" as Mempool

// Minimal theme-aware line price chart with subtle area fade and hover scrub.
Column {
  id: chart

  required property var strings
  required property var points         // [{ t: unixMs, p: number }, ...]
  required property bool loading
  required property bool hasError
  required property string range     // "24h" | "7d" | "30d" | "1y"
  required property string livePriceText
  required property string currencyPrefix
  required property bool compact

  signal rangeSelected(string range)

  readonly property color fg: Commons.Color.popups.text
  readonly property color mutedFg: Util.alpha(fg, 0.56)
  readonly property color subtleFg: Util.alpha(fg, 0.38)
  readonly property color accentColor: Commons.Color.accent
  readonly property color urgentColor: Commons.Color.urgent
  readonly property real pillRadius: Math.max(2, Math.min(Style.cornerRadius, Style.space(5)))

  property int hoverIndex: -1

  readonly property bool hasSeries: Array.isArray(points) && points.length >= 2
  readonly property real firstPrice: hasSeries ? points[0].p : 0
  readonly property real lastPrice: hasSeries ? points[points.length - 1].p : 0
  readonly property real minPrice: {
    if (!hasSeries) return 0
    var m = points[0].p
    for (var i = 1; i < points.length; i++) if (points[i].p < m) m = points[i].p
    return m
  }
  readonly property real maxPrice: {
    if (!hasSeries) return 0
    var m = points[0].p
    for (var i = 1; i < points.length; i++) if (points[i].p > m) m = points[i].p
    return m
  }
  readonly property var activePoint: (hasSeries && hoverIndex >= 0 && hoverIndex < points.length)
    ? points[hoverIndex] : null
  readonly property real shownPrice: activePoint ? activePoint.p : lastPrice
  readonly property real changePct: (hasSeries && firstPrice > 0)
    ? ((shownPrice - firstPrice) / firstPrice) * 100 : 0
  readonly property bool isUp: changePct >= 0
  readonly property color lineColor: isUp ? accentColor : urgentColor

  function formatVal(val) {
    var n = Number(val)
    if (!isFinite(n) || n <= 0) return "—"
    var dec = n >= 1000 ? 0 : 2
    return currencyPrefix + n.toLocaleString(Qt.locale(Commons.I18n.formatLocale), "f", dec)
  }

  function formatHoverTime(ms) {
    var d = new Date(ms)
    var loc = Qt.locale(Commons.I18n.formatLocale)
    if (range === "24h") return d.toLocaleString(loc, "HH:mm")
    if (range === "1y") return d.toLocaleString(loc, "MMM d, yyyy")
    return d.toLocaleString(loc, "MMM d HH:mm")
  }

  function formatPct(pct) {
    if (!isFinite(pct)) return ""
    var sign = pct >= 0 ? "+" : ""
    return sign + pct.toFixed(2) + "%"
  }

  spacing: Style.space(6)

  // Price readout + timeframe switcher row
  Item {
    width: parent.width
    height: Math.max(readoutRow.implicitHeight, rangeRow.implicitHeight)

    Row {
      id: readoutRow
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(8)

      PlainText {
        text: chart.activePoint ? chart.formatVal(chart.activePoint.p) : chart.livePriceText
        color: chart.fg
        font.pixelSize: chart.compact ? Style.font.heading : Style.font.display
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter
      }

      PlainText {
        visible: chart.hasSeries
        text: chart.formatPct(chart.changePct)
        color: chart.lineColor
        font.pixelSize: Style.font.bodySmall
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter
      }

      PlainText {
        visible: !!chart.activePoint
        text: chart.activePoint ? chart.formatHoverTime(chart.activePoint.t) : ""
        color: chart.subtleFg
        font.pixelSize: Style.font.caption
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    Row {
      id: rangeRow
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(4)

      Repeater {
        model: [
          { id: "24h", label: "24H" },
          { id: "7d",  label: "7D"  },
          { id: "30d", label: "30D" },
          { id: "1y",  label: "1Y"  }
        ]
        delegate: Rectangle {
          required property var modelData
          readonly property bool selected: modelData.id === chart.range
          readonly property bool hovered: rMouse.containsMouse

          height: Style.space(20)
          width: rLabel.implicitWidth + Style.space(10)
          radius: chart.pillRadius
          color: selected ? Util.alpha(chart.accentColor, 0.16)
            : (hovered ? Style.hoverFillFor(chart.fg, chart.accentColor) : "transparent")
          border.width: 1
          border.color: selected ? Util.alpha(chart.accentColor, 0.55)
            : (hovered ? Util.alpha(chart.fg, 0.20) : Util.alpha(chart.fg, 0.08))

          PlainText {
            id: rLabel
            anchors.centerIn: parent
            text: modelData.label
            color: parent.selected ? chart.accentColor : chart.mutedFg
            font.pixelSize: Style.font.caption
            font.bold: parent.selected
          }

          MouseArea {
            id: rMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chart.rangeSelected(modelData.id)
          }
        }
      }
    }
  }

  // Line plot surface
  Rectangle {
    width: parent.width
    height: chart.compact ? Style.space(76) : Style.space(116)
    radius: Math.max(2, Math.min(Style.cornerRadius, Style.space(6)))
    color: Util.alpha(chart.fg, 0.03)
    border.width: 1
    border.color: Util.alpha(chart.fg, 0.10)
    clip: true

    Canvas {
      id: canvas
      anchors.fill: parent
      antialiasing: true

      property var series: chart.points
      property color strokeColor: chart.lineColor
      property color textColor: chart.fg
      property int scrubIdx: chart.hoverIndex

      onSeriesChanged: requestPaint()
      onStrokeColorChanged: requestPaint()
      onTextColorChanged: requestPaint()
      onScrubIdxChanged: requestPaint()
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()

      onPaint: {
        var ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        if (!chart.hasSeries || width <= 4 || height <= 4) return

        var pts = chart.points
        var n = pts.length
        var padX = 8
        var padTop = 18
        var padBot = 16
        var plotW = Math.max(1, width - padX * 2)
        var plotH = Math.max(1, height - padTop - padBot)

        var minP = chart.minPrice
        var maxP = chart.maxPrice
        var span = maxP - minP
        if (span <= 0) span = Math.max(1e-9, maxP * 0.01)

        function xAt(i) { return padX + (i / (n - 1)) * plotW }
        function yAt(p) { return padTop + (1 - (p - minP) / span) * plotH }

        // Subtle dashed baseline at period opening price
        var baseY = yAt(pts[0].p)
        ctx.save()
        ctx.strokeStyle = Qt.rgba(textColor.r, textColor.g, textColor.b, 0.14)
        ctx.lineWidth = 1
        ctx.setLineDash([3, 4])
        ctx.beginPath()
        ctx.moveTo(padX, baseY)
        ctx.lineTo(width - padX, baseY)
        ctx.stroke()
        ctx.restore()

        // Area gradient under curve
        var grad = ctx.createLinearGradient(0, padTop, 0, height)
        grad.addColorStop(0.0, Qt.rgba(strokeColor.r, strokeColor.g, strokeColor.b, 0.20))
        grad.addColorStop(1.0, Qt.rgba(strokeColor.r, strokeColor.g, strokeColor.b, 0.0))

        ctx.beginPath()
        ctx.moveTo(xAt(0), height - 1)
        for (var i = 0; i < n; i++) ctx.lineTo(xAt(i), yAt(pts[i].p))
        ctx.lineTo(xAt(n - 1), height - 1)
        ctx.closePath()
        ctx.fillStyle = grad
        ctx.fill()

        // Crisp line path
        ctx.beginPath()
        for (var j = 0; j < n; j++) {
          var lx = xAt(j)
          var ly = yAt(pts[j].p)
          if (j === 0) ctx.moveTo(lx, ly)
          else ctx.lineTo(lx, ly)
        }
        ctx.strokeStyle = strokeColor
        ctx.lineWidth = 1.75
        ctx.lineJoin = "round"
        ctx.lineCap = "round"
        ctx.stroke()

        // Hover crosshair or trailing live dot
        var idx = (scrubIdx >= 0 && scrubIdx < n) ? scrubIdx : (n - 1)
        var cx = xAt(idx)
        var cy = yAt(pts[idx].p)

        if (scrubIdx >= 0 && scrubIdx < n) {
          ctx.save()
          ctx.strokeStyle = Qt.rgba(textColor.r, textColor.g, textColor.b, 0.25)
          ctx.lineWidth = 1
          ctx.setLineDash([2, 3])
          ctx.beginPath()
          ctx.moveTo(cx, 2)
          ctx.lineTo(cx, height - 2)
          ctx.stroke()
          ctx.restore()
        }

        // Glow halo + dot
        ctx.beginPath()
        ctx.arc(cx, cy, 5, 0, Math.PI * 2)
        ctx.fillStyle = Qt.rgba(strokeColor.r, strokeColor.g, strokeColor.b, 0.22)
        ctx.fill()

        ctx.beginPath()
        ctx.arc(cx, cy, 2.5, 0, Math.PI * 2)
        ctx.fillStyle = strokeColor
        ctx.fill()
      }
    }

    // Loading / error overlay when no series yet
    PlainText {
      visible: !chart.hasSeries
      anchors.centerIn: parent
      text: chart.loading ? chart.strings.t("chart.loading")
        : (chart.hasError ? chart.strings.t("chart.error") : "—")
      color: chart.hasError && !chart.loading ? Commons.Color.urgent : chart.subtleFg
      font.pixelSize: Style.font.caption
    }

    // Subtle high / low bounds inside right edge
    PlainText {
      visible: chart.hasSeries
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.topMargin: Style.space(3)
      anchors.rightMargin: Style.space(6)
      text: chart.formatVal(chart.maxPrice)
      color: chart.subtleFg
      font.pixelSize: Style.font.caption
    }

    PlainText {
      visible: chart.hasSeries
      anchors.bottom: parent.bottom
      anchors.right: parent.right
      anchors.bottomMargin: Style.space(3)
      anchors.rightMargin: Style.space(6)
      text: chart.formatVal(chart.minPrice)
      color: chart.subtleFg
      font.pixelSize: Style.font.caption
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      onPositionChanged: function(mouse) {
        if (!chart.hasSeries || width <= 16) return
        var ratio = Math.max(0, Math.min(1, (mouse.x - 8) / (width - 16)))
        chart.hoverIndex = Math.round(ratio * (chart.points.length - 1))
      }
      onExited: chart.hoverIndex = -1
    }
  }
}
