import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "./App";
import { EXPANDED_KEY } from "./MyBar";
import { isMemberScreen } from "./Shell";
import { isSingleMemberSession } from "../api/me";

// One shell for everybody (2026-12-15): a member session (« membre seulement »)
// gets the same rail, mobile bar and My Bar as the team, with only the entries
// its roles open. Personnes fictives.
const MEMBER = {
  me: {
    id: 7, session_kind: "member_only", name: "Camille Portail", first_name: "Camille", last_name: "Portail",
    email: "camille.portail@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [], grants: [], espace_membre: true, asbl_member: true, espace_formateur: true, espace_experience: false,
    superadmin: false, apercu_rapports: false, impersonation: null,
  },
};
const TEAM = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: ["academio", "administratio"], espace_membre: true, active_member: true,
  },
};

const TEAM_MENUS = ["Projets", "Messagerie", "Agenda", "Mes tâches", "Academy", "Administratif", "Finances", "Contacts", "Recherche", "Mon compte", "Outils d'équipe", "Pour toi"];

// The portal bar reads the Semos wallet for the avatar: answered at once, so no test waits on it.
const WALLET = { my_semos: { etat: "portefeuille", aujourdhui: "2026-11-04", portefeuille: { balance_cents: 1200 }, activation: null } };

function answer(me: unknown, calls: string[] = []) {
  return vi.fn().mockImplementation((url: string) => {
    calls.push(String(url));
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

// My Bar only shows from `md` up, unfolded when the device remembers it so.
function desktop() {
  vi.stubGlobal("matchMedia", (q: string) => ({ matches: true, media: q, addEventListener: () => {}, removeEventListener: () => {} }));
  window.localStorage.setItem(EXPANDED_KEY, "1");
}

const rail = () => screen.getAllByRole("navigation", { name: "Navigation principale" })[0]!;
const mobile = () => screen.getAllByRole("navigation", { name: "Navigation principale" })[1]!;

afterEach(() => {
  vi.unstubAllGlobals();
  window.localStorage.removeItem(EXPANDED_KEY);
  document.head.querySelectorAll('meta[name="session-kind"]').forEach((m) => m.remove());
});

describe("la barre d'une session du portail", () => {
  it("n'a que l'accueil, l'espace membre et le profil : aucun menu d'équipe", async () => {
    vi.stubGlobal("fetch", answer(MEMBER));
    renderAt("/");
    await within(rail()).findByRole("link", { name: "Missions" });
    fireEvent.click(within(mobile()).getByRole("button", { name: "Plus" }));
    const entries = {
      Accueil: "/",
      Missions: "/member/missions",
      "Mes activités": "/member/activities",
      Carnets: "/member/notebooks",
      Annuaire: "/member/directory",
      Marketplace: "/marketplace",
      "Mon profil": "/member/profile",
    };
    for (const [name, href] of Object.entries(entries)) {
      const links = screen.getAllByRole("link", { name: name });
      expect(links.length, name).toBeGreaterThan(0);
      expect(links[0]!.getAttribute("href"), name).toBe(href);
    }
    // « Accueil » lights up on `/` only, not under every /member/… screen.
    expect(screen.getAllByRole("link", { name: "Accueil" })[0]).toHaveAttribute("aria-current", "page");
    expect(screen.getAllByRole("link", { name: "Missions" })[0]).not.toHaveAttribute("aria-current");
    expect(screen.getAllByRole("link", { name: "Mes activités" })[0]).not.toHaveAttribute("aria-current");
    expect(screen.getAllByRole("button", { name: "Me déconnecter" }).length).toBeGreaterThan(0);
    for (const name of TEAM_MENUS) {
      expect(screen.queryByRole("link", { name: name }), name).toBeNull();
      expect(screen.queryByRole("button", { name: name }), name).toBeNull();
    }
    fireEvent.keyDown(document, { key: "j", metaKey: true });
    expect(screen.queryByRole("dialog", { name: "Recherche" })).toBeNull();
  });

  it("a la même My Bar : le profil, le portefeuille de Semos et la sortie, sans tiroirs d'équipe", async () => {
    desktop();
    vi.stubGlobal("fetch", answer(MEMBER));
    renderAt("/");
    // The bar is the team's until /me says the session is a member one.
    expect(await screen.findByRole("link", { name: "Camille, mon profil" })).toHaveAttribute("href", "/member/profile");
    const bar = screen.getByRole("navigation", { name: "My Bar" });
    expect(await within(bar).findByRole("link", { name: "Mon portefeuille, 12 Semos" })).toHaveAttribute("href", "/semos");
    expect(within(bar).getByRole("button", { name: "Me déconnecter" })).toBeInTheDocument();
    for (const drawer of ["Tâches", "Agenda", "Signets", "Notes", "Heures", "Pour toi"]) {
      expect(within(bar).queryByRole("button", { name: drawer }), drawer).toBeNull();
    }
  });

  it("ne fait AUCUN appel d'équipe : ni messagerie, ni notifications", async () => {
    const meta = document.createElement("meta");
    meta.name = "session-kind";
    meta.content = "member_only";
    document.head.appendChild(meta);
    const calls: string[] = [];
    vi.stubGlobal("fetch", answer(MEMBER, calls));
    renderAt("/");
    await within(rail()).findByRole("link", { name: "Missions" });
    await waitFor(() => expect(calls.some((a) => a.endsWith("/me"))).toBe(true));
    expect(calls.filter((a) => /messaging|pings|notifications|projects|chats|my\/bar/.test(a))).toEqual([]);
  });

  it("choisit la barre d'après le HTML, avant même la réponse de /me", () => {
    const meta = document.createElement("meta");
    meta.name = "session-kind";
    meta.content = "member_only";
    document.head.appendChild(meta);
    // /me ne répond jamais : la barre est déjà celle du portail.
    vi.stubGlobal("fetch", vi.fn().mockReturnValue(new Promise(() => {})));
    renderAt("/");
    expect(screen.getAllByRole("link", { name: "Accueil" }).length).toBeGreaterThan(0);
    expect(screen.queryByRole("link", { name: "Projets" })).toBeNull();
    expect(screen.queryByRole("link", { name: "Messagerie" })).toBeNull();
  });

  it("ramène une adresse d'équipe tapée à la main à l'accueil", async () => {
    vi.stubGlobal("fetch", answer(MEMBER));
    const router = renderAt("/projects");
    await waitFor(() => expect(router.state.location.pathname).toBe("/"));
    await act(() => router.navigate("/administration/invoices"));
    await waitFor(() => expect(router.state.location.pathname).toBe("/"));
    await act(() => router.navigate("/semos"));
    await waitFor(() => expect(router.state.location.pathname).toBe("/semos"));
  });

  it("se déconnecte par l'API du portail et suit la porte de sortie", async () => {
    const assign = vi.fn();
    vi.stubGlobal("location", { ...window.location, assign });
    const f = vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (String(url).endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(MEMBER), { status: 200 }));
      if (String(url).endsWith("/my/session") && init?.method === "DELETE") return Promise.resolve(new Response(JSON.stringify({ redirect: "/session/new" }), { status: 200 }));
      return Promise.resolve(new Response("{}", { status: 404 }));
    });
    vi.stubGlobal("fetch", f);
    renderAt("/");
    await within(rail()).findByRole("link", { name: "Missions" });
    fireEvent.click(within(mobile()).getByRole("button", { name: "Plus" }));
    fireEvent.click(within(mobile()).getByRole("button", { name: "Me déconnecter" }));
    await waitFor(() => expect(assign).toHaveBeenCalledWith("/session/new"));
    vi.unstubAllGlobals();
  });

  it("dit qu'une prise d'identité du portail se lit seule", async () => {
    vi.stubGlobal("fetch", answer({ me: { ...MEMBER.me, portal_impersonation: true } }));
    renderAt("/");
    expect(await screen.findByTestId("bandeau-lecture-seule")).toHaveTextContent("lecture seule");
  });

  it("quitte une prise d'identité du portail depuis le bandeau et revient à la liste de l'admin", async () => {
    const assign = vi.fn();
    vi.stubGlobal("location", { ...window.location, assign });
    const me = { me: { ...MEMBER.me, portal_impersonation: true } };
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init?: RequestInit) => {
        if (String(url).endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(me), { status: 200 }));
        if (String(url).endsWith("/my/session") && init?.method === "DELETE")
          return Promise.resolve(new Response(JSON.stringify({ redirect: "/app/network/impersonations" }), { status: 200 }));
        return Promise.resolve(new Response("{}", { status: 404 }));
      }),
    );
    renderAt("/");
    const banner = await screen.findByTestId("bandeau-lecture-seule");
    fireEvent.click(within(banner).getByRole("button", { name: "Quitter son espace" }));
    await waitFor(() => expect(assign).toHaveBeenCalledWith("/app/network/impersonations"));
  });

  it("ne s'imprime pas : la coque (navigation, lien d'évitement) se masque à l'impression", async () => {
    vi.stubGlobal("fetch", answer(MEMBER));
    renderAt("/");
    await within(rail()).findByRole("link", { name: "Missions" });
    for (const nav of screen.getAllByRole("navigation", { name: "Navigation principale", hidden: true })) {
      expect(nav).toHaveClass("print:hidden");
    }
    expect(screen.getByRole("link", { name: "Aller au contenu" })).toHaveClass("print:hidden");
    expect(document.getElementById("contenu")).toHaveClass("print:p-0");
  });

  it("garde la coque d'équipe hors de l'impression", async () => {
    vi.stubGlobal("fetch", answer(TEAM));
    renderAt("/projects");
    await screen.findAllByRole("link", { name: "Projets" });
    for (const nav of screen.getAllByRole("navigation", { name: "Navigation principale", hidden: true })) {
      expect(nav).toHaveClass("print:hidden");
    }
    expect(document.getElementById("contenu")).toHaveClass("print:p-0");
  });

  it("ne change rien pour une session d'équipe : tous ses menus restent", async () => {
    vi.stubGlobal("fetch", answer(TEAM));
    renderAt("/");
    await waitFor(() => expect(screen.getAllByRole("link", { name: "Academy" }).length).toBeGreaterThan(0));
    expect(screen.getAllByRole("link", { name: "Projets" }).length).toBeGreaterThan(0);
  });

  it("montre l'espace membre dans le rail d'équipe, après les entrées des membres actifs", async () => {
    vi.stubGlobal("fetch", answer(TEAM));
    renderAt("/");
    const rail = screen.getAllByRole("navigation", { name: "Navigation principale" })[0]!;
    await waitFor(() => expect(within(rail).getByRole("link", { name: "Missions" })).toBeInTheDocument());
    const links = within(rail).getAllByRole("link").map((l) => l.getAttribute("aria-label"));
    const start = links.indexOf("Agenda");
    expect(links.slice(start, start + 10)).toEqual(["Agenda", "Projets", "Bibliothèque", "Tâches", "Discussions", "Playbook", "Outils d'équipe", "Mes activités", "Missions", "Carnets"]);
    expect(within(rail).getByRole("link", { name: "Missions" })).toHaveAttribute("href", "/member/missions");
  });

  it("place l'espace membre après les Outils d'équipe dans « Plus »", async () => {
    vi.stubGlobal("fetch", answer(TEAM));
    renderAt("/");
    const mobile = screen.getAllByRole("navigation", { name: "Navigation principale" })[1]!;
    await waitFor(() => expect(screen.getAllByRole("link", { name: "Missions" }).length).toBeGreaterThan(0));
    fireEvent.click(within(mobile).getByRole("button", { name: "Plus" }));
    const sheet = within(mobile).getByRole("dialog", { name: "Plus de destinations" });
    const labels = within(sheet).getAllByRole("link").map((l) => l.textContent);
    const start = labels.indexOf("Outils d'équipe");
    expect(labels.slice(start, start + 4)).toEqual(["Outils d'équipe", "Mes activités", "Missions", "Carnets"]);
  });

  it("montre Annuaire et Marketplace à un membre de l'association, dans le rail et dans « Plus »", async () => {
    vi.stubGlobal("fetch", answer({ me: { ...TEAM.me, asbl_member: true } }));
    renderAt("/");
    const [rail, mobile] = screen.getAllByRole("navigation", { name: "Navigation principale" });
    await waitFor(() => expect(within(rail!).getByRole("link", { name: "Annuaire" })).toHaveAttribute("href", "/member/directory"));
    expect(within(rail!).getByRole("link", { name: "Marketplace" })).toHaveAttribute("href", "/marketplace");
    fireEvent.click(within(mobile!).getByRole("button", { name: "Plus" }));
    const sheet = within(mobile!).getByRole("dialog", { name: "Plus de destinations" });
    const labels = within(sheet).getAllByRole("link").map((l) => l.textContent);
    const start = labels.indexOf("Mes activités");
    expect(labels.slice(start, start + 5)).toEqual(["Mes activités", "Missions", "Carnets", "Annuaire", "Marketplace"]);
  });

  it("montre Pépinière à un membre en ordre de cotisation, la cache aux autres", async () => {
    vi.stubGlobal("fetch", answer({ me: { ...TEAM.me, asbl_member: true, membership_in_order: true } }));
    renderAt("/");
    const rail = () => screen.getAllByRole("navigation", { name: "Navigation principale" })[0]!;
    await waitFor(() => expect(within(rail()).getByRole("link", { name: "Pépinière" })).toHaveAttribute("href", "/member/nursery"));
    cleanup();
    vi.stubGlobal("fetch", answer({ me: { ...TEAM.me, asbl_member: true, membership_in_order: false } }));
    renderAt("/");
    await waitFor(() => expect(within(rail()).getByRole("link", { name: "Annuaire" })).toBeInTheDocument());
    expect(within(rail()).queryByRole("link", { name: "Pépinière" })).toBeNull();
  });

  it("cache Annuaire et Marketplace à qui n'est pas membre de l'association", async () => {
    vi.stubGlobal("fetch", answer({ me: { ...TEAM.me, asbl_member: false } }));
    renderAt("/");
    await waitFor(() => expect(screen.getAllByRole("link", { name: "Missions" }).length).toBeGreaterThan(0));
    const rail = screen.getAllByRole("navigation", { name: "Navigation principale" })[0]!;
    expect(within(rail).queryByRole("link", { name: "Annuaire" })).toBeNull();
    expect(within(rail).queryByRole("link", { name: "Marketplace" })).toBeNull();
  });

  it("cache Recherche, Agenda, Projets, Bibliothèque, Tâches, Playbook et Outils à qui n'est pas membre actif", async () => {
    vi.stubGlobal("fetch", answer({ me: { ...TEAM.me, asbl_member: true, active_member: false } }));
    renderAt("/");
    const [rail, mobile] = screen.getAllByRole("navigation", { name: "Navigation principale" });
    await waitFor(() => expect(within(rail!).getByRole("link", { name: "Annuaire" })).toBeInTheDocument());
    fireEvent.click(within(mobile!).getByRole("button", { name: "Plus" }));
    for (const name of ["Agenda", "Projets", "Bibliothèque", "Tâches", "Playbook", "Outils d'équipe"]) {
      expect(within(rail!).queryByRole("link", { name: name }), name).toBeNull();
    }
    for (const name of ["Agenda", "Projets", "Bibliothèque", "Playbook", "Outils d'équipe"]) {
      expect(within(mobile!).queryByRole("link", { name: name }), name).toBeNull();
    }
    expect(screen.queryByRole("button", { name: "Recherche" })).toBeNull();
    fireEvent.keyDown(document, { key: "j", metaKey: true });
    expect(screen.queryByRole("dialog", { name: "Recherche" })).toBeNull();
    expect(within(rail!).queryByRole("img", { name: "Réservé aux membres actifs du hub" })).toBeNull();
    expect(within(rail!).getByRole("img", { name: "Ton espace de membre de Semisto" })).toBeInTheDocument();
  });

  it("cache l'espace membre dans le rail d'équipe sans porte sur le portail", async () => {
    vi.stubGlobal("fetch", answer({ me: { ...TEAM.me, espace_membre: false } }));
    renderAt("/");
    await waitFor(() => expect(screen.getAllByRole("link", { name: "Projets" }).length).toBeGreaterThan(0));
    for (const name of ["Mes activités", "Missions", "Carnets"]) expect(screen.queryByRole("link", { name: name }), name).toBeNull();
  });
});

describe("les helpers de la session du portail", () => {
  it("ne reconnaît que l'accueil et la profondeur membre", () => {
    for (const ok of ["/", "/member", "/member/missions/hero-month", "/semos/send", "/marketplace/orders/3", "/news/9"]) expect(isMemberScreen(ok), ok).toBe(true);
    for (const not of ["/projects", "/academy", "/administration", "/account", "/network/hubs", "/membership"]) expect(isMemberScreen(not), not).toBe(false);
  });

  it("lit la session dans /me, sinon dans le HTML", () => {
    const doc = document.implementation.createHTMLDocument("x");
    expect(isSingleMemberSession(undefined, doc)).toBe(false);
    doc.head.innerHTML = '<meta name="session-kind" content="member_only">';
    expect(isSingleMemberSession(undefined, doc)).toBe(true);
    expect(isSingleMemberSession({ ...TEAM.me, session_kind: "team" } as never, doc)).toBe(false);
    expect(isSingleMemberSession(MEMBER.me as never, doc)).toBe(true);
  });
});
