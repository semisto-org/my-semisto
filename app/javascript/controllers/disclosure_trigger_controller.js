import { Controller } from "@hotwired/stimulus"

// Déclencheur DÉPORTÉ d'un disclosure — pour un bouton qui ne vit pas dans son
// contrôleur.
//
// Retour Michael (2026-10-07) : « Academy - Types : rien ne se passe quand je clique
// sur "ajouter un type" ». Sous une lentille, `shared/_interface_header` déplace les
// actions de page dans la barre permanente (#577), que le layout rend HORS du
// `<div data-controller="disclosure">` de la vue. Or `data-action="disclosure#toggle"`
// n'est entendu que par un contrôleur ANCÊTRE : le bouton n'en avait plus, et le clic
// tombait dans le vide — sur Types, Lieux, Congés et Idées, à toutes les largeurs.
//
// Le bouton nomme donc son disclosure par un outlet (un sélecteur CSS, en pratique un
// id) et lui délègue le geste. Le contrôleur visé reste seul maître de l'état :
// ouverture, focus sur le premier champ, `inert`.
//
//   data-controller="disclosure-trigger"
//   data-disclosure-trigger-disclosure-outlet="#types-new"
//   data-action="disclosure-trigger#toggle"
export default class extends Controller {
  static outlets = ["disclosure"]

  toggle() {
    if (this.hasDisclosureOutlet) this.disclosureOutlet.toggle()
  }

  open() {
    if (this.hasDisclosureOutlet) this.disclosureOutlet.open()
  }
}
