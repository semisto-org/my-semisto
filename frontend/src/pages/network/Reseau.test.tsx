import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { HubDuReseau, Reseau } from "../../api/hubs";
import { repondreSommaireVide } from "../../test/sommaireVide";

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

const WALLONIE: HubDuReseau = {
  id: 1,
  name: "Semisto Wallonie",
  slug: "semisto-wallonie",
  default_locale: "fr",
  country: "BE",
  currency: "EUR",
  created_at: "2026-01-01T10:00:00Z",
  stats: { active_members: 1234, active_projects: 12, recordings_last_30d: 87, nova_tokens: 15000, storage_bytes: 5 * 1024 * 1024 },
};
const RESEAU: Reseau = { hubs: [WALLONIE], github: { configured: false, repo: "semisto-org/exemple" } };

type Appel = { url: string; method: string; body: unknown };
type Reponse = { status: number; json?: unknown };

function stub({
  liste = { status: 200, json: RESEAU } as Reponse,
  fiche = { status: 200, json: { hub: WALLONIE } } as Reponse,
  ecrire = undefined as Reponse | undefined,
} = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(me), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method && init.method !== "GET") {
        appels.push({ url, method: init.method, body: init.body ? JSON.parse(String(init.body)) : null });
        return Promise.resolve(new Response(JSON.stringify(ecrire?.json ?? {}), { status: ecrire?.status ?? 200 }));
      }
      const r = /\/hubs\/\d+$/.test(url) ? fiche : liste;
      return Promise.resolve(new Response(JSON.stringify(r.json ?? { error: { code: "boom" } }), { status: r.status }));
    }),
  );
  return appels;
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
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
  it("la table : un hub par ligne et ses agrégats, l'état GitHub, et les entrées du réseau", async () => {
    stub();
    renderPage("/network/hubs");
    await waitFor(() => expect(document.activeElement?.textContent).toBe("Réseau des hubs"));
    const ligne = screen.getByTestId("hub-row");
    expect(within(ligne).getByRole("link", { name: "Semisto Wallonie" }).getAttribute("href")).toBe("/network/hubs/1");
    expect(within(ligne).getByTestId("stat-active-members").textContent).toBe(new Intl.NumberFormat("fr-BE").format(1234));
    expect(within(ligne).getByTestId("stat-storage").textContent).toBe("5 Mo");
    expect(screen.getByTestId("github-state").textContent).toBe("GitHub : non configuré");
    expect(screen.getByTestId("github-repo").textContent).toBe("semisto-org/exemple");
    expect(screen.getByRole("link", { name: "Savoirs de Nova" }).getAttribute("href")).toBe("/network/nova_skills");
    expect(screen.getByRole("link", { name: "Prendre l'identité d'un utilisateur" }).getAttribute("href")).toBe("/network/impersonations");
    expect(screen.getByRole("link", { name: "Nouveau hub" }).getAttribute("href")).toBe("/network/hubs/new");
    // La table défile seule sur un téléphone : sa région se nomme et prend le focus clavier.
    expect(screen.getByRole("region", { name: "Hubs du réseau et leurs agrégats" }).getAttribute("tabindex")).toBe("0");
  });

  it("à qui n'est pas superadmin, la page le dit, sans « Réessayer »", async () => {
    stub({ liste: { status: 403, json: { error: { code: "forbidden" } } } });
    renderPage("/network/hubs");
    expect((await screen.findByTestId("reseau-refus")).textContent).toBe("Cette page est réservée aux superadmins.");
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
    expect(screen.queryByRole("link", { name: "Nouveau hub" })).toBeNull();
  });

  it("un échec de chargement garde « Réessayer » monté pendant le nouvel essai", async () => {
    stub({ liste: { status: 500 } });
    renderPage("/network/hubs");
    const reessayer = await screen.findByRole("button", { name: "Réessayer" });
    reessayer.focus();
    fireEvent.click(reessayer);
    expect(screen.getByTestId("reseau-echec").contains(document.activeElement)).toBe(true);
    await waitFor(() => expect(reessayer.getAttribute("aria-disabled")).toBeNull());
    expect(reessayer.isConnected).toBe(true);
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

    stub({ fiche: { status: 404, json: { error: { code: "not_found" } } } });
    renderPage("/network/hubs/99");
    expect((await screen.findByTestId("hub-absent")).textContent).toBe("Ce hub n'existe pas.");
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
  });
});

describe("Créer un hub", () => {
  it("nom et e-mail de l'admin exigés : les champs sont marqués et décrits, rien ne part", async () => {
    const appels = stub();
    renderPage("/network/hubs/new");
    const nom = await screen.findByLabelText(/^Nom \(/);
    fireEvent.click(screen.getByRole("button", { name: "Créer le hub" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte.textContent).toBe("Donne un nom au hub. Indique l'e-mail de l'admin initial.");
    expect(document.activeElement).toBe(nom);
    expect(nom.getAttribute("aria-invalid")).toBe("true");
    expect(nom.getAttribute("aria-describedby")).toBe(alerte.id);
    const email = screen.getByLabelText(/^E-mail de l'admin initial/);
    expect(email.getAttribute("aria-invalid")).toBe("true");
    expect(email.getAttribute("aria-describedby")).toContain(alerte.id);
    expect(appels).toHaveLength(0);
  });

  it("créer : le provisioning part, puis la fiche du hub l'annonce", async () => {
    const appels = stub({ ecrire: { status: 201, json: { hub: { ...WALLONIE, id: 9, name: "Semisto Occitanie" } } } });
    const router = renderPage("/network/hubs/new");
    fireEvent.change(await screen.findByLabelText(/^Nom \(/), { target: { value: "Semisto Occitanie" } });
    fireEvent.change(screen.getByLabelText("Pays"), { target: { value: "FR" } });
    fireEvent.change(screen.getByLabelText(/^E-mail de l'admin initial/), { target: { value: "admin@exemple.org" } });
    fireEvent.change(screen.getByLabelText("Nom de l'admin"), { target: { value: "Camille" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le hub" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/network/hubs/9"));
    expect(appels).toEqual([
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
    stub({ ecrire: { status: 422, json: { error: { code: "invalid", messages: ["Slug est déjà utilisé(e)"], fields: ["slug"] } } } });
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
