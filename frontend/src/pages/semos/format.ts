// Les montants et les dates de « Mes Semos », écrits exactement comme la v1.
//
// Montants : `Semos.amount` (app/services/semos.rb). En centi-Semos, deux
// décimales au plus, zéros inutiles retirés, virgule décimale, milliers séparés
// par une espace fine insécable (U+202F), vrai signe moins (U+2212) ; « + »
// devant un crédit quand on demande le signe. Calculé sur des entiers : aucun
// arrondi flottant, aucune dépendance aux données de locale du navigateur.

const MOINS = "\u2212";
const MILLIERS = "\u202f";

export function montant(cents: number, { signe = false }: { signe?: boolean } = {}): string {
  const absolu = Math.abs(Math.trunc(cents));
  const entier = Math.floor(absolu / 100)
    .toString()
    .replace(/\B(?=(\d{3})+(?!\d))/g, MILLIERS);
  const centimes = absolu % 100;
  const decimales = centimes === 0 ? "" : `,${String(centimes).padStart(2, "0").replace(/0$/, "")}`;
  const nombre = `${entier}${decimales}`;
  if (cents < 0) return `${MOINS}${nombre}`;
  if (signe && cents > 0) return `+${nombre}`;
  return nombre;
}

const MOIS = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"];

function morceaux(iso: string): [number, string, number] {
  const [a, m, j] = iso.slice(0, 10).split("-").map(Number);
  return [j ?? 1, MOIS[(m ?? 1) - 1] ?? "", a ?? 1970];
}

// La date d'une ligne du relevé : `l(date, format: "%-d %B %Y")`, « 1 novembre 2026 ».
export function dateLigne(iso: string): string {
  const [j, mois, a] = morceaux(iso);
  return `${j} ${mois} ${a}`;
}

// `Semos.date` : « 1er novembre 2026 », « 14 octobre » sans l'année.
export function dateSemos(iso: string, { annee = true }: { annee?: boolean } = {}): string {
  const [j, mois, a] = morceaux(iso);
  return `${j === 1 ? "1er" : j} ${mois}${annee ? ` ${a}` : ""}`;
}

// Le lendemain d'un jour « AAAA-MM-JJ », calculé en UTC.
export function lendemain(iso: string): string {
  const [a, m, j] = iso.slice(0, 10).split("-").map(Number);
  const d = new Date(Date.UTC(a ?? 1970, (m ?? 1) - 1, (j ?? 1) + 1));
  return d.toISOString().slice(0, 10);
}
