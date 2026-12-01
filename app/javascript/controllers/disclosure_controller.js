import { Controller } from "@hotwired/stimulus"

// Disclosure — révèle un panneau (typiquement un formulaire de création) depuis un ou
// plusieurs déclencheurs : le bouton d'en-tête ET l'action de l'état vide.
//
// Le problème qu'il règle : les écrans référentiels (Idées, Lieux, Types, Congés)
// portaient un formulaire DÉPLIÉ EN PERMANENCE tout en bas de page, sous la liste — et
// aucune action de création en tête d'écran. Sur Idées, ça donnait un état vide affirmant
// « Note ICI tes idées » posé AU-DESSUS du formulaire où étaient réellement les champs :
// « ici » désignait un endroit qui n'était pas là.
//
// Désormais : le formulaire vit EN TÊTE DE LISTE, replié ; on l'ouvre depuis l'en-tête ou
// depuis l'état vide (qui contient enfin son action). Le focus part sur le premier champ —
// on ouvre un formulaire pour écrire, pas pour le regarder.
//
// Sans JavaScript, le panneau reste visible (aucun `hidden` en HTML) : la création reste
// possible. Le repli est une amélioration progressive, jamais une condition d'accès.
export default class extends Controller {
  static targets = ["panel"]
  static values = {
    open: { type: Boolean, default: false },
    // Employé en MENU (la nav « Réglages ») : se referme sur un clic à l'extérieur et sur
    // Échap. Un formulaire de création, lui, ne se referme pas tout seul — on perdrait la
    // saisie en cours au moindre clic à côté.
    dismissable: { type: Boolean, default: false },
    // #1113 — un panneau qui porte un FORMULAIRE se prend le focus à l'ouverture : on
    // l'ouvre pour écrire. Une SECTION de page repliée (l'ordre du jour, les notes de
    // séance…) n'est pas un formulaire : la déplier pour LIRE ne doit ni sauter dans un
    // champ ni faire défiler la page jusqu'à lui. Ces sections posent
    // `data-disclosure-focus-value="false"` ; tout le reste garde le comportement d'avant.
    focus: { type: Boolean, default: true }
  }

  connect() {
    if (!this.openValue) this.#hide()
    else this.panelTarget.inert = false

    if (this.dismissableValue) {
      this.outsideHandler = (event) => {
        if (!this.element.contains(event.target)) this.close()
      }
      this.escHandler = (event) => {
        if (event.key === "Escape") this.close()
      }
      document.addEventListener("click", this.outsideHandler)
      document.addEventListener("keydown", this.escHandler)
    }

    // Le #hide() ci-dessus doit être INSTANTANÉ pour les panneaux qui démarrent
    // fermés (Idées, Lieux, Types, Congés…) : sans ce garde-fou, chaque
    // chargement de page jouerait une fermeture visible avant que quiconque
    // ait cliqué. La classe n'arrive qu'à la frame suivante — motion/panneaux.css
    // coupe toute transition tant qu'elle est absente.
    requestAnimationFrame(() => this.element.classList.add("tn-disclosure-ready"))
  }

  disconnect() {
    if (this.outsideHandler) document.removeEventListener("click", this.outsideHandler)
    if (this.escHandler) document.removeEventListener("keydown", this.escHandler)
  }

  open() {
    this.#show()
    if (!this.focusValue) return
    // Le premier champ saisissable, pas le premier élément focusable (qui pourrait être
    // un bouton) : on vient écrire.
    const field = this.panelTarget.querySelector("input:not([type=hidden]), textarea, select")
    if (field) field.focus()
  }

  close() {
    this.#hide()
  }

  toggle() {
    this.openValue ? this.close() : this.open()
  }

  // Le panneau reste dans le DOM (jamais `hidden`) : c'est ce qui permet à
  // grid-template-rows d'animer sa hauteur (motion/panneaux.css, .tn-acc-panel).
  // `inert` retire son contenu du clavier/lecteur d'écran quand il est
  // replié — sans quoi un champ resterait atteignable par Tab sous 0px de
  // hauteur (piège relevé par le skill transitions-dev pour les accordéons).
  #show() {
    this.panelTarget.inert = false
    this.openValue = true
  }

  #hide() {
    this.panelTarget.inert = true
    this.openValue = false
  }
}
