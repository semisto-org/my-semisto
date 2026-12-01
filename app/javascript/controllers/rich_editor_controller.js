import { Controller } from "@hotwired/stimulus"

// Le chargement de Lexxy pour l'éditeur riche PARTAGÉ (shared/_rich_editor) —
// messages, documents, commentaires, notes de tâches, check-ins.
//
// Même patron que le chat (chat_editor_controller.js, qui porte le pourquoi
// complet) : import DYNAMIQUE et gardé — 612 Ko hors du bootstrap, et un import
// qui échoue ne coûte que l'éditeur (le champ reste un `<lexxy-editor>` non
// promu), jamais tout Stimulus (leçon de la PR #328). Aucun CDN : l'asset est
// servi par Propshaft depuis le gem.
//
// La promesse est mémorisée au niveau du module : dix éditeurs sur une page de
// liste de tâches ne chargent Lexxy qu'une fois — et si le chat ou le pad l'a
// déjà demandé, le cache des modules du navigateur rend celui-ci gratuit.
let lexxy = null

export default class extends Controller {
  connect() {
    lexxy ||= import("lexxy").catch((erreur) => {
      // On relâche la mémorisation : un échec réseau ponctuel ne doit pas
      // condamner l'éditeur pour toute la durée de la session.
      lexxy = null
      console.error("[éditeur] Lexxy n'a pas pu être chargé — le champ reste inerte", erreur)
    })
  }
}
