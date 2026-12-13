import { Controller } from "@hotwired/stimulus"
import { addBottlePhoto } from "controllers/bottle_photo"

// "Fill in" suggestions on the add-a-bottle form.
//
// As the bottle's name is typed, asks the server for real bottle names that
// match (a hidden reference list; never existing bottles) and lists up to
// three under the name box. Choosing one fills the form's name and, where
// the list knows them and the member has not typed their own, the
// distillery, style and ABV. Nothing is saved: the member checks the form
// and submits it, and the usual "Did you mean" check still runs.
//
// Without JavaScript the panel stays hidden and the form works as before.
// All rendering is textContent/createElement; nothing typed becomes HTML.
export default class extends Controller {
  static targets = ["name", "distillery", "region", "style", "abv", "panel", "list", "status", "used"]
  static values = { url: String, delay: { type: Number, default: 250 } }

  connect() {
    this.request = 0
    if (this.hasUsedTarget && this.usedTarget.value === "1") {
      this.filledName = this.nameTarget.value.trim()
      if (this.element.dataset.prefilled === "true") {
        for (const field of [this.distilleryTarget, this.regionTarget, this.styleTarget, this.abvTarget]) {
          field.dataset.referenceFilled = field.value
        }
      }
      return
    }
    // A name carried in by the link that led here ("+ Add … as a new bottle").
    if (this.nameTarget.value.trim().length >= 3) this.lookUp()
  }

  disconnect() {
    clearTimeout(this.timer)
    this.request += 1
  }

  query() {
    clearTimeout(this.timer)
    this.close()
    this.statusTarget.classList.add("hidden")
    if (this.filledName && this.nameTarget.value.trim() !== this.filledName) {
      this.filledName = null
      this.usedTarget.value = ""
      for (const field of this.element.querySelectorAll("[data-reference-filled]")) {
        if (field.value === field.dataset.referenceFilled) field.value = ""
        delete field.dataset.referenceFilled
      }
    }
    const typed = this.nameTarget.value.trim()
    // The name a suggestion just filled in needs no second lookup.
    if (typed.length < 3 || typed === this.filledName) { this.close(); return }
    this.timer = setTimeout(() => this.lookUp(), this.delayValue)
  }

  async lookUp() {
    const typed = this.nameTarget.value.trim()
    const request = ++this.request
    const params = new URLSearchParams({ q: typed })
    if (this.hasDistilleryTarget && this.distilleryTarget.value.trim()) params.set("distillery", this.distilleryTarget.value.trim())

    let suggestions = []
    try {
      const response = await fetch(`${this.urlValue}?${params}`, { headers: { Accept: "application/json" } })
      if (response.ok) suggestions = await response.json()
    } catch {
      // Offline or interrupted: the form works without suggestions.
    }
    // A slower, older answer must not replace a newer one.
    if (request !== this.request) return
    Array.isArray(suggestions) && suggestions.length ? this.show(suggestions) : this.close()
  }

  show(suggestions) {
    this.listTarget.textContent = ""
    for (const suggestion of suggestions) this.listTarget.appendChild(this.row(suggestion))
    this.panelTarget.classList.remove("hidden")
  }

  close() {
    this.request += 1
    this.panelTarget.classList.add("hidden")
    this.listTarget.textContent = ""
  }

  row(suggestion) {
    const item = document.createElement("li")
    item.className = "flex flex-col gap-3 py-3 sm:flex-row sm:items-center sm:justify-between"

    const text = document.createElement("div")
    text.className = "min-w-0"
    const name = document.createElement("p")
    name.className = "font-semibold text-ink [overflow-wrap:anywhere]"
    name.textContent = suggestion.name
    addBottlePhoto(text, suggestion.photo_url)
    text.appendChild(name)
    if (suggestion.detail) {
      const detail = document.createElement("p")
      detail.className = "mt-1 text-sm text-mute"
      detail.textContent = suggestion.detail
      text.appendChild(detail)
    }

    const button = document.createElement("button")
    button.type = "button"
    button.className = "btn btn-secondary min-h-11 w-full shrink-0 cursor-pointer sm:w-auto"
    button.textContent = "Fill in"
    button.setAttribute("aria-label", `Fill in ${suggestion.name}`)
    button.addEventListener("click", () => this.fill(suggestion))

    item.append(text, button)
    return item
  }

  fill(suggestion) {
    this.nameTarget.value = suggestion.name
    this.filledName = suggestion.name
    this.fillField("distillery", suggestion.distillery)
    this.fillField("region", suggestion.region)
    this.fillField("style", suggestion.style)
    this.fillField("abv", suggestion.abv)
    if (this.hasUsedTarget) this.usedTarget.value = "1"
    this.close()
    this.statusTarget.classList.remove("hidden")
    this.nameTarget.focus()
  }

  // A field the member typed in themselves is theirs: only an empty field,
  // or one an earlier suggestion filled, takes a suggestion's value.
  fillField(name, value) {
    const targetName = `${name}Target`
    if (!this[`has${name[0].toUpperCase()}${name.slice(1)}Target`]) return
    const field = this[targetName]
    const ours = field.dataset.referenceFilled === field.value
    if (field.value.trim() !== "" && !ours) return

    field.value = value || ""
    field.dataset.referenceFilled = field.value
  }
}
