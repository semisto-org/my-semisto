import { describe, expect, it } from "vitest";

// Un lien de l'API passe par `Lien` (le routeur pour `/app/…`) : une balise `<a href>`
// rechargerait la page, vers la v1 si le serveur y menait. Ne gardent leur `<a>` que
// les adresses qui ne sont pas des écrans : mailto, tel, fichiers, sites extérieurs, la
// porte `ouvrirRecording` (/ouvrir) et le composant `Lien` lui-même. Les pages publiques
// rendues par Rails (page entreprises, suivi d'un bon cadeau) s'ouvrent dans un nouvel onglet,
// comme la page semisto.org d'une session (parcours d'inscription) et la page publique
// d'initiation de Semisto Experience (`lien`, ExperienceFormateurs, #500).
const sources = import.meta.glob("./**/*.tsx", { query: "?raw", import: "default", eager: true }) as Record<string, string>;

const PERMIS = [/^`mailto:/, /^`tel:/, /^url$/, /^doc\.download_url$/, /^t\.site_web$/, /^c\.linkedin$/, /^f\.url$/, /^i\.apercu$/, /^ouvrirRecording\(/, /^pageV1DuType\(/, /^d\.export_url$/, /^d\.lien_entreprises$/, /^c\.lien_suivi$/, /^p\.page\.url$/, /^lien$/, /^page\.export_url$/, /^export_/, /^"#/];

describe("Academy : aucun lien de l'API ne recharge la page", () => {
  it("toute balise <a href> pointe vers un fichier, une adresse extérieure ou la porte /ouvrir", () => {
    const fautes: string[] = [];
    for (const [fichier, texte] of Object.entries(sources)) {
      if (fichier.endsWith(".test.tsx")) continue;
      for (const m of texte.matchAll(/<a\s+(?:[^>]*?\s)?href=\{([^}]*)\}/g)) {
        const cible = m[1]!.trim();
        if (!PERMIS.some((p) => p.test(cible))) fautes.push(`${fichier} : href={${cible}}`);
      }
    }
    expect(fautes).toEqual([]);
  });
});
