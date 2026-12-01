import { Controller } from "@hotwired/stimulus"

// #1262 (ISC-1320) — LE MARQUEUR « LU » SE RE-POSE PENDANT QU'ON REGARDE.
//
// `CampfiresController#show` marque lu à l'ouverture, mais on laisse un salon
// ouvert des heures : sans ce contrôleur, les lignes arrivées SOUS LES YEUX
// repasseraient en « nouveau » au premier rechargement, et la pastille de
// l'en-tête s'allumerait pour une conversation qu'on est en train de suivre.
//
// DEUX CONDITIONS, et ce sont elles la fonctionnalité :
//   • une ligne est ARRIVÉE — on observe le conteneur qui reçoit les
//     `broadcast_prepend_to` de `CampfireLine` ; pas de trafic, pas de requête ;
//   • l'onglet est VISIBLE (`document.visibilityState`). En arrière-plan, rien
//     n'est marqué lu : c'est précisément là que le non-lu doit s'accumuler.
//     `document.hasFocus()` serait trop strict — lire à côté de son éditeur, sur
//     un second écran, c'est lire.
//
// La requête est DÉBOUNCÉE : un salon vivant produit vingt lignes en cinq
// minutes, et vingt PATCH pour un seul horodatage seraient dix-neuf de trop.
export default class extends Controller {
  static values = { url: String, delay: { type: Number, default: 1500 } }

  connect() {
    this.observer = new MutationObserver(() => this.planifier())
    this.observer.observe(this.element, { childList: true })
    // Revenir sur l'onglet marque lu ce qui est arrivé pendant l'absence : le
    // rattrapage est le pendant de la règle « en arrière-plan, rien n'est lu ».
    this.onVisibility = () => { if (this.visible) this.planifier() }
    document.addEventListener("visibilitychange", this.onVisibility)
  }

  disconnect() {
    this.observer?.disconnect()
    document.removeEventListener("visibilitychange", this.onVisibility)
    clearTimeout(this.timer)
  }

  // La Messagerie en panneau (2026-10-07) : panneau refermé, le cadre reste
  // vivant et visible pour le navigateur, mais personne ne le lit — la page
  // qui l'héberge pose `data-panneau-ferme` sur sa racine.
  get visible() {
    return document.visibilityState === "visible" && !document.documentElement.hasAttribute("data-panneau-ferme")
  }

  planifier() {
    if (!this.hasUrlValue || !this.visible) return

    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.marquer(), this.delayValue)
  }

  marquer() {
    // Re-testé au moment de partir : l'onglet a pu passer en arrière-plan
    // pendant l'attente du débounce.
    if (!this.visible) return

    fetch(this.urlValue, {
      method: "PATCH",
      headers: {
        "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content
      }
    })
  }
}
