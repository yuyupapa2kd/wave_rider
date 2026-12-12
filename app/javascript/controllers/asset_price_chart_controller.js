import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["canvas"]
  static values = { points: Array }

  async connect() {
    this.active = true
    if (!this.pointsValue.length) return
    const { createChart, LineSeries, createSeriesMarkers } = await import("lightweight-charts")
    if (!this.active) return
    this.chart = createChart(this.canvasTarget, {
      autoSize: true, height: 170,
      layout: { attributionLogo: false, background: { color: "#131f30" }, textColor: "#a4b3c5" },
      grid: { vertLines: { visible: false }, horzLines: { color: "#25364b" } },
      rightPriceScale: { borderVisible: false },
      timeScale: { borderVisible: false }, handleScroll: false, handleScale: false
    })
    const series = this.chart.addSeries(LineSeries, {
      color: "#45c7bb", lineWidth: 2, priceLineVisible: false, lastValueVisible: false,
      priceFormat: { type: "price", precision: this.pointsValue.at(-1).value < 10 ? 4 : 2, minMove: this.pointsValue.at(-1).value < 10 ? 0.0001 : 0.01 }
    })
    series.setData(this.pointsValue)
    const last = this.pointsValue.at(-1)
    createSeriesMarkers(series, [{ time: last.time, position: "inBar", shape: "circle", color: last.pending ? "#efb65c" : "#53c6be", size: 1 }])
    this.chart.timeScale().fitContent()

  }

  disconnect() {
    this.active = false
    this.chart?.remove()
  }
}
