import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MesProjets, Projet } from "../../api/myProjects";
import type { FileALire } from "../../api/readingQueue";
import { remplacerConsommateur, type Rappels } from "../../lib/cable";

// L'accueil des projets (`/projets`) porte ce que la v1 montrait sur `projects#index` : « À lire » (les
// conversations et les salons qui attendent, mis à jour par le signal « colonne » de la Messagerie),
// « Récemment visités », les trois liens rapides de l'en-tête et la goutte de teinte.

const TEINTES = [
  { cle: "mousse", nom: "Mousse", couleur: "#eef4ec" },
  { cle: "lin", nom: "Lin", couleur: "#f9f5ea" },
];

const ME = (extra: Record<string, unknown> = {}) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [], teinte: null, teinte_couleur: null, teintes: TEINTES, ...extra,
  },
});

const projet = (id: number, name: string): Projet => ({
  id, name, hub_id: 1, folder_id: null, kind: "Standard", kind_key: "circle", featured: false, ouvert: false, pole: null, resume: null,
  archived: false, hq: false, member: true, starred: false, read_only: false, membres: [], membres_total: 0,
  derniere_activite: new Date().toISOString(), nouveau: false,
});

const MIENS: MesProjets = {
  vue: "miens",
  hubs: [{ id: 1, name: "Semisto Wallonie" }],
  types: [{ key: "circle", label: "Standard" }],
  dossiers: [],
  accueil: {
    qg: [], mis_en_avant: [], actifs: [], modeles: [],
    recents: [{ id: 2, name: "Forêt comestible d'Erpent", hub_id: 1 }, { id: 1, name: "Verger des Sources", hub_id: 1 }],
  },
  projets: [projet(1, "Verger des Sources"), projet(2, "Forêt comestible d'Erpent")],
};

const FILE: FileALire = {
  hub: { id: 1, name: "Semisto Wallonie" },
  total: 3,
  conversations: [
    { id: 12, nom: "Les jardiniers", groupe: true, participants: [{ id: 2, name: "Julie Dupont" }], couverture: null, non_lus: 2, auteur: "Julie Dupont", extrait: "Tu as vu le devis ?", at: new Date(Date.now() - 3 * 60_000).toISOString() },
  ],
  conversations_autres: 2,
  salons: [
    { id: 55, projet: { id: 1, name: "Verger des Sources" }, non_lus: 4, auteur: "Tom Lambert", extrait: null, at: new Date(Date.now() - 3600_000).toISOString() },
  ],
  salons_autres: 1,
};

type Appel = { url: string; method: string; hub: string | null; body?: Record<string, unknown> };

function stub(file: FileALire | null = FILE, me = ME()) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      appels.push({ url, method: init.method ?? "GET", hub: headers["X-Hub-Id"] ?? null, body: init.body ? JSON.parse(String(init.body)) : undefined });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(me), { status: 200 }));
      if (url.endsWith("/my/folders")) return Promise.resolve(new Response(JSON.stringify({ my_folders: { dossiers: [] } }), { status: 200 }));
      if (url.endsWith("/my/reading-queue")) return Promise.resolve(new Response(JSON.stringify({ reading_queue: file }), { status: 200 }));
      if (url.endsWith("/account/background_tint")) return Promise.resolve(new Response(JSON.stringify({ account: {} }), { status: 200 }));
      if (url.includes("/my/messaging")) return Promise.resolve(new Response("{}", { status: 404 }));
      return Promise.resolve(new Response(JSON.stringify({ my_projects: MIENS }), { status: 200 }));
    }),
  );
  return appels;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/projets"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

describe("Projets : À lire, récents, raccourcis, teinte", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    document.body.style.backgroundColor = "";
    remplacerConsommateur({ abonner: () => ({ fermer: () => {} }) });
  });

  it("« À lire » : les conversations puis les salons qui attendent, dans la Messagerie du hub, avec leurs non-lus", async () => {
    const appels = stub();
    renderPage();
    const bloc = await screen.findByTestId("home-a-lire");
    expect(within(bloc).getByRole("heading", { name: /À lire/ })).toHaveTextContent("(3)");
    expect(appels.some((a) => a.url.endsWith("/my/reading-queue") && a.hub === "1")).toBe(true);

    const ping = within(bloc).getByTestId("a-lire-ping");
    expect(ping).toHaveAttribute("href", "/messagerie/direct/12?hub=1");
    expect(within(ping).getByText("Les jardiniers")).toBeInTheDocument();
    expect(within(ping).getByText(/Tu as vu le devis \?/)).toBeInTheDocument();
    expect(within(ping).getByText("il y a 3 min")).toBeInTheDocument();
    expect(within(ping).getByTestId("a-lire-ping-ball")).toHaveTextContent("2");
    expect(within(ping).getByText("(2 nouveaux messages)", { exact: false })).toBeInTheDocument();

    const salon = within(bloc).getByTestId("a-lire-campfire");
    expect(salon).toHaveAttribute("href", "/messagerie/canal/55?hub=1");
    expect(within(salon).getByText("Verger des Sources")).toBeInTheDocument();
    expect(within(salon).getByTestId("a-lire-campfire-count")).toHaveTextContent("4 nouveaux");
    // Une ligne sans texte (un fichier) le dit, sans rien montrer de la pièce.
    expect(within(salon).getByText(/a partagé un fichier/)).toBeInTheDocument();

    expect(within(bloc).getByTestId("a-lire-pings-autres")).toHaveTextContent("et 2 autres conversations");
    expect(within(bloc).getByTestId("a-lire-pings-autres")).toHaveAttribute("href", "/messagerie?hub=1");
    expect(within(bloc).getByTestId("a-lire-salons-autres")).toHaveTextContent("et 1 autre salon");
    // Les conversations d'abord, les salons ensuite (l'ordre de la v1).
    const liens = within(bloc).getAllByRole("link").map((l) => l.getAttribute("href"));
    expect(liens.indexOf("/messagerie/direct/12?hub=1")).toBeLessThan(liens.indexOf("/messagerie/canal/55?hub=1"));
  });

  it("rien à lire : la section n'existe pas", async () => {
    stub({ hub: { id: 1, name: "Semisto Wallonie" }, total: 0, conversations: [], conversations_autres: 0, salons: [], salons_autres: 0 });
    renderPage();
    await screen.findByRole("heading", { level: 1, name: "Projets" });
    await screen.findByTestId("home-recents");
    expect(screen.queryByTestId("home-a-lire")).not.toBeInTheDocument();
    expect(screen.queryByRole("heading", { name: /À lire/ })).not.toBeInTheDocument();
  });

  it("en direct : le signal « colonne » de la Messagerie relit la file ; sans websocket, elle se relit seule", async () => {
    let rappels: Rappels | null = null;
    let identifiant: Record<string, unknown> | null = null;
    remplacerConsommateur({
      abonner: (id, r) => {
        if (id.channel === "MessagerieChannel") {
          identifiant = id;
          rappels = r;
        }
        return { fermer: () => {} };
      },
    });
    const appels = stub();
    renderPage();
    await screen.findByTestId("home-a-lire");
    expect(identifiant).toEqual({ channel: "MessagerieChannel", hub_id: 1 });
    const lectures = () => appels.filter((a) => a.url.endsWith("/my/reading-queue")).length;
    const avant = lectures();

    // Un signal d'écriture ne relit rien ; « colonne » (le non-lu a changé) relit.
    act(() => rappels!.recu({ type: "ecrit", lieu: "direct", id: 12, qui: { id: 2, name: "Julie" } }));
    expect(lectures()).toBe(avant);
    act(() => rappels!.recu({ type: "colonne" }));
    await waitFor(() => expect(lectures()).toBe(avant + 1));
  });

  it("« Récemment visités » : des raccourcis vers les projets ouverts, et les trois liens rapides de l'en-tête", async () => {
    stub();
    renderPage();
    const recents = await screen.findByTestId("home-recents");
    expect(within(recents).getAllByRole("link").map((l) => [l.textContent, l.getAttribute("href")])).toEqual([
      ["Forêt comestible d'Erpent", "/projets/2"],
      ["Verger des Sources", "/projets/1"],
    ]);
    const nav = screen.getByRole("navigation", { name: "Raccourcis" });
    expect(within(nav).getByRole("link", { name: "Activité" })).toHaveAttribute("href", "/activity");
    expect(within(nav).getByRole("link", { name: "Calendrier" })).toHaveAttribute("href", "/calendar");
    expect(within(nav).getByRole("link", { name: "Tous les projets" })).toHaveAttribute("href", "/projets?vue=tous");
  });

  it("la goutte de teinte : la palette fermée, un choix enregistré (PATCH), le retour au défaut, Échap rend le focus", async () => {
    const appels = stub();
    renderPage();
    const goutte = await screen.findByRole("button", { name: "Teinte de fond" });
    expect(goutte).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(goutte);
    expect(goutte).toHaveAttribute("aria-expanded", "true");
    const panneau = screen.getByRole("group", { name: "Teinte de fond" });
    expect(within(panneau).getAllByRole("button").map((b) => b.getAttribute("aria-label") ?? b.textContent)).toEqual(["Mousse", "Lin", "Teinte par défaut"]);

    fireEvent.click(within(panneau).getByRole("button", { name: "Mousse" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/account/background_tint") && a.method === "PATCH" && a.body?.background_tint === "mousse")).toBe(true));
    await waitFor(() => expect(screen.getByRole("status")).toHaveTextContent("Teinte de fond : Mousse."));

    fireEvent.click(within(panneau).getByRole("button", { name: "Teinte par défaut" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/account/background_tint") && a.body?.background_tint === "")).toBe(true));

    fireEvent.keyDown(document, { key: "Escape" });
    await waitFor(() => expect(screen.queryByRole("group", { name: "Teinte de fond" })).not.toBeInTheDocument());
    expect(goutte).toHaveFocus();
  });

  it("la teinte choisie colore le fond de la page", async () => {
    stub(FILE, ME({ teinte: "mousse", teinte_couleur: "#eef4ec" }));
    renderPage();
    await screen.findByRole("heading", { level: 1, name: "Projets" });
    await waitFor(() => expect(document.body.style.backgroundColor).toBe("rgb(238, 244, 236)"));
  });
});
