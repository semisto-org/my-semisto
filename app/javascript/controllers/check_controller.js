import { Controller } from "@hotwired/stimulus"

// La case RONDE d'une sous-tâche (registre carte `_subtask_list` ET tiroir
// `_todo_subtasks_drawer`, mêmes deux gabarits, même contrôleur) trace sa
// coche au lieu d'apparaître pleine — transition #25 du skill
// transitions-dev. Les deux vues rendent maintenant le <path> à CHAQUE
// montage, coché ou pas ; c'est stroke-dashoffset (feedback.css) qui le
// cache, jamais un `<% if %>` de vue — sinon il n'y a aucun état de départ
// à interpoler.
export default class extends Controller {
  connect() {
    const path = this.element.querySelector("svg path")
    if (!path) return

    // Longueur RÉELLE de CE tracé, jamais codée en dur (piège du skill : un
    // dasharray approximatif pré-révèle ou tronque le trait). Posée en
    // inline sur le <path> — la feuille externe la lit via `var(--check-
    // len, …)`, l'inline gagne sur la règle.
    path.style.setProperty("--check-len", Math.ceil(path.getTotalLength()) + 1)

    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    if (reduce || this.element.getAttribute("aria-checked") !== "true") return

    // Le serveur rend déjà `aria-checked="true"` au premier paint (source
    // de vérité, jamais touchée) : sans ce hook la coche apparaîtrait toute
    // dessinée dès le montage. `.t-check--pre-draw` fait croire au CSS,
    // le temps d'un reflow, que le trait n'est pas encore là — puis on la
    // retire à la frame suivante pour laisser la vraie transition dessiner.
    this.element.classList.add("t-check--pre-draw")
    void path.getTotalLength() // accès layout = reflow garanti
    requestAnimationFrame(() => this.element.classList.remove("t-check--pre-draw"))
  }
}
