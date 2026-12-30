// Les montants et les dates de « Mes Semos », écrits exactement comme la v1.
//
// Montants : `Semos.amount` (app/services/semos.rb). En centi-Semos, deux
// décimales au plus, zéros inutiles retirés, virgule décimale, milliers séparés
// par une espace fine insécable (U+202F), vrai signe moins (U+2212) ; « + »
// devant un crédit quand on demande le signe. Calculé sur des entiers : aucun
// arrondi flottant, aucune dépendance aux données de locale du navigateur.

const LESS = "\u2212";
const THOUSANDS = "\u202f";

export function amount(cents: number, { sign = false }: { sign?: boolean } = {}): string {
  const absolute = Math.abs(Math.trunc(cents));
  const integer = Math.floor(absolute / 100)
    .toString()
    .replace(/\B(?=(\d{3})+(?!\d))/g, THOUSANDS);
  const centsValue = absolute % 100;
  const decimals = centsValue === 0 ? "" : `,${String(centsValue).padStart(2, "0").replace(/0$/, "")}`;
  const number = `${integer}${decimals}`;
  if (cents < 0) return `${LESS}${number}`;
  if (sign && cents > 0) return `+${number}`;
  return number;
}

const MONTH = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"];

function chunks(iso: string): [number, string, number] {
  const [a, m, j] = iso.slice(0, 10).split("-").map(Number);
  return [j ?? 1, MONTH[(m ?? 1) - 1] ?? "", a ?? 1970];
}

// La date d'une ligne du relevé : `l(date, format: "%-d %B %Y")`, « 1 novembre 2026 ».
export function rowDate(iso: string): string {
  const [j, month, a] = chunks(iso);
  return `${j} ${month} ${a}`;
}

// `Semos.date` : « 1er novembre 2026 », « 14 octobre » sans l'année.
export function dateSemos(iso: string, { annee: year = true }: { annee?: boolean } = {}): string {
  const [j, month, a] = chunks(iso);
  return `${j === 1 ? "1er" : j} ${month}${year ? ` ${a}` : ""}`;
}

// Le lendemain d'un jour « AAAA-MM-JJ », calculé en UTC.
export function nextDay(iso: string): string {
  const [a, m, j] = iso.slice(0, 10).split("-").map(Number);
  const d = new Date(Date.UTC(a ?? 1970, (m ?? 1) - 1, (j ?? 1) + 1));
  return d.toISOString().slice(0, 10);
}
