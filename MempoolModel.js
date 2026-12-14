.pragma library

var DEFAULT_BTC_API = "https://mempool.space"
var DEFAULT_XMR_NODE = "https://node.sethforprivacy.com"
var FALLBACK_XMR_NODE = "https://xmr-node.cakewallet.com:18081"
var MAX_PAYLOAD_CHARS = 524288

// Strip markup/control chars so strings passed to tooltips or labels stay plain.
function safeText(value, maxLen) {
  var limit = maxLen > 0 ? maxLen : 64
  var s = String(value === undefined || value === null ? "" : value)
  s = s.replace(/[\x00-\x1f\x7f]/g, " ")
       .replace(/[<>&]/g, "")
       .replace(/\s+/g, " ")
       .trim()
  if (s.length > limit) s = s.slice(0, limit - 1) + "…"
  return s
}

// Allow only HTTPS URLs, or HTTP to loopback (for a local node).
function sanitizeUrl(raw, fallback) {
  var s = String(raw || "").trim().replace(/\/+$/, "")
  if (!s || s.length > 200) return fallback
  if (/[\s"'`$;|&<>\\]/.test(s)) return fallback
  if (/^https:\/\/[A-Za-z0-9.-]+(?::[0-9]{1,5})?(?:\/[A-Za-z0-9._~\/-]*)?$/.test(s)) return s
  if (/^http:\/\/(?:127\.0\.0\.1|localhost)(?::[0-9]{1,5})?(?:\/[A-Za-z0-9._~\/-]*)?$/.test(s)) return s
  return fallback
}

function hostFromUrl(url) {
  var m = String(url || "").match(/^https?:\/\/([^\/]+)/)
  return m ? safeText(m[1], 40) : ""
}

function finiteNumber(v, fallback) {
  var n = Number(v)
  return isFinite(n) ? n : (fallback !== undefined ? fallback : 0)
}

function clamp01(v) {
  var n = finiteNumber(v, 0)
  return Math.max(0, Math.min(1, n))
}

function formatFeeRate(v) {
  var n = finiteNumber(v, 0)
  if (n <= 0) return "0"
  if (n >= 100) return String(Math.round(n))
  if (n >= 10) return String(Math.round(n * 10) / 10)
  if (n >= 1) return String(Math.round(n * 10) / 10)
  return String(Math.round(n * 100) / 100)
}

function formatNXmrPerByte(piconeroPerByte) {
  var n = finiteNumber(piconeroPerByte, 0) / 1000 // 1 nXMR = 1000 piconero
  if (n >= 1000) {
    var k = n / 1000
    return (k >= 10 ? Math.round(k) : Math.round(k * 10) / 10) + "k"
  }
  if (n >= 10) return String(Math.round(n))
  return String(Math.round(n * 10) / 10)
}

function formatXmrFee(piconeroPerByte, bytes) {
  var totalXmr = (finiteNumber(piconeroPerByte, 0) * Math.max(500, finiteNumber(bytes, 1600))) / 1e12
  if (totalXmr <= 0) return "0 XMR"
  if (totalXmr >= 0.01) return totalXmr.toFixed(3) + " XMR"
  if (totalXmr >= 0.001) return totalXmr.toFixed(4) + " XMR"
  return totalXmr.toFixed(5) + " XMR"
}

function formatCompact(n) {
  var v = finiteNumber(n, 0)
  if (v >= 1000000) return (v / 1000000).toFixed(1) + "M"
  if (v >= 10000) return Math.round(v / 1000) + "k"
  if (v >= 1000) return (v / 1000).toFixed(1) + "k"
  return String(Math.round(v))
}

function formatHeight(h) {
  var n = Math.max(0, Math.round(finiteNumber(h, 0)))
  if (n === 0) return "—"
  return String(n).replace(/\B(?=(\d{3})+(?!\d))/g, ",")
}

function formatMB(bytes) {
  var mb = finiteNumber(bytes, 0) / 1e6
  if (mb >= 100) return Math.round(mb) + " MB"
  if (mb >= 10) return mb.toFixed(1) + " MB"
  return mb.toFixed(2) + " MB"
}

function formatVMB(vbytes) {
  var mb = finiteNumber(vbytes, 0) / 1e6
  if (mb >= 100) return Math.round(mb) + " vMB"
  if (mb >= 10) return mb.toFixed(1) + " vMB"
  return mb.toFixed(2) + " vMB"
}

function formatKB(bytes) {
  var kb = finiteNumber(bytes, 0) / 1000
  if (kb >= 1000) return (kb / 1000).toFixed(2) + " MB"
  if (kb >= 10) return Math.round(kb) + " kB"
  return kb.toFixed(1) + " kB"
}

function formatAge(unixSec, nowMs, strings) {
  var ts = finiteNumber(unixSec, 0)
  if (ts <= 0) return "—"
  var diffSec = Math.max(0, Math.floor((nowMs - ts * 1000) / 1000))
  if (diffSec < 15) return strings ? strings.t("mempool.justNow") : "just now"
  if (diffSec < 60) return strings ? strings.t("mempool.secAgo").arg(diffSec) : (diffSec + "s ago")
  var mins = Math.floor(diffSec / 60)
  if (mins < 60) return strings ? strings.t("mempool.minAgo").arg(mins) : (mins + "m ago")
  var hrs = Math.floor(mins / 60)
  var remMins = mins % 60
  return strings ? strings.t("mempool.hourAgo").arg(hrs).arg(remMins) : (hrs + "h " + remMins + "m ago")
}

// Parse mempool.space 4-part response separated by ASCII 0x1E (record separator).
function parseBtcPayload(rawText, host) {
  var raw = String(rawText || "")
  if (!raw || raw.length > MAX_PAYLOAD_CHARS) return null

  var parts = raw.split("\x1e")
  if (parts.length < 4) return null

  var feesJson, pendingJson, blocksJson, summaryJson
  try {
    feesJson = JSON.parse(parts[0].trim())
    pendingJson = JSON.parse(parts[1].trim())
    blocksJson = JSON.parse(parts[2].trim())
    summaryJson = JSON.parse(parts[3].trim())
  } catch (e) {
    return null
  }

  if (!Array.isArray(blocksJson) || blocksJson.length === 0) return null
  if (!Array.isArray(pendingJson)) pendingJson = []

  // Projected blocks: mempool.space returns index 0 = next block (~10m), 1 = ~20m, 2 = ~30m.
  // Display left-to-right like mempool.space: [+3, +2, +1] so +1 sits right next to the divider.
  var pendingBlocks = []
  for (var p = 2; p >= 0; p--) {
    var eta = p === 0 ? "~10m" : (p === 1 ? "~20m" : "~30m")
    if (p < pendingJson.length && pendingJson[p]) {
      var pb = pendingJson[p]
      var vsize = Math.max(0, finiteNumber(pb.blockVSize !== undefined ? pb.blockVSize : pb.vsize, 0))
      var medFee = finiteNumber(pb.medianFee, 0)
      var range = Array.isArray(pb.feeRange) ? pb.feeRange : []
      var lowFee = range.length > 0 ? finiteNumber(range[0], medFee) : medFee
      var highFee = range.length > 0 ? finiteNumber(range[range.length - 1], medFee) : medFee
      pendingBlocks.push({
        empty: false,
        isNext: p === 0,
        eta: eta,
        fill: clamp01(vsize / 1000000),
        value: "~" + formatFeeRate(medFee),
        unit: "sat/vB",
        bottom: formatCompact(pb.nTx) + " tx",
        rangeText: formatFeeRate(lowFee) + "–" + formatFeeRate(highFee)
      })
    } else {
      pendingBlocks.push({
        empty: true,
        isNext: p === 0,
        eta: eta,
        fill: 0,
        value: "—",
        unit: "",
        bottom: "",
        rangeText: ""
      })
    }
  }

  // Confirmed blocks: index 0 = latest tip. Keep 4 newest left-to-right [tip, tip-1, tip-2, tip-3].
  var confirmedBlocks = []
  var maxConfirmed = Math.min(4, blocksJson.length)
  for (var c = 0; c < maxConfirmed; c++) {
    var cb = blocksJson[c] || {}
    var extras = cb.extras || {}
    var poolName = extras.pool && extras.pool.name ? safeText(extras.pool.name, 20) : ""
    var med = extras.medianFee !== undefined ? finiteNumber(extras.medianFee, 0)
      : (extras.avgFeeRate !== undefined ? finiteNumber(extras.avgFeeRate, 0) : 0)
    var weight = finiteNumber(cb.weight, 0)
    var size = finiteNumber(cb.size, 0)
    confirmedBlocks.push({
      isTip: c === 0,
      height: Math.max(0, Math.round(finiteNumber(cb.height, 0))),
      timestamp: Math.max(0, Math.round(finiteNumber(cb.timestamp, 0))),
      txCount: Math.max(0, Math.round(finiteNumber(cb.tx_count, 0))),
      fill: weight > 0 ? clamp01(weight / 4000000) : clamp01(size / 1500000),
      value: med > 0 ? ("~" + formatFeeRate(med)) : formatMB(size),
      unit: med > 0 ? "sat/vB" : (formatCompact(cb.tx_count) + " tx"),
      pool: poolName
    })
  }

  var tip = confirmedBlocks[0]
  var feeTiers = [
    { key: "mempool.fee.fast",   value: formatFeeRate(feesJson.fastestFee),  unit: "sat/vB", sub: "~10m", accent: true },
    { key: "mempool.fee.medium", value: formatFeeRate(feesJson.halfHourFee), unit: "sat/vB", sub: "~30m", accent: false },
    { key: "mempool.fee.low",    value: formatFeeRate(feesJson.hourFee),     unit: "sat/vB", sub: "~1h",  accent: false },
    { key: "mempool.fee.min",    value: formatFeeRate(feesJson.minimumFee !== undefined ? feesJson.minimumFee : feesJson.economyFee), unit: "sat/vB", sub: "min", accent: false }
  ]

  return {
    chain: "btc",
    host: safeText(host, 40),
    pendingBlocks: pendingBlocks,
    confirmedBlocks: confirmedBlocks,
    tipHeight: tip.height,
    lastBlockTime: tip.timestamp,
    lastBlockSub: tip.pool || "",
    mempoolCount: Math.max(0, Math.round(finiteNumber(summaryJson.count, 0))),
    mempoolSizeText: formatVMB(summaryJson.vsize),
    heightSubKey: "mempool.btcTarget",
    heightSubArg: "",
    feeTiers: feeTiers
  }
}

// Parse Monero 4-part daemon RPC response separated by ASCII 0x1E:
// [0] get_info, [1] get_transaction_pool_stats, [2] get_fee_estimate, [3] get_block_headers_range
function parseXmrPayload(rawText, host) {
  var raw = String(rawText || "")
  if (!raw || raw.length > MAX_PAYLOAD_CHARS) return null

  var parts = raw.split("\x1e")
  if (parts.length < 4) return null

  var infoJson, poolJson, feeJson, headersJson
  try {
    infoJson = JSON.parse(parts[0].trim())
    poolJson = JSON.parse(parts[1].trim())
    feeJson = JSON.parse(parts[2].trim())
    headersJson = JSON.parse(parts[3].trim())
  } catch (e) {
    return null
  }

  var info = infoJson && infoJson.result ? infoJson.result : null
  var pool = poolJson && poolJson.pool_stats ? poolJson.pool_stats : null
  var feeRes = feeJson && feeJson.result ? feeJson.result : null
  var headers = headersJson && headersJson.result && Array.isArray(headersJson.result.headers)
    ? headersJson.result.headers : null

  if (!info || !headers || headers.length === 0) return null

  var medianWeight = Math.max(100000, finiteNumber(info.block_weight_median || info.block_size_median, 300000))
  var poolBytes = pool ? Math.max(0, finiteNumber(pool.bytes_total, 0)) : 0
  var poolTxs = pool ? Math.max(0, Math.round(finiteNumber(pool.txs_total, info.tx_pool_size))) : Math.max(0, Math.round(finiteNumber(info.tx_pool_size, 0)))
  var medTxBytes = pool && finiteNumber(pool.bytes_med, 0) > 0 ? finiteNumber(pool.bytes_med, 1600) : 1600

  // Slice pending mempool into up to 3 projected 2-minute blocks using Monero's
  // penalty-free median block weight (typically 300 kB).
  var b1Bytes = Math.min(poolBytes, medianWeight)
  var b2Bytes = Math.min(Math.max(0, poolBytes - medianWeight), medianWeight)
  var b3Bytes = Math.max(0, poolBytes - medianWeight * 2)
  var b1Txs = poolBytes > 0 ? Math.round(poolTxs * (b1Bytes / poolBytes)) : poolTxs
  var b2Txs = poolBytes > 0 ? Math.round(poolTxs * (b2Bytes / poolBytes)) : 0
  var b3Txs = Math.max(0, poolTxs - b1Txs - b2Txs)

  function makeXmrPending(eta, bytes, txs, isNext) {
    if (bytes > 0 || (isNext && txs > 0)) {
      var ratio = clamp01(bytes / medianWeight)
      return {
        empty: false,
        isNext: isNext,
        eta: eta,
        fill: ratio,
        value: formatKB(bytes),
        unit: formatCompact(txs) + " tx",
        bottom: Math.round(ratio * 100) + "% med"
      }
    }
    return {
      empty: true,
      isNext: isNext,
      eta: eta,
      fill: 0,
      value: "—",
      unit: "",
      bottom: ""
    }
  }

  var pendingBlocks = [
    makeXmrPending("~6m", b3Bytes, b3Txs, false),
    makeXmrPending("~4m", b2Bytes, b2Txs, false),
    makeXmrPending("~2m", b1Bytes, b1Txs, true)
  ]

  // get_block_headers_range returns ascending heights; reverse so newest is index 0.
  var sorted = headers.slice().sort(function(a, b) {
    return finiteNumber(b.height, 0) - finiteNumber(a.height, 0)
  })
  var confirmedBlocks = []
  var maxConfirmed = Math.min(4, sorted.length)
  for (var i = 0; i < maxConfirmed; i++) {
    var h = sorted[i] || {}
    var bw = Math.max(0, finiteNumber(h.block_weight !== undefined ? h.block_weight : h.block_size, 0))
    confirmedBlocks.push({
      isTip: i === 0,
      height: Math.max(0, Math.round(finiteNumber(h.height, 0))),
      timestamp: Math.max(0, Math.round(finiteNumber(h.timestamp, 0))),
      txCount: Math.max(0, Math.round(finiteNumber(h.num_txes, 0))),
      fill: clamp01(bw / medianWeight),
      value: formatKB(bw),
      unit: formatCompact(h.num_txes) + " tx",
      rewardXmr: (finiteNumber(h.reward, 0) / 1e12).toFixed(2)
    })
  }

  var tip = confirmedBlocks[0]
  var feesArr = feeRes && Array.isArray(feeRes.fees) && feeRes.fees.length >= 4
    ? feeRes.fees
    : [
        finiteNumber(feeRes ? feeRes.fee : 20000, 20000),
        finiteNumber(feeRes ? feeRes.fee : 20000, 20000) * 4,
        finiteNumber(feeRes ? feeRes.fee : 20000, 20000) * 16,
        finiteNumber(feeRes ? feeRes.fee : 20000, 20000) * 200
      ]

  var feeTiers = [
    { key: "mempool.xmrFee.slow",     value: formatNXmrPerByte(feesArr[0]), unit: "nXMR/B", sub: formatXmrFee(feesArr[0], medTxBytes), accent: false },
    { key: "mempool.xmrFee.normal",   value: formatNXmrPerByte(feesArr[1]), unit: "nXMR/B", sub: formatXmrFee(feesArr[1], medTxBytes), accent: true },
    { key: "mempool.xmrFee.fast",     value: formatNXmrPerByte(feesArr[2]), unit: "nXMR/B", sub: formatXmrFee(feesArr[2], medTxBytes), accent: false },
    { key: "mempool.xmrFee.priority", value: formatNXmrPerByte(feesArr[3]), unit: "nXMR/B", sub: formatXmrFee(feesArr[3], medTxBytes), accent: false }
  ]

  return {
    chain: "xmr",
    host: safeText(host, 40),
    pendingBlocks: pendingBlocks,
    confirmedBlocks: confirmedBlocks,
    tipHeight: tip.height,
    lastBlockTime: tip.timestamp,
    lastBlockSub: tip.rewardXmr ? (tip.rewardXmr + " XMR") : "",
    mempoolCount: poolTxs,
    mempoolSizeText: formatKB(poolBytes),
    heightSubKey: "mempool.xmrTarget",
    heightSubArg: String(Math.round(medianWeight / 1000)),
    feeTiers: feeTiers
  }
}

// --------------------------------------------------------------- Price Charts

function downsamplePoints(points, maxCount) {
  var limit = maxCount > 2 ? maxCount : 120
  if (!Array.isArray(points) || points.length <= limit) return points || []
  var out = []
  var step = (points.length - 1) / (limit - 1)
  for (var i = 0; i < limit; i++) {
    var idx = Math.min(points.length - 1, Math.round(i * step))
    out.push(points[idx])
  }
  return out
}

function chartSourceFor(assetId, range, currency) {
  var cur = String(currency || "usd").toLowerCase().replace(/[^a-z]/g, "") || "usd"
  var r = (range === "7d" || range === "30d" || range === "1y") ? range : "24h"
  if (assetId === "btc" || assetId === "xmr") {
    var coin = assetId === "btc" ? "bitcoin" : "monero"
    var days = r === "1y" ? "365" : (r === "30d" ? "30" : (r === "7d" ? "7" : "1"))
    return {
      kind: "coingecko",
      host: "coingecko.com",
      url: "https://api.coingecko.com/api/v3/coins/" + coin + "/market_chart?vs_currency=" + cur + "&days=" + days
    }
  }
  if (assetId === "xau" || assetId === "xag") {
    var sym = assetId === "xau" ? "GC=F" : "SI=F"
    var qs = r === "1y" ? "range=1y&interval=1d"
      : (r === "30d" ? "range=1mo&interval=1h"
      : (r === "7d" ? "range=5d&interval=1h" : "range=2d&interval=15m"))
    return {
      kind: "yahoo",
      host: "finance.yahoo.com",
      url: "https://query1.finance.yahoo.com/v8/finance/chart/" + sym + "?" + qs
    }
  }
  if (assetId === "spy" || assetId === "ixic") {
    var eqSym = assetId === "spy" ? "SPY" : "%5EIXIC"
    var eqQs = r === "1y" ? "range=1y&interval=1d"
      : (r === "30d" ? "range=1mo&interval=1h" : "range=5d&interval=15m")
    return {
      kind: "yahoo-equity",
      host: "finance.yahoo.com",
      url: "https://query1.finance.yahoo.com/v8/finance/chart/" + eqSym + "?" + eqQs
    }
  }
  return null
}

function parseCoinGeckoChart(rawText) {
  var raw = String(rawText || "")
  if (!raw || raw.length > MAX_PAYLOAD_CHARS) return null
  var data
  try {
    data = JSON.parse(raw)
  } catch (e) {
    return null
  }
  if (!data || !Array.isArray(data.prices) || data.prices.length < 2) return null
  var pts = []
  for (var i = 0; i < data.prices.length; i++) {
    var row = data.prices[i]
    if (!Array.isArray(row) || row.length < 2) continue
    var t = finiteNumber(row[0], 0)
    var p = finiteNumber(row[1], 0)
    if (t > 0 && p > 0) pts.push({ t: t, p: p })
  }
  if (pts.length < 2) return null
  return downsamplePoints(pts, 120)
}

function parseYahooChart(rawText, fx, range, isEquity) {
  var raw = String(rawText || "")
  if (!raw || raw.length > MAX_PAYLOAD_CHARS) return null
  var data
  try {
    data = JSON.parse(raw)
  } catch (e) {
    return null
  }
  var res = data && data.chart && Array.isArray(data.chart.result) ? data.chart.result[0] : null
  if (!res || !Array.isArray(res.timestamp)) return null
  var quotes = res.indicators && Array.isArray(res.indicators.quote) ? res.indicators.quote[0] : null
  var closes = quotes && Array.isArray(quotes.close) ? quotes.close : null
  if (!closes) return null

  var rate = finiteNumber(fx, 1)
  if (rate <= 0) rate = 1
  var pts = []
  var len = Math.min(res.timestamp.length, closes.length)
  for (var i = 0; i < len; i++) {
    var ts = finiteNumber(res.timestamp[i], 0)
    var val = closes[i]
    if (val === null || val === undefined) continue
    var p = finiteNumber(val, 0) * rate
    if (ts > 0 && p > 0) pts.push({ t: ts * 1000, p: p })
  }
  if (pts.length < 2) return null

  // Slice trailing trading day for 24h view so weekends still render a crisp curve.
  if (range === "24h") {
    if (isEquity) {
      var cutoff = pts[pts.length - 1].t - 20 * 3600 * 1000
      var dayPts = pts.filter(function(pt) { return pt.t >= cutoff })
      pts = dayPts.length >= 2 ? dayPts : pts.slice(Math.max(0, pts.length - 27))
    } else if (pts.length > 96) {
      pts = pts.slice(pts.length - 96)
    }
  }
  return downsamplePoints(pts, 120)
}
