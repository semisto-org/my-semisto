import { QueryClientProvider } from "@tanstack/react-query";
import { act, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "./App";
import { estEcranMembre } from "./ShellMembre";
import { estSessionMembreSeule } from "../api/me";

// Une session du portail (« membre seulement ») : la barre n'a que l'espace
// membre. Personnes fictives.
const MEMBRE = {
  me: {
    id: 7, session_kind: "member_only", name: "Camille Portail", first_name: "Camille", last_name: "Portail",
    email: "camille.portail@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [], grants: [], espace_membre: true, espace_formateur: true, espace_experience: false,
    superadmin: false, apercu_rapports: false, impersonation: null,
  },
};
const EQUIPE = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: ["academio", "administratio"], espace_membre: true, active_member: true,
  },
};

const MENUS_D_EQUIPE = ["Projets", "Messagerie", "Agenda", "Mes tâches", "Academy", "Administratif", "Finances", "Contacts", "Recherche", "Mon compte", "Plus", "Outils d'équipe", "Pour toi"];

// The portal bar reads the Semos wallet for the avatar: answered at once, so no test waits on it.
const WALLET = { my_semos: { etat: "portefeuille", aujourdhui: "2026-11-04", portefeuille: { balance_cents: 1200 }, activation: null } };

function repondre(me: unknown, appels: string[] = []) {
  return vi.fn().mockImplementation((url: string) => {
    appels.push(String(url));
    if (String(url).endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(me), { status: 200 }));
    if (String(url).endsWith("/my/semos/wallet")) return Promise.resolve(new Response(JSON.stringify(WALLET), { status: 200 }));
    return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
  });
}

function renderAt(path: string) {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

afterEach(() => {
  vi.unstubAllGlobals();
  document.head.querySelectorAll('meta[name="session-kind"]').forEach((m) => m.remove());
});

describe("la barre d'une session du portail", () => {
  it("n'a que Accueil, Missions, Mes activités, Carnets, Annuaire et le profil : aucun menu d'équipe", async () => {
    vi.stubGlobal("fetch", repondre(MEMBRE));
    renderAt("/");
    await screen.findByTestId("shell-membre");
    const entrees = {
      Accueil: "/",
      Missions: "/member/missions",
      "Mes activités": "/member/activities",
      Carnets: "/member/notebooks",
      Annuaire: "/member/directory",
      "Mon profil": "/member/profile",
    };
    for (const [nom, href] of Object.entries(entrees)) {
      const liens = screen.getAllByRole("link", { name: nom });
      expect(liens.length, nom).toBeGreaterThan(0);
      expect(liens[0]!.getAttribute("href"), nom).toBe(href);
    }
    // « Accueil » lights up on `/` only, not under every /member/… screen.
    expect(screen.getAllByRole("link", { name: "Accueil" })[0]).toHaveAttribute("aria-current", "page");
    expect(screen.getAllByRole("link", { name: "Missions" })[0]).not.toHaveAttribute("aria-current");
    expect(screen.getAllByRole("link", { name: "Mes activités" })[0]).not.toHaveAttribute("aria-current");
    expect(screen.getAllByRole("button", { name: "Me déconnecter" }).length).toBeGreaterThan(0);
    for (const nom of MENUS_D_EQUIPE) {
      expect(screen.queryByRole("link", { name: nom }), nom).toBeNull();
      expect(screen.queryByRole("button", { name: nom }), nom).toBeNull();
    }
    fireEvent.keyDown(document, { key: "j", metaKey: true });
    expect(screen.queryByRole("dialog", { name: "Recherche" })).toBeNull();
  });

  it("shows the Semos balance under the avatar, and names it", async () => {
    vi.stubGlobal("fetch", repondre(MEMBRE));
    renderAt("/");
    expect((await screen.findAllByRole("link", { name: "Mon profil · 12 Semos" })).length).toBeGreaterThan(0);
    expect(screen.getAllByTestId("shell-membre-semos")[0]).toHaveTextContent("12Semos");
  });

  it("ne fait AUCUN appel d'équipe : ni messagerie, ni notifications", async () => {
    const meta = document.createElement("meta");
    meta.name = "session-kind";
    meta.content = "member_only";
    document.head.appendChild(meta);
    const appels: string[] = [];
    vi.stubGlobal("fetch", repondre(MEMBRE, appels));
    renderAt("/");
    await screen.findByTestId("shell-membre");
    await waitFor(() => expect(appels.some((a) => a.endsWith("/me"))).toBe(true));
    expect(appels.filter((a) => /messagerie|pings|notifications|projects|chats/.test(a))).toEqual([]);
  });

  it("choisit la barre d'après le HTML, avant même la réponse de /me", () => {
    const meta = document.createElement("meta");
    meta.name = "session-kind";
    meta.content = "member_only";
    document.head.appendChild(meta);
    // /me ne répond jamais : la barre est déjà celle du portail.
    vi.stubGlobal("fetch", vi.fn().mockReturnValue(new Promise(() => {})));
    renderAt("/");
    expect(screen.getByTestId("shell-membre")).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Projets" })).toBeNull();
  });

  it("ramène une adresse d'équipe tapée à la main à l'accueil", async () => {
    vi.stubGlobal("fetch", repondre(MEMBRE));
    const router = renderAt("/projets");
    await waitFor(() => expect(router.state.location.pathname).toBe("/"));
    await act(() => router.navigate("/administratif/factures"));
    await waitFor(() => expect(router.state.location.pathname).toBe("/"));
    await act(() => router.navigate("/semos"));
    await waitFor(() => expect(router.state.location.pathname).toBe("/semos"));
  });

  it("se déconnecte par l'API du portail et suit la porte de sortie", async () => {
    const assign = vi.fn();
    vi.stubGlobal("location", { ...window.location, assign });
    const f = vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (String(url).endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(MEMBRE), { status: 200 }));
      if (String(url).endsWith("/my/session") && init?.method === "DELETE") return Promise.resolve(new Response(JSON.stringify({ redirect: "/my/login" }), { status: 200 }));
      return Promise.resolve(new Response("{}", { status: 404 }));
    });
    vi.stubGlobal("fetch", f);
    renderAt("/");
    fireEvent.click((await screen.findAllByRole("button", { name: "Me déconnecter" }))[0]!);
    await waitFor(() => expect(assign).toHaveBeenCalledWith("/my/login"));
    vi.unstubAllGlobals();
  });

  it("dit qu'une prise d'identité du portail se lit seule", async () => {
    vi.stubGlobal("fetch", repondre({ me: { ...MEMBRE.me, portal_impersonation: true } }));
    renderAt("/");
    expect(await screen.findByTestId("bandeau-lecture-seule")).toHaveTextContent("lecture seule");
  });

  it("ne s'imprime pas : la coque (navigation, lien d'évitement) se masque à l'impression", async () => {
    vi.stubGlobal("fetch", repondre(MEMBRE));
    renderAt("/");
    await screen.findByTestId("shell-membre");
    for (const nav of screen.getAllByRole("navigation", { name: "Navigation principale", hidden: true })) {
      expect(nav).toHaveClass("print:hidden");
    }
    expect(screen.getByRole("link", { name: "Aller au contenu" })).toHaveClass("print:hidden");
    expect(document.getElementById("contenu")).toHaveClass("print:p-0");
  });

  it("garde la coque d'équipe hors de l'impression", async () => {
    vi.stubGlobal("fetch", repondre(EQUIPE));
    renderAt("/projets");
    await screen.findAllByRole("link", { name: "Projets" });
    for (const nav of screen.getAllByRole("navigation", { name: "Navigation principale", hidden: true })) {
      expect(nav).toHaveClass("print:hidden");
    }
    expect(document.getElementById("contenu")).toHaveClass("print:p-0");
  });

  it("ne change rien pour une session d'équipe : tous ses menus restent", async () => {
    vi.stubGlobal("fetch", repondre(EQUIPE));
    renderAt("/");
    await waitFor(() => expect(screen.getAllByRole("link", { name: "Academy" }).length).toBeGreaterThan(0));
    expect(screen.getAllByRole("link", { name: "Projets" }).length).toBeGreaterThan(0);
    expect(screen.queryByTestId("shell-membre")).toBeNull();
  });

  it("montre Missions dans le rail d'équipe, après les entrées des membres actifs", async () => {
    vi.stubGlobal("fetch", repondre(EQUIPE));
    renderAt("/");
    const rail = screen.getAllByRole("navigation", { name: "Navigation principale" })[0]!;
    await waitFor(() => expect(within(rail).getByRole("link", { name: "Missions" })).toBeInTheDocument());
    const liens = within(rail).getAllByRole("link").map((l) => l.getAttribute("aria-label"));
    const debut = liens.indexOf("Agenda");
    expect(liens.slice(debut, debut + 8)).toEqual(["Agenda", "Projets", "Bibliothèque", "Tâches", "Messages", "Playbook", "Outils d'équipe", "Missions"]);
    expect(within(rail).getByRole("link", { name: "Missions" })).toHaveAttribute("href", "/member/missions");
  });

  it("place Missions après les Outils d'équipe dans « Plus »", async () => {
    vi.stubGlobal("fetch", repondre(EQUIPE));
    renderAt("/");
    const mobile = screen.getAllByRole("navigation", { name: "Navigation principale" })[1]!;
    await waitFor(() => expect(screen.getAllByRole("link", { name: "Missions" }).length).toBeGreaterThan(0));
    fireEvent.click(within(mobile).getByRole("button", { name: "Plus" }));
    const feuille = within(mobile).getByRole("dialog", { name: "Plus de destinations" });
    const libelles = within(feuille).getAllByRole("link").map((l) => l.textContent);
    expect(libelles.indexOf("Missions")).toBe(libelles.indexOf("Outils d'équipe") + 1);
  });

  it("montre Annuaire et Marketplace à un membre de l'association, dans le rail et dans « Plus »", async () => {
    vi.stubGlobal("fetch", repondre({ me: { ...EQUIPE.me, asbl_member: true } }));
    renderAt("/");
    const [rail, mobile] = screen.getAllByRole("navigation", { name: "Navigation principale" });
    await waitFor(() => expect(within(rail!).getByRole("link", { name: "Annuaire" })).toHaveAttribute("href", "/member/directory"));
    expect(within(rail!).getByRole("link", { name: "Marketplace" })).toHaveAttribute("href", "/marketplace");
    fireEvent.click(within(mobile!).getByRole("button", { name: "Plus" }));
    const feuille = within(mobile!).getByRole("dialog", { name: "Plus de destinations" });
    const libelles = within(feuille).getAllByRole("link").map((l) => l.textContent);
    const debut = libelles.indexOf("Annuaire");
    expect(libelles.slice(debut, debut + 3)).toEqual(["Annuaire", "Missions", "Marketplace"]);
  });

  it("cache Annuaire et Marketplace à qui n'est pas membre de l'association", async () => {
    vi.stubGlobal("fetch", repondre({ me: { ...EQUIPE.me, asbl_member: false } }));
    renderAt("/");
    await waitFor(() => expect(screen.getAllByRole("link", { name: "Missions" }).length).toBeGreaterThan(0));
    const rail = screen.getAllByRole("navigation", { name: "Navigation principale" })[0]!;
    expect(within(rail).queryByRole("link", { name: "Annuaire" })).toBeNull();
    expect(within(rail).queryByRole("link", { name: "Marketplace" })).toBeNull();
  });

  it("cache Recherche, Agenda, Projets, Bibliothèque, Tâches, Playbook et Outils à qui n'est pas membre actif", async () => {
    vi.stubGlobal("fetch", repondre({ me: { ...EQUIPE.me, asbl_member: true, active_member: false } }));
    renderAt("/");
    const [rail, mobile] = screen.getAllByRole("navigation", { name: "Navigation principale" });
    await waitFor(() => expect(within(rail!).getByRole("link", { name: "Annuaire" })).toBeInTheDocument());
    fireEvent.click(within(mobile!).getByRole("button", { name: "Plus" }));
    for (const nom of ["Agenda", "Projets", "Bibliothèque", "Tâches", "Playbook", "Outils d'équipe"]) {
      expect(within(rail!).queryByRole("link", { name: nom }), nom).toBeNull();
    }
    for (const nom of ["Agenda", "Projets", "Bibliothèque", "Playbook", "Outils d'équipe"]) {
      expect(within(mobile!).queryByRole("link", { name: nom }), nom).toBeNull();
    }
    expect(screen.queryByRole("button", { name: "Recherche" })).toBeNull();
    fireEvent.keyDown(document, { key: "j", metaKey: true });
    expect(screen.queryByRole("dialog", { name: "Recherche" })).toBeNull();
    expect(within(rail!).queryByRole("img", { name: "Réservé aux membres actifs du hub" })).toBeNull();
    expect(within(rail!).getByRole("img", { name: "Accessible à tous les membres du hub" })).toBeInTheDocument();
  });

  it("cache Missions dans le rail d'équipe sans espace membre", async () => {
    vi.stubGlobal("fetch", repondre({ me: { ...EQUIPE.me, espace_membre: false } }));
    renderAt("/");
    await waitFor(() => expect(screen.getAllByRole("link", { name: "Projets" }).length).toBeGreaterThan(0));
    expect(screen.queryByRole("link", { name: "Missions" })).toBeNull();
  });
});

describe("les helpers de la session du portail", () => {
  it("ne reconnaît que l'accueil et la profondeur membre", () => {
    for (const ok of ["/", "/member", "/member/missions/hero-month", "/semos/send", "/marketplace/orders/3", "/news/9"]) expect(estEcranMembre(ok), ok).toBe(true);
    for (const non of ["/projets", "/academy", "/administratif", "/account", "/network/hubs", "/membership"]) expect(estEcranMembre(non), non).toBe(false);
  });

  it("lit la session dans /me, sinon dans le HTML", () => {
    const doc = document.implementation.createHTMLDocument("x");
    expect(estSessionMembreSeule(undefined, doc)).toBe(false);
    doc.head.innerHTML = '<meta name="session-kind" content="member_only">';
    expect(estSessionMembreSeule(undefined, doc)).toBe(true);
    expect(estSessionMembreSeule({ ...EQUIPE.me, session_kind: "team" } as never, doc)).toBe(false);
    expect(estSessionMembreSeule(MEMBRE.me as never, doc)).toBe(true);
  });
});
