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

const THRESHOLD_MS = 2_000;

let offset = 0;

export function noteServerHour(dateHeader: string | null | undefined, sendingMs: number, receptionMs: number) {
  if (!dateHeader) return;
  const server = Date.parse(dateHeader);
  if (Number.isNaN(server)) return;
  // Une réponse lente ne dit pas grand-chose de l'heure : on l'écarte.
  if (receptionMs - sendingMs > 5_000) return;
  const gap = server + 500 - (sendingMs + receptionMs) / 2;
  if (Math.abs(gap) < THRESHOLD_MS) {
    offset = 0;
    return;
  }
  // Une nouvelle mesure proche de l'ancienne ne la remplace pas : le chrono ne saute pas.
  if (Math.abs(gap - offset) < THRESHOLD_MS) return;
  offset = Math.round(gap);
}

// Date.now(), à l'heure du serveur.
export function currentNow(): number {
  return Date.now() + offset;
}

// Pour les tests.
export function serverOffset(): number {
  return offset;
}

export function forgetServerHour() {
  offset = 0;
}
