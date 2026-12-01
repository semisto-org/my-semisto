import { Controller } from "@hotwired/stimulus"

// Les panneaux de la barre du bas (parité Basecamp — leurs « trays »).
//
// Le contenu est une Turbo Frame qu'on ne charge qu'à la PREMIÈRE ouverture :
// quatre panneaux chargés d'emblée sur chaque page, ce serait quatre requêtes
// pour des données que personne n'a demandées.
//
// Pourquoi pas `loading="lazy"` tout court, qui fait exactement ça : dans un
// `<details>` fermé, à l'intérieur d'un pied de page `fixed`, l'IntersectionObserver
// de Turbo ne se déclenche jamais — vérifié à l'écran, zéro requête réseau même
// panneau ouvert. On pose donc le `src` nous-mêmes, une seule fois.
//
// Et un panneau ouvert en ferme les autres : deux panneaux superposés au-dessus
// d'une barre de 40 px se recouvrent et on ne sait plus lequel on lit.
export default class extends Controller {
  static values = { src: String }
  // 2026-10-28 — le pointage s'ouvre en MODALE CENTRÉE (`<dialog>` dans le
  // `<details>`). Le `<details>` reste la source de l'état ouvert/fermé : la
  // modale le suit dans les deux sens.
  static targets = ["dialog"]

  // #784 — l'onglet « Mes tâches » n'est plus un `<details>` : il ouvre un
  // overlay large. La règle « un panneau ouvert en ferme les autres » vaut
  // quand même — une modale par-dessus un panneau ancré laisse le panneau
  // dépasser sous le fond assombri. Le geste passe donc par ici, où la règle
  // vit déjà, plutôt que par un second mécanisme.
  static closeAll() {
    document.querySelectorAll("details[data-controller~='tray'][open]").forEach((d) => { d.open = false })
  }

  load() {
    if (!this.element.open) {
      if (this.hasDialogTarget && this.dialogTarget.open) this.dialogTarget.close()
      return
    }

    this.#closeSiblings()

    const frame = this.element.querySelector("turbo-frame")
    if (frame && !frame.getAttribute("src")) frame.setAttribute("src", this.srcValue)
    if (this.hasDialogTarget && !this.dialogTarget.open) {
      this.dialogTarget.showModal()
      // `.tn-modal` part à `opacity: 0` (motion/modales.css) : la classe d'état
      // s'ajoute après que la pose de départ a été peinte, comme dans
      // `modal_controller` — sinon pas de transition, ou pas d'apparition.
      requestAnimationFrame(() => requestAnimationFrame(() => this.dialogTarget.classList.add("is-open")))
    }
  }

  // La modale se ferme seule (Échap natif, bouton « Fermer », clic sur le
  // fond) : le `<details>` doit suivre, sinon le prochain clic sur l'onglet
  // le refermerait au lieu de rouvrir la modale.
  dialogClosed() {
    this.dialogTarget.classList.remove("is-open")
    if (!this.element.open) return
    this.element.open = false
    this.element.querySelector("summary")?.focus()
  }

  // Un clic sur le FOND assombri : la cible est le `<dialog>` lui-même, jamais
  // un de ses enfants (la boîte blanche les couvre tous).
  backdropClick(event) {
    if (event.target === this.dialogTarget) this.dialogTarget.close()
  }

  close() {
    if (this.hasDialogTarget && this.dialogTarget.open) this.dialogTarget.close()
    else this.element.open = false
  }

  closeOnEsc(event) {
    if (event.key === "Escape" && this.element.open) {
      this.element.open = false
      this.element.querySelector("summary")?.focus()
    }
  }

  #closeSiblings() {
    document.querySelectorAll("details[data-controller~='tray']").forEach((other) => {
      if (other !== this.element) other.open = false
    })
  }
}
