import { Controller } from "@hotwired/stimulus"
import { findComposerField, focusComposerField } from "focus_composer"

// Rangée d'actions du composer d'événement — relevée sur le Basecamp de Michael
// le 2026-07-31 et déclarée essentielle par lui.
//
// Le modèle : quatre pastilles côte à côte (Lien · Répéter · Notes · Compte-rendu).
// Cliquer une pastille la fait QUITTER la rangée ; sa section apparaît dans le
// corps du formulaire, avec une croix pour la refermer — et la pastille revient.
// Le formulaire se construit donc au fur et à mesure, au lieu d'exposer d'emblée
// tous ses champs.
//
// Une section déjà remplie (édition d'un événement existant) s'ouvre à la
// connexion : on ne cache jamais une valeur saisie derrière une pastille.
export default class extends Controller {
  static targets = ["section", "chip", "row"]

  connect() {
    this.sectionTargets.forEach((section) => {
      if (section.dataset.filled === "true") this.#open(section, { focus: false })
      else this.#close(section)
    })
    this.#syncRow()
  }

  reveal(event) {
    const key = event.currentTarget.dataset.section
    const section = this.sectionTargets.find((s) => s.dataset.section === key)
    if (section) this.#open(section, { focus: true })
    this.#syncRow()
  }

  hide(event) {
    const section = event.currentTarget.closest("[data-composer-actions-target='section']")
    if (!section) return
    this.#close(section)
    this.#clear(section)
    this.#syncRow()
    // Rendre le focus à la pastille qui vient de réapparaître : sans ça, le focus
    // retombe sur le <body> et la navigation au clavier repart de zéro.
    this.#chipFor(section)?.focus()
  }

  // --- interne ---------------------------------------------------------------

  #open(section, { focus }) {
    section.hidden = false
    const chip = this.#chipFor(section)
    if (chip) chip.hidden = true
    // #800 — deux ratés d'un coup : le sélecteur ne connaissait pas
    // `lexxy-editor` (les composeurs y sont passés), et un sélecteur à plat
    // trouvait d'abord le champ de lien de la BARRE D'OUTILS, posée avant
    // l'éditeur. Le helper porte les deux règles et leur pourquoi.
    if (focus) focusComposerField(findComposerField(section))
  }

  #close(section) {
    section.hidden = true
    const chip = this.#chipFor(section)
    if (chip) chip.hidden = false
  }

  // Refermer une section, c'est renoncer à ce qu'elle contenait : on vide ses
  // champs. Sinon un lieu saisi puis « retiré » partirait quand même au serveur —
  // la croix mentirait.
  #clear(section) {
    section.querySelectorAll("input:not([type=hidden]), textarea").forEach((el) => { el.value = "" })
    section.querySelectorAll("select").forEach((el) => { el.selectedIndex = 0 })
    // #800 — vider un éditeur riche : `value = ""` pour Lexxy (son accesseur),
    // `loadHTML("")` pour Trix. Sans le premier, refermer une section laissait le
    // texte saisi partir quand même au serveur — exactement le mensonge que le
    // commentaire ci-dessus dit vouloir éviter.
    section.querySelectorAll("lexxy-editor").forEach((el) => { try { el.value = "" } catch { /* pas encore promu */ } })
    section.querySelectorAll("trix-editor").forEach((el) => { el.editor?.loadHTML("") })
    section.querySelectorAll("input[type=checkbox]").forEach((el) => { el.checked = false })
  }

  #chipFor(section) {
    return this.chipTargets.find((c) => c.dataset.section === section.dataset.section)
  }

  // La rangée disparaît quand elle n'a plus rien à proposer : une bordure vide
  // sous le formulaire ne dit rien à personne.
  #syncRow() {
    if (!this.hasRowTarget) return
    this.rowTarget.hidden = this.chipTargets.every((c) => c.hidden)
  }
}
