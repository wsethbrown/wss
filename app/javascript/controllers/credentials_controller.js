import { Controller } from "@hotwired/stimulus"

// Only the password path needs to decide between an existing and a new account.
// Keep the email in one field so Enter and autofill use the visible address.
export default class extends Controller {
  static targets = ["email", "link", "passwords", "signin", "signup", "notice", "description",
                    "secret", "reveal", "toggleLabel", "error", "heading", "switch"]
  static values = { checkUrl: String, joining: Boolean }

  disconnect() {
    this.cancel()
  }

  toggle(event) {
    this.cancel()
    const usePassword = this.passwordsTarget.hidden
    this.linkTarget.hidden = usePassword
    this.descriptionTarget.hidden = usePassword
    this.passwordsTarget.hidden = !usePassword
    this.switchTarget.hidden = usePassword
    event.currentTarget.setAttribute("aria-expanded", String(usePassword))
    this.toggleLabelTarget.textContent = usePassword ? "Use an email link instead" : "Use a password instead"
    this.clearSecrets()
    if (!usePassword) {
      this.headingTarget.textContent = this.joiningValue ? "Join the Society" : "Sign in"
      this.emailTarget.setAttribute("form", "email-form")
      this.emailTarget.name = "email"
      this.emailTarget.focus()
      return
    }

    this.emailTarget.name = "user[email]"
    this.display(this.joiningValue)
    if (this.emailTarget.validity.valid) this.check(true)
    else this.emailTarget.focus()
  }

  edit() {
    if (this.passwordsTarget.hidden) return
    this.cancel()
    this.clearSecrets()
    if (!this.emailTarget.validity.valid) return
    this.timer = setTimeout(() => this.check(false), 400)
  }

  clearSecrets() {
    this.passwordsTarget.querySelectorAll('input[autocomplete$="password"]').forEach(field => field.value = "")
    this.showPassword(false)
    this.noticeTarget.hidden = true
    if (this.hasErrorTarget) this.errorTarget.hidden = true
  }

  cancel() {
    clearTimeout(this.timer)
    this.request?.abort()
    this.request = null
  }

  async check(focus) {
    const email = this.emailTarget.value.trim()
    const request = this.request = new AbortController()
    try {
      const response = await fetch(this.checkUrlValue, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || ""
        },
        body: JSON.stringify({ email }), signal: request.signal
      })
      if (!response.ok) throw new Error()
      const { exists } = await response.json()
      if (this.request !== request || email !== this.emailTarget.value.trim()) return
      if (typeof exists !== "boolean") throw new Error()
      this.display(!exists)
      if (!exists && !this.joiningValue) {
        this.notice("No account uses " + email + " yet. Check the address or create an account below.")
      } else if (exists && this.joiningValue) {
        this.notice("You already have an account. Sign in with your password or use an email link.")
      }
      if (focus && document.activeElement === this.toggleLabelTarget.parentElement) {
        const field = exists ? this.secretTarget : this.signupTarget.querySelector("input[autocomplete=given-name]")
        field.focus()
      }
    } catch {
      if (this.request === request) this.notice("We couldn’t check that address. Try again or use an email link.")
    }
  }

  display(signup) {
    this.headingTarget.textContent = signup ? "Create account" : "Sign in"
    this.signinTarget.hidden = signup
    this.signupTarget.hidden = !signup
    this.emailTarget.setAttribute("form", signup ? "signup-form" : "signin-form")
  }

  notice(message) {
    this.noticeTarget.hidden = false
    this.noticeTarget.textContent = message
  }

  reveal() {
    this.showPassword(this.secretTarget.type === "password")
  }

  showPassword(visible) {
    this.secretTarget.type = visible ? "text" : "password"
    this.revealTarget.textContent = visible ? "Hide" : "Show"
    this.revealTarget.setAttribute("aria-label", visible ? "Hide password" : "Show password")
  }
}
