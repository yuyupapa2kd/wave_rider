import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { url: String }

  connect() { this.active = true; this.attempts = 0; this.schedule() }
  disconnect() { this.active = false; clearTimeout(this.timer); this.request?.abort() }

  schedule() {
    if (this.active && this.attempts < 60 && this.element.querySelector('[data-chart-pending="true"]')) {
      this.timer = setTimeout(() => this.refresh(), 5000)
    }
  }

  async refresh() {
    this.attempts += 1
    this.request = new AbortController()
    try {
      const response = await fetch(this.urlValue, { signal: this.request.signal, headers: { Accept: "text/html" } })
      if (response.ok && !response.redirected && this.active) this.element.innerHTML = await response.text()
    } catch (error) {
      if (error.name === "AbortError") return
    }
    this.schedule()
  }
}
