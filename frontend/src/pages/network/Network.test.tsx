import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { NetworkHub, Network } from "../../api/hubs";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "human",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants: [],
  },
};

const WALLONIE: NetworkHub = {
  id: 1,
  name: "Semisto Wallonie",
  slug: "semisto-wallonie",
  default_locale: "fr",
  country: "BE",
  currency: "EUR",
  created_at: "2026-01-01T10:00:00Z",
  stats: { active_members: 1234, active_projects: 12, recordings_last_30d: 87, nova_tokens: 15000, storage_bytes: 5 * 1024 * 1024 },
};
const NETWORK: Network = { hubs: [WALLONIE] };

type Call = { url: string; method: string; body: unknown };
type Answer = { status: number; json?: unknown };

function stub({
  list: list = { status: 200, json: NETWORK } as Answer,
  record_sheet: record = { status: 200, json: { hub: WALLONIE } } as Answer,
  write: write = undefined as Answer | undefined,
} = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(me), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET") {
        calls.push({ url, method: init.method, body: init.body ? JSON.parse(String(init.body)) : null });
        return Promise.resolve(new Response(JSON.stringify(write?.json ?? {}), { status: write?.status ?? 200 }));
      }
      const r = /\/hubs\/\d+$/.test(url) ? record : list;
      return Promise.resolve(new Response(JSON.stringify(r.json ?? { error: { code: "boom" } }), { status: r.status }));
    }),
  );
  return calls;
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Le réseau des hubs", () => {
  it("la table : un hub par ligne et ses agrégats, et les entrées du réseau", async () => {
    stub();
    renderPage("/network/hubs");
    await waitFor(() => expect(document.activeElement?.textContent).toBe("Réseau des hubs"));
    const row = screen.getByTestId("hub-row");
    expect(within(row).getByRole("link", { name: "Semisto Wallonie" }).getAttribute("href")).toBe("/network/hubs/1");
    expect(within(row).getByTestId("stat-active-members").textContent).toBe(new Intl.NumberFormat("fr-BE").format(1234));
    expect(within(row).getByTestId("stat-storage").textContent).toBe("5 Mo");
    expect(screen.getByRole("link", { name: "Savoirs de Nova" }).getAttribute("href")).toBe("/network/nova");
    expect(screen.getByRole("link", { name: "Prendre l'identité d'un utilisateur" }).getAttribute("href")).toBe("/network/impersonations");
    expect(screen.getByRole("link", { name: "Nouveau hub" }).getAttribute("href")).toBe("/network/hubs/new");
    // La table défile seule sur un téléphone : sa région se nomme et prend le focus clavier.
    expect(screen.getByRole("region", { name: "Hubs du réseau et leurs agrégats" }).getAttribute("tabindex")).toBe("0");
  });

  it("à qui n'est pas superadmin, la page le dit, sans « Réessayer »", async () => {
    stub({ list: { status: 403, json: { error: { code: "forbidden" } } } });
    renderPage("/network/hubs");
    expect((await screen.findByTestId("reseau-refus")).textContent).toBe("Cette page est réservée aux superadmins.");
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
    expect(screen.queryByRole("link", { name: "Nouveau hub" })).toBeNull();
  });

  it("un échec de chargement garde « Réessayer » monté pendant le nouvel essai", async () => {
    stub({ list: { status: 500 } });
    renderPage("/network/hubs");
    const retry = await screen.findByRole("button", { name: "Réessayer" });
    retry.focus();
    fireEvent.click(retry);
    expect(screen.getByTestId("reseau-echec").contains(document.activeElement)).toBe(true);
    await waitFor(() => expect(retry.getAttribute("aria-disabled")).toBeNull());
    expect(retry.isConnected).toBe(true);
  });

  it("la fiche d'un hub : identité, agrégats, fil d'Ariane ; un hub absent le dit", async () => {
    stub();
    renderPage("/network/hubs/1");
    await waitFor(() => expect(document.activeElement?.textContent).toBe("Semisto Wallonie"));
    expect(
      within(screen.getByRole("navigation", { name: "Fil d'Ariane" }))
        .getByRole("link", { name: "Réseau des hubs" })
        .getAttribute("href"),
    ).toBe("/network/hubs");
    expect(screen.getByText("BE")).toBeTruthy();
    expect(screen.getByTestId("stat-recordings-30d").textContent).toContain("87");
    expect(screen.getByTestId("hub-impersonate-link").getAttribute("href")).toBe("/network/impersonations");
    cleanup();
    vi.unstubAllGlobals();

    stub({ record_sheet: { status: 404, json: { error: { code: "not_found" } } } });
    renderPage("/network/hubs/99");
    expect((await screen.findByTestId("hub-absent")).textContent).toBe("Ce hub n'existe pas.");
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
  });
});

describe("Créer un hub", () => {
  it("nom et e-mail de l'admin exigés : les champs sont marqués et décrits, rien ne part", async () => {
    const calls = stub();
    renderPage("/network/hubs/new");
    const name = await screen.findByLabelText(/^Nom \(/);
    fireEvent.click(screen.getByRole("button", { name: "Créer le hub" }));
    const alert = await screen.findByRole("alert");
    expect(alert.textContent).toBe("Donne un nom au hub. Indique l'e-mail de l'admin initial.");
    expect(document.activeElement).toBe(name);
    expect(name.getAttribute("aria-invalid")).toBe("true");
    expect(name.getAttribute("aria-describedby")).toBe(alert.id);
    const email = screen.getByLabelText(/^E-mail de l'admin initial/);
    expect(email.getAttribute("aria-invalid")).toBe("true");
    expect(email.getAttribute("aria-describedby")).toContain(alert.id);
    expect(calls).toHaveLength(0);
  });

  it("créer : le provisioning part, puis la fiche du hub l'annonce", async () => {
    const calls = stub({ write: { status: 201, json: { hub: { ...WALLONIE, id: 9, name: "Semisto Occitanie" } } } });
    const router = renderPage("/network/hubs/new");
    fireEvent.change(await screen.findByLabelText(/^Nom \(/), { target: { value: "Semisto Occitanie" } });
    fireEvent.change(screen.getByLabelText("Pays"), { target: { value: "FR" } });
    fireEvent.change(screen.getByLabelText(/^E-mail de l'admin initial/), { target: { value: "admin@exemple.org" } });
    fireEvent.change(screen.getByLabelText("Nom de l'admin"), { target: { value: "Camille" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le hub" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/network/hubs/9"));
    expect(calls).toEqual([
      {
        url: expect.stringMatching(/\/api\/v1\/hubs$/),
        method: "POST",
        body: {
          hub: {
            name: "Semisto Occitanie",
            slug: "",
            default_locale: "fr",
            country: "FR",
            currency: "EUR",
            admin_email: "admin@exemple.org",
            admin_name: "Camille",
          },
        },
      },
    ]);
    await waitFor(() => expect(screen.getByTestId("hub-annonce").textContent).toBe("Hub « Semisto Occitanie » créé. L'admin initial a reçu son invitation."));
  });

  it("un 422 qui nomme un champ le marque et y met le focus", async () => {
    stub({ write: { status: 422, json: { error: { code: "invalid", messages: ["Slug est déjà utilisé(e)"], fields: ["slug"] } } } });
    renderPage("/network/hubs/new");
    fireEvent.change(await screen.findByLabelText(/^Nom \(/), { target: { value: "Semisto Wallonie" } });
    const slug = screen.getByLabelText("Identifiant (slug)");
    fireEvent.change(slug, { target: { value: "semisto-wallonie" } });
    fireEvent.change(screen.getByLabelText(/^E-mail de l'admin initial/), { target: { value: "admin@exemple.org" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le hub" }));
    expect((await screen.findByRole("alert")).textContent).toBe("Slug est déjà utilisé(e)");
    expect(document.activeElement).toBe(slug);
    expect(slug.getAttribute("aria-invalid")).toBe("true");
    expect(screen.getByLabelText(/^Nom \(/).getAttribute("aria-invalid")).toBeNull();
  });
});
