// La lecture de `MontantSaisi` côté serveur, pour prévenir avant l'envoi :
// « 12,50 », « 1 234,56 », « 1.234,56 », « 1,234.56 » et « 12 € » se lisent ;
// avec la virgule et le point ensemble, le dernier sépare les décimales ; une
// virgule seule sépare les décimales ; plusieurs points sans virgule séparent
// les milliers. Deux décimales au plus : « 12,345 » ne se lit pas (jamais
// arrondi). Rend des cents, ou null quand rien ne se lit.
export function lireMontant(texte: string): number | null {
  let t = texte.replace(/[\s  €]/g, "");
  if (!t) return null;
  const virgule = t.lastIndexOf(",");
  const point = t.lastIndexOf(".");
  if (virgule >= 0 && point >= 0) t = virgule > point ? t.replace(/\./g, "").replace(",", ".") : t.replace(/,/g, "");
  else if (virgule >= 0) {
    if (t.split(",").length > 2) return null;
    t = t.replace(",", ".");
  } else if (point >= 0 && t.split(".").length > 2) t = t.replace(/\./g, "");
  if (!/^-?\d+(\.\d{1,2})?$/.test(t)) return null;
  const [entier, decimales = ""] = t.replace("-", "").split(".");
  const cents = Number(entier) * 100 + Number(decimales.padEnd(2, "0"));
  return t.startsWith("-") ? -cents : cents;
}

// Des cents au champ de saisie : « 1234,56 », sans séparateur de milliers.
export const versSaisie = (cents: number) => (Math.abs(cents) / 100).toFixed(2).replace(".", ",");
