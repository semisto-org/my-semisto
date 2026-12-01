// #848 — ActionCable ne reconnaît plus l'état de sa propre WebSocket.
//
// `Connection#getState` ÉNUMÈRE les constantes statiques du constructeur :
//
//     for (let state in adapters.WebSocket) {
//       if (adapters.WebSocket[state] === this.webSocket.readyState) return state.toLowerCase()
//     }
//     return null
//
// Chrome 151 ne les expose plus comme énumérables. Mesuré sur la production :
// `for (const s in WebSocket)` rend `[]` alors que `WebSocket.OPEN` vaut 1.
// `getState()` renvoie donc `null` en permanence, `isOpen()` est toujours faux,
// aucun `<turbo-cable-stream-source>` ne reçoit son attribut `connected`, et le
// ConnectionMonitor démolit la connexion toutes les 30-40 s en la croyant
// périmée — les journaux de prod montrent le cycle, et chaque coupure perd les
// diffusions émises pendant ce temps. Le chat est touché comme le reste.
//
// POURQUOI ON TOUCHE AU GLOBAL, alors qu'un adaptateur suffirait en théorie :
// `turbo.min.js` EMBARQUE sa propre copie d'ActionCable (vérifié — la chaîne
// `actioncable-v1-json` y est en dur, il n'importe pas le module épinglé).
// Remplacer `adapters.WebSocket` du module `@rails/actioncable` ne l'atteint
// donc pas. Le seul point que les deux copies partagent est `self.WebSocket`.
//
// On ne peut pas rendre les constantes énumérables EN PLACE : la spécification
// les déclare `configurable: false`, et `defineProperty` lève. On substitue donc
// une sous-classe qui porte ses propres copies énumérables — même comportement,
// mêmes valeurs, et les instances restent `instanceof WebSocket`.
//
// L'ORDRE COMPTE : ActionCable capture `self.WebSocket` à l'évaluation de son
// module (`adapters = { logger: self.console, WebSocket: self.WebSocket }`).
// Ce fichier est donc importé AVANT `@hotwired/turbo-rails` dans application.js.

const ETATS = { CONNECTING: 0, OPEN: 1, CLOSING: 2, CLOSED: 3 }

const enumerables = () => {
  const vues = []
  for (const cle in globalThis.WebSocket) vues.push(cle)
  return Object.keys(ETATS).every((etat) => vues.includes(etat))
}

// Déjà énumérables (navigateur plus ancien, ou correctif amont) : on s'abstient.
if (globalThis.WebSocket && !enumerables()) {
  class WebSocketEnumerable extends globalThis.WebSocket {}
  for (const [ etat, valeur ] of Object.entries(ETATS)) {
    Object.defineProperty(WebSocketEnumerable, etat, { value: valeur, enumerable: true, configurable: true })
  }
  globalThis.WebSocket = WebSocketEnumerable
}
