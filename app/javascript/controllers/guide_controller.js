import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  measure(kind) {
    // The visitor can change consent while this slide deck stays open.
    const endpoint = document.querySelector("[data-preview-measurement]")?.dataset.previewMeasurement
    if (!endpoint || this.measured?.has(kind)) return
    this.measured ||= new Set()
    this.measured.add(kind)
    fetch(endpoint, {
      method: "POST", body: new URLSearchParams({ kind }),
      headers: { "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "" }
    }).catch(() => {})
  }

  static targets = ["art", "stage", "frame", "zoom", "projected", "back", "forward",
    "fade", "counter", "offer", "reader", "slide", "script", "next", "prev", "progress",
    "large", "full", "guests", "plus", "minus", "first", "second", "both"]

  connect() {
    this.reset()
    if (this.hasGuestsTarget) this.scale(1)
  }

  reset() {
    this.index = -1
    this.artTarget.hidden = false
    if (!this.hasStageTarget) return
    this.stageTarget.hidden = true
    this.frameTargets.forEach(el => el.setAttribute("aria-pressed", "false"))
    this.close()
    this.shrink()
  }

  select(event) {
    const index = this.frameTargets.indexOf(event.currentTarget)
    if (index === this.index) this.reset()
    else this.show(index)
  }

  show(index) {
    const frames = this.frameTargets
    if (!frames[index]) return
    this.measure("slides")
    this.index = index
    this.artTarget.hidden = true
    this.stageTarget.hidden = false
    this.copyImage(frames[index], this.projectedTarget)
    frames.forEach((el, i) => el.setAttribute("aria-pressed", String(i === index)))
    this.backTarget.disabled = index === 0
    this.forwardTarget.disabled = index === frames.length - 1
    this.counterTarget.textContent = (index + 1) + " / " + frames.length
    this.zoomTarget.disabled = frames[index].classList.contains("teaser")
    this.fadeTarget.hidden = !this.zoomTarget.disabled
  }

  copyImage(frame, dest) {
    const image = frame.querySelector("img")
    dest.src = image.src
    dest.alt = image.alt
  }

  back() { this.show(this.index - 1) }
  forward() { this.show(this.index + 1) }
  options() {
    this.offerTarget.focus({ preventScroll: true })
    this.offerTarget.scrollIntoView({ block: "center" })
  }

  read() {
    this.showScript(this.scriptTargets[this.index] ? this.index : 0)
    this.readerTarget.showModal()
    this.measure("script")
  }

  showScript(index) {
    const scripts = this.scriptTargets
    if (!scripts[index]) return
    this.scriptIndex = index
    this.copyImage(this.frameTargets[index], this.slideTarget)
    scripts.forEach((el, i) => el.hidden = i !== index)
    this.progressTarget.textContent = "Preview " + (index + 1) + " of " + scripts.length
    this.prevTarget.disabled = index === 0
    this.nextTarget.disabled = index === scripts.length - 1
    this.readerTarget.scrollTop = 0
  }

  nextScript() { this.showScript(this.scriptIndex + 1) }
  prevScript() { this.showScript(this.scriptIndex - 1) }
  close() { this.readerTarget.close() }

  enlarge() {
    const i = this.readerTarget.open ? this.scriptIndex : this.index
    if (!this.frameTargets[i] || this.frameTargets[i].classList.contains("teaser")) return
    this.copyImage(this.frameTargets[i], this.fullTarget)
    this.largeTarget.showModal()
  }

  shrink() { this.largeTarget.close() }
  increase() { this.scale(this.guests + 1) }
  decrease() { this.scale(this.guests - 1) }

  scale(n) {
    this.guests = Math.min(24, Math.max(1, n))
    this.minusTarget.disabled = this.guests === 1
    this.plusTarget.disabled = this.guests === 24
    this.guestsTarget.value = this.guests
    const ounces = halves => {
      const count = halves * this.guests
      return (Math.floor(count / 2) || "") + (count % 2 ? "½" : "") + " oz"
    }
    this.firstTarget.textContent = ounces(3) + " cognac, " + ounces(1) + " peach brandy and optional berries."
    this.secondTarget.textContent = ounces(4) + " bourbon."
    this.bothTarget.textContent = ounces(1) + " simple syrup, " + 16 * this.guests + " mint leaves and crushed ice."
  }
}
