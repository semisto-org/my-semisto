import { Controller } from "@hotwired/stimulus"

// Le formulaire de connexion refusé SECOUE — transition #12 du skill
// transitions-dev, réduite à sa seule secousse (le message rouge existe
// déjà, servi par le layout ; ce qui manquait, c'est le geste). Le
// contrôleur vit sur le <form> lui-même (classe `t-input`) : au montage, si
// le layout a rendu une alerte de connexion refusée (`#alert`, posé par
// `sessions/new`), la page qu'on vient de charger EST la réponse à un
// échec — pas besoin d'un signal séparé, le flash suffit à savoir qu'on
// vient d'échouer.
//
// `shake()` est une méthode PUBLIQUE (pas un détail interne) : c'est elle
// que prouve le test système en l'appelant deux fois de suite sur le même
// formulaire monté, sans rechargement — le seul moyen de vérifier que le
// piège du reflow est évité (sans lui, le deuxième appel ne réveille rien :
// `classList.add` sur une classe déjà posée est un no-op silencieux).
export default class extends Controller {
  connect() {
    if (document.getElementById("alert") && !this.prefersReducedMotion) this.shake()
  }

  get prefersReducedMotion() {
    return window.matchMedia("(prefers-reduced-motion: reduce)").matches
  }

  shake() {
    // Reflow forcé ENTRE le retrait et la remise de la classe : c'est lui,
    // et lui seul, qui permet à la secousse de rejouer. Sans le
    // `void …offsetWidth`, remettre une classe déjà présente ne redémarre
    // aucune animation CSS — le navigateur ne voit aucun changement.
    this.element.classList.remove("is-shaking")
    void this.element.offsetWidth
    this.element.classList.add("is-shaking")
  }
}
