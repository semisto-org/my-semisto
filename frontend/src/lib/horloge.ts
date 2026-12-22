// L'heure du serveur, vue du navigateur. Les chronos d'une réunion en cours
// comptent depuis un horodatage du serveur (`current_since`, `started_at`) :
// sur un portable dont l'horloge retarde de deux minutes, le point « durait »
// deux minutes de moins que chez les autres, et le dépassement n'arrivait pas
// au même moment pour tout le monde. Chaque réponse de l'API porte son en-tête
// `Date` : on en tire l'écart entre les deux horloges, et `maintenant()` le
// corrige.
//
// L'en-tête est à la seconde (tronquée) : on vise le milieu de la seconde, et
// on ignore un écart de moins de deux secondes, que la mesure ne distingue pas
// du bruit (et qui ne se voit pas sur un chrono).

const SEUIL_MS = 2_000;

let decalage = 0;

export function noterHeureServeur(enTeteDate: string | null | undefined, envoiMs: number, receptionMs: number) {
  if (!enTeteDate) return;
  const serveur = Date.parse(enTeteDate);
  if (Number.isNaN(serveur)) return;
  // Une réponse lente ne dit pas grand-chose de l'heure : on l'écarte.
  if (receptionMs - envoiMs > 5_000) return;
  const ecart = serveur + 500 - (envoiMs + receptionMs) / 2;
  if (Math.abs(ecart) < SEUIL_MS) {
    decalage = 0;
    return;
  }
  // Une nouvelle mesure proche de l'ancienne ne la remplace pas : le chrono ne saute pas.
  if (Math.abs(ecart - decalage) < SEUIL_MS) return;
  decalage = Math.round(ecart);
}

// Date.now(), à l'heure du serveur.
export function maintenant(): number {
  return Date.now() + decalage;
}

// Pour les tests.
export function decalageServeur(): number {
  return decalage;
}

export function oublierHeureServeur() {
  decalage = 0;
}
