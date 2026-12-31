// LE lecteur de montants du front, jumeau de `EnteredAmount` côté serveur
// (app/models/entered_amount.rb) : l'écran prévient avant l'envoi de ce que le
// serveur refuserait, et lit exactement ce qu'il lit. Un seul module : avant
// lui, trois copies (`readAmount`, `lireSaisie`, `centsDe`) divergeaient.
//
// « 12,50 », « 1 234,56 », « 1.234,56 », « 1,234.56 » et « 12 € » se lisent ;
// avec la virgule et le point ensemble, le dernier sépare les décimales et
// l'autre les milliers ; une virgule seule sépare les décimales ; plusieurs
// points sans virgule séparent les milliers. Deux décimales au plus :
// « 1.234 » ou « 12,345 » ne se lisent pas (jamais arrondis). Les cas qui le
// prouvent sont partagés avec le test du serveur (`enteredAmount.cas.json`).

// Des centièmes (des cents pour un montant, des centièmes de kilomètre pour une
// distance), ou null quand rien ne se lit. Le signe est gardé.
export function readAmount(text: string): number | null {
  let t = text.replace(/[\s  €]/g, "");
  if (!t) return null;
  const comma = t.lastIndexOf(",");
  const point = t.lastIndexOf(".");
  if (comma >= 0 && point >= 0) t = comma > point ? t.replace(/\./g, "").replace(",", ".") : t.replace(/,/g, "");
  else if (comma >= 0) {
    if (t.split(",").length > 2) return null;
    t = t.replace(",", ".");
  } else if (point >= 0 && t.split(".").length > 2) t = t.replace(/\./g, "");
  if (!/^-?\d+(\.\d{1,2})?$/.test(t)) return null;
  const [integer = "0", decimals = ""] = t.replace("-", "").split(".");
  const centiemes = Number(integer) * 100 + Number(decimals.padEnd(2, "0"));
  return t.startsWith("-") ? -centiemes : centiemes;
}

// Un montant qui doit être positif (une régularisation, un prix) : null pour
// ce qui ne se lit pas, pour zéro et pour un négatif.
export function readPositifAmount(text: string): number | null {
  const cents = readAmount(text);
  return cents !== null && cents > 0 ? cents : null;
}

// Des cents au champ de saisie, deux décimales, sans signe ni milliers :
// « 1234,56 », « 12,00 ». Ce que `readAmount` relit à l'identique.
export const toInput = (cents: number) => (Math.abs(cents) / 100).toFixed(2).replace(".", ",");

// La même chose, sans décimales inutiles : « 95 », « 80,5 », « 1234,56 » ;
// vide pour un montant absent.
export function toShortInput(cents: number | null | undefined): string {
  if (cents === null || cents === undefined) return "";
  const sign = cents < 0 ? "-" : "";
  const abs = Math.abs(cents);
  const remainder = abs % 100;
  const integer = String(Math.floor(abs / 100));
  if (!remainder) return `${sign}${integer}`;
  return `${sign}${integer},${String(remainder).padStart(2, "0").replace(/0$/, "")}`;
}
