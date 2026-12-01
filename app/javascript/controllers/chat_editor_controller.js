import { Controller } from "@hotwired/stimulus"

// Le chargement de Lexxy — l'éditeur riche du chat (#597).
//
// L'import est DYNAMIQUE et gardé, pas statique dans `application.js`. Deux
// raisons, dans cet ordre :
//
//   1. le poids. `lexxy.min.js` fait 612 Ko (187 Ko une fois compressé) : c'est
//      Lexical, le moteur de Meta, avec ses nœuds, son historique et sa
//      coloration syntaxique. Le mettre dans le bootstrap le ferait payer à
//      TOUTES les pages de l'app pour un éditeur qui ne sert que sur l'écran de
//      chat ;
//   2. la leçon de la PR #328. Un import bloqué dans le bootstrap ne casse pas
//      seulement sa fonctionnalité — il tue TOUT Stimulus, donc le menu, la
//      navigation, tout. Un import dynamique qui échoue ne coûte que l'éditeur :
//      le champ reste un `<lexxy-editor>` non promu, la page vit.
//
// L'asset est servi par Propshaft depuis le gem (`lexxy/app/assets/javascript`).
// AUCUN CDN : rien d'extérieur ne peut être injoignable.
//
// La promesse est mémorisée au niveau du module : deux éditeurs sur la même page
// (le composer et le formulaire d'édition d'une ligne) ne chargent Lexxy qu'une
// fois, et une visite Turbo qui revient sur le chat n'en repaie pas le coût.
let lexxy = null

export default class extends Controller {
  connect() {
    lexxy ||= import("lexxy").catch((erreur) => {
      // On relâche la mémorisation : un échec réseau ponctuel ne doit pas
      // condamner l'éditeur pour toute la durée de la session.
      lexxy = null
      console.error("[chat] Lexxy n'a pas pu être chargé — le champ reste inerte", erreur)
    })
  }
}
