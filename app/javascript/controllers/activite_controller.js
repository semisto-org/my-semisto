import { Controller } from "@hotwired/stimulus"

// L'indicateur « quelqu'un écrit » de la My Bar s'éteint seul. Chaque frappe
// relayée le remplace par une version neuve, donc relance ce délai : il reste
// allumé tant qu'on écrit, et disparaît peu après la dernière frappe — ou
// après l'envoi, ou si l'auteur ferme son onglet sans rien envoyer.
export default class extends Controller {
  static values = { duree: { type: Number, default: 6000 } }

  connect() {
    this.minuteur = setTimeout(() => { this.element.hidden = true }, this.dureeValue)
  }

  disconnect() {
    clearTimeout(this.minuteur)
  }
}
