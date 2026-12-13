import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// Never replace an unfinished note when the host advances.
export default class extends Controller {
  static values = { url: String, state: Array }
  static targets = ["count", "notice", "save"]

  connect() {
    this.dirty = false
    this.timer = setInterval(() => this.poll(), 4000)
  }

  editing(event) {
    this.dirty = true
    if (event.target.name === "rating") this.saveTarget.disabled = false
  }

  disconnect() {
    clearInterval(this.timer)
    this.request?.abort()
  }

  async poll() {
    if (document.hidden || this.request) return
    this.request = new AbortController()
    try {
      const res = await fetch(this.urlValue, { signal: this.request.signal, headers: { Accept: "application/json" } })
      if (res.redirected || res.status === 401) return this.refresh()
      if (!res.ok) return
      const [id, revealed, votes] = await res.json()
      if (this.hasCountTarget) this.countTarget.textContent = votes
      if (id !== this.stateValue[0] || revealed !== this.stateValue[1]) this.refresh()
    } catch {
      // Retry on the next tick, leaving the current form intact.
    } finally { this.request = null }
  }

  refresh() {
    clearInterval(this.timer)
    if (this.dirty) this.noticeTarget.hidden = false
    else Turbo.visit(window.location.href, { action: "replace" })
  }
}
