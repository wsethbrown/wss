import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["deck", "list", "query", "results", "hint", "edited"]
  static values = { decks: Object, url: String }

  connect() {
    const suggested = new Set(this.picks.map(row => row.id))
    this.rows = Array.from(this.listTarget.children, li => {
      const id = Number(li.querySelector("input").value)
      return { id, name: li.textContent, fromDeck: suggested.has(id) }
    })
    this.describe()
    this.render()
  }

  get picks() {
    return this.hasDeckTarget ? this.decksValue[this.deckTarget.value] || [] : []
  }

  describe() {
    const missing = this.picks.filter(r => !r.id && !r.flexible).map(r => r.name)
    const recipes = this.picks.filter(r => r.flexible).map(r => r.name)
    const hints = []
    if (missing.length) hints.push("Choose a bottle for " + missing.join(", ") + ".")
    if (recipes.length) hints.push("Choose the bottles for " + recipes.join(", ") + ". Add the bottles you plan to use below.")
    this.hintTarget.textContent = hints.join(" ")
  }

  choose() {
    this.rows = this.rows.filter(r => !r.fromDeck)
    for (const row of this.picks) {
      if (row.id && !this.rows.some(r => r.id === row.id)) this.rows.push({...row, fromDeck: true})
    }
    this.describe()
    this.render()
  }

  prevent(event) { event.preventDefault() }

  search() {
    clearTimeout(this.timer)
    this.request?.abort()
    this.resultsTarget.replaceChildren()
    const query = this.queryTarget.value.trim()
    if (query.length < 2) return
    this.timer = setTimeout(async () => {
      this.request = new AbortController()
      try {
        const response = await fetch(this.urlValue + "?q=" + encodeURIComponent(query), {signal: this.request.signal})
        if (!response.ok) throw new Error()
        const matches = await response.json()
        if (this.queryTarget.value.trim() !== query) return
        if (!matches.length) this.resultsTarget.textContent = "No matches."
        for (const match of matches) {
          const button = this.button([match.display_name, match.detail].filter(Boolean).join(" — "), () => {
            this.rows.push({id: match.id, name: match.display_name})
            this.queryTarget.value = ""
            this.resultsTarget.replaceChildren()
            this.render()
            this.queryTarget.focus()
          })
          button.disabled = this.rows.some(row => row.id === match.id)
          button.className = "block w-full border-b border-hairline py-3 text-left disabled:opacity-50"
          this.resultsTarget.append(button)
        }
      } catch (error) {
        if (error.name !== "AbortError") this.resultsTarget.textContent = "Search unavailable. Try again."
      }
    }, 200)
  }

  button(label, action) {
    const button = document.createElement("button")
    button.type = "button"
    button.textContent = label
    button.className = "min-h-11 px-3 font-semibold disabled:opacity-30"
    button.onclick = action
    return button
  }

  render() {
    this.editedTarget.value = "1"
    this.listTarget.replaceChildren()
    this.rows.forEach((row, i) => {
      const li = document.createElement("li")
      li.className = "flex flex-wrap items-center py-2"
      const name = document.createElement("span")
      name.className = "min-w-0 flex-1 [overflow-wrap:anywhere]"
      name.textContent = (i + 1) + ". " + row.name
      const field = document.createElement("input")
      field.type = "hidden"
      field.name = "lineup[]"
      field.value = row.id
      li.append(field, name)
      for (const [label, delta] of [["↑",-1],["↓",1],["Remove",0]]) {
        const button = this.button(label, () => {
          this.rows.splice(i, 1)
          if (delta) this.rows.splice(i + delta, 0, row)
          this.render()
        })
        button.disabled = i + delta < 0 || i + delta >= this.rows.length
        button.setAttribute("aria-label", (delta ? "Move " + (delta < 0 ? "up " : "down ") : "Remove ") + row.name)
        li.append(button)
      }
      this.listTarget.append(li)
    })
  }

  disconnect() {
    clearTimeout(this.timer)
    this.request?.abort()
  }
}
