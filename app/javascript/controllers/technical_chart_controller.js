import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["canvas", "status", "readout", "retry"]
  static values = { url: String, timeframe: String }

  connect() {
    this.active = true
    this.details = this.element.closest("details")
    this.onToggle = () => { if (this.details.open) this.load() }
    this.details?.addEventListener("toggle", this.onToggle)
    this.observer = new IntersectionObserver(entries => {
      if (entries.some(entry => entry.isIntersecting)) this.load()
    }, { rootMargin: "150px" })
    this.observer.observe(this.element)
  }

  disconnect() {
    this.active = false
    this.observer?.disconnect()
    this.details?.removeEventListener("toggle", this.onToggle)
    this.request?.abort()
    this.chart?.remove()
    this.chart = null
  }

  async load() {
    if (!this.active || this.loaded || this.loading || (this.details && !this.details.open)) return
    this.loading = true
    this.retryTarget.hidden = true
    this.statusTarget.textContent = "차트를 불러오는 중…"
    this.request = new AbortController()
    try {
      const response = await fetch(this.urlValue, {
        headers: { Accept: "application/json" }, signal: this.request.signal
      })
      if (response.redirected) throw new Error("로그인 후 페이지를 다시 열어주세요.")
      const payload = await response.json()
      if (!response.ok) throw new Error(payload.error || "시세를 불러오지 못했습니다.")
      if (!payload.bars?.length) throw new Error("조회 가능한 시세가 없습니다.")
      const library = await import("lightweight-charts")
      if (!this.active) return
      this.renderChart(library, payload)
      this.loaded = true
      this.observer.disconnect()
    } catch (error) {
      if (error.name === "AbortError" || !this.active) return
      this.chart?.remove()
      this.chart = null
      this.statusTarget.textContent = error.message
      this.retryTarget.hidden = false
    } finally {
      this.loading = false
    }
  }

  retry() { this.load() }

  renderChart(library, payload) {
    const { createChart, CandlestickSeries, LineSeries, HistogramSeries } = library
    this.bars = payload.bars
    this.rows = new Map(this.bars.map(row => [row.time, row]))
    this.canvasTarget.classList.toggle("is-daily", this.timeframeValue === "daily")
    this.chart = createChart(this.canvasTarget, {
      autoSize: true,
      layout: { textColor: "#a4b3c5", background: { type: "solid", color: "#131f30" }, attributionLogo: true, panes: { separatorColor: "#2b3d52", separatorHoverColor: "#45c7bb" } },
      grid: { vertLines: { color: "#1e2e42" }, horzLines: { color: "#25364b" } },
      localization: { locale: "ko-KR" },
      rightPriceScale: { minimumWidth: 65, borderColor: "#2b3d52" },
      timeScale: { borderColor: "#2b3d52", rightOffset: 2 },
      handleScroll: { vertTouchDrag: false, horzTouchDrag: true },
      handleScale: { pinch: true, mouseWheel: true, axisPressedMouseMove: true }
    })
    const candles = this.chart.addSeries(CandlestickSeries, {
      upColor: "#ff7b87", downColor: "#78a9ff", borderVisible: false,
      wickUpColor: "#ff7b87", wickDownColor: "#78a9ff", priceLineVisible: false
    })
    candles.setData(this.bars.map(row => {
      const candle = { time: row.time, open: row.open, high: row.high, low: row.low, close: row.close }
      if (row.confirmed === false) {
        candle.color = row.close >= row.open ? "#c79af8" : "#45c7bb"
        candle.wickColor = candle.color
      }
      return candle
    }))
    const sma = this.chart.addSeries(LineSeries, { color: "#e8a028", lineWidth: 2, ...this.indicatorOptions() })
    sma.setData(this.points("sma20"))
    const volumes = this.chart.addSeries(HistogramSeries, {
      ...this.indicatorOptions({ volume: true })
    }, 1)
    volumes.setData(this.bars.map(row => ({ time: row.time, value: row.volume, color: row.close >= row.open ? "#ef9a9a" : "#93b7f7" })))
    let oscillatorPane = 2
    if (this.timeframeValue === "daily") {
      oscillatorPane = 3
      const k = this.chart.addSeries(LineSeries, { color: "#ea9b23", lineWidth: 2, ...this.indicatorOptions() }, 2)
      const d = this.chart.addSeries(LineSeries, { color: "#945ec7", lineWidth: 2, ...this.indicatorOptions() }, 2)
      k.setData(this.points("slow_k"))
      d.setData(this.points("slow_d"))
      for (const price of [20, 80]) k.createPriceLine({ price, color: "#61748c", lineWidth: 1, lineStyle: 2, axisLabelVisible: false })
    }
    const oscillator = this.chart.addSeries(HistogramSeries, {
      ...this.indicatorOptions()
    }, oscillatorPane)
    oscillator.setData(this.points("oscillator").map(point => ({ ...point, color: point.value >= 0 ? "#efb291" : "#97cbe3" })))
    oscillator.createPriceLine({ price: 0, color: "#879bb2", lineWidth: 1, axisLabelVisible: false })
    this.chart.panes()[0].setHeight(250)
    this.chart.panes()[1].setHeight(90)
    if (oscillatorPane === 3) this.chart.panes()[2].setHeight(115)
    this.chart.panes()[oscillatorPane].setHeight(120)
    this.chart.subscribeCrosshairMove(param => this.showValues(param.time))
    this.chart.subscribeClick(param => this.showValues(param.time))
    const pending = this.bars.some(row => row.confirmed === false) ? " · 보라/청록 주봉은 진행 중" : ""
    this.statusTarget.textContent = `기준 ${payload.trade_date} · 과거 조회 ${this.bars[0].time}부터${pending}${payload.error ? " · 갱신 실패: 이전 시세" : ""}`
    this.reset()
    this.showValues(this.bars.at(-1).time)
  }

  indicatorOptions({ volume = false } = {}) {
    return { title: "", priceLineVisible: false, lastValueVisible: false,
      ...(volume ? { priceFormat: { type: "volume" } } : {}) }
  }

  points(key) {
    return this.bars.map(row => row[key] == null ? { time: row.time } : { time: row.time, value: row[key] })
  }

  reset() {
    if (!this.chart) return
    const latest = new Date(`${this.bars.at(-1).time}T00:00:00Z`)
    if (this.timeframeValue === "weekly") latest.setUTCFullYear(latest.getUTCFullYear() - 2)
    else latest.setUTCMonth(latest.getUTCMonth() - 6)
    const from = latest.toISOString().slice(0, 10)
    const index = this.bars.findIndex(row => row.time >= from)
    this.chart.timeScale().setVisibleLogicalRange({ from: Math.max(0, index), to: this.bars.length + 1 })
  }

  showValues(time) {
    if (!time) return
    const key = typeof time === "string" ? time : `${time.year}-${String(time.month).padStart(2, "0")}-${String(time.day).padStart(2, "0")}`
    const row = this.rows.get(key)
    if (!row) return
    const fmt = value => value == null ? "자료 부족" : Number(value).toLocaleString("ko-KR", { maximumFractionDigits: 2 })
    const values = [`${key}${row.confirmed === false ? " (진행 중)" : ""}`, `시 ${fmt(row.open)} 고 ${fmt(row.high)} 저 ${fmt(row.low)} 종 ${fmt(row.close)}`, `SMA20 ${fmt(row.sma20)}`, `거래량 ${fmt(row.volume)}`, `Osc ${fmt(row.oscillator)}`]
    if (this.timeframeValue === "daily") values.push(`Slow K ${fmt(row.slow_k)} / D ${fmt(row.slow_d)}`)
    this.readoutTarget.textContent = values.join(" · ")
  }
}
