import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// « Fusionner des personnes » du HUB (v1 /adminland/people_merges/new) : les
// humains de CE hub, un compte d'un autre hub réservé aux superadmins, les deux
// comptes de la page v1 repris dans l'adresse. Personnes fictives.

const me = (superadmin: boolean) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "human",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants: [], espace_membre: false, superadmin, impersonation: null,
  },
});

const hub = { id: 1, name: "Semisto Wallonie" };
const CAMILLE = { id: 10, name: "Camille Gagnante", display_name: "Camille", email: "gagnante@exemple.org", hubs: [hub], out_of_reach: false };
const DUPLICATE = { id: 11, name: "Camille Doublon", display_name: "Camille D.", email: "doublon@exemple.org", hubs: [hub], out_of_reach: false };
const ELSEWHERE = { id: 12, name: "Camille Voyageuse", display_name: "Camille V.", email: "voyageuse@exemple.org", hubs: [hub], out_of_reach: true };
const RECAP = {
  preview: { recordings: 3, events: 1, comments: 0, boosts: 2, subscriptions: 1, assignments: 4, timesheet_hours: 1.5, enrollments: 1, double_paid_hubs: [] },
  survivor: CAMILLE,
  absorbed: { ...DUPLICATE, alias_email: "doublon@exemple.org" },
};

type Call = { url: string; method: string; body: Record<string, unknown> | null };

function stub({ superadmin = false, refuserAilleurs: refuseElsewhere = false } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const json = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return json(me(superadmin));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const method = init?.method ?? "GET";
      const body = init?.body ? (JSON.parse(String(init.body)) as Record<string, unknown>) : null;
      calls.push({ url, method, body });
      if (method === "POST") {
        if (refuseElsewhere)
          return json({ error: { code: "needs_superadmin", message: "Camille V. appartient aussi à un autre hub : seul un superadmin peut la faire." } }, 403);
        if (body?.dry_run) return json(RECAP);
        return json({ merged: true, message: "Comptes fusionnés : Camille porte maintenant tout l'historique de Camille D." });
      }
      const u = new URL(url, "http://x");
      const ids = u.searchParams.get("ids");
      const q = u.searchParams.get("q") ?? "";
      const results = ids
        ? [CAMILLE, DUPLICATE].filter((p) => ids.split(",").includes(String(p.id)))
        : q.includes("gagn") ? [CAMILLE] : q.includes("doublon") ? [DUPLICATE] : q.includes("voyage") ? [ELSEWHERE] : [];
      return json({ people_merges: { query: q, results, truncated: false, results_max: 50 } });
    }),
  );
  return calls;
}

function renderPage(entry = "/hub/settings/people-merges") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

async function choose(testId: string, reason: string, name: string) {
  const block = await screen.findByTestId(testId);
  fireEvent.change(within(block).getByLabelText("Nom, prénom ou e-mail"), { target: { value: reason } });
  fireEvent.click(within(block).getByRole("button", { name: "Chercher" }));
  fireEvent.click(await within(block).findByRole("button", { name: `Choisir ${name}` }));
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Fusionner des personnes du hub", () => {
  it("cherche DANS le hub (adresse d'Adminland), récapitule puis fusionne après confirmation", async () => {
    const calls = stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Fusionner des personnes" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Adminland" })).toHaveAttribute("href", "/hub/settings/adminland");

    await choose("fusion-gardee", "gagn", "Camille Gagnante");
    await choose("fusion-absorbee", "doublon", "Camille Doublon");
    expect(await screen.findByTestId("fusion-recap")).toBeInTheDocument();
    // Le shell lit d'autres choses (notifications, messagerie) : seule la recherche de personnes compte ici.
    const searches = calls.filter((a) => a.method === "GET" && a.url.includes("people_merges"));
    expect(searches.length).toBeGreaterThan(0);
    expect(searches.every((a) => a.url.startsWith("/api/v1/adminland/people_merges?q="))).toBe(true);
    expect(calls.find((a) => a.method === "POST")).toMatchObject({ url: "/api/v1/adminland/people_merges", body: { survivor_id: 10, absorbed_id: 11, dry_run: true } });

    fireEvent.click(screen.getByTestId("fusion-demander"));
    fireEvent.click(await screen.findByTestId("fusion-valider"));
    expect(await screen.findByTestId("fusion-faite")).toHaveTextContent("Comptes fusionnés");
    expect(calls.filter((a) => a.method === "POST").at(-1)?.body).toEqual({ survivor_id: 10, absorbed_id: 11, confirmed: true });
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Fusionner des personnes" })).toHaveFocus());
  });

  it("reprend les deux comptes de la page v1 (survivor_id, absorbed_id) et montre tout de suite le récapitulatif", async () => {
    const calls = stub();
    renderPage("/hub/settings/people-merges?survivor_id=10&absorbed_id=11");
    expect(await screen.findByTestId("fusion-recap")).toBeInTheDocument();
    expect(screen.getByTestId("fusion-gardee-choisie")).toHaveTextContent("Camille Gagnante");
    expect(screen.getByTestId("fusion-absorbee-choisie")).toHaveTextContent("Camille Doublon");
    expect(calls.find((a) => a.url.includes("ids="))?.url).toBe("/api/v1/adminland/people_merges?ids=10,11");
    // Rien n'est fusionné tant qu'on n'a pas confirmé.
    expect(calls.filter((a) => a.method === "POST").every((a) => a.body?.dry_run === true)).toBe(true);
  });

  it("un compte d'un autre hub est signalé, et le refus du serveur se dit sans fermer la page", async () => {
    stub({ refuserAilleurs: true });
    renderPage();
    await choose("fusion-gardee", "gagn", "Camille Gagnante");
    const block = await screen.findByTestId("fusion-absorbee");
    fireEvent.change(within(block).getByLabelText("Nom, prénom ou e-mail"), { target: { value: "voyage" } });
    fireEvent.click(within(block).getByRole("button", { name: "Chercher" }));
    expect(await within(block).findByText(/et un autre hub : seul un superadmin la fusionne/)).toBeInTheDocument();
    fireEvent.click(within(block).getByRole("button", { name: "Choisir Camille Voyageuse" }));
    expect(await screen.findByTestId("fusion-apercu-erreur")).toHaveTextContent("seul un superadmin peut la faire");
    expect(screen.queryByTestId("fusion-refus")).toBeNull();
    expect(screen.queryByTestId("fusion-recap")).toBeNull();
  });
});
