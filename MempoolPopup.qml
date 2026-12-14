import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "MempoolModel.js" as Mempool

// Minimal theme-aware popup card for BTC, XMR, Gold, and Silver.
// Shows a live line price chart for every asset, plus a mempool.space-style
// linear block strip and fee rates for Bitcoin and Monero.
PopupCard {
  id: popup

  required property var strings
  required property var assets
  required property int activeIndex
  required property string priceText
  required property string currencyPrefix

  required property var chartPoints
  required property bool chartLoading
  required property bool chartError
  required property string chartRange
  required property string chartHost

  required property var mempoolData
  required property bool mempoolLoading
  required property bool mempoolError
  required property string updatedAt
  required property real nowMs

  signal assetSelected(int index)
  signal rangeSelected(string range)
  signal refreshRequested()

  readonly property var currentAsset: assets[activeIndex] || assets[0]
  readonly property bool hasMempool: currentAsset && currentAsset.hasMempool === true
  readonly property bool anyLoading: chartLoading || (hasMempool && mempoolLoading)
  readonly property color fg: Commons.Color.popups.text
  readonly property color mutedFg: Util.alpha(fg, 0.56)
  readonly property color subtleFg: Util.alpha(fg, 0.36)
  readonly property color accentColor: Commons.Color.accent
  readonly property real tileRadius: Math.max(2, Math.min(Style.cornerRadius, Style.space(5)))
  readonly property real pillRadius: Math.max(2, Math.min(Style.cornerRadius, Style.space(5)))

  readonly property string titleText: {
    var id = currentAsset ? currentAsset.id : "btc"
    if (id === "btc") return strings.t("mempool.btcTitle")
    if (id === "xmr") return strings.t("mempool.xmrTitle")
    if (id === "xau") return strings.t("mempool.xauTitle")
    if (id === "xag") return strings.t("mempool.xagTitle")
    if (id === "spy") return strings.t("mempool.spyTitle")
    return strings.t("mempool.ixicTitle")
  }

  contentWidth: popup.fittedContentWidth(Style.space(560))
  contentHeight: popup.fittedContentHeight(content.implicitHeight)

  Column {
    id: content
    width: parent.width
    spacing: Style.space(10)

    // ---------------------------------------------------------------- Header
    Item {
      width: parent.width
      height: Math.max(titleRow.implicitHeight, controlsRow.implicitHeight)

      Row {
        id: titleRow
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(6)

        PlainText {
          text: popup.currentAsset.icon
          color: popup.accentColor
          font.pixelSize: Style.font.subtitle
          anchors.verticalCenter: parent.verticalCenter
        }

        PlainText {
          text: popup.titleText
          color: popup.fg
          font.pixelSize: Style.font.subtitle
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter
        }

        PlainText {
          visible: popup.currentAsset.symbol !== popup.currentAsset.icon
          text: popup.currentAsset.symbol
          color: popup.subtleFg
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      Row {
        id: controlsRow
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(4)

        // Compact asset switcher pills (BTC / XMR / Au / Ag)
        Repeater {
          model: popup.assets
          delegate: Rectangle {
            required property var modelData
            required property int index

            readonly property bool selected: index === popup.activeIndex
            readonly property bool hovered: pillMouse.containsMouse

            height: Style.space(22)
            width: pillLabel.implicitWidth + Style.space(10)
            radius: popup.pillRadius
            color: selected ? Util.alpha(popup.accentColor, 0.18)
              : (hovered ? Style.hoverFillFor(popup.fg, popup.accentColor) : "transparent")
            border.width: 1
            border.color: selected ? Util.alpha(popup.accentColor, 0.65)
              : (hovered ? Util.alpha(popup.fg, 0.22) : Util.alpha(popup.fg, 0.10))

            PlainText {
              id: pillLabel
              anchors.centerIn: parent
              text: modelData.shortLabel
              color: parent.selected ? popup.accentColor : popup.mutedFg
              font.pixelSize: Style.font.caption
              font.bold: parent.selected
            }

            MouseArea {
              id: pillMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: popup.assetSelected(index)
            }
          }
        }

        // Manual refresh icon button
        Rectangle {
          width: Style.space(22)
          height: Style.space(22)
          radius: popup.pillRadius
          color: refreshMouse.containsMouse ? Style.hoverFillFor(popup.fg, popup.accentColor) : "transparent"
          border.width: 1
          border.color: refreshMouse.containsMouse ? Util.alpha(popup.fg, 0.22) : Util.alpha(popup.fg, 0.10)

          PlainText {
            id: refreshGlyph
            anchors.centerIn: parent
            text: "󰑐"
            color: popup.anyLoading ? popup.accentColor : popup.mutedFg
            font.pixelSize: Style.font.bodySmall

            RotationAnimation on rotation {
              from: 0
              to: 360
              duration: Style.duration(900)
              loops: Animation.Infinite
              running: popup.anyLoading && !Style.reduceMotion
              onRunningChanged: if (!running) refreshGlyph.rotation = 0
            }
          }

          MouseArea {
            id: refreshMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: popup.refreshRequested()
          }
        }
      }
    }

    PanelSeparator {
      foreground: popup.fg
    }

    // --------------------------------------------------- Price Line Chart
    PriceChart {
      id: priceChart
      width: parent.width
      strings: popup.strings
      points: popup.chartPoints
      loading: popup.chartLoading
      hasError: popup.chartError
      range: popup.chartRange
      livePriceText: popup.priceText
      currencyPrefix: popup.currencyPrefix
      compact: popup.hasMempool
      onRangeSelected: function(r) { popup.rangeSelected(r) }
    }

    // Period summary row for metals (Gold / Silver)
    Row {
      visible: !popup.hasMempool && priceChart.hasSeries
      width: parent.width
      spacing: Style.space(8)

      readonly property real colW: Math.floor((width - spacing * 2) / 3)

      Column {
        width: parent.colW
        spacing: Style.space(2)
        PlainText {
          text: popup.strings.t("chart.open")
          color: popup.subtleFg
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.5
        }
        PlainText {
          text: priceChart.formatVal(priceChart.firstPrice)
          color: popup.fg
          font.pixelSize: Style.font.body
          font.bold: true
        }
      }

      Column {
        width: parent.colW
        spacing: Style.space(2)
        PlainText {
          text: popup.strings.t("chart.high")
          color: popup.subtleFg
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.5
        }
        PlainText {
          text: priceChart.formatVal(priceChart.maxPrice)
          color: popup.fg
          font.pixelSize: Style.font.body
          font.bold: true
        }
      }

      Column {
        width: parent.colW
        spacing: Style.space(2)
        PlainText {
          text: popup.strings.t("chart.low")
          color: popup.subtleFg
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.5
        }
        PlainText {
          text: priceChart.formatVal(priceChart.minPrice)
          color: popup.fg
          font.pixelSize: Style.font.body
          font.bold: true
        }
      }
    }

    // --------------------------------------------------- Mempool Section
    PanelSeparator {
      visible: popup.hasMempool
      foreground: popup.fg
    }

    // Loading / Error state when mempool hasn't loaded yet
    Item {
      visible: popup.hasMempool && !popup.mempoolData
      width: parent.width
      height: Style.space(104)

      Column {
        anchors.centerIn: parent
        spacing: Style.space(8)

        PlainText {
          anchors.horizontalCenter: parent.horizontalCenter
          text: popup.mempoolLoading ? popup.strings.t("mempool.loading") : popup.strings.t("mempool.error")
          color: popup.mempoolError && !popup.mempoolLoading ? Commons.Color.urgent : popup.mutedFg
          font.pixelSize: Style.font.body
        }

        Rectangle {
          visible: popup.mempoolError && !popup.mempoolLoading
          anchors.horizontalCenter: parent.horizontalCenter
          width: retryText.implicitWidth + Style.space(18)
          height: Style.space(26)
          radius: popup.pillRadius
          color: retryMouse.containsMouse ? Style.hoverFillFor(popup.fg, popup.accentColor) : Style.normalFillFor(popup.fg, popup.accentColor)
          border.width: 1
          border.color: Util.alpha(popup.fg, 0.25)

          PlainText {
            id: retryText
            anchors.centerIn: parent
            text: popup.strings.t("mempool.retry")
            color: popup.fg
            font.pixelSize: Style.font.bodySmall
          }

          MouseArea {
            id: retryMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: popup.refreshRequested()
          }
        }
      }
    }

    // Live Mempool.space-style linear block conveyor + metrics + fee tiers
    Column {
      id: mempoolBody
      visible: popup.hasMempool && !!popup.mempoolData
      width: parent.width
      spacing: Style.space(10)

      // Section labels above the 7-block linear chain strip: MEMPOOL (3) | CONFIRMED (4)
      Item {
        width: parent.width
        height: pendingHeading.implicitHeight
        LayoutMirroring.enabled: false

        readonly property real tileGap: Style.space(6)
        readonly property real baseDividerW: Style.space(10)
        readonly property real tileW: Math.floor((width - tileGap * 7 - baseDividerW) / 7)
        readonly property real dividerW: width - tileW * 7 - tileGap * 7

        PlainText {
          id: pendingHeading
          x: 0
          text: popup.strings.t("mempool.pending")
          color: Util.alpha(popup.accentColor, 0.85)
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.6
        }

        PlainText {
          x: parent.tileW * 3 + parent.tileGap * 4 + parent.dividerW
          text: popup.strings.t("mempool.confirmed")
          color: popup.mutedFg
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.6
        }
      }

      // Linear mempool.space chain line:
      // [ ~30m ] [ ~20m ] [ ~10m ]  ¦  [ tip ] [ tip-1 ] [ tip-2 ] [ tip-3 ]
      // ETA / height sits cleanly above each cube, matching mempool.space.
      Row {
        id: chainStrip
        width: parent.width
        spacing: Style.space(6)
        LayoutMirroring.enabled: false
        LayoutMirroring.childrenInherit: true

        readonly property real baseDividerW: Style.space(10)
        readonly property real tileW: Math.floor((width - spacing * 7 - baseDividerW) / 7)
        readonly property real dividerW: width - tileW * 7 - spacing * 7
        readonly property real cubeH: Style.space(64)
        readonly property real headerH: Style.space(14)

        // 3 Pending (projected mempool) blocks
        Repeater {
          model: popup.mempoolData ? popup.mempoolData.pendingBlocks : []
          delegate: Column {
            required property var modelData
            width: chainStrip.tileW
            spacing: Style.space(4)

            PlainText {
              width: parent.width
              height: chainStrip.headerH
              horizontalAlignment: Text.AlignHCenter
              verticalAlignment: Text.AlignVCenter
              text: modelData.eta
              color: modelData.isNext ? popup.accentColor : popup.mutedFg
              font.pixelSize: Style.font.caption
              font.bold: modelData.isNext
              elide: Text.ElideRight
            }

            Rectangle {
              width: parent.width
              height: chainStrip.cubeH
              radius: popup.tileRadius
              clip: true
              color: modelData.empty
                ? Util.alpha(popup.fg, 0.025)
                : Util.alpha(popup.accentColor, modelData.isNext ? 0.09 : 0.05)
              border.width: 1
              border.color: modelData.empty
                ? Util.alpha(popup.fg, 0.10)
                : Util.alpha(popup.accentColor, modelData.isNext ? 0.60 : 0.30)

              // Bottom-up fullness fill bar
              Rectangle {
                visible: !modelData.empty && modelData.fill > 0
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 1
                height: Math.max(Style.space(3), Math.round((parent.height - 2) * modelData.fill))
                radius: Math.max(1, popup.tileRadius - 1)
                color: Util.alpha(popup.accentColor, modelData.isNext ? 0.20 : 0.12)
              }

              Column {
                anchors.centerIn: parent
                width: parent.width - Style.space(6)
                spacing: Style.space(1)

                PlainText {
                  width: parent.width
                  horizontalAlignment: Text.AlignHCenter
                  text: modelData.empty ? "—" : modelData.value
                  color: modelData.empty ? popup.subtleFg : popup.fg
                  font.pixelSize: Style.font.bodySmall
                  font.bold: !modelData.empty
                  elide: Text.ElideRight
                }

                PlainText {
                  visible: modelData.empty || modelData.unit !== ""
                  width: parent.width
                  horizontalAlignment: Text.AlignHCenter
                  text: modelData.empty ? popup.strings.t("mempool.empty") : modelData.unit
                  color: modelData.empty ? popup.subtleFg : popup.mutedFg
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }

                PlainText {
                  visible: !modelData.empty && modelData.bottom !== ""
                  width: parent.width
                  horizontalAlignment: Text.AlignHCenter
                  text: modelData.bottom
                  color: popup.subtleFg
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }
            }
          }
        }

        // Dashed vertical divider aligned with the block cubes
        Item {
          width: chainStrip.dividerW
          height: chainStrip.headerH + Style.space(4) + chainStrip.cubeH

          Column {
            anchors.horizontalCenter: parent.horizontalCenter
            y: chainStrip.headerH + Style.space(4) + Math.round((chainStrip.cubeH - implicitHeight) / 2)
            spacing: Style.space(4)

            Repeater {
              model: 6
              delegate: Rectangle {
                width: Style.space(2)
                height: Style.space(5)
                radius: 1
                color: Util.alpha(popup.accentColor, 0.58)
              }
            }
          }
        }

        // 4 Confirmed (mined) blocks
        Repeater {
          model: popup.mempoolData ? popup.mempoolData.confirmedBlocks : []
          delegate: Column {
            required property var modelData
            width: chainStrip.tileW
            spacing: Style.space(4)

            PlainText {
              width: parent.width
              height: chainStrip.headerH
              horizontalAlignment: Text.AlignHCenter
              verticalAlignment: Text.AlignVCenter
              text: Mempool.formatHeight(modelData.height)
              color: modelData.isTip ? popup.accentColor : popup.mutedFg
              font.pixelSize: Style.font.caption
              font.bold: modelData.isTip
              elide: Text.ElideRight
            }

            Rectangle {
              width: parent.width
              height: chainStrip.cubeH
              radius: popup.tileRadius
              clip: true
              color: Util.alpha(popup.fg, modelData.isTip ? 0.065 : 0.04)
              border.width: 1
              border.color: Util.alpha(popup.fg, modelData.isTip ? 0.30 : 0.14)

              // Bottom-up block fullness bar
              Rectangle {
                visible: modelData.fill > 0
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 1
                height: Math.max(Style.space(3), Math.round((parent.height - 2) * modelData.fill))
                radius: Math.max(1, popup.tileRadius - 1)
                color: Util.alpha(popup.fg, modelData.isTip ? 0.10 : 0.06)
              }

              Column {
                anchors.centerIn: parent
                width: parent.width - Style.space(6)
                spacing: Style.space(1)

                PlainText {
                  width: parent.width
                  horizontalAlignment: Text.AlignHCenter
                  text: modelData.value
                  color: popup.fg
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                  elide: Text.ElideRight
                }

                PlainText {
                  width: parent.width
                  horizontalAlignment: Text.AlignHCenter
                  text: modelData.unit
                  color: popup.mutedFg
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }

                PlainText {
                  width: parent.width
                  horizontalAlignment: Text.AlignHCenter
                  text: Mempool.formatAge(modelData.timestamp, popup.nowMs, popup.strings)
                  color: popup.subtleFg
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }
            }
          }
        }
      }

      // --------------------------------------------------- Key Metrics Row
      Row {
        id: metricsRow
        width: parent.width
        spacing: Style.space(8)

        readonly property real colW: Math.floor((width - spacing * 2) / 3)

        Column {
          width: metricsRow.colW
          spacing: Style.space(2)

          PlainText {
            text: popup.strings.t("mempool.lastBlock")
            color: popup.subtleFg
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 0.5
          }

          PlainText {
            width: parent.width
            text: popup.mempoolData ? Mempool.formatAge(popup.mempoolData.lastBlockTime, popup.nowMs, popup.strings) : "—"
            color: popup.fg
            font.pixelSize: Style.font.subtitle
            font.bold: true
            elide: Text.ElideRight
          }

          PlainText {
            visible: popup.mempoolData && popup.mempoolData.lastBlockSub !== ""
            width: parent.width
            text: popup.mempoolData ? popup.mempoolData.lastBlockSub : ""
            color: popup.mutedFg
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }
        }

        Column {
          width: metricsRow.colW
          spacing: Style.space(2)

          PlainText {
            text: popup.strings.t("mempool.queue")
            color: popup.subtleFg
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 0.5
          }

          PlainText {
            width: parent.width
            text: popup.mempoolData ? popup.strings.t("mempool.txCount").arg(Mempool.formatCompact(popup.mempoolData.mempoolCount)) : "—"
            color: popup.fg
            font.pixelSize: Style.font.subtitle
            font.bold: true
            elide: Text.ElideRight
          }

          PlainText {
            width: parent.width
            text: popup.mempoolData ? popup.mempoolData.mempoolSizeText : ""
            color: popup.mutedFg
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }
        }

        Column {
          width: metricsRow.colW
          spacing: Style.space(2)

          PlainText {
            text: popup.strings.t("mempool.height")
            color: popup.subtleFg
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 0.5
          }

          PlainText {
            width: parent.width
            text: popup.mempoolData ? ("#" + Mempool.formatHeight(popup.mempoolData.tipHeight)) : "—"
            color: popup.fg
            font.pixelSize: Style.font.subtitle
            font.bold: true
            elide: Text.ElideRight
          }

          PlainText {
            width: parent.width
            text: !popup.mempoolData ? ""
              : (popup.mempoolData.heightSubArg !== ""
                  ? popup.strings.t(popup.mempoolData.heightSubKey).arg(popup.mempoolData.heightSubArg)
                  : popup.strings.t(popup.mempoolData.heightSubKey))
            color: popup.mutedFg
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }
        }
      }

      PanelSeparator {
        foreground: popup.fg
      }

      // --------------------------------------------------- Fee Rates Strip
      Column {
        width: parent.width
        spacing: Style.space(6)

        PlainText {
          text: popup.strings.t("mempool.fees")
          color: popup.subtleFg
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.5
        }

        Row {
          id: feeRow
          width: parent.width
          spacing: Style.space(6)

          readonly property real tierW: (width - spacing * 3) / 4

          Repeater {
            model: popup.mempoolData ? popup.mempoolData.feeTiers : []
            delegate: Rectangle {
              required property var modelData

              width: feeRow.tierW
              height: feeCol.implicitHeight + Style.space(10)
              radius: popup.tileRadius
              color: modelData.accent
                ? Util.alpha(popup.accentColor, 0.12)
                : Util.alpha(popup.fg, 0.045)
              border.width: 1
              border.color: modelData.accent
                ? Util.alpha(popup.accentColor, 0.45)
                : Util.alpha(popup.fg, 0.12)

              Column {
                id: feeCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Style.space(6)
                spacing: Style.space(2)

                PlainText {
                  width: parent.width
                  horizontalAlignment: Text.AlignHCenter
                  text: popup.strings.t(modelData.key)
                  color: modelData.accent ? popup.accentColor : popup.mutedFg
                  font.pixelSize: Style.font.caption
                  font.bold: modelData.accent
                  elide: Text.ElideRight
                }

                PlainText {
                  width: parent.width
                  horizontalAlignment: Text.AlignHCenter
                  text: modelData.value + " " + modelData.unit
                  color: popup.fg
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                  elide: Text.ElideRight
                }

                PlainText {
                  width: parent.width
                  horizontalAlignment: Text.AlignHCenter
                  text: modelData.sub
                  color: popup.subtleFg
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }
            }
          }
        }
      }
    }

    // ---------------------------------------------------------------- Footer
    Item {
      width: parent.width
      height: Math.max(footerLeft.implicitHeight, footerRight.implicitHeight)

      PlainText {
        id: footerLeft
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width * 0.65
        elide: Text.ElideRight
        text: {
          var host = popup.hasMempool && popup.mempoolData ? popup.mempoolData.host : popup.chartHost
          var parts = []
          if (host) parts.push(host)
          if (popup.updatedAt) parts.push(popup.strings.t("mempool.updated").arg(popup.updatedAt))
          if (popup.hasMempool && popup.mempoolError && popup.mempoolData) parts.push(popup.strings.t("mempool.stale"))
          return parts.join(" · ")
        }
        color: popup.hasMempool && popup.mempoolError && popup.mempoolData ? Commons.Color.warning : popup.subtleFg
        font.pixelSize: Style.font.caption
      }

      PlainText {
        id: footerRight
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: popup.strings.t("mempool.hint")
        color: popup.subtleFg
        font.pixelSize: Style.font.caption
      }
    }
  }
}
