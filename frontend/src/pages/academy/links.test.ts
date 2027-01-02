import { describe, expect, it } from "vitest";

// Un lien de l'API passe par `AppLink` (le routeur pour `/app/…`) : une balise `<a href>`
// rechargerait la page, vers la v1 si le serveur y menait. Ne gardent leur `<a>` que
// les adresses qui ne sont pas des écrans : mailto, tel, fichiers, sites extérieurs, la
// porte `openRecording` (/ouvrir) et le composant `AppLink` lui-même. Les pages publiques
// rendues par Rails (page entreprises, suivi d'un bon cadeau) s'ouvrent dans un nouvel onglet,
// comme la page semisto.org d'une session (parcours d'inscription) et la page publique
// Semisto Experience à diffuser ou le test d'envie d'une idée (`publicPage`). A venue's sheet leads out to Google Maps, to its
// website and to its booking contact (`contactLink`).
const sources = import.meta.glob("./**/*.tsx", { query: "?raw", import: "default", eager: true }) as Record<string, string>;

const PERMIS = [/^`mailto:/, /^`tel:/, /^url$/, /^doc\.download_url$/, /^t\.site_web$/, /^c\.linkedin$/, /^f\.url$/, /^i\.preview$/, /^openRecording\(/, /^typePageV1\(/, /^d\.export_url$/, /^d\.companies_link$/, /^c\.tracked_link$/, /^p\.page\.url$/, /^page\.export_url$/, /^publicPage$/, /^export_/, /^textDirectionsLink\(/, /^v\.website_url$/, /^contactLink$/, /^"#/];

describe("Academy : aucun lien de l'API ne recharge la page", () => {
  it("toute balise <a href> pointe vers un fichier, une adresse extérieure ou la porte /ouvrir", () => {
    const mistakes: string[] = [];
    for (const [file, text] of Object.entries(sources)) {
      if (file.endsWith(".test.tsx")) continue;
      for (const m of text.matchAll(/<a\s+(?:[^>]*?\s)?href=\{([^}]*)\}/g)) {
        const target = m[1]!.trim();
        if (!PERMIS.some((p) => p.test(target))) mistakes.push(`${file} : href={${target}}`);
      }
    }
    expect(mistakes).toEqual([]);
  });
});
