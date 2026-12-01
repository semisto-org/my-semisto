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
//     l'icône « Ouvrir le détail » (`data-col-tete`) en premier.
export default class extends Controller {
  static targets = ["style", "item", "liste", "compte", "appliquer", "table"]
  static values = { url: String, table: String, compteUne: String, comptePlusieurs: String }

  connect() {
    if (this.hasAppliquerTarget) this.appliquerTarget.hidden = true
  }

  // ── Afficher / masquer ───────────────────────────────────────────────────
  basculer() {
    this.appliquerStyle()
    this.enregistrer()
  }

  // ── Réordonner depuis le menu ────────────────────────────────────────────
  monter(event) { this.deplacerItem(event, -1) }
  descendre(event) { this.deplacerItem(event, 1) }

  deplacerItem(event, sens) {
    event.preventDefault()
    const item = event.currentTarget.closest("[data-table-columns-target=item]")
    const voisin = sens < 0 ? item.previousElementSibling : item.nextElementSibling
    if (!voisin) return
    voisin.insertAdjacentElement(sens < 0 ? "beforebegin" : "afterend", item)
    event.currentTarget.focus()
    this.appliquerOrdre()
    this.enregistrer()
  }

  saisirItem(event) {
    this.itemSaisi = event.currentTarget
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", "") // Firefox exige une donnée
    requestAnimationFrame(() => this.itemSaisi?.classList.add("opacity-40"))
  }

  survolItem(event) {
    if (!this.itemSaisi) return
    event.preventDefault()
    const cible = event.currentTarget
    if (cible === this.itemSaisi) return
    const rect = cible.getBoundingClientRect()
    const apres = event.clientY > rect.top + rect.height / 2
    cible.insertAdjacentElement(apres ? "afterend" : "beforebegin", this.itemSaisi)
  }

  lacherItem(event) { if (this.itemSaisi) event.preventDefault() }

  finItem() {
    if (!this.itemSaisi) return
    this.itemSaisi.classList.remove("opacity-40")
    this.itemSaisi = null
    this.appliquerOrdre()
    this.enregistrer()
  }

  // ── Réordonner en glissant un en-tête du tableau ─────────────────────────
  saisirEntete(event) {
    this.colonneSaisie = event.currentTarget.dataset.col
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", "")
  }

  survolEntete(event) {
    if (!this.colonneSaisie) return
    event.preventDefault()
    const cible = event.currentTarget
    this.effacerCibles()
    if (cible.dataset.col === this.colonneSaisie) return
    cible.classList.add(this.apres(event, cible) ? "tn-colonne-cible-apres" : "tn-colonne-cible-avant")
  }

  lacherEntete(event) {
    if (!this.colonneSaisie) return
    event.preventDefault()
    const cible = event.currentTarget
    const saisie = this.itemTargets.find((i) => i.dataset.col === this.colonneSaisie)
    const repere = this.itemTargets.find((i) => i.dataset.col === cible.dataset.col)
    if (saisie && repere && saisie !== repere) {
      repere.insertAdjacentElement(this.apres(event, cible) ? "afterend" : "beforebegin", saisie)
      this.appliquerOrdre()
      this.enregistrer()
    }
    this.finEntete()
  }

  finEntete() {
    this.colonneSaisie = null
    this.effacerCibles()
  }

  apres(event, cible) {
    const rect = cible.getBoundingClientRect()
    return event.clientX > rect.left + rect.width / 2
  }

  effacerCibles() {
    this.element.querySelectorAll(".tn-colonne-cible-avant, .tn-colonne-cible-apres")
      .forEach((th) => th.classList.remove("tn-colonne-cible-avant", "tn-colonne-cible-apres"))
  }

  // ── Revenir aux colonnes par défaut ──────────────────────────────────────
  async retablir(event) {
    event.preventDefault()
    await this.envoyer("DELETE")
    window.Turbo ? window.Turbo.visit(window.location.href, { action: "replace" }) : window.location.reload()
  }

  // ── L'écran et le serveur ────────────────────────────────────────────────
  get ordre() { return this.itemTargets.map((i) => i.dataset.col) }

  get masquees() {
    return this.itemTargets
      .filter((i) => { const c = i.querySelector("input[type=checkbox]"); return c && !c.disabled && !c.checked })
      .map((i) => i.dataset.col)
  }

  appliquerStyle() {
    const masquees = this.masquees
    const selecteurs = masquees.map((c) => `[data-columns-table="${this.tableValue}"] [data-col="${c}"]`)
    if (this.hasStyleTarget) this.styleTarget.textContent = selecteurs.length ? `${selecteurs.join(",")}{display:none}` : ""
    if (this.hasCompteTarget) {
      this.compteTarget.textContent = (masquees.length > 1 ? this.comptePlusieursValue : this.compteUneValue).replace("%{count}", masquees.length)
      this.compteTarget.classList.toggle("hidden", masquees.length === 0)
    }
  }

  appliquerOrdre() {
    const ordre = this.ordre
    this.tableTargets.forEach((table) => {
      table.querySelectorAll("tr").forEach((tr) => {
        const cellules = Array.from(tr.children)
        const parColonne = new Map(cellules.filter((c) => c.dataset.col).map((c) => [ c.dataset.col, c ]))
        if (parColonne.size === 0) return
        // 2026-11-27 : l'icône « Ouvrir le détail » (`data-col-tete`) reste en tête.
        const tete = cellules.filter((c) => !c.dataset.col && "colTete" in c.dataset)
        const reste = cellules.filter((c) => !c.dataset.col && !("colTete" in c.dataset))
        tr.replaceChildren(...tete, ...ordre.map((c) => parColonne.get(c)).filter(Boolean), ...reste)
      })
    })
  }

  enregistrer() {
    return this.envoyer("PATCH", { order: this.ordre, hidden: this.masquees })
  }

  envoyer(method, body) {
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
