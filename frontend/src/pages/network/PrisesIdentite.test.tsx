import { QueryClientProvider } from "@tanstack/react-query";
import {
  cleanup,
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PrisesIdentite } from "../../api/network";
import { repondreSommaireVide } from "../../test/sommaireVide";

const moi = (extra: Record<string, unknown> = {}) => ({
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
    espace_membre: false,
    superadmin: true,
    impersonation: null,
    ...extra,
  },
});

const VIDE: PrisesIdentite = {
  open: [],
  query: "",
  results: [],
  truncated: false,
  results_max: 50,
  portal_results: [],
  portal_truncated: false,
  journal: [],
};
const AVEC: PrisesIdentite = {
  ...VIDE,
  open: [
    {
      id: 7,
      superadmin: { id: 1, name: "Léa" },
      target: { id: 2, name: "Noé" },
      hub: { id: 1, name: "Semisto Wallonie" },
      started_at: "2026-12-01T09:00:00Z",
      stale: true,
    },
  ],
  journal: [
    {
      id: 6,
      superadmin: { id: 1, name: "Léa" },
      target: { id: 3, name: "Camille" },
      hub: { id: 1, name: "Semisto Wallonie" },
      started_at: "2026-11-30T09:00:00Z",
      ended_at: "2026-11-30T09:20:00Z",
      target_role: "member",
      target_role_label: "Membre",
    },
  ],
};
const CAMILLE = {
  user_id: 3,
  name: "Camille Delvaux",
  display_name: "Camille",
  email: "camille@exemple.org",
  hub: { id: 1, name: "Semisto Wallonie" },
  role: "member",
  role_label: "Membre",
};

const NOAH = {
  member_id: 42,
  name: "Noah Lambert",
  email: "noah@exemple.org",
  hubs: [{ id: 1, name: "Semisto Wallonie" }],
  role_label: "Espace Membre",
};

type Appel = { url: string; method: string; body: unknown };

function stub({
  me = moi(),
  liste = (q: string) => ({
    status: 200,
    json: {
      impersonations: q ? { ...VIDE, query: q, results: [CAMILLE] } : VIDE,
    } as unknown,
  }),
  ecrire = {
    status: 201,
    json: {
      redirect: "/",
      message: "Tu agis maintenant en tant que Camille.",
    } as unknown,
  },
}: {
  me?: unknown;
  liste?: (q: string) => { status: number; json: unknown };
  ecrire?: { status: number; json: unknown };
} = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (url.endsWith("/me"))
        return Promise.resolve(
          new Response(JSON.stringify(typeof me === "function" ? me() : me), {
            status: 200,
          }),
        );
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method && init.method !== "GET") {
        appels.push({
          url,
          method: init.method,
          body: init.body ? JSON.parse(String(init.body)) : null,
        });
        return Promise.resolve(
          new Response(JSON.stringify(ecrire.json), { status: ecrire.status }),
        );
      }
      const q = new URL(url, "http://x").searchParams.get("q") ?? "";
      const r = liste(q);
      return Promise.resolve(
        new Response(JSON.stringify(r.json), { status: r.status }),
      );
    }),
  );
  const assign = vi.fn();
  vi.stubGlobal("location", { ...window.location, assign });
  return { appels, assign };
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

describe("Prendre l'identité d'un utilisateur", () => {
  it("les sessions en cours (une oubliée est signalée) et le journal, avec le rôle de la cible", async () => {
    stub({ liste: () => ({ status: 200, json: { impersonations: AVEC } }) });
    renderPage("/network/impersonations");
    await waitFor(() =>
      expect(document.activeElement?.textContent).toBe(
        "Prendre l'identité d'un utilisateur",
      ),
    );
    const ouverte = screen.getByTestId("prise-identite-ouverte");
    expect(ouverte.textContent).toContain("Léa en tant que Noé");
    expect(
      within(ouverte).getByTestId("prise-identite-oubliee").textContent,
    ).toBe("Ouverte depuis plus de 24 h");
    expect(screen.getByTestId("prise-identite-passee").textContent).toContain(
      "Camille · Semisto Wallonie · Membre",
    );
  });

  it("chercher, puis « Entrer » : le serveur bascule la session et l'écran recharge son adresse", async () => {
    const { appels, assign } = stub();
    const router = renderPage("/network/impersonations");
    const champ = await screen.findByLabelText("Nom, prénom ou e-mail");
    fireEvent.change(champ, { target: { value: "delv" } });
    fireEvent.click(screen.getByRole("button", { name: "Chercher" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=delv"));
    const ligne = await screen.findByTestId("prise-identite-candidat");
    expect(ligne.textContent).toContain("Camille Delvaux");
    expect(ligne.textContent).toContain("camille@exemple.org");
    expect(within(ligne).getByTestId("prise-identite-hub").textContent).toBe(
      "Semisto Wallonie",
    );
    expect(within(ligne).getByTestId("prise-identite-role").textContent).toBe(
      "Membre",
    );
    await waitFor(() =>
      expect(screen.getByTestId("prises-identite-annonce").textContent).toBe(
        "1 personne trouvée.",
      ),
    );
    // La même recherche une seconde fois redit le compte (la région est vidée, puis remplie).
    fireEvent.click(screen.getByRole("button", { name: "Chercher" }));
    await waitFor(() =>
      expect(screen.getByTestId("prises-identite-annonce").textContent).toBe(
        "",
      ),
    );
    await waitFor(() =>
      expect(screen.getByTestId("prises-identite-annonce").textContent).toBe(
        "1 personne trouvée.",
      ),
    );

    fireEvent.click(
      within(ligne).getByRole("button", {
        name: "Entrer en tant que Camille, dans Semisto Wallonie",
      }),
    );
    await waitFor(() => expect(assign).toHaveBeenCalledWith("/"));
    expect(appels).toEqual([
      {
        url: expect.stringMatching(/\/network\/impersonations$/),
        method: "POST",
        body: { user_id: 3, hub_id: 1 },
      },
    ]);
  });

  it("un refus du serveur se dit près des résultats, et le focus revient au bouton", async () => {
    const { assign } = stub({
      ecrire: {
        status: 422,
        json: {
          error: {
            code: "not_member",
            message: "Cette personne n'a pas d'adhésion dans ce hub.",
          },
        },
      },
    });
    renderPage("/network/impersonations?q=delv");
    const ligne = await screen.findByTestId("prise-identite-candidat");
    const entrer = within(ligne).getByRole("button", {
      name: /^Entrer en tant que Camille/,
    });
    fireEvent.click(entrer);
    expect((await screen.findByRole("alert")).textContent).toBe(
      "Cette personne n'a pas d'adhésion dans ce hub.",
    );
    expect(document.activeElement).toBe(entrer);
    expect(entrer.textContent).toBe("Entrer");
    expect(assign).not.toHaveBeenCalled();
  });

  it("un membre non actif (juste l'Espace Membre) est trouvé, et « Ouvrir son Espace Membre » suit l'adresse du portail", async () => {
    const { appels, assign } = stub({
      liste: (q) => ({
        status: 200,
        json: {
          impersonations: {
            ...VIDE,
            query: q,
            results: [CAMILLE],
            portal_results: [NOAH],
          },
        },
      }),
      ecrire: {
        status: 201,
        json: { redirect: "http://www.example.com/my/auth/verify?token=abc" },
      },
    });
    renderPage("/network/impersonations?q=a");
    const bloc = await screen.findByTestId("prises-identite-espace-membre");
    expect(
      within(bloc).getByRole("heading", { name: "Membres non actifs" }),
    ).toBeTruthy();
    const ligne = within(bloc).getByTestId("prise-identite-membre");
    expect(ligne.textContent).toContain("Noah Lambert");
    expect(ligne.textContent).toContain("noah@exemple.org");
    expect(
      within(ligne).getByTestId("prise-identite-membre-hubs").textContent,
    ).toBe("Semisto Wallonie");
    expect(
      within(ligne).getByTestId("prise-identite-membre-role").textContent,
    ).toBe("Espace Membre");

    fireEvent.click(
      within(ligne).getByRole("button", {
        name: "Ouvrir l'Espace Membre de Noah Lambert",
      }),
    );
    await waitFor(() =>
      expect(assign).toHaveBeenCalledWith(
        "http://www.example.com/my/auth/verify?token=abc",
      ),
    );
    expect(appels).toEqual([
      {
        url: expect.stringMatching(/\/network\/impersonations\/member_portal$/),
        method: "POST",
        body: { member_id: 42 },
      },
    ]);
  });

  it("seuls des membres non actifs : pas de « aucune personne », la liste de l'Espace Membre suffit", async () => {
    stub({
      liste: (q) => ({
        status: 200,
        json: { impersonations: { ...VIDE, query: q, portal_results: [NOAH] } },
      }),
    });
    renderPage("/network/impersonations?q=noah");
    expect(await screen.findByTestId("prise-identite-membre")).toBeTruthy();
    expect(screen.queryByTestId("prises-identite-aucun")).toBeNull();
    expect(screen.queryByTestId("prise-identite-candidat")).toBeNull();
  });

  it("une recherche sans résultat le dit ; une recherche qui déborde aussi", async () => {
    stub({
      liste: (q) => ({
        status: 200,
        json: { impersonations: { ...VIDE, query: q } },
      }),
    });
    renderPage("/network/impersonations?q=zzz");
    expect(
      (await screen.findByTestId("prises-identite-aucun")).textContent,
    ).toBe("Aucune personne ne correspond à cette recherche.");
    cleanup();
    vi.unstubAllGlobals();

    stub({
      liste: (q) => ({
        status: 200,
        json: {
          impersonations: {
            ...VIDE,
            query: q,
            results: [CAMILLE],
            truncated: true,
          },
        },
      }),
    });
    renderPage("/network/impersonations?q=a");
    expect(
      (await screen.findByTestId("prises-identite-tronque")).textContent,
    ).toBe("Plus de 50 personnes correspondent : affine la recherche.");
  });

  it("à qui n'est pas superadmin, la page le dit, sans « Réessayer », et la rail ne la propose pas", async () => {
    stub({
      me: moi({ superadmin: false }),
      liste: () => ({ status: 403, json: { error: { code: "forbidden" } } }),
    });
    renderPage("/network/impersonations");
    expect(
      (await screen.findByTestId("prises-identite-refus")).textContent,
    ).toBe("Cette page est réservée aux superadmins.");
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
    expect(
      screen.queryByRole("link", { name: "Prendre l'identité" }),
    ).toBeNull();
  });

  it("le message laissé par le serveur (« Tu as repris ton identité… ») s'affiche une fois à l'arrivée", async () => {
    stub();
    const meta = document.createElement("meta");
    meta.name = "flash-notice";
    meta.content =
      "Tu as repris ton identité (fin de la prise d'identité de Camille).";
    document.head.appendChild(meta);
    renderPage("/network/impersonations");
    await waitFor(() =>
      expect(screen.getByTestId("message-navigation").textContent).toBe(
        "Tu as repris ton identité (fin de la prise d'identité de Camille).",
      ),
    );
    expect(document.querySelector('meta[name="flash-notice"]')).toBeNull();
  });

  it("un refus laissé par le serveur (flash-alert) s'affiche en danger, annoncé en alerte, et la balise est retirée", async () => {
    stub();
    const meta = document.createElement("meta");
    meta.name = "flash-alert";
    meta.content =
      "Le mandat n'a pas pu être enregistré : le nom est obligatoire.";
    document.head.appendChild(meta);
    renderPage("/network/impersonations");
    await waitFor(() =>
      expect(screen.getByTestId("message-navigation").textContent).toBe(
        "Le mandat n'a pas pu être enregistré : le nom est obligatoire.",
      ),
    );
    const zone = screen.getByTestId("message-navigation");
    expect(zone.getAttribute("role")).toBe("alert");
    expect(zone.className).toContain("text-ton-erreur");
    expect(document.querySelector('meta[name="flash-alert"]')).toBeNull();
  });

  it("un superadmin ne trouve plus l'entrée dans la rail", async () => {
    stub();
    renderPage("/");
    await waitFor(() =>
      expect(
        screen.getAllByRole("navigation", { name: "Navigation principale" })
          .length,
      ).toBeGreaterThan(0),
    );
    expect(
      screen.queryByRole("link", { name: "Prendre l'identité" }),
    ).toBeNull();
  });
});

describe("Le bandeau de prise d'identité", () => {
  it("dit pour qui l'on agit sur chaque écran ; « Quitter » rend la session et recharge", async () => {
    const { appels, assign } = stub({
      me: moi({
        superadmin: false,
        impersonation: {
          target_name: "Camille",
          hub_name: "Semisto Wallonie",
          collapsed: false,
        },
      }),
      ecrire: {
        status: 200,
        json: { redirect: "/app/network/impersonations", message: "Fin." },
      },
    });
    renderPage("/nulle-part");
    const bandeau = await screen.findByTestId("prise-identite-bandeau");
    expect(
      screen.getByRole("complementary", { name: "Prise d'identité" }),
    ).toBe(bandeau);
    expect(within(bandeau).getByRole("status").textContent).toBe(
      "Tu agis en tant que Camille · Semisto Wallonie",
    );
    fireEvent.click(within(bandeau).getByRole("button", { name: "Quitter" }));
    await waitFor(() =>
      expect(assign).toHaveBeenCalledWith("/app/network/impersonations"),
    );
    expect(appels).toEqual([
      {
        url: expect.stringMatching(/\/api\/v1\/impersonation$/),
        method: "DELETE",
        body: null,
      },
    ]);
  });

  it("« Réduire » le replie en languette (l'état vient du serveur) et le focus la suit", async () => {
    let replie = false;
    const { appels } = stub({
      me: () =>
        moi({
          superadmin: false,
          impersonation: {
            target_name: "Camille",
            hub_name: "Semisto Wallonie",
            collapsed: replie,
          },
        }),
      ecrire: { status: 200, json: { collapsed: true } },
    });
    renderPage("/nulle-part");
    const bandeau = await screen.findByTestId("prise-identite-bandeau");
    replie = true;
    fireEvent.click(within(bandeau).getByRole("button", { name: "Réduire" }));
    const languette = await screen.findByTestId("prise-identite-languette");
    expect(languette).toHaveAccessibleName(
      "Rouvrir le bandeau de prise d'identité : tu agis en tant que Camille",
    );
    await waitFor(() => expect(document.activeElement).toBe(languette));
    expect(languette.closest("aside")).toHaveAccessibleName("Prise d'identité");
    expect(
      appels.map((a) => [a.method, a.url.replace(/.*\/api\/v1/, "")]),
    ).toEqual([["PATCH", "/impersonation/banner"]]);
  });
});
