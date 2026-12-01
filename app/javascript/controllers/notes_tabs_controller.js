import { Controller } from "@hotwired/stimulus"

// Les onglets de « Mes notes » (2026-11-04, demande de Mohammad).
//
// Deux gestes vivent ici, le reste est du HTML (liens et formulaires ciblés
// sur la frame `notes-pad`) :
//   1. renommer l'onglet actif : le nom cède la place à un champ ; Entrée ou
//      la perte du focus enregistrent, Échap annule ;
//   2. réordonner en glissant : la rangée est réécrite dans le DOM pendant le
//      survol, puis le rang final part en PATCH …/move (204, rien à redessiner).
export default class extends Controller {
  static targets = [ "tab", "label", "form", "input", "actions" ]
  static values = { rename: Boolean }

  connect() {
    if (this.renameValue) this.rename()
  }

  rename(event) {
    event?.preventDefault()
    if (!this.hasFormTarget) return
    this.original = this.inputTarget.value
    this.labelTarget.hidden = true
    this.actionsTarget.hidden = true
    this.formTarget.hidden = false
    this.inputTarget.focus()
    this.inputTarget.select()
  }

  key(event) {
    if (event.key === "Enter") {
      event.preventDefault()
      this.commit()
    } else if (event.key === "Escape") {
      // L'Échap ne doit pas refermer tout le panneau (tray#closeOnEsc).
      event.preventDefault()
      event.stopPropagation()
      this.cancel()
    }
  }

  commit() {
    if (this.formTarget.hidden || this.submitting) return
    const value = this.inputTarget.value.trim()
    if (!value || value === this.original) return this.cancel()
    this.submitting = true
    this.formTarget.requestSubmit()
  }

  cancel() {
    this.inputTarget.value = this.original ?? this.inputTarget.value
    this.formTarget.hidden = true
    this.labelTarget.hidden = false
    this.actionsTarget.hidden = false
  }

  // La suppression est confirmée (`turbo:submit-start` part APRÈS la boîte de
  // confirmation) : l'éditeur de cet onglet ne doit plus rien enregistrer en
  // se déconnectant, la note n'existera plus.
  discard() {
    this.dispatch("discard", { prefix: "notes", target: document })
  }

  dragStart(event) {
    if (event.target.closest?.("input, button")) return
    this.dragged = event.currentTarget
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", "")
    this.dragged.classList.add("is-dragging")
  }

  dragOver(event) {
    if (!this.dragged) return
    event.preventDefault()
    const tab = event.currentTarget
    if (tab === this.dragged) return
    const { left, width } = tab.getBoundingClientRect()
    const after = event.clientX > left + width / 2
    tab.parentNode.insertBefore(this.dragged, after ? tab.nextElementSibling : tab)
  }

  drop(event) {
    event.preventDefault()
  }

  dragEnd() {
    const tab = this.dragged
    if (!tab) return
    tab.classList.remove("is-dragging")
    this.dragged = null
    const position = this.tabTargets.indexOf(tab)
    const body = new FormData()
    body.append("position", position)
    fetch(tab.dataset.moveUrl, {
      method: "PATCH",
      headers: { "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content },
      body
    })
  }
}
