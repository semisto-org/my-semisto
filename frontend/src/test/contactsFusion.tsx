import { QueryClientProvider } from "@tanstack/react-query";
import { render } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Comparaison, Doublons, FicheFusion } from "../api/contactsFusion";
import { repondreSommaireVide } from "./sommaireVide";

// Les doublures des écrans Doublons et Fusionner des Contacts (C3).

const me = (grants: string[]) => ({
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

export const fiche = (id: number, nom: string, reste: Partial<FicheFusion> = {}): FicheFusion => ({
  id,
  nom,
  initiales: nom.slice(0, 2).toUpperCase(),
  organisation: false,
  email: null,
  telephone: null,
  tva: null,
  cree_le: "2026-03-14",
  url: `/contacto/contacts/${id}`,
  porte: [],
  poids: 0,
  ...reste,
});

export const groupes = (): Doublons => ({
  total: 1,
  groupes: [
    {
      cle: "groupe-5",
      type: "person",
      raisons: [
        { cle: "email", libelle: "même adresse" },
        { cle: "nom", libelle: "même nom" },
      ],
      proposee_id: 6,
      fiches: [
        fiche(5, "Alice EXEMPLE", { email: "alice@exemple.org" }),
        fiche(6, "Alice EXEMPLE", { email: "alice@exemple.org", telephone: "+32 470 00 00 01", porte: ["2 inscriptions"], poids: 2 }),
        fiche(7, "EXEMPLE Alice"),
      ],
    },
  ],
});

type Appel = { url: string; method: string; corps: unknown };

export function stub({
  grants = ["contacto"],
  fusion = 200,
  comparaison,
}: { grants?: string[]; fusion?: number; comparaison?: (p: URLSearchParams) => Comparaison | number } = {}) {
  const appels: Appel[] = [];
  let fusionne = false;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, corps: init?.body ? JSON.parse(String(init.body)) : null });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (!grants.includes("contacto") && url.includes("/my/contacts")) return ok({ error: { code: "insufficient_scope" } }, 403);
      if (url.includes("/my/contacts/fusion") && method === "POST") {
        if (fusion === 422) return ok({ error: { code: "merge_refused", message: "les deux contacts doivent être du même type" } }, 422);
        if (fusion !== 200) return ok({ error: { code: "unknown" } }, fusion);
        fusionne = true;
        const corps = JSON.parse(String(init!.body)) as { garder_id: number; absorber_ids: number[] };
        const n = corps.absorber_ids.length;
        return ok({
          message: n > 1 ? `${n} fiches fusionnées dans « Alice EXEMPLE ».` : "1 fiche fusionnée dans « Alice EXEMPLE »." ,
          absorbees: [],
          gardee: fiche(corps.garder_id, "Alice EXEMPLE", { porte: ["3 inscriptions"] }),
        });
      }
      if (url.includes("/my/contacts/doublons")) return ok({ contacts_doublons: fusionne ? { total: 0, groupes: [] } : groupes() });
      if (url.includes("/my/contacts/fusion") && comparaison) {
        const r = comparaison(new URL(url, "http://x").searchParams);
        return typeof r === "number" ? ok({ error: { code: "not_found" } }, r) : ok({ contacts_fusion: r });
      }
      return ok({});
    }),
  );
  return appels;
}

export function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

