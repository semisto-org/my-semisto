import { QueryClientProvider } from "@tanstack/react-query";
import { render } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Comparison, Duplicates, MergeRecord } from "../api/contactsMerge";
import { answerEmptyTableOfContents } from "./emptyTableOfContents";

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

export const record = (id: number, name: string, remainder: Partial<MergeRecord> = {}): MergeRecord => ({
  id,
  nom: name,
  initiales: name.slice(0, 2).toUpperCase(),
  organisation: false,
  email: null,
  telephone: null,
  tva: null,
  cree_le: "2026-03-14",
  url: `/contacto/contacts/${id}`,
  porte: [],
  poids: 0,
  ...remainder,
});

export const groups = (): Duplicates => ({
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
        record(5, "Alice EXEMPLE", { email: "alice@exemple.org" }),
        record(6, "Alice EXEMPLE", { email: "alice@exemple.org", telephone: "+32 470 00 00 01", porte: ["2 inscriptions"], poids: 2 }),
        record(7, "EXEMPLE Alice"),
      ],
    },
  ],
});

type Call = { url: string; method: string; corps: unknown };

export function stub({
  grants = ["contacto"],
  fusion: merge = 200,
  comparison,
}: { grants?: string[]; fusion?: number; comparison?: (p: URLSearchParams) => Comparison | number } = {}) {
  const calls: Call[] = [];
  let merged = false;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, corps: init?.body ? JSON.parse(String(init.body)) : null });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (!grants.includes("contacto") && url.includes("/my/contacts")) return ok({ error: { code: "insufficient_scope" } }, 403);
      if (url.includes("/my/contacts/merge") && method === "POST") {
        if (merge === 422) return ok({ error: { code: "merge_refused", message: "les deux contacts doivent être du même type" } }, 422);
        if (merge !== 200) return ok({ error: { code: "unknown" } }, merge);
        merged = true;
        const body = JSON.parse(String(init!.body)) as { garder_id: number; absorber_ids: number[] };
        const n = body.absorber_ids.length;
        return ok({
          message: n > 1 ? `${n} fiches fusionnées dans « Alice EXEMPLE ».` : "1 fiche fusionnée dans « Alice EXEMPLE »." ,
          absorbees: [],
          gardee: record(body.garder_id, "Alice EXEMPLE", { porte: ["3 inscriptions"] }),
        });
      }
      if (url.includes("/my/contacts/duplicates")) return ok({ contacts_doublons: merged ? { total: 0, groupes: [] } : groups() });
      if (url.includes("/my/contacts/merge") && comparison) {
        const r = comparison(new URL(url, "http://x").searchParams);
        return typeof r === "number" ? ok({ error: { code: "not_found" } }, r) : ok({ contacts_fusion: r });
      }
      return ok({});
    }),
  );
  return calls;
}

export function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

