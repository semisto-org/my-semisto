import { Controller } from "@hotwired/stimulus"

// La Messagerie EN PANNEAU, côté cadre (Michael, 2026-10-07). Posé sur le
// <body> d'une page de la Messagerie rendue dans le cadre que la My Bar ouvre
// par-dessus la page courante (cf. `messagerie_panneau_controller`, côté page).
//
// Trois choses, et seulement celles-là :
//   • chaque visite Turbo du cadre redemande la page SANS chrome : l'en-tête
//     `X-Panneau-Messagerie` le dit au serveur (`dans_panneau_messagerie?`) ;
//   • le cadre n'écrit pas dans l'historique de l'onglet : changer de canal ne
//     doit pas faire du « Précédent » du navigateur une navigation invisible
//     dans un panneau fermé. Chaque `pushState` devient un `replaceState` ;
//   • un lien qui SORT de la Messagerie (un projet, un document cité) s'ouvre
//     dans la page, pas dans le cadre — et le panneau se referme (en grand ;
//     sur le côté, il reste ouvert et suit la page : la page en décide).
export default class extends Controller {
  connect() {
    this.avantRequete = (event) => {
      event.detail.fetchOptions.headers["X-Panneau-Messagerie"] = "1"
    }
    this.avantVisite = (event) => {
      const url = new URL(event.detail.url, window.location.href)
      if (url.origin === window.location.origin && url.pathname.startsWith("/messaging")) return

      event.preventDefault()
      this.ouvrirDansLaPage(url.href)
    }
    this.clicExterne = (event) => this.siLienExterne(event)

    document.addEventListener("turbo:before-fetch-request", this.avantRequete)
    document.addEventListener("turbo:before-visit", this.avantVisite)
    // Sur `window`, en bulle, et donc APRÈS Turbo et les contrôleurs de la
    // page : un clic qu'ils ont déjà pris (`defaultPrevented`) n'est pas à nous.
    window.addEventListener("click", this.clicExterne)

    if (!window.__messageriePanneauHistorique) {
      window.__messageriePanneauHistorique = true
      const remplacer = window.history.replaceState.bind(window.history)
      window.history.pushState = (etat, titre, url) => remplacer(etat, titre, url)
    }
  }

  disconnect() {
    document.removeEventListener("turbo:before-fetch-request", this.avantRequete)
    document.removeEventListener("turbo:before-visit", this.avantVisite)
    window.removeEventListener("click", this.clicExterne)
  }

  // Un lien vers un AUTRE site, sans cible : Turbo ne le prend pas, et le
  // navigateur l'ouvrirait dans le cadre. Un lien de conversation s'ouvre à
  // côté, dans un nouvel onglet.
  siLienExterne(event) {
    if (event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return

    const lien = event.target.closest?.("a[href]")
    if (!lien || lien.hasAttribute("download")) return
    const cible = lien.getAttribute("target")
    if (cible && cible !== "_self") return

    const url = new URL(lien.href, window.location.href)
    if (!/^https?:$/.test(url.protocol) || url.origin === window.location.origin) return

    event.preventDefault()
    window.open(url.href, "_blank", "noopener")
  }

  ouvrirDansLaPage(url) {
    const page = window.parent
    if (page && page !== window && page.Turbo) {
      page.dispatchEvent(new CustomEvent("messagerie-panneau:fermer"))
      page.Turbo.visit(url)
    } else {
      window.top.location.href = url
    }
  }
}
