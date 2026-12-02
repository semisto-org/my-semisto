import "@testing-library/jest-dom/vitest";
import { remplacerConsommateur } from "./lib/cable";

// Pas de websocket dans les tests : un consommateur muet, que les tests du
// temps réel remplacent par leur faux (`remplacerConsommateur`).
remplacerConsommateur({ abonner: () => ({ fermer: () => {} }) });

// Node 24 : une navigation React Router déclenchée par un geste construit une
// Request avec l'AbortSignal de jsdom, que undici refuse (« Expected signal to
// be an instance of AbortSignal »). Les tests n'ont pas besoin d'annuler ces
// requêtes de navigation : on les construit sans signal.
const RequeteNative = globalThis.Request;
globalThis.Request = class extends RequeteNative {
  constructor(input: RequestInfo | URL, init: RequestInit = {}) {
    const { signal: _signal, ...reste } = init;
    super(input, reste);
  }
} as typeof Request;
