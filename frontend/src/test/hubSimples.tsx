import { QueryClientProvider } from "@tanstack/react-query";
import { render } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { ReglagesJetons, ReglagesNova, ReglagesSimples, Savoir } from "../api/hubSimples";
import { repondreSommaireVide } from "./sommaireVide";

// Les décors des écrans C7 (réglages simples, Nova, jetons) : un hub fictif,
// un `fetch` qui répond aux lectures et note chaque appel.

const me = (role: string) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role, default: true }],
    grants: [],
  },
});

const cadre = {
  hub: { id: 1, nom: "Semisto Wallonie" },
  navigation: [
    {
      cle: "hub",
      libelle: "Le hub",
      entrees: [
        { cle: "langue", libelle: "Langue", url: "/app/hub/reglages/langue" },
        { cle: "finances", libelle: "Finances", url: "/app/hub/reglages/finances" },
        { cle: "fiscalite", libelle: "Fiscalité", url: "/app/hub/reglages/fiscalite" },
        { cle: "categories_comptables", libelle: "Catégories comptables", url: "/app/administratif/categories" },
      ],
    },
  ],
};

export const simples = (): ReglagesSimples => ({
  ...cadre,
  langue: { actuelle: "fr", choix: [{ cle: "fr", libelle: "Français" }, { cle: "en", libelle: "English" }] },
  finances: { mois_securite: 3, taux_horaire: null },
  fiscalite: { taux_tva: "0, 6, 12, 21", tarif_km: "0,45", plafond_km: "0,4326", au_dessus_du_plafond: true },
  google: { allume: false, configure: false, manque: ["GOOGLE_CLIENT_ID"], compte: "agenda@exemple.org" },
  accueil: { allume: false, adresse: null, en_attente: [{ id: 7, nom: "Tom Dupont" }, { id: 8, nom: "Zoé Leroy" }] },
});

export const savoir = (id: number, titre: string, extra: Partial<Savoir> = {}): Savoir => ({
  id, titre, usage: null, kind: "savoir", type_reunion: null, actif: true, propose: false, propose_par: null,
  propose_le: "2026-11-02", modifie_le: "2026-11-20", corps_html: `<p>${titre} : le détail</p>`, edition_v1: null, ...extra,
});

export const nova = (): ReglagesNova => ({
  ...cadre,
  propositions: [savoir(1, "Tarif des stages", { propose: true, actif: false, propose_par: "Tom Dupont" })],
  savoirs: [savoir(2, "Horaires de la pépinière"), savoir(3, "Ancien tarif", { actif: false, edition_v1: "/hub_settings/nova_skills/3/edit" })],
  gabarits: [],
  globaux: [{ id: 9, titre: "Semisto en bref", usage: null }],
  depots: [{ id: 4, url: "https://github.com/exemple/nova-skills", actif: true, jeton: true }],
  depots_globaux: [],
  types_reunion: [{ id: 11, nom: "Semisto Day" }],
  max_corps: 20000,
});

export const jetons = (): ReglagesJetons => ({
  ...cadre,
  jetons: [
    { id: 21, nom: "Agenda partagé", personne: "Tom Dupont", scopes: ["projecto"], cree_le: "2026-10-01", dernier_usage: "Jamais utilisé", revoque: false, expire: false },
    { id: 22, nom: "Ancien outil", personne: "Zoé Leroy", scopes: ["projecto", "academio"], cree_le: "2026-01-01", dernier_usage: "Dernière utilisation : il y a 3 mois", revoque: true, expire: false },
  ],
  emettre_url: "/account/api_tokens",
});

export type Appel = { url: string; method: string; body?: unknown };

export function stub({ role = "admin", reponses = {} as Record<string, [unknown, number]> } = {}) {
  const appels: Appel[] = [];
  const etat = { simples: simples(), nova: nova(), jetons: jetons() };
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(role));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const r = reponses[`${method} ${url}`];
      if (r) return ok(r[0], r[1]);
      if (url === "/api/v1/my/hub/reglages/simples") return ok({ hub_reglages_simples: etat.simples });
      if (url === "/api/v1/my/hub/reglages/nova") return ok({ hub_reglages_nova: etat.nova });
      if (url === "/api/v1/my/hub/reglages/jetons") return ok({ hub_reglages_jetons: etat.jetons });
      return ok({});
    }),
  );
  return { appels, etat };
}

export function renderPage(chemin: string) {
  const router = createMemoryRouter(routes, { initialEntries: [chemin] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}
