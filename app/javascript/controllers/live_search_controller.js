import { Controller } from "@hotwired/stimulus"

// Un champ de recherche qui cherche À LA FRAPPE, dans un frame.
//
// Pourquoi pas `db-search`, qui temporise déjà : celui-là porte une garde
// « geste humain » avec une fenêtre d'amorçage de 250 ms, posée là-bas contre
// les soumissions en boucle des `change` de filtres au montage de la page. Sur
// un tiroir qu'on ouvre pour taper aussitôt, cette fenêtre AVALE la première
// recherche — sans second événement pour la rejouer, le tiroir reste sur son
// invite et le catalogue a l'air vide. Mesuré au banc système : « malus » dans
// le champ, zéro résultat.
//
// Ici l'écoute est sur `input` d'un champ texte : il n'y a pas de boucle
// possible, donc pas de garde à porter. Rien que la respiration.
export default class extends Controller {
  static values = { delay: { type: Number, default: 300 } }

  search() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.element.requestSubmit(), this.delayValue)
  }

  disconnect() {
    clearTimeout(this.timer)
  }
}
