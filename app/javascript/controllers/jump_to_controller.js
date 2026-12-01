import { Controller } from "@hotwired/stimulus"

// Live "Jump-to" navigator (ISC-174/175). Attached to the search field inside
// the jump menu. As the user types, it fetches the server-rendered jump panel
// (search?mode=jump) and swaps it into `panel`. Keyboard parity:
//   Cmd/Ctrl+Enter → search ALL projects       (ISC-175)
//   Shift+Enter    → search the CURRENT project (ISC-175)
//   Enter          → run the default search ("Search for this")
export default class extends Controller {
  static targets = ["input", "panel", "archived"]
  static values = { url: String, projectId: String }

  connect() {
    this._debounce = null
  }

  // Debounced live fetch of the jump panel.
  type() {
    clearTimeout(this._debounce)
    const q = this.inputTarget.value.trim()
    if (!q) { this.clear(); return }
    this._debounce = setTimeout(() => this.fetchPanel(q), 150)
  }

  async fetchPanel(q) {
    if (!this.hasPanelTarget) return
    const url = `${this.urlValue}?mode=jump&q=${encodeURIComponent(q)}`
    try {
      const res = await fetch(url, { headers: { Accept: "text/html" } })
      if (res.ok) this.panelTarget.innerHTML = await res.text()
    } catch (_) { /* network hiccup — leave the last panel in place */ }
  }

  clear() {
    if (this.hasPanelTarget) this.panelTarget.innerHTML = ""
  }

  // Submit semantics on the input (ISC-175).
  keydown(e) {
    if (e.key !== "Enter") return
    const q = this.inputTarget.value.trim()
    if (!q) return

    if (e.metaKey || e.ctrlKey) {          // Cmd/Ctrl+Enter → all projects
      e.preventDefault()
      this.go(this.searchUrl(q, { scope: "all" }))
    } else if (e.shiftKey && this.projectIdValue) { // Shift+Enter → current project
      e.preventDefault()
      this.go(this.searchUrl(q, { scope: "current", project_id: this.projectIdValue }))
    }
    // plain Enter falls through to the form's normal GET submit.
  }

  searchUrl(q, extra = {}) {
    const params = new URLSearchParams({ q, ...extra })
    // ISC-175 — the panel's "include archived projects" checkbox rides along
    // on the keyboard shortcuts too (plain Enter carries it via the form).
    if (this.hasArchivedTarget && this.archivedTarget.checked) params.set("archived", "1")
    return `${this.urlValue}?${params.toString()}`
  }

  go(path) {
    window.Turbo ? window.Turbo.visit(path) : (window.location = path)
  }
}
