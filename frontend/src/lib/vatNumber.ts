// Le n° de TVA tel que la v1 le lit (`numero_tva_controller.js`, `NumeroTva`) :
// majuscules sans séparateurs, « BE » ajouté à 9 ou 10 chiffres, le 0 de tête
// d'un ancien numéro belge à 9 chiffres ; un numéro belge vérifie sa clé
// modulo 97, un autre a la forme « code pays + 2 à 13 caractères ».

export function normalizeVat(value: string): string | null {
  let flat = value.toUpperCase().replace(/[^A-Z0-9]/g, "");
  if (!flat) return null;
  if (/^\d{9,10}$/.test(flat)) flat = `BE${flat}`;
  if (/^BE\d{9}$/.test(flat)) flat = `BE0${flat.slice(2)}`;
  return flat;
}

export const VAT_MESSAGES = {
  belgian: "Un numéro belge, c'est BE suivi de 10 chiffres commençant par 0 ou 1.",
  cle: "Ce numéro belge a une faute de frappe : sa clé de contrôle ne tombe pas juste.",
  shape: "Un numéro de TVA commence par le code du pays (BE, FR, NL…) suivi de 2 à 13 caractères.",
};

export function vatError(number: string): string | null {
  if (number.startsWith("BE")) {
    if (!/^BE[01]\d{9}$/.test(number)) return VAT_MESSAGES.belgian;
    const figures = number.slice(2);
    return 97 - (Number(figures.slice(0, 8)) % 97) === Number(figures.slice(8)) ? null : VAT_MESSAGES.cle;
  }
  return /^[A-Z]{2}[0-9A-Z]{2,13}$/.test(number) ? null : VAT_MESSAGES.shape;
}
