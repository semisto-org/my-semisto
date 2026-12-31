import { Controller } from "@hotwired/stimulus"

// 2026-11-01 (Michael) — les tableaux Recettes et Dépenses « façon Airtable » :
// afficher ou masquer une colonne, changer leur ordre (dans le menu « Colonnes »,
// ou en glissant un en-tête du tableau). Le geste s'applique tout de suite à
// l'écran, puis part au serveur qui le retient pour la personne
// (`Administratio::TableColumnsController`).
//
//   - Masquer : une feuille de style (`style`) cache les cellules `[data-col]`
//     de la colonne ; les rangées renvoyées par l'édition en ligne la suivent.
//   - Réordonner : chaque rangée du tableau remet ses cellules `[data-col]`
//     dans l'ordre ; la colonne des actions (sans `data-col`) reste en dernier,
//     l'icône « Ouvrir le détail » (`data-col-head`) en premier.
export default class extends Controller {
  static targets = ["style", "item", "list", "count", "apply", "table"]
  static values = { url: String, table: String, countOne: String, countMany: String }

  connect() {
    if (this.hasApplyTarget) this.applyTarget.hidden = true
  }

  // ── Afficher / masquer ───────────────────────────────────────────────────
  toggle() {
    this.applyStyle()
    this.save()
  }

  // ── Réordonner depuis le menu ────────────────────────────────────────────
  moveUp(event) { this.moveItem(event, -1) }
  moveDown(event) { this.moveItem(event, 1) }

  moveItem(event, direction) {
    event.preventDefault()
    const item = event.currentTarget.closest("[data-table-columns-target=item]")
    const neighbor = direction < 0 ? item.previousElementSibling : item.nextElementSibling
    if (!neighbor) return
    neighbor.insertAdjacentElement(direction < 0 ? "beforebegin" : "afterend", item)
    event.currentTarget.focus()
    this.applyOrder()
    this.save()
  }

  grabItem(event) {
    this.grabbedItem = event.currentTarget
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", "") // Firefox exige une donnée
    requestAnimationFrame(() => this.grabbedItem?.classList.add("opacity-40"))
  }

  hoverItem(event) {
    if (!this.grabbedItem) return
    event.preventDefault()
    const target = event.currentTarget
    if (target === this.grabbedItem) return
    const rect = target.getBoundingClientRect()
    const after = event.clientY > rect.top + rect.height / 2
    target.insertAdjacentElement(after ? "afterend" : "beforebegin", this.grabbedItem)
  }

  dropItem(event) { if (this.grabbedItem) event.preventDefault() }

  endItem() {
    if (!this.grabbedItem) return
    this.grabbedItem.classList.remove("opacity-40")
    this.grabbedItem = null
    this.applyOrder()
    this.save()
  }

  // ── Réordonner en glissant un en-tête du tableau ─────────────────────────
  grabHeading(event) {
    this.grabbedColumn = event.currentTarget.dataset.col
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", "")
  }

  hoverHeading(event) {
    if (!this.grabbedColumn) return
    event.preventDefault()
    const target = event.currentTarget
    this.clearTargets()
    if (target.dataset.col === this.grabbedColumn) return
    target.classList.add(this.after(event, target) ? "tn-column-target-after" : "tn-column-target-before")
  }

  dropHeading(event) {
    if (!this.grabbedColumn) return
    event.preventDefault()
    const target = event.currentTarget
    const input = this.itemTargets.find((i) => i.dataset.col === this.grabbedColumn)
    const marker = this.itemTargets.find((i) => i.dataset.col === target.dataset.col)
    if (input && marker && input !== marker) {
      marker.insertAdjacentElement(this.after(event, target) ? "afterend" : "beforebegin", input)
      this.applyOrder()
      this.save()
    }
    this.endHeading()
  }

  endHeading() {
    this.grabbedColumn = null
    this.clearTargets()
  }

  after(event, target) {
    const rect = target.getBoundingClientRect()
    return event.clientX > rect.left + rect.width / 2
  }

  clearTargets() {
    this.element.querySelectorAll(".tn-column-target-before, .tn-column-target-after")
      .forEach((th) => th.classList.remove("tn-column-target-before", "tn-column-target-after"))
  }

  // ── Revenir aux colonnes par défaut ──────────────────────────────────────
  async restore(event) {
    event.preventDefault()
    await this.send("DELETE")
    window.Turbo ? window.Turbo.visit(window.location.href, { action: "replace" }) : window.location.reload()
  }

  // ── L'écran et le serveur ────────────────────────────────────────────────
  get order() { return this.itemTargets.map((i) => i.dataset.col) }

  get hidden() {
    return this.itemTargets
      .filter((i) => { const c = i.querySelector("input[type=checkbox]"); return c && !c.disabled && !c.checked })
      .map((i) => i.dataset.col)
  }

  applyStyle() {
    const hidden = this.hidden
    const selectors = hidden.map((c) => `[data-columns-table="${this.tableValue}"] [data-col="${c}"]`)
    if (this.hasStyleTarget) this.styleTarget.textContent = selectors.length ? `${selectors.join(",")}{display:none}` : ""
    if (this.hasCountTarget) {
      this.countTarget.textContent = (hidden.length > 1 ? this.countManyValue : this.countOneValue).replace("%{count}", hidden.length)
      this.countTarget.classList.toggle("hidden", hidden.length === 0)
    }
  }

  applyOrder() {
    const order = this.order
    this.tableTargets.forEach((table) => {
      table.querySelectorAll("tr").forEach((tr) => {
        const cells = Array.from(tr.children)
        const byColumn = new Map(cells.filter((c) => c.dataset.col).map((c) => [ c.dataset.col, c ]))
        if (byColumn.size === 0) return
        // 2026-11-27 : l'icône « Ouvrir le détail » (`data-col-head`) reste en tête.
        const tete = cells.filter((c) => !c.dataset.col && "colTete" in c.dataset)
        const remaining = cells.filter((c) => !c.dataset.col && !("colTete" in c.dataset))
        tr.replaceChildren(...tete, ...order.map((c) => byColumn.get(c)).filter(Boolean), ...remaining)
      })
    })
  }

  save() {
    return this.send("PATCH", { order: this.order, hidden: this.hidden })
  }

  send(method, body) {
    return fetch(this.urlValue, {
      method,
      headers: {
        "Content-Type": "application/json",
        Accept: "application/json",
        "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content
      },
      body: body ? JSON.stringify(body) : undefined,
      credentials: "same-origin"
    })
  }
}
