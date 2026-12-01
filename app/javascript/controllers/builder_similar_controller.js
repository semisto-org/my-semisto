import { Controller } from "@hotwired/stimulus"

// ISC-1143 (#1182) — « ÇA RESSEMBLE À… », PENDANT QU'ON ÉCRIT.
//
// Le doublon ne se règle pas après coup : une fois la demande envoyée, personne
// ne la relira pour la fusionner. Le seul moment où l'on peut encore décider
// d'aller ajouter son grain de sel ailleurs, c'est pendant qu'on écrit le titre.
//
// DEUX SEUILS, et chacun a sa raison :
//
//   300 ms sans frappe — on ne part pas chercher à chaque touche. À vitesse de
//     frappe normale (5 à 8 caractères par seconde), une requête par touche
//     ferait une quinzaine d'allers-retours pour un titre, dont quatorze déjà
//     périmés à leur arrivée.
//
//   4 caractères — en-dessous, la recherche ne peut rien dire : le serveur
//     n'indexe que les mots de quatre lettres et plus (« sur », « pas », « bug »
//     sont dans la moitié des demandes). On tient donc le même seuil des deux
//     côtés plutôt que d'envoyer une requête dont on connaît déjà la réponse.
//
// LA RÉPONSE LA PLUS RÉCENTE GAGNE. Deux requêtes lancées à 300 ms d'écart
// peuvent revenir dans le désordre (le réseau ne garantit rien) ; sans le
// compteur de génération ci-dessous, une réponse ancienne écraserait parfois la
// bonne, et la liste montrerait les suggestions d'un titre qu'on a déjà quitté.
export default class extends Controller {
  static targets = ["input", "results"]
  static values = { url: String, delay: { type: Number, default: 300 }, minimum: { type: Number, default: 4 } }

  connect() {
    this.generation = 0
  }

  disconnect() {
    clearTimeout(this.timer)
  }

  search() {
    clearTimeout(this.timer)
    const query = this.inputTarget.value.trim()
    if (query.length < this.minimumValue) {
      this.clear()
      return
    }
    this.timer = setTimeout(() => this.fetch(query), this.delayValue)
  }

  async fetch(query) {
    const generation = ++this.generation
    const url = new URL(this.urlValue, window.location.origin)
    url.searchParams.set("q", query)
    try {
      const response = await fetch(url, { headers: { Accept: "text/html" } })
      if (!response.ok) return
      const html = await response.text()
      // Arrivée d'une réponse périmée : on la jette. Elle ne dit rien de faux,
      // elle répond simplement à une question qu'on ne pose plus.
      if (generation !== this.generation) return
      this.resultsTarget.innerHTML = html
    } catch {
      // Réseau coupé, onglet fermé pendant la requête : une suggestion est un
      // CONFORT. Elle ne doit jamais empêcher d'envoyer sa demande, ni afficher
      // une erreur pour quelque chose que personne n'a demandé.
    }
  }

  clear() {
    this.generation++
    this.resultsTarget.replaceChildren()
  }
}
