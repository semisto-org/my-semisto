// LE lecteur de montants du front, jumeau de `MontantSaisi` côté serveur
// (app/models/montant_saisi.rb) : l'écran prévient avant l'envoi de ce que le
// serveur refuserait, et lit exactement ce qu'il lit. Un seul module : avant
// lui, trois copies (`lireMontant`, `lireSaisie`, `centsDe`) divergeaient.
//
// « 12,50 », « 1 234,56 », « 1.234,56 », « 1,234.56 » et « 12 € » se lisent ;
// avec la virgule et le point ensemble, le dernier sépare les décimales et
// l'autre les milliers ; une virgule seule sépare les décimales ; plusieurs
// points sans virgule séparent les milliers. Deux décimales au plus :
// « 1.234 » ou « 12,345 » ne se lisent pas (jamais arrondis). Les cas qui le
// prouvent sont partagés avec le test du serveur (`montantSaisi.cas.json`).

// Des centièmes (des cents pour un montant, des centièmes de kilomètre pour une
// distance), ou null quand rien ne se lit. Le signe est gardé.
export function lireMontant(texte: string): number | null {
  let t = texte.replace(/[\s  €]/g, "");
  if (!t) return null;
  const virgule = t.lastIndexOf(",");
  const point = t.lastIndexOf(".");
  if (virgule >= 0 && point >= 0) t = virgule > point ? t.replace(/\./g, "").replace(",", ".") : t.replace(/,/g, "");
  else if (virgule >= 0) {
    if (t.split(",").length > 2) return null;
    t = t.replace(",", ".");
  } else if (point >= 0 && t.split(".").length > 2) t = t.replace(/\./g, "");
  if (!/^-?\d+(\.\d{1,2})?$/.test(t)) return null;
  const [entier = "0", decimales = ""] = t.replace("-", "").split(".");
  const centiemes = Number(entier) * 100 + Number(decimales.padEnd(2, "0"));
  return t.startsWith("-") ? -centiemes : centiemes;
}

// Un montant qui doit être positif (une régularisation, un prix) : null pour
// ce qui ne se lit pas, pour zéro et pour un négatif.
export function lireMontantPositif(texte: string): number | null {
  const cents = lireMontant(texte);
  return cents !== null && cents > 0 ? cents : null;
}

// Des cents au champ de saisie, deux décimales, sans signe ni milliers :
// « 1234,56 », « 12,00 ». Ce que `lireMontant` relit à l'identique.
export const versSaisie = (cents: number) => (Math.abs(cents) / 100).toFixed(2).replace(".", ",");

// La même chose, sans décimales inutiles : « 95 », « 80,5 », « 1234,56 » ;
// vide pour un montant absent.
export function versSaisieCourte(cents: number | null | undefined): string {
  if (cents === null || cents === undefined) return "";
  const signe = cents < 0 ? "-" : "";
  const abs = Math.abs(cents);
  const reste = abs % 100;
  const entier = String(Math.floor(abs / 100));
  if (!reste) return `${signe}${entier}`;
  return `${signe}${entier},${String(reste).padStart(2, "0").replace(/0$/, "")}`;
}
