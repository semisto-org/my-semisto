// Le n° de TVA tel que la v1 le lit (`numero_tva_controller.js`, `NumeroTva`) :
// majuscules sans séparateurs, « BE » ajouté à 9 ou 10 chiffres, le 0 de tête
// d'un ancien numéro belge à 9 chiffres ; un numéro belge vérifie sa clé
// modulo 97, un autre a la forme « code pays + 2 à 13 caractères ».

export function normaliserTva(valeur: string): string | null {
  let plat = valeur.toUpperCase().replace(/[^A-Z0-9]/g, "");
  if (!plat) return null;
  if (/^\d{9,10}$/.test(plat)) plat = `BE${plat}`;
  if (/^BE\d{9}$/.test(plat)) plat = `BE0${plat.slice(2)}`;
  return plat;
}

export const MESSAGES_TVA = {
  belge: "Un numéro belge, c'est BE suivi de 10 chiffres commençant par 0 ou 1.",
  cle: "Ce numéro belge a une faute de frappe : sa clé de contrôle ne tombe pas juste.",
  forme: "Un numéro de TVA commence par le code du pays (BE, FR, NL…) suivi de 2 à 13 caractères.",
};

export function erreurTva(numero: string): string | null {
  if (numero.startsWith("BE")) {
    if (!/^BE[01]\d{9}$/.test(numero)) return MESSAGES_TVA.belge;
    const chiffres = numero.slice(2);
    return 97 - (Number(chiffres.slice(0, 8)) % 97) === Number(chiffres.slice(8)) ? null : MESSAGES_TVA.cle;
  }
  return /^[A-Z]{2}[0-9A-Z]{2,13}$/.test(numero) ? null : MESSAGES_TVA.forme;
}
