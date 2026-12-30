import { QueryClientProvider } from "@tanstack/react-query";
import { render } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { ApiTokensSettings, NovaSettings, SimpleSettings, Skill } from "../api/hubSettings";
import { answerEmptyTableOfContents } from "./emptyTableOfContents";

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

const frame = {
  hub: { id: 1, nom: "Semisto Wallonie" },
  navigation: [
    {
      cle: "hub",
      libelle: "Le hub",
      entrees: [
        { cle: "language", libelle: "Langue", url: "/app/hub/settings/language" },
        { cle: "finances", libelle: "Finances", url: "/app/hub/settings/finances" },
        { cle: "taxes", libelle: "Fiscalité", url: "/app/hub/settings/taxes" },
        { cle: "finance_categories", libelle: "Catégories comptables", url: "/app/administration/categories" },
      ],
    },
  ],
};

export const simpleSettings = (): SimpleSettings => ({
  ...frame,
  language: { current: "fr", choices: [{ key: "fr", label: "Français" }, { key: "en", label: "English" }] },
  finances: { safety_months: 3, hourly_rate: null },
  taxes: { vat_rates: "0, 6, 12, 21", mileage_rate: "0,45", mileage_ceiling: "0,4326", above_ceiling: true },
  google_calendar: { enabled: false, configured: false, missing: ["GOOGLE_CLIENT_ID"], account: "agenda@exemple.org" },
  welcome_screen: { enabled: false, address: null, waiting: [{ id: 7, name: "Tom Dupont" }, { id: 8, name: "Zoé Leroy" }] },
});

export const skill = (id: number, title: string, extra: Partial<Skill> = {}): Skill => ({
  id, title, usage: null, kind: "savoir", meeting_type: null, enabled: true, pending: false, proposed_by: null,
  proposed_on: "2026-11-02", updated_on: "2026-11-20", body_html: `<p>${title} : le détail</p>`, body_source_html: `<p>${title} : le détail</p>`, ...extra,
});

export const novaSettings = (): NovaSettings => ({
  ...frame,
  proposals: [skill(1, "Tarif des stages", { pending: true, enabled: false, proposed_by: "Tom Dupont" })],
  skills: [skill(2, "Horaires de la pépinière"), skill(3, "Ancien tarif", { enabled: false, body_html: "<p>Une vidéo.</p>", body_source_html: null })],
  templates: [],
  network_skills: [{ id: 9, title: "Semisto en bref", usage: null }],
  repos: [{ id: 4, url: "https://github.com/exemple/nova-skills", enabled: true, has_token: true }],
  network_repos: [],
  meeting_types: [{ id: 11, name: "Semisto Day" }],
  max_body: 20000,
});

export const apiTokens = (): ApiTokensSettings => ({
  ...frame,
  tokens: [
    { id: 21, name: "Agenda partagé", owner: "Tom Dupont", scopes: ["projecto"], created_on: "2026-10-01", last_used: "Jamais utilisé", revoked: false, expired: false },
    { id: 22, name: "Ancien outil", owner: "Zoé Leroy", scopes: ["projecto", "academio"], created_on: "2026-01-01", last_used: "Dernière utilisation : il y a 3 mois", revoked: true, expired: false },
  ],
  issue_url: "/account/api_tokens",
});

export type Call = { url: string; method: string; body?: unknown };

export function stub({ role = "admin", responses = {} as Record<string, [unknown, number]> } = {}) {
  const calls: Call[] = [];
  const state = { simple: simpleSettings(), nova: novaSettings(), apiTokens: apiTokens() };
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(role));
      const summary = answerEmptyTableOfContents(url);
      if (summary) return summary;
      const r = responses[`${method} ${url}`];
      if (r) return ok(r[0], r[1]);
      if (url === "/api/v1/my/hub/settings/simple") return ok({ hub_simple_settings: state.simple });
      if (url === "/api/v1/my/hub/settings/nova") return ok({ hub_nova_settings: state.nova });
      if (url === "/api/v1/my/hub/settings/api_tokens") return ok({ hub_api_tokens: state.apiTokens });
      // Les gestes de Nova changent ce que la relecture rend : une ligne validée,
      // refusée ou retirée disparaît de la page, comme sur le serveur.
      const n = state.nova;
      const approved = method === "PATCH" && url.match(/^\/api\/v1\/hub_settings\/nova_skills\/(\d+)\/approve$/);
      if (approved) {
        const s = n.proposals.find((x) => x.id === Number(approved[1]));
        n.proposals = n.proposals.filter((x) => x !== s);
        if (s) n.skills = [...n.skills, { ...s, pending: false, enabled: true }];
      }
      const deleted = method === "DELETE" && url.match(/^\/api\/v1\/hub_settings\/nova_skills\/(\d+)$/);
      if (deleted) {
        n.proposals = n.proposals.filter((x) => x.id !== Number(deleted[1]));
        n.skills = n.skills.filter((x) => x.id !== Number(deleted[1]));
      }
      const repo = method === "DELETE" && url.match(/^\/api\/v1\/hub_settings\/nova_skill_repos\/(\d+)$/);
      if (repo) n.repos = n.repos.filter((x) => x.id !== Number(repo[1]));
      return ok({});
    }),
  );
  return { calls, state };
}

export function renderPage(path: string) {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}
