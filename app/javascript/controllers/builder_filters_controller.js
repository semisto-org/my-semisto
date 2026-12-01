import { Controller } from "@hotwired/stimulus"

// ISC-1149 (#1183) — LA BARRE DE FILTRES S'APPLIQUE TOUTE SEULE.
//
// Douze lignes, et elles remplacent le geste le plus pénible d'un tableau de
// tri : cocher, puis aller chercher un bouton « Filtrer ». Un `change` sur
// n'importe quel champ renvoie le formulaire, et comme c'est un GET, l'URL
// porte l'état — donc un filtre posé se partage, se met en favori et revient
// avec le bouton Précédent.
//
// `requestSubmit()` et non `submit()` : le premier passe par la validation et
// par Turbo (donc pas de rechargement complet), le second court-circuite les
// deux et ferait clignoter la page à chaque case cochée.
//
// Le bouton « Filtrer » reste rendu dans la vue : sans JavaScript, il est le
// seul chemin, et les deux mènent à la même URL.
export default class extends Controller {
  submit() {
    this.element.requestSubmit()
  }
}
