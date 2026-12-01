import { Controller } from "@hotwired/stimulus"

// 2026-11-03 : les lignes d'une facture (Michael : « pouvoir les réorganiser,
// avec du glisser-déposer ou des flèches, et ajouter des séparateurs avec du
// texte »). Ajouter une ligne ou un séparateur clone son modèle (clé
// NEW_RECORD → horodatage unique) ; retirer coche _destroy (ligne enregistrée)
// ou ôte la ligne. L'ordre se lit dans le DOM vivant et s'écrit dans le champ
// `position` de chaque ligne, à chaque déplacement et avant l'envoi : le
// serveur enregistre exactement ce que l'œil voit.
export default class extends Controller {
  static targets = ["rows", "itemTemplate", "sectionTemplate", "row", "position", "up", "down"]

  connect() {
    this.renumber()
    this.submitHandler = () => this.renumber()
    this.element.closest("form")?.addEventListener("submit", this.submitHandler)
  }

  disconnect() {
    this.element.closest("form")?.removeEventListener("submit", this.submitHandler)
  }

  addItem(event) {
    this.append(event, this.itemTemplateTarget)
  }

  addSection(event) {
    this.append(event, this.sectionTemplateTarget)
  }

  append(event, template) {
    event.preventDefault()
    const html = template.innerHTML.replaceAll("NEW_RECORD", `${Date.now()}${Math.floor(Math.random() * 1000)}`)
    this.rowsTarget.insertAdjacentHTML("beforeend", html)
    this.renumber()
    this.visibleRows().at(-1)?.querySelector("input[type='text']")?.focus()
  }

  remove(event) {
    event.preventDefault()
    const row = event.target.closest("[data-invoice-lines-target='row']")
    const destroyField = row.querySelector("input[name*='_destroy']")
    if (destroyField && row.querySelector("input[name*='[id]']")) {
      destroyField.value = "1"
      row.hidden = true
    } else {
      row.remove()
    }
    this.renumber()
  }

  moveUp(event) {
    event.preventDefault()
    const row = event.target.closest("[data-invoice-lines-target='row']")
    const rows = this.visibleRows()
    const previous = rows[rows.indexOf(row) - 1]
    if (previous) previous.before(row)
    this.settle(row, event.currentTarget)
  }

  moveDown(event) {
    event.preventDefault()
    const row = event.target.closest("[data-invoice-lines-target='row']")
    const rows = this.visibleRows()
    const next = rows[rows.indexOf(row) + 1]
    if (next) next.after(row)
    this.settle(row, event.currentTarget)
  }

  // Après un déplacement aux flèches : l'ordre est réécrit, la ligne clignote
  // brièvement et le focus reste sur la flèche (ou passe à l'autre, au bord).
  settle(row, button) {
    this.renumber()
    row.classList.add("bg-adm/10")
    setTimeout(() => row.classList.remove("bg-adm/10"), 400)
    if (button.disabled) {
      const other = button.dataset.invoiceLinesTarget === "up" ? "down" : "up"
      row.querySelector(`[data-invoice-lines-target='${other}']`)?.focus()
    } else {
      button.focus()
    }
  }

  // La poignée « arme » la ligne : seule elle rend la ligne glissable, si bien
  // qu'on sélectionne toujours du texte dans les champs.
  arm(event) {
    event.currentTarget.closest("[data-invoice-lines-target='row']").draggable = true
  }

  dragStart(event) {
    const row = event.currentTarget
    if (!row.draggable) return
    this.dragging = row
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", "") // Firefox exige une donnée
    requestAnimationFrame(() => row.classList.add("opacity-40"))
  }

  dragEnd() {
    if (this.dragging) {
      this.dragging.classList.remove("opacity-40")
      this.dragging.draggable = false
    }
    this.dragging = null
    this.renumber()
  }

  dragOver(event) {
    if (!this.dragging) return
    event.preventDefault()
    event.dataTransfer.dropEffect = "move"
    const target = event.currentTarget
    if (target === this.dragging) return
    const rect = target.getBoundingClientRect()
    const after = event.clientY > rect.top + rect.height / 2
    if (after) target.after(this.dragging)
    else target.before(this.dragging)
  }

  drop(event) {
    if (!this.dragging) return
    event.preventDefault()
    this.renumber()
  }

  visibleRows() {
    return this.rowTargets.filter((row) => !row.hidden)
  }

  // Positions 0, 1, 2… dans l'ordre de l'écran ; flèches inactives aux bords.
  renumber() {
    const rows = this.visibleRows()
    this.rowTargets.forEach((row) => {
      const index = rows.indexOf(row)
      const position = row.querySelector("[data-invoice-lines-target='position']")
      if (position) position.value = index === -1 ? this.rowTargets.length : index
      const up = row.querySelector("[data-invoice-lines-target='up']")
      const down = row.querySelector("[data-invoice-lines-target='down']")
      if (up) up.disabled = index <= 0
      if (down) down.disabled = index === -1 || index === rows.length - 1
    })
  }
}
