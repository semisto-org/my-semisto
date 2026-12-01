import { Controller } from "@hotwired/stimulus"

// Modale générique sur <dialog> natif — focus piégé, Esc et aria gérés par le
// navigateur, centrage par la feuille de style UA. data-controller="modal" sur un
// conteneur, data-modal-target="dialog" sur le <dialog>, data-action="modal#open"
// sur le déclencheur. Un clic sur le backdrop (l'élément <dialog> lui-même, hors
// boîte) ferme, comme Esc. JS requis pour OUVRIR : sans JS le déclencheur est
// inerte — assumé pour une app interne (même statut que le jump menu).
//
// Transition 06-modal (docs/design-motion.md ; CSS dans motion/modales.css,
// classes .is-open / .is-closing) : le <dialog> natif ne laisse aucune prise
// pour transitionner tout seul, dans les deux sens.
//   - OUVERTURE — showModal() bascule [open] et affiche la boîte D'UN COUP (la
//     feuille UA passe de `display: none` à `display: block` sans transition
//     intermédiaire, et rien ne transitionne si le style de départ n'a jamais
//     été PEINT). On ajoute donc `.is-open` après un DOUBLE
//     requestAnimationFrame plutôt qu'un seul : la première frame garantit que
//     le navigateur a peint l'état de départ (scale/opacity de motion/modales.css),
//     la seconde bascule vers l'état ouvert — avec un seul rAF, les deux
//     changements se fondent parfois dans la même frame et rien ne bouge.
//   - FERMETURE — dialog.close() natif retire [open] IMMÉDIATEMENT : l'élément
//     disparaît avant que la transition CSS n'ait joué. On retarde donc l'appel
//     réel de close() du temps de la transition, lue depuis --duration-quick
//     pour rester synchronisée si le token bouge, pendant que .is-closing joue.
//     Et comme Échap déclenche `cancel` PUIS ferme en DIRECT (le navigateur ne
//     passe pas par notre méthode close()), on intercepte `cancel` pour que
//     toute fermeture — croix, fond, Échap — emprunte le même chemin animé.
export default class extends Controller {
  static targets = ["dialog"]
  // #784 — `clearOnClose` : à la fermeture, la frame qui portait la modale est
  // VIDÉE. Sans ça, rouvrir la popup « Mes tâches » ne rejouerait rien — le
  // contenu est déjà là, Turbo remplace des nœuds identiques, Stimulus ne
  // reconnecte pas, et le <dialog> resterait fermé. La vider rend le second clic
  // aussi vrai que le premier, et garantit au passage un contenu à jour.
  static values = { openOnConnect: Boolean, clearOnClose: Boolean }

  // Les modales chargées par Turbo Frame (détail d'événement, composer du
  // calendrier — art. 1120) arrivent déjà dans le DOM : elles doivent s'ouvrir
  // seules. openOnConnect reste false pour les déclencheurs classiques (bouton).
  connect() {
    if (this.hasDialogTarget) this.dialogTarget.addEventListener("cancel", this.onCancel)
    if (this.openOnConnectValue) this.open()
    if (this.clearOnCloseValue && this.hasDialogTarget) {
      this.dialogTarget.addEventListener("close", () => this.element.closest("turbo-frame")?.replaceChildren())
    }
  }

  disconnect() {
    if (this.hasDialogTarget) this.dialogTarget.removeEventListener("cancel", this.onCancel)
    if (this.closeTimeout) clearTimeout(this.closeTimeout)
  }

  // Échap → l'événement `cancel` arrive avant la fermeture native : on
  // l'empêche pour rejouer close() nous-mêmes, animation comprise.
  onCancel = (event) => {
    event.preventDefault()
    this.close()
  }

  open() {
    if (!this.hasDialogTarget || typeof this.dialogTarget.showModal !== "function") return
    if (this.closeTimeout) {
      clearTimeout(this.closeTimeout)
      this.closeTimeout = null
    }
    const dialog = this.dialogTarget
    dialog.classList.remove("is-closing")
    dialog.showModal()
    requestAnimationFrame(() => {
      requestAnimationFrame(() => dialog.classList.add("is-open"))
    })
  }

  close() {
    if (!this.hasDialogTarget) return
    const dialog = this.dialogTarget
    // Déjà fermée, ou fermeture déjà en cours (double clic, Échap répété) —
    // sans cette garde le second appel écraserait le minuteur du premier et
    // .is-closing resterait collée plus longtemps qu'il ne faut.
    if (!dialog.open || dialog.classList.contains("is-closing")) return
    dialog.classList.remove("is-open")
    dialog.classList.add("is-closing")
    this.closeTimeout = setTimeout(() => {
      dialog.classList.remove("is-closing")
      dialog.close()
      this.closeTimeout = null
    }, this.closeDurationMs())
  }

  backdropClose(event) {
    if (event.target === this.dialogTarget) this.close()
  }

  // « Réduire les animations » (OS) : l'état final doit être IMMÉDIAT, jamais
  // « rien ne se passe » — motion/modales.css coupe déjà la transition visuelle
  // (transition: none !important), mais sans ce raccourci le <dialog> resterait
  // ouvert et piégerait le focus pendant --duration-quick sans plus rien montrer
  // à l'écran.
  closeDurationMs() {
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return 0
    const raw = getComputedStyle(document.documentElement).getPropertyValue("--duration-quick")
    const ms = parseFloat(raw)
    return Number.isFinite(ms) ? ms : 150
  }
}
