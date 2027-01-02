import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ProjectHome, HomeTool } from "../../api/projectHome";
import type { ProjectSettings } from "../../api/projectSettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { TOOLS_WITHOUT_SCREEN } from "./ProjectHome";

// La barre permanente de la page d'un projet (v1 `projects/show`) : l'étoile du titre, les personnes et
// l'accès, « Inviter », le bouton Chat, « Ajouter un outil », et les gestes du ··· (copier le lien,
// enregistrer comme modèle, quitter). Et la règle des cartes : aucune ne mène à /open/project (la page
// redirigée y bouclerait).

const ME = (role: string) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role, default: true }],
    grants: [],
  },
});

const tool = (id: number, kind: string, name: string, extra: Partial<HomeTool> = {}): HomeTool => ({
  id, kind, name, description: null, root: id * 10, url: null, preview: [], ...extra,
});

const BASE: ProjectHome = {
  project: {
    id: 7, name: "Verger des Sources", hub_id: 1, kind: "Cercle", pole: null, description: null, archived: false, read_only: false,
    access: "invite_only", access_request: null, manage: true,
    star: false, member: true, me: 1, can_leave: true, can_make_template: true, hq: false,
  },
  chat: { offered: true, active: true, can_manage: true, rooms: [{ id: 500, name: "Général", unread: 3 }] },
  tools: [tool(1, "message_board", "Messages"), tool(2, "plan", "Conception"), tool(3, "palette", "Palette"), tool(4, "participant_list", "Participants")],
  featured: [],
  members: [{ id: 2, name: "Julie Dupont" }, { id: 3, name: "Tom Lambert" }],
};

const SETTINGS = {
  project: { id: 7, hub_id: 1, name: "Verger des Sources" },
  tools: [],
  tools_outside_tabs: [],
  addable: [
    { kind: "vault", label: "Docs et fichiers", url_required: false },
    { kind: "external_link", label: "Lien externe", url_required: true },
  ],
} as unknown as ProjectSettings;

type Call = { url: string; method: string; hub: string | null; body?: Record<string, unknown> };

type Override = (url: string, method: string) => Response | undefined;

function stub(data: ProjectHome = BASE, role = "member", override?: Override) {
  const calls: Call[] = [];
  const state = structuredClone(data);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const method = init.method ?? "GET";
      calls.push({ url, method: method, hub: headers["X-Hub-Id"] ?? null, body: init.body ? JSON.parse(String(init.body)) : undefined });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME(role)), { status: 200 }));
      const force = override?.(url, method);
      if (force) return Promise.resolve(force);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.endsWith("/my/projects/7/settings")) return Promise.resolve(new Response(JSON.stringify({ project_settings: SETTINGS }), { status: 200 }));
      if (url.endsWith("/projects/7/star")) {
        state.project.star = method === "PATCH";
        return Promise.resolve(new Response("{}", { status: 200 }));
      }
      if (url.endsWith("/projects/7/chat")) {
        const active = Boolean((JSON.parse(String(init.body)) as { enabled: boolean }).enabled);
        state.chat.active = active;
        state.chat.rooms = active ? [{ id: 500, name: "Général", unread: 0 }] : [];
        return Promise.resolve(new Response("{}", { status: 200 }));
      }
      if (url.endsWith("/projects/7/template")) return Promise.resolve(new Response(JSON.stringify({ project: { id: 99, name: "Verger des Sources (modèle)" } }), { status: 201 }));
      if (url.endsWith("/projects/7/people/1")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/projects/7/tools")) return Promise.resolve(new Response("{}", { status: 201 }));
      return Promise.resolve(new Response(JSON.stringify({ project_home: state }), { status: 200 }));
    }),
  );
  return calls;
}

function renderPage(entry = "/projects/7") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

async function openActions() {
  const button = await screen.findByRole("button", { name: "Plus d'actions" });
  fireEvent.click(button);
  return within(await screen.findByRole("menu", { name: "Plus d'actions" }));
}

describe("Accueil d'un projet : la barre permanente", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les personnes et l'accès mènent à Personnes ; « Inviter » aussi pour un admin du hub, un membre lit « Personnes du projet »", async () => {
    stub(BASE, "admin");
    renderPage();
    const bar = await screen.findByTestId("perma-toolbar");
    const people = within(bar).getByTestId("pt-project-people");
    expect(people).toHaveAttribute("href", "/projects/7/people");
    expect(within(people).getByText("Sur invitation")).toBeInTheDocument();
    expect(within(bar).getByRole("link", { name: "Inviter des personnes" })).toHaveAttribute("href", "/projects/7/people");
    cleanup();

    stub(BASE, "member");
    renderPage();
    const memberBar = await screen.findByTestId("perma-toolbar");
    expect(await within(memberBar).findByRole("link", { name: "Personnes du projet" })).toHaveAttribute("href", "/projects/7/people");
    expect(within(memberBar).queryByRole("link", { name: "Inviter des personnes" })).not.toBeInTheDocument();
  });

  it("l'étoile du titre épingle avec le hub du projet, garde le focus et l'annonce", async () => {
    const calls = stub();
    renderPage();
    const star = await screen.findByRole("button", { name: "Ajouter aux favoris" });
    star.focus();
    fireEvent.click(star);
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/projects/7/star") && a.method === "PATCH" && a.hub === "1")).toBe(true));
    const remove = await screen.findByRole("button", { name: "Retirer des favoris" });
    expect(remove).toBe(star);
    expect(star).toHaveFocus();
    expect(screen.getByRole("status")).toHaveTextContent("Verger des Sources ajouté aux favoris.");
    fireEvent.click(remove);
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/projects/7/star") && a.method === "DELETE")).toBe(true));
  });

  it("l'étoile qui échoue le dit à l'écran, sous le titre, et le message part quand un nouvel essai réussit (#375)", async () => {
    let refusal = true;
    const calls = stub(BASE, "member", (url, method) =>
      url.endsWith("/projects/7/star") && method === "PATCH" && refusal
        ? new Response(JSON.stringify({ error: { code: "cross_origin" } }), { status: 403 })
        : undefined,
    );
    renderPage();
    const star = await screen.findByRole("button", { name: "Ajouter aux favoris" });
    fireEvent.click(star);
    const error = await screen.findByTestId("project-header-star-error");
    expect(error).toBeVisible();
    expect(error).toHaveAttribute("role", "alert");
    expect(error).toHaveTextContent("Le projet n'a pas pu être ajouté aux favoris. Réessaie.");
    // Le bouton n'a pas changé d'état, et il est décrit par le message.
    expect(screen.getByRole("button", { name: "Ajouter aux favoris" })).toBe(star);
    expect(star).toHaveAttribute("aria-describedby", error.id);
    // Une seule annonce : l'alerte ; la région d'état de l'écran reste vide.
    expect(screen.getByRole("status")).toHaveTextContent("");

    refusal = false;
    fireEvent.click(star);
    await screen.findByRole("button", { name: "Retirer des favoris" });
    expect(screen.queryByTestId("project-header-star-error")).not.toBeInTheDocument();
    expect(star).not.toHaveAttribute("aria-describedby");
    expect(calls.filter((a) => a.url.endsWith("/projects/7/star") && a.method === "PATCH")).toHaveLength(2);
  });

  it("le Chat allumé : pas de liens vers les salons dans la barre permanente ; « Désactiver le chat » est dans ···", async () => {
    const data = structuredClone(BASE);
    data.chat.rooms = [{ id: 500, name: "Général", unread: 3 }, { id: 501, name: "Chantier", unread: 0 }];
    stub(data);
    renderPage();
    await screen.findByTestId("perma-toolbar");
    expect(screen.queryByTestId("project-chat")).not.toBeInTheDocument();
    expect(screen.queryByTestId("project-chat-open")).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /Chat ·/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Désactiver le chat" })).not.toBeInTheDocument();
    const menu = await openActions();
    expect(menu.getByRole("menuitem", { name: "Désactiver le chat" })).toBeInTheDocument();
  });

  it("le Chat éteint s'allume d'un clic pour qui règle le projet, et un lecteur n'en lit que l'état", async () => {
    const off = structuredClone(BASE);
    off.chat = { offered: true, active: false, can_manage: true, rooms: [] };
    const calls = stub(off);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Chat désactivé : l'activer" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/projects/7/chat") && a.method === "PATCH" && a.body?.enabled === true && a.hub === "1")).toBe(true));
    expect(screen.getByRole("status")).toHaveTextContent("Chat activé.");
    // The activate button disappeared: focus returns to the ··· that holds « Désactiver le chat ».
    await waitFor(() => expect(screen.getByTestId("project-gestes-trigger")).toHaveFocus());
    cleanup();

    const reader = structuredClone(BASE);
    reader.chat = { offered: true, active: false, can_manage: false, rooms: [] };
    stub(reader);
    renderPage();
    expect(await screen.findByText("Chat désactivé")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /l'activer/ })).not.toBeInTheDocument();
  });

  it("un hub qui n'offre pas le Chat : aucun bouton", async () => {
    const data = structuredClone(BASE);
    data.chat = { offered: false, active: false, can_manage: false, rooms: [] };
    stub(data);
    renderPage();
    await screen.findByTestId("perma-toolbar");
    expect(screen.queryByTestId("project-chat")).not.toBeInTheDocument();
  });

  it("« Désactiver le chat » l'éteint sans rien détruire", async () => {
    const calls = stub();
    renderPage();
    const menu = await openActions();
    fireEvent.click(menu.getByRole("menuitem", { name: "Désactiver le chat" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/projects/7/chat") && a.body?.enabled === false)).toBe(true));
    const relight = await screen.findByRole("button", { name: "Chat désactivé : l'activer" });
    // « Désactiver le chat » left the menu: focus returns to the button that turns Chat back on.
    await waitFor(() => expect(relight).toHaveFocus());
  });

  it("« Ajouter un outil » ouvre le formulaire des réglages et pose l'outil avec le hub du projet", async () => {
    const calls = stub();
    renderPage();
    const trigger = await screen.findByRole("button", { name: "Ajouter un outil" });
    expect(trigger).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(trigger);
    const form = await screen.findByTestId("add-tool-form");
    expect(trigger).toHaveAttribute("aria-expanded", "true");
    expect(await within(form).findByRole("combobox", { name: "Outil" })).toBeInTheDocument();
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/projects/7/tools") && a.method === "POST" && a.body?.kind === "vault" && a.hub === "1")).toBe(true));
    fireEvent.keyDown(form, { key: "Escape" });
    expect(screen.queryByTestId("add-tool-form")).not.toBeInTheDocument();
    expect(trigger).toHaveFocus();
  });

  it("sans droit de régler le projet : ni « Ajouter un outil », ni modèle ; un membre simple peut encore quitter", async () => {
    const data = structuredClone(BASE);
    data.project = { ...data.project, manage: false, can_make_template: false };
    data.chat = { ...data.chat, can_manage: false };
    stub(data);
    renderPage();
    await screen.findByTestId("perma-toolbar");
    expect(screen.queryByRole("button", { name: "Ajouter un outil" })).not.toBeInTheDocument();
    const menu = await openActions();
    expect(menu.queryByRole("menuitem", { name: "Enregistrer comme modèle" })).not.toBeInTheDocument();
    expect(menu.queryByRole("menuitem", { name: "Désactiver le chat" })).not.toBeInTheDocument();
    expect(menu.queryByRole("menuitem", { name: "Réglages du projet" })).not.toBeInTheDocument();
    expect(menu.getByRole("menuitem", { name: "Quitter ce projet" })).toBeInTheDocument();
  });

  it("« Enregistrer comme modèle » demande confirmation, copie, annonce et ne bouge pas le projet", async () => {
    const calls = stub(BASE, "admin");
    renderPage();
    const trigger = await screen.findByTestId("project-gestes-trigger");
    fireEvent.click((await openActions()).getByRole("menuitem", { name: "Enregistrer comme modèle" }));
    const group = await screen.findByRole("group", { name: /Créer un modèle à partir de/ });
    fireEvent.click(within(group).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(trigger).toHaveFocus());
    expect(calls.some((a) => a.url.endsWith("/projects/7/template"))).toBe(false);

    fireEvent.click((await openActions()).getByRole("menuitem", { name: "Enregistrer comme modèle" }));
    fireEvent.click(within(await screen.findByRole("group", { name: /Créer un modèle à partir de/ })).getByRole("button", { name: "Enregistrer le modèle" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/projects/7/template") && a.method === "POST" && a.hub === "1")).toBe(true));
    expect(await screen.findByTestId("project-template-saved")).toHaveTextContent("Modèle « Verger des Sources (modèle) » enregistré.");
    expect(screen.getByRole("link", { name: "Voir les modèles du hub" })).toHaveAttribute("href", "/hub/settings/templates");
    expect(screen.getByRole("heading", { level: 1, name: "Verger des Sources" })).toBeInTheDocument();
  });

  it("« Quitter ce projet » : confirmation, puis retour à la liste avec l'annonce", async () => {
    const calls = stub();
    const router = renderPage();
    fireEvent.click((await openActions()).getByRole("menuitem", { name: "Quitter ce projet" }));
    fireEvent.click(within(await screen.findByRole("group", { name: "Te retirer de ce projet ?" })).getByRole("button", { name: "Me retirer" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/projects/7/people/1") && a.method === "DELETE" && a.hub === "1")).toBe(true));
    await waitFor(() => expect(router.state.location.pathname).toBe("/tasks"));
    await waitFor(() => expect(screen.getByTestId("message-navigation")).toHaveTextContent("Tu as quitté « Verger des Sources »."));
  });

  it.each([
    ["last_member", {}, "Tu es la dernière personne sur ce projet : invite quelqu'un avant de partir, sinon plus personne ne saura qu'il existe."],
    ["last_project_admin", {}, "C'est le dernier admin de ce projet : nomme d'abord quelqu'un d'autre admin du projet."],
    ["carried_by_groups", { groups: ["Équipe verger", "Bénévoles"] }, "Tu as accès à ce projet par Équipe verger et Bénévoles. Sors-toi du groupe, ou délie le groupe du projet."],
  ])("« Quitter ce projet » refusé (%s) : la règle de la v1, sans « Réessaie »", async (code, extra, message) => {
    stub(BASE, "member", (url, method) =>
      url.endsWith("/projects/7/people/1") && method === "DELETE"
        ? new Response(JSON.stringify({ error: { code, ...extra } }), { status: 422 })
        : undefined,
    );
    renderPage();
    fireEvent.click((await openActions()).getByRole("menuitem", { name: "Quitter ce projet" }));
    fireEvent.click(within(await screen.findByRole("group", { name: "Te retirer de ce projet ?" })).getByRole("button", { name: "Me retirer" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent(message);
    expect(alert).not.toHaveTextContent("Réessaie");
  });

  it("« Quitter ce projet » : une erreur inconnue dit « Réessaie »", async () => {
    stub(BASE, "member", (url, method) => (url.endsWith("/projects/7/people/1") && method === "DELETE" ? new Response("{}", { status: 500 }) : undefined));
    renderPage();
    fireEvent.click((await openActions()).getByRole("menuitem", { name: "Quitter ce projet" }));
    fireEvent.click(within(await screen.findByRole("group", { name: "Te retirer de ce projet ?" })).getByRole("button", { name: "Me retirer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Tu n'as pas pu quitter ce projet. Réessaie.");
  });

  it("projet design : « Conception (ancien) » et les outils déplacés sont des liens de la rangée de gestes", async () => {
    const data = structuredClone(BASE);
    data.project = {
      ...data.project, design: true, conception_url: "/projects/7/conception",
      former_tools: [{ name: "Tâches (ancien)", url: "/todosets/70" }, { name: "Docs et fichiers (ancien)", url: "/vaults/71" }],
    };
    stub(data);
    renderPage();
    const actions = await screen.findByTestId("project-gestes");
    expect(within(actions).getByRole("link", { name: "Conception (ancien)" })).toHaveAttribute("href", "/projects/7/conception");
    expect(within(actions).getByRole("link", { name: "Tâches (ancien)" })).toHaveAttribute("href", "/todosets/70");
    expect(within(actions).getByRole("link", { name: "Docs et fichiers (ancien)" })).toHaveAttribute("href", "/vaults/71");
  });

  it("hors projet design : aucun lien ancien", async () => {
    stub();
    renderPage();
    await screen.findByTestId("project-gestes");
    expect(screen.queryByTestId("project-design-anciens")).not.toBeInTheDocument();
  });

  it("« Partager au réseau Nova » : réservé à l'admin du hub, confirmé, annoncé, focus gardé", async () => {
    const calls = stub(BASE, "member");
    renderPage();
    const memberMenu = await openActions();
    expect(memberMenu.queryByRole("menuitem", { name: /réseau Nova/ })).not.toBeInTheDocument();
    cleanup();

    const adminCalls = stub(BASE, "admin");
    renderPage();
    const trigger = await screen.findByTestId("project-gestes-trigger");
    fireEvent.click((await openActions()).getByRole("menuitem", { name: "Partager au réseau Nova" }));
    const group = await screen.findByRole("group", { name: "Exposer les données de ce projet à Nova pour les autres hubs ?" });
    fireEvent.click(within(group).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(trigger).toHaveFocus());
    expect(adminCalls.some((a) => a.url.endsWith("/nova_sharing"))).toBe(false);

    fireEvent.click((await openActions()).getByRole("menuitem", { name: "Partager au réseau Nova" }));
    fireEvent.click(within(await screen.findByRole("group", { name: /Exposer les données/ })).getByRole("button", { name: "Partager au réseau Nova" }));
    await waitFor(() => expect(adminCalls.some((a) => a.url.endsWith("/projects/7/nova_sharing") && a.method === "POST" && a.hub === "1")).toBe(true));
    expect(await screen.findByRole("status")).toHaveTextContent("Projet partagé au réseau Nova.");
    await waitFor(() => expect(trigger).toHaveFocus());
    expect(calls.some((a) => a.url.endsWith("/nova_sharing"))).toBe(false);
  });

  it("projet déjà partagé : « Partagé au réseau Nova ✓ », retrait confirmé par DELETE", async () => {
    const data = structuredClone(BASE);
    data.project.nova_sharing = true;
    const calls = stub(data, "admin");
    renderPage();
    fireEvent.click((await openActions()).getByRole("menuitem", { name: "Partagé au réseau Nova ✓" }));
    fireEvent.click(within(await screen.findByRole("group", { name: "Retirer ce projet du réseau Nova ?" })).getByRole("button", { name: "Retirer du réseau Nova" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/projects/7/nova_sharing") && a.method === "DELETE" && a.hub === "1")).toBe(true));
    expect(await screen.findByRole("status")).toHaveTextContent("Projet retiré du réseau Nova.");
  });

  it("projet archivé : « Désarchiver » sur la pastille pour qui règle le projet, le focus va au nom", async () => {
    const data = structuredClone(BASE);
    data.project.archived = true;
    const calls = stub(data);
    renderPage();
    expect(await screen.findByText("Archivé")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Désarchiver" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/projects/7") && a.method === "PATCH" && a.body?.status === "active" && a.hub === "1")).toBe(true));
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Verger des Sources" })).toHaveFocus());
    expect(screen.getByRole("status")).toHaveTextContent("Verger des Sources désarchivé.");
    cleanup();

    const withoutRight = structuredClone(BASE);
    withoutRight.project = { ...withoutRight.project, archived: true, manage: false };
    stub(withoutRight);
    renderPage();
    expect(await screen.findByText("Archivé")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Désarchiver" })).not.toBeInTheDocument();
  });

  it("« Copier le lien » copie l'adresse de l'écran du projet", async () => {
    const write = vi.fn().mockResolvedValue(undefined);
    vi.stubGlobal("navigator", { ...navigator, clipboard: { writeText: write } });
    stub();
    renderPage();
    fireEvent.click((await openActions()).getByRole("menuitem", { name: "Copier le lien" }));
    await waitFor(() => expect(write).toHaveBeenCalledWith(`${window.location.origin}/app/projects/7`));
    expect(screen.getByRole("status")).toHaveTextContent("Lien copié.");
  });

  it("le ··· regroupe réglages, corbeille, archives et gestes ; Escape le ferme et rend le focus", async () => {
    stub();
    renderPage();
    const trigger = await screen.findByRole("button", { name: "Plus d'actions" });
    expect(screen.queryByRole("link", { name: "Réglages du projet" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Copier le lien" })).not.toBeInTheDocument();
    const menu = await openActions();
    expect(menu.getByRole("menuitem", { name: "Réglages du projet" })).toHaveAttribute("href", "/projects/7/settings");
    expect(menu.getByRole("menuitem", { name: "Corbeille" })).toHaveAttribute("href", "/projects/7/trash");
    expect(menu.getByRole("menuitem", { name: "Éléments archivés" })).toHaveAttribute("href", "/projects/7/archived-items");
    expect(menu.getByRole("menuitem", { name: "Copier le lien" })).toBeInTheDocument();
    expect(menu.getByRole("menuitem", { name: "Quitter ce projet" })).toHaveClass("text-alerte");
    fireEvent.keyDown(screen.getByRole("menu", { name: "Plus d'actions" }), { key: "Escape" });
    expect(screen.queryByRole("menu", { name: "Plus d'actions" })).not.toBeInTheDocument();
    expect(trigger).toHaveFocus();
  });

  it("aucune carte, aucun lien de la page ne mène à /open/project : les outils sans écran React ouvrent leur page v1", async () => {
    const data = structuredClone(BASE);
    data.tools.push(tool(9, "message_board", "Sans racine", { root: null }));
    stub(data);
    renderPage();
    const tools = await screen.findByRole("region", { name: "Outils" });
    for (const kind of TOOLS_WITHOUT_SCREEN.filter((k) => data.tools.some((o) => o.kind === k))) {
      const o = data.tools.find((x) => x.kind === kind)!;
      expect(within(tools).getByRole("link", { name: new RegExp(`^${o.name}`) })).toHaveAttribute("href", `/open/recording/${o.root}`);
    }
    // Un outil sans racine ni adresse n'est pas un lien, et le dit.
    expect(within(tools).queryByRole("link", { name: /Sans racine/ })).not.toBeInTheDocument();
    expect(within(tools).getByText("Sans racine")).toBeInTheDocument();
    expect(within(tools).getByText("Cet outil n'a pas encore d'écran dans cette version.")).toBeInTheDocument();
    for (const link of screen.getAllByRole("link")) expect(link.getAttribute("href") ?? "").not.toMatch(/\/open\/project\//);
  });
});
