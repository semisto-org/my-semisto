import { Controller } from "@hotwired/stimulus"

// Administratif (2026-11-01, Michael) — un formulaire d'édition DANS le panneau
// latéral (Administratio::DrawerEditing, `administratio/_drawer_form`).
//
// À l'envoi, il ajoute les paramètres que la rangée du tableau appelant attend
// pour se redessiner à l'identique (`data-drawer-params` sur la rangée, en JSON :
// ex. la variante « sans fournisseur » de la fiche fournisseur). La rangée est
// celle de la pièce ouverte (`data-record-drawer-url-value` du panneau).
//
// `formdata` ne bouillonne pas : on l'écoute en phase de capture.
export default class extends Controller {
  connect() {
    this.element.addEventListener("formdata", this.onFormdata, true)
  }

  disconnect() {
    this.element.removeEventListener("formdata", this.onFormdata, true)
  }

  onFormdata = (event) => {
    const url = this.element.closest("[data-record-drawer-url-value]")?.dataset.recordDrawerUrlValue
    if (!url) return
    const row = Array.from(document.querySelectorAll("tr[data-row-link-url-value]"))
      .find((r) => r.dataset.rowLinkUrlValue === url)
    if (!row?.dataset.drawerParams) return
    try {
      Object.entries(JSON.parse(row.dataset.drawerParams)).forEach(([k, v]) => event.formData.set(k, v))
    } catch (_) { /* paramètres illisibles : la rangée par défaut fera l'affaire */ }
  }
}
