import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "MempoolModel.js" as Mempool

// Price ticker for the Omarchy bar. Shows one asset at a time — BTC, XMR,
// gold (XAU), silver (XAG). Left-click opens a minimal popup with a live line
// price chart for all assets, plus a mempool.space-style linear block strip
// and fee rates for Bitcoin and Monero.
BarWidget {
  id: root
  moduleName: "jwh.prices"

  readonly property string currency: String(setting("currency", "usd")).toLowerCase()
  readonly property int refreshSeconds: Math.max(15, Number(setting("refreshSeconds", 900)))
  readonly property bool showSymbol: setting("showSymbol", false) === true
  readonly property string btcApiUrl: Mempool.sanitizeUrl(setting("btcApiUrl", Mempool.DEFAULT_BTC_API), Mempool.DEFAULT_BTC_API)
  readonly property string xmrNodeUrl: Mempool.sanitizeUrl(setting("xmrNodeUrl", Mempool.DEFAULT_XMR_NODE), Mempool.DEFAULT_XMR_NODE)
  readonly property string xmrFallbackUrl: xmrNodeUrl === Mempool.DEFAULT_XMR_NODE ? Mempool.FALLBACK_XMR_NODE : ""

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // Display order. Icons: nf-fa-bitcoin for BTC, the Monero ɱ symbol (Nerd
  // Fonts has no Monero glyph), chemical symbols for metals, and short codes
  // for equities/indices.
  readonly property var assets: [
    { id: "btc",  name: "Bitcoin", symbol: "BTC",   shortLabel: "BTC", icon: "",   hasMempool: true,  isIndex: false },
    { id: "xmr",  name: "Monero",  symbol: "XMR",   shortLabel: "XMR", icon: "ɱ",   hasMempool: true,  isIndex: false },
    { id: "xau",  name: "Gold",    symbol: "XAU",   shortLabel: "Au",  icon: "Au",  hasMempool: false, isIndex: false },
    { id: "xag",  name: "Silver",  symbol: "XAG",   shortLabel: "Ag",  icon: "Ag",  hasMempool: false, isIndex: false },
    { id: "spy",  name: "S&P 500", symbol: "SPY",   shortLabel: "SPY", icon: "SPY", hasMempool: false, isIndex: false },
    { id: "ixic", name: "NASDAQ",  symbol: "^IXIC", shortLabel: "NDQ", icon: "NDQ", hasMempool: false, isIndex: true  }
  ]

  property int index: 0
  property var prices: ({})          // asset id -> number, in `currency` (or points for indices)
  property real fx: 1                // USD -> currency, derived from BTC quotes
  property string updatedAt: ""
  property bool cryptoError: false
  property bool metalsError: false
  property bool equitiesError: false

  // Popup & chart state (fetched lazily on open; zero background polling when closed).
  property bool popupOpen: false
  property string chartRange: "24h"
  property var chartCache: ({})      // "btc:24h" -> { points, fetchedAt, updatedAt, host }
  property var chartErrors: ({})     // "btc:24h" -> bool
  property var chartInFlight: null   // { key, assetId, range, kind, host, url }
  property var chartQueued: null

  property var btcMempool: null
  property var xmrMempool: null
  property real btcMempoolAt: 0
  property real xmrMempoolAt: 0
  property string btcMempoolUpdated: ""
  property string xmrMempoolUpdated: ""
  property bool btcMempoolError: false
  property bool xmrMempoolError: false
  property real nowMs: Date.now()

  readonly property var current: assets[index] || assets[0]
  readonly property bool currentHasMempool: current.hasMempool === true
  readonly property bool currentIsIndex: current.isIndex === true
  readonly property string priceText: formatPrice(prices[current.id], currentIsIndex)
  readonly property string label: current.icon + " " + priceText + (showSymbol && current.symbol !== current.icon ? " " + current.symbol : "")

  readonly property string activeChartKey: current.id + ":" + chartRange
  readonly property var activeChartEntry: chartCache[activeChartKey] || null
  readonly property var activeChartPoints: activeChartEntry ? activeChartEntry.points : []
  readonly property bool activeChartLoading: chartProc.running && chartInFlight && chartInFlight.key === activeChartKey
  readonly property bool activeChartError: chartErrors[activeChartKey] === true
  readonly property string activeChartHost: {
    if (activeChartEntry && activeChartEntry.host) return activeChartEntry.host
    var src = Mempool.chartSourceFor(current.id, chartRange, currency)
    return src ? src.host : ""
  }

  readonly property var activeMempoolData: current.id === "btc" ? btcMempool
    : (current.id === "xmr" ? xmrMempool : null)
  readonly property bool activeMempoolLoading: current.id === "btc" ? btcMempoolProc.running
    : (current.id === "xmr" ? xmrMempoolProc.running : false)
  readonly property bool activeMempoolError: current.id === "btc" ? btcMempoolError
    : (current.id === "xmr" ? xmrMempoolError : false)
  readonly property string activeUpdatedAt: {
    if (current.id === "btc") return btcMempoolUpdated || (activeChartEntry ? activeChartEntry.updatedAt : root.updatedAt)
    if (current.id === "xmr") return xmrMempoolUpdated || (activeChartEntry ? activeChartEntry.updatedAt : root.updatedAt)
    return activeChartEntry ? activeChartEntry.updatedAt : root.updatedAt
  }

  function close() {
    popupOpen = false
  }

  function selectAsset(nextIndex) {
    var clamped = ((nextIndex % assets.length) + assets.length) % assets.length
    index = clamped
    if (popupOpen) {
      nowMs = Date.now()
      ensureChartFresh(assets[clamped].id, chartRange)
      if (assets[clamped].hasMempool) ensureMempoolFresh(assets[clamped].id)
    }
  }

  function selectRange(nextRange) {
    if (nextRange !== "24h" && nextRange !== "7d" && nextRange !== "30d" && nextRange !== "1y") return
    chartRange = nextRange
    if (popupOpen) ensureChartFresh(current.id, chartRange)
  }

  function cycle(step) {
    selectAsset(index + step)
  }

  function next() { cycle(1) }
  function prev() { cycle(-1) }

  function toggleMempool() {
    popupOpen = !popupOpen
  }

  onPopupOpenChanged: {
    if (popupOpen) {
      nowMs = Date.now()
      ensureChartFresh(current.id, chartRange)
      if (currentHasMempool) ensureMempoolFresh(current.id)
    }
  }

  // `omarchy-shell jwh.prices next|prev|refresh|toggleMempool` — handy for keybindings.
  IpcHandler {
    target: "jwh.prices"
    function next(): void { root.broadcast("next") }
    function prev(): void { root.broadcast("prev") }
    function refresh(): void { root.broadcast("refresh") }
    function toggleMempool(): void { root.toggleMempool() }
  }

  function refresh() {
    if (!cryptoProc.running) cryptoProc.running = true
    if (!metalsProc.running) metalsProc.running = true
    if (!equitiesProc.running) equitiesProc.running = true
    if (popupOpen) refreshPopup()
  }

  function refreshPopup() {
    nowMs = Date.now()
    fetchChart(current.id, chartRange)
    if (currentHasMempool) refreshMempool(current.id)
  }

  function ensureChartFresh(assetId, range) {
    var key = assetId + ":" + range
    var entry = chartCache[key]
    if (!entry || (Date.now() - entry.fetchedAt) > 300000) {
      fetchChart(assetId, range)
    }
  }

  function fetchChart(assetId, range) {
    var src = Mempool.chartSourceFor(assetId, range, currency)
    if (!src) return
    var req = {
      key: assetId + ":" + range,
      assetId: assetId,
      range: range,
      kind: src.kind,
      host: src.host,
      url: src.url
    }
    if (chartProc.running) {
      chartQueued = req
      return
    }
    startChartFetch(req)
  }

  function startChartFetch(req) {
    chartInFlight = req
    var nextErr = Object.assign({}, chartErrors)
    nextErr[req.key] = false
    chartErrors = nextErr
    chartProc.command = ["curl", "-fsS", "--max-time", "10", "--max-filesize", "524288",
      "--globoff", "-A", "Mozilla/5.0", req.url]
    chartProc.running = true
  }

  function ensureMempoolFresh(chain) {
    var age = Date.now() - (chain === "btc" ? btcMempoolAt : xmrMempoolAt)
    var hasData = chain === "btc" ? !!btcMempool : !!xmrMempool
    if (!hasData || age > 25000) refreshMempool(chain)
  }

  function refreshMempool(chain) {
    nowMs = Date.now()
    if (chain === "btc") {
      if (!btcMempoolProc.running) {
        btcMempoolError = false
        btcMempoolProc.running = true
      }
    } else if (chain === "xmr") {
      if (!xmrMempoolProc.running) {
        xmrMempoolError = false
        xmrMempoolProc.running = true
      }
    }
  }

  function formatPrice(value, isIndex) {
    var n = Number(value)
    if (value === undefined || value === null || isNaN(n)) return "—"
    var decimals = n >= 1000 ? 0 : 2
    return (isIndex ? "" : prefix()) + n.toLocaleString(Qt.locale(Commons.I18n.formatLocale), "f", decimals)
  }

  function prefix() {
    switch (currency) {
      case "usd": return "$"
      case "eur": return "€"
      case "gbp": return "£"
      case "jpy": return "¥"
      case "aud": return "A$"
      case "cad": return "C$"
      default: return ""
    }
  }

  function nowClock() {
    return Qt.formatTime(new Date(), "HH:mm")
  }

  function stamp() {
    updatedAt = nowClock()
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Timer {
    interval: root.refreshSeconds * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  // The shell starts before the network is up at login, so the first fetch
  // usually fails. Retry quickly until every source has answered, rather
  // than sitting on "—" until the next scheduled refresh.
  readonly property bool needsRetry: cryptoError || metalsError || equitiesError
    || prices.btc === undefined || prices.xau === undefined || prices.spy === undefined
  Timer {
    interval: 30000
    running: root.needsRetry
    repeat: true
    onTriggered: root.refresh()
  }

  // Live mempool refresh ONLY while the popup is open on BTC or XMR.
  Timer {
    interval: 30000
    running: root.popupOpen && root.currentHasMempool
    repeat: true
    onTriggered: root.refreshMempool(root.current.id)
  }

  // Lightweight relative-age tick ("4m ago") ONLY while the popup is open.
  Timer {
    interval: 15000
    running: root.popupOpen
    repeat: true
    onTriggered: root.nowMs = Date.now()
  }

  onCurrencyChanged: {
    chartCache = ({})
    refresh()
  }

  // BTC + XMR in one call. CoinGecko's free tier allows ~30 req/min. USD is
  // always requested too so the BTC quote pair yields a USD->currency rate
  // for the metals, which gold-api only serves in USD.
  Process {
    id: cryptoProc
    command: ["curl", "-fsS", "--max-time", "10", "--max-filesize", "65536",
      "https://api.coingecko.com/api/v3/simple/price?ids=bitcoin,monero&vs_currencies=usd," + root.currency]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var data = JSON.parse(String(text || ""))
          var next = Object.assign({}, root.prices)
          if (data.bitcoin && data.bitcoin[root.currency] !== undefined) next.btc = data.bitcoin[root.currency]
          if (data.monero && data.monero[root.currency] !== undefined) next.xmr = data.monero[root.currency]
          if (data.bitcoin && data.bitcoin.usd > 0 && data.bitcoin[root.currency] > 0) {
            var rate = data.bitcoin[root.currency] / data.bitcoin.usd
            if (rate !== root.fx) {
              // Rebase any USD-quoted assets already shown onto the new rate.
              if (next.xau !== undefined) next.xau = next.xau / root.fx * rate
              if (next.xag !== undefined) next.xag = next.xag / root.fx * rate
              if (next.spy !== undefined) next.spy = next.spy / root.fx * rate
              root.fx = rate
            }
          }
          root.prices = next
          root.cryptoError = false
          root.stamp()
        } catch (e) {
          root.cryptoError = true
        }
      }
    }
    onExited: function(code) { if (code !== 0) root.cryptoError = true }
  }

  // Gold and silver spot from gold-api.com. USD only, so scaled by `fx`.
  Process {
    id: metalsProc
    command: ["bash", "-c",
      "curl -fsS --max-time 10 --max-filesize 65536 https://api.gold-api.com/price/XAU; echo; curl -fsS --max-time 10 --max-filesize 65536 https://api.gold-api.com/price/XAG"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").trim().split("\n")
        var next = Object.assign({}, root.prices)
        var ok = false
        for (var i = 0; i < lines.length; i++) {
          try {
            var data = JSON.parse(lines[i])
            if (data.symbol === "XAU") { next.xau = data.price * root.fx; ok = true }
            else if (data.symbol === "XAG") { next.xag = data.price * root.fx; ok = true }
          } catch (e) { /* skip bad line */ }
        }
        if (ok) { root.prices = next; root.stamp() }
        root.metalsError = !ok
      }
    }
    onExited: function(code) { if (code !== 0) root.metalsError = true }
  }

  // SPY (USD, scaled by `fx`) and NASDAQ Composite (^IXIC, points) from Yahoo Finance.
  Process {
    id: equitiesProc
    command: [
      "bash", "-c",
      'd=$(mktemp -d) || exit 1; trap \'rm -rf "$d"\' EXIT; ' +
      'curl -fsS --max-time 10 --max-filesize 65536 -A "Mozilla/5.0" "https://query1.finance.yahoo.com/v8/finance/chart/SPY?range=1d&interval=1d" -o "$d/spy" & ' +
      'curl -fsS --max-time 10 --max-filesize 65536 -A "Mozilla/5.0" "https://query1.finance.yahoo.com/v8/finance/chart/%5EIXIC?range=1d&interval=1d" -o "$d/ixic" & ' +
      'wait; ' +
      'cat "$d/spy" 2>/dev/null; printf "\\n\\036\\n"; cat "$d/ixic" 2>/dev/null'
    ]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parts = String(text || "").split("\x1e")
        var next = Object.assign({}, root.prices)
        var ok = false
        for (var i = 0; i < parts.length; i++) {
          try {
            var data = JSON.parse(parts[i].trim())
            var meta = data && data.chart && data.chart.result && data.chart.result[0] ? data.chart.result[0].meta : null
            if (!meta || typeof meta.regularMarketPrice !== "number") continue
            if (meta.symbol === "SPY") { next.spy = meta.regularMarketPrice * root.fx; ok = true }
            else if (meta.symbol === "^IXIC") { next.ixic = meta.regularMarketPrice; ok = true }
          } catch (e) { /* skip bad chunk */ }
        }
        if (ok) { root.prices = next; root.stamp() }
        root.equitiesError = !ok
      }
    }
    onExited: function(code) { if (code !== 0) root.equitiesError = true }
  }

  // Price history fetcher for all 6 assets (CoinGecko for BTC/XMR, Yahoo Finance for metals & equities).
  Process {
    id: chartProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var req = root.chartInFlight
        if (!req) return
        var isIndex = req.assetId === "ixic"
        var pts = req.kind === "coingecko"
          ? Mempool.parseCoinGeckoChart(text)
          : Mempool.parseYahooChart(text, isIndex ? 1 : root.fx, req.range, req.kind === "yahoo-equity")
        if (pts && pts.length >= 2) {
          var nextCache = Object.assign({}, root.chartCache)
          nextCache[req.key] = {
            points: pts,
            fetchedAt: Date.now(),
            updatedAt: root.nowClock(),
            host: req.host
          }
          root.chartCache = nextCache
          var clearErr = Object.assign({}, root.chartErrors)
          clearErr[req.key] = false
          root.chartErrors = clearErr
        } else {
          var setErr = Object.assign({}, root.chartErrors)
          setErr[req.key] = true
          root.chartErrors = setErr
        }
      }
    }
    onExited: function(code) {
      var req = root.chartInFlight
      if (code !== 0 && req) {
        var setErr = Object.assign({}, root.chartErrors)
        setErr[req.key] = true
        root.chartErrors = setErr
      }
      root.chartInFlight = null
      if (root.chartQueued) {
        var queued = root.chartQueued
        root.chartQueued = null
        root.startChartFetch(queued)
      }
    }
  }

  // Bitcoin mempool via mempool.space REST API (4 endpoints in parallel).
  Process {
    id: btcMempoolProc
    command: [
      "bash", "-c",
      'base="$1"; ' +
      'd=$(mktemp -d) || exit 1; trap \'rm -rf "$d"\' EXIT; ' +
      '(curl -fsS --max-time 8 --max-filesize 524288 --globoff "$base/api/v1/fees/precise" -o "$d/f" 2>/dev/null || curl -fsS --max-time 8 --max-filesize 524288 --globoff "$base/api/v1/fees/recommended" -o "$d/f") & ' +
      'curl -fsS --max-time 8 --max-filesize 524288 --globoff "$base/api/v1/fees/mempool-blocks" -o "$d/mb" & ' +
      'curl -fsS --max-time 8 --max-filesize 524288 --globoff "$base/api/v1/blocks" -o "$d/bl" & ' +
      'curl -fsS --max-time 8 --max-filesize 524288 --globoff "$base/api/mempool" -o "$d/mp" & ' +
      'wait; ' +
      '[[ -s "$d/f" && -s "$d/mb" && -s "$d/bl" && -s "$d/mp" ]] || exit 1; ' +
      'cat "$d/f"; printf "\\n\\036\\n"; cat "$d/mb"; printf "\\n\\036\\n"; cat "$d/bl"; printf "\\n\\036\\n"; cat "$d/mp"',
      "bash",
      root.btcApiUrl
    ]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Mempool.parseBtcPayload(text, Mempool.hostFromUrl(root.btcApiUrl))
        if (parsed) {
          root.btcMempool = parsed
          root.btcMempoolAt = Date.now()
          root.btcMempoolUpdated = root.nowClock()
          root.btcMempoolError = false
          root.nowMs = Date.now()
        } else {
          root.btcMempoolError = true
        }
      }
    }
    onExited: function(code) { if (code !== 0) root.btcMempoolError = true }
  }

  // Monero mempool via public monerod restricted JSON-RPC (4 recent blocks, automatic fallback).
  Process {
    id: xmrMempoolProc
    command: [
      "bash", "-c",
      'fetch_xmr() { ' +
      '  local base="$1" d="$2"; rm -f "$d"/*; ' +
      '  curl -fsS --max-time 8 --max-filesize 524288 --globoff -H "Content-Type: application/json" -d \'{"jsonrpc":"2.0","id":"0","method":"get_info"}\' "$base/json_rpc" -o "$d/info" & ' +
      '  curl -fsS --max-time 8 --max-filesize 524288 --globoff -H "Content-Type: application/json" -d \'{}\' "$base/get_transaction_pool_stats" -o "$d/pool" & ' +
      '  curl -fsS --max-time 8 --max-filesize 524288 --globoff -H "Content-Type: application/json" -d \'{"jsonrpc":"2.0","id":"0","method":"get_fee_estimate"}\' "$base/json_rpc" -o "$d/fee" & ' +
      '  wait; ' +
      '  [[ -s "$d/info" && -s "$d/pool" && -s "$d/fee" ]] || return 1; ' +
      '  local h; h=$(grep -oE \'"height"[[:space:]]*:[[:space:]]*[0-9]+\' "$d/info" | head -n1 | grep -oE \'[0-9]+\'); ' +
      '  [[ -n "$h" && "$h" -gt 4 ]] || return 1; ' +
      '  local start=$((h - 4)) end=$((h - 1)); ' +
      '  curl -fsS --max-time 8 --max-filesize 524288 --globoff -H "Content-Type: application/json" ' +
      '    -d "{\\"jsonrpc\\":\\"2.0\\",\\"id\\":\\"0\\",\\"method\\":\\"get_block_headers_range\\",\\"params\\":{\\"start_height\\":$start,\\"end_height\\":$end}}" ' +
      '    "$base/json_rpc" -o "$d/hdrs" || return 1; ' +
      '  [[ -s "$d/hdrs" ]] || return 1; ' +
      '  printf "%s\\n\\036\\n" "$base"; ' +
      '  cat "$d/info"; printf "\\n\\036\\n"; cat "$d/pool"; printf "\\n\\036\\n"; cat "$d/fee"; printf "\\n\\036\\n"; cat "$d/hdrs"; ' +
      '  return 0; ' +
      '}; ' +
      'd=$(mktemp -d) || exit 1; trap \'rm -rf "$d"\' EXIT; ' +
      'fetch_xmr "$1" "$d" || { [[ -n "${2:-}" && "$2" != "$1" ]] && fetch_xmr "$2" "$d"; }',
      "bash",
      root.xmrNodeUrl,
      root.xmrFallbackUrl
    ]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "")
        var sep = raw.indexOf("\x1e")
        if (sep < 0) {
          root.xmrMempoolError = true
          return
        }
        var usedUrl = raw.slice(0, sep).trim()
        var payload = raw.slice(sep + 1)
        var parsed = Mempool.parseXmrPayload(payload, Mempool.hostFromUrl(usedUrl || root.xmrNodeUrl))
        if (parsed) {
          root.xmrMempool = parsed
          root.xmrMempoolAt = Date.now()
          root.xmrMempoolUpdated = root.nowClock()
          root.xmrMempoolError = false
          root.nowMs = Date.now()
        } else {
          root.xmrMempoolError = true
        }
      }
    }
    onExited: function(code) { if (code !== 0) root.xmrMempoolError = true }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.vertical ? root.current.icon : root.label
    fontSize: Style.font.body
    dimmed: root.priceText === "—"
    tooltipText: Mempool.safeText(root.current.name + " (" + root.current.symbol + ")"
      + (root.updatedAt ? " · " + strings.t("tooltip.updated").arg(root.updatedAt) : " · " + strings.t("tooltip.loading"))
      + ((root.cryptoError && root.index < 2) || (root.metalsError && root.index >= 2 && root.index < 4) || (root.equitiesError && root.index >= 4) ? " · " + strings.t("tooltip.failed") : ""), 120)
      + "\n" + strings.t("tooltip.hint")

    onPressed: function(b) {
      if (b === Qt.MiddleButton) root.refresh()
      else if (b === Qt.RightButton) root.cycle(1)
      else root.popupOpen = !root.popupOpen
    }
    onWheelMoved: function(delta) { root.cycle(delta < 0 ? 1 : -1) }
  }

  MempoolPopup {
    id: mempoolPopup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    strings: strings
    assets: root.assets
    activeIndex: root.index
    priceText: root.priceText
    currencyPrefix: root.currentIsIndex ? "" : root.prefix()

    chartPoints: root.activeChartPoints
    chartLoading: root.activeChartLoading
    chartError: root.activeChartError
    chartRange: root.chartRange
    chartHost: root.activeChartHost

    mempoolData: root.activeMempoolData
    mempoolLoading: root.activeMempoolLoading
    mempoolError: root.activeMempoolError
    updatedAt: root.activeUpdatedAt
    nowMs: root.nowMs

    onAssetSelected: function(idx) { root.selectAsset(idx) }
    onRangeSelected: function(r) { root.selectRange(r) }
    onRefreshRequested: root.refreshPopup()
  }
}
