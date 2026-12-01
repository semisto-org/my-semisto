import { Controller } from "@hotwired/stimulus"

// Recherche de la base botanique. Le formulaire vise le frame des résultats :
// seul l'inventaire se recharge, donc rien à restaurer — ni scroll, ni focus, ni
// état du tiroir. Ce contrôleur n'ajoute que ce que le HTML ne sait pas faire :
// soumettre au changement d'une case, temporiser la frappe, ouvrir le tiroir.
export default class extends Controller {
  static targets = ["filters", "filtersFlag", "scrim"]

  connect() {
    // Garde apprise à la dure : un `change` qui n'est pas un geste humain
    // (restauration de formulaire au retour arrière, extension de navigateur) ou
    // émis pendant que la page se met en place déclenchait une soumission en
    // boucle. On attend que la page soit posée.
    this.ready = false
    this.readyTimer = setTimeout(() => { this.ready = true }, 250)
  }

  disconnect() {
    clearTimeout(this.readyTimer)
    clearTimeout(this.timer)
  }

  submit(event) {
    if (!this.#humanGesture(event)) return
    this.#send()
  }

  // La frappe attend une respiration — sinon chaque lettre part en requête.
  debounced(event) {
    if (!this.#humanGesture(event)) return
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.#send(), 350)
  }

  // Le tiroir reste ouvert d'une recherche à l'autre : son état part avec le
  // formulaire, et comme seul le frame se recharge, il ne bouge tout simplement pas.
  toggleFilters() {
    const open = !this.filtersTarget.classList.contains("is-open")
    this.filtersTarget.classList.toggle("is-open", open)
    if (this.hasScrimTarget) this.scrimTarget.classList.toggle("is-open", open)
    if (this.hasFiltersFlagTarget) this.filtersFlagTarget.value = open ? "1" : "0"
  }

  #send() {
    this.#resetPage()
    this.element.requestSubmit()
  }

  #humanGesture(event) {
    if (!this.ready) return false
    return !event || event.isTrusted !== false
  }

  // Changer un filtre remet à la première page : rester en page 7 d'un résultat
  // qui n'en compte plus que 2 afficherait un vide trompeur.
  #resetPage() {
    const page = this.element.querySelector("input[name='page']")
    if (page) page.value = 1
  }
}
