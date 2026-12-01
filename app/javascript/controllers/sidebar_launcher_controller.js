import { Controller } from "@hotwired/stimulus"

// Le lanceur de la barre latérale Pings + notifications (en-tête, à droite).
// Même canal que ⇧S : l'événement document, écouté par notifications_sidebar_controller —
// le lanceur ne sait rien du panneau, il n'a donc rien à savoir.
export default class extends Controller {
  toggle() {
    document.dispatchEvent(new CustomEvent("notifications-sidebar:toggle"))
  }

  // #1263 — OUVRIR, et seulement ouvrir. La file « À lire » de l'accueil charge
  // la conversation dans le cadre de la barre (Turbo s'en occupe) et demande
  // ici que la barre soit VISIBLE. `toggle` ne convient pas : cliquer une
  // deuxième ligne alors que la barre est déjà ouverte la refermerait sur la
  // conversation qu'on vient d'y charger.
  open() {
    document.dispatchEvent(new CustomEvent("notifications-sidebar:open"))
  }
}
