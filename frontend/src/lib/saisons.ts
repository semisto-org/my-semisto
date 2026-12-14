// La saison du moment, dite comme sur l'accueil v1 (`SaisonsHelper#saison_phrase`) : Semisto travaille avec
// le vivant, le calendrier le dit. Bornes astronomiques arrondies (hémisphère nord) : 21/3, 21/6, 23/9, 21/12.

export type Saison = "printemps" | "ete" | "automne" | "hiver";

const SAISONS: Record<Saison, { nom: string; geste: string }> = {
  printemps: { nom: "Printemps", geste: "on suit la reprise et on greffe" },
  ete: { nom: "Été", geste: "on paille, on arrose, on observe" },
  automne: { nom: "Automne", geste: "la saison des plantations commence" },
  hiver: { nom: "Hiver", geste: "on taille, on conçoit, on prépare les commandes" },
};

export function saisonDu(iso: string): Saison {
  const md = Number(iso.slice(5, 7)) * 100 + Number(iso.slice(8, 10));
  if (md >= 321 && md < 621) return "printemps";
  if (md >= 621 && md < 923) return "ete";
  if (md >= 923 && md < 1221) return "automne";
  return "hiver";
}

// « Automne · la saison des plantations commence »
export function phraseDeSaison(iso: string): string {
  const s = SAISONS[saisonDu(iso)];
  return `${s.nom} · ${s.geste}`;
}
