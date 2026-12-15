import "@testing-library/jest-dom/vitest";
import { configure } from "@testing-library/react";
import { remplacerConsommateur } from "./lib/cable";
import { setTaskCompleteDelayForTests } from "./lib/taskCompletion";

// Check-off flourish is instant in the suite; the dedicated unit test restores timing.
setTaskCompleteDelayForTests(0);

// Pas de websocket dans les tests : un consommateur muet, que les tests du
// temps réel remplacent par leur faux (`remplacerConsommateur`).
remplacerConsommateur({ abonner: () => ({ fermer: () => {}, dire: () => {} }) });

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

// Le seuil d'abandon des attentes (`findBy…`, `waitFor`), partagé par toute la
// suite. Celui de Testing Library par défaut, 1 s, ne suffisait pas au premier
// test d'un fichier sous la charge de la suite complète : il paie le premier
// rendu de tout l'arbre des routes et la chaîne de requêtes (/me, puis l'écran),
// et « Réglages › Lieux > la liste » échouait à 1,16 s sur un `findByRole` qui
// abandonnait à 1 s. Comme `ATTENTE_SERVEUR` côté Rails : un seuil large ne
// coûte rien quand tout va bien (une attente sort dès que sa condition est
// vraie), et on ne réécrit pas de `timeout` en dur dans les tests.
export const ATTENTE_TESTS = 5000;
configure({ asyncUtilTimeout: ATTENTE_TESTS });
