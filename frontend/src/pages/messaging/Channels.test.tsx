import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Pane, Message, TableOfContents } from "../../api/messaging";
import { highlight } from "./Search";

// Les canaux (créer, renommer, supprimer, les archives de la colonne) et la
// recherche dans une conversation.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};
const TABLE_OF_CONTENTS: TableOfContents = {
  hub: { id: 1, name: "Semisto Wallonie" },
  unread: [],
  favorites: [],
  qg: null,
  sections: [{ key: "x", title: null, color: null, channels: [{ location: "canal", id: 40, name: "Verger d'Erpent", project_id: 4, unread: 0, mute: false }] }],
  directs: [],
  archives: [
    { location: "canal", id: 41, name: "Ancienne pépinière", project_id: 5, unread: 0, mute: false },
    { location: "canal", id: 42, name: "Vieux potager", project_id: 7, unread: 0, mute: false },
  ],
  no_channel: false,
  no_direct_message: false,
  guards_to_process: 0,
  unread_threads: null,
};
const msg = (id: number, body: string): Message => ({
  id, body: body, body_html: `<p>${body}</p>`, edit_body: null, author: { id: 2, name: "Julie Exemple" }, mine: false, created_at: `2026-12-01T10:${String(id % 60).padStart(2, "0")}:00Z`,
  replies: 0, thread_of: null, root_thread_id: null, last_responders: [], last_answer_at: null, guard_id: null, files: [], voice_note: null,
  boosts: [], reply_to: null, editable: false, destroyable: false, previews: [], preview_hideable: false,
});
const channel = (id: number, extra: Partial<Pane["conversation"]> = {}): Pane => ({
  conversation: {
    location: "canal", id, name: id === 41 ? "Ancienne pépinière" : "Verger d'Erpent", project: { id: 4, name: "Verger d'Erpent" },
    archive: id === 41, read_only: id === 41, mute: false, channel_name: "Chat", renamable: id !== 41, deletable: id === 40, ...extra,
  },
  messages: [msg(11, "On plante samedi ?"), msg(12, "La récolte des pommes est prévue samedi"), msg(13, "Rien à voir")],
  older: false,
  boundary_id: null,
});
import { findDialog } from "../../test/waitFor";

type Call = { url: string; method: string; body: Record<string, unknown> | undefined };

function stub({ projects: projects = [{ id: 4, name: "Verger d'Erpent" }, { id: 6, name: "Forêt comestible de Bossière" }] } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, body });
      const ok = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      const empty = () => Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok({ messaging: structuredClone(TABLE_OF_CONTENTS) });
      if (url.endsWith("/read") || url.endsWith("/name") || (method === "DELETE" && url.endsWith("/channels/40"))) return empty();
      if (url.endsWith("/presence")) return ok({ online: [] });
      if (url.endsWith("/channels/40/members"))
        return ok({
          members: [
            { id: 2, name: "Julie Exemple", online: false, me: false },
            { id: 1, name: "Léa Martin", online: false, me: true },
            { id: 3, name: "Marc Exemple", online: true, me: false },
          ],
        });
      if (url.endsWith("/channel_projects")) return ok({ offered: true, projects: projects });
      if (url.endsWith("/my/messaging/channels") && method === "POST") return ok({ conversation: { location: "canal", id: 40 } }, 201);
      if (url.includes("/search")) {
        const p = new URL(url, "http://exemple.org").searchParams;
        const q = p.get("q") ?? "";
        const results = q.includes("pommes")
          ? [
              { id: 12, excerpt: "…la récolte des Pommes est prévue samedi…", created_at: "2026-12-01T10:12:00Z", root_thread_id: null, in_flow: true, author: { id: 2, name: "Julie Exemple" } },
              { id: 99, excerpt: "Des pommes dans le fil", created_at: "2026-12-01T10:30:00Z", root_thread_id: 11, in_flow: false, author: { id: 3, name: "Marc Exemple" } },
              { id: 13, excerpt: "Des pommes aussi au canal", created_at: "2026-12-01T10:31:00Z", root_thread_id: 11, in_flow: true, author: { id: 2, name: "Julie Exemple" } },
            ].filter((r) => !p.get("author") || String(r.author.id) === p.get("author"))
          : [];
        return ok({ authors: [{ id: 2, name: "Julie Exemple" }, { id: 3, name: "Marc Exemple" }], words: q.split(" "), results: results, cap: false });
      }
      if (url.includes("/threads/11"))
        return ok({ conversation: channel(40).conversation, root: msg(11, "On plante samedi ?"), replies: [msg(99, "Des pommes dans le fil")], tracked: true, concerned: true });
      if (url.includes("/my/messaging/channels/41")) return ok(channel(41));
      return ok(channel(40));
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

const menu = async () => {
  fireEvent.click(await screen.findByRole("button", { name: "Options de la conversation" }));
  return screen.getByRole("menu", { name: "Options de la conversation" });
};

describe("Messagerie : les canaux et la recherche", () => {
  beforeEach(() => window.localStorage.clear());
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("nouveau canal : le projet, puis le nom ; le canal s'ouvre, le focus sur son titre", async () => {
    const calls = stub();
    const router = renderPage("/messaging");
    fireEvent.click(await screen.findByRole("button", { name: "Nouveau canal" }));
    const box = await findDialog("Nouveau canal");
    const project = await within(box).findByRole("combobox", { name: "Équipe ou activité" });
    // Les projets arrivés, le focus passe du titre au choix du projet.
    await waitFor(() => expect(project).toHaveFocus());
    fireEvent.click(project);
    expect(within(box).getAllByRole("option").map((o) => o.textContent)).toEqual(["Choisir une équipe ou une activité…", "Verger d'Erpent", "Forêt comestible de Bossière"]);
    fireEvent.click(within(box).getByRole("button", { name: "Créer le canal" }));
    expect(within(box).getByRole("alert")).toHaveTextContent("Choisis l'équipe ou l'activité du canal.");
    fireEvent.click(project);
    fireEvent.click(within(box).getByRole("option", { name: "Verger d'Erpent" }));
    fireEvent.click(within(box).getByRole("button", { name: "Créer le canal" }));
    expect(within(box).getByRole("alert")).toHaveTextContent("Donne un nom au canal.");
    expect(calls.filter((a) => a.method === "POST" && a.url.endsWith("/my/messaging/channels"))).toHaveLength(0);
    fireEvent.change(within(box).getByRole("textbox", { name: "Nom du canal" }), { target: { value: "Semis" } });
    fireEvent.click(within(box).getByRole("button", { name: "Créer le canal" }));
    await waitFor(() => expect(calls.find((a) => a.method === "POST" && a.url.endsWith("/my/messaging/channels"))?.body).toEqual({ project_id: 4, name: "Semis" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messaging/channel/40"));
    const title = await screen.findByRole("heading", { level: 2, name: /Verger d'Erpent/ });
    await waitFor(() => expect(title).toHaveFocus());
  });

  it("nouveau canal sans projet dont on est membre : l'écran le dit", async () => {
    stub({ projects: [] });
    renderPage("/messaging");
    fireEvent.click(await screen.findByRole("button", { name: "Nouveau canal" }));
    const box = await findDialog("Nouveau canal");
    expect(await within(box).findByText(/Tu n'es membre d'aucune équipe ni activité en cours/)).toBeInTheDocument();
    expect(within(box).queryByRole("button", { name: "Créer le canal" })).toBeNull();
  });

  it("le menu d'un canal : renommer, puis supprimer après confirmation ; la Messagerie l'annonce", async () => {
    const calls = stub();
    const router = renderPage("/messaging/channel/40");
    await screen.findByRole("heading", { level: 2, name: /Verger d'Erpent/ });
    let m = await menu();
    expect(within(m).getAllByRole("menuitem").map((i) => i.textContent)).toEqual(["Ajouter aux favoris", "Mettre en sourdine", "Renommer le canal", "Supprimer le canal"]);
    fireEvent.click(within(m).getByRole("menuitem", { name: "Renommer le canal" }));
    const rename = screen.getByRole("dialog", { name: "Renommer le canal" });
    const field = within(rename).getByRole("textbox", { name: "Nom du canal" });
    expect(field).toHaveValue("Chat");
    fireEvent.change(field, { target: { value: "Organisation" } });
    fireEvent.click(within(rename).getByRole("button", { name: "Renommer" }));
    await waitFor(() => expect(calls.find((a) => a.method === "PATCH" && a.url.endsWith("/my/messaging/channels/40/name"))?.body).toEqual({ name: "Organisation" }));
    expect(await screen.findByText("Canal renommé « Organisation ».")).toBeInTheDocument();

    const confirm = vi.spyOn(window, "confirm").mockReturnValueOnce(false).mockReturnValue(true);
    m = await menu();
    fireEvent.click(within(m).getByRole("menuitem", { name: "Supprimer le canal" }));
    expect(confirm).toHaveBeenCalledWith(
      "Supprimer le canal « Chat » ? Il disparaît de la Messagerie pour tout le monde. Il reste dans la corbeille, d'où il peut être restauré.",
    );
    expect(calls.filter((a) => a.method === "DELETE")).toHaveLength(0);
    m = await menu();
    fireEvent.click(within(m).getByRole("menuitem", { name: "Supprimer le canal" }));
    await waitFor(() => expect(calls.find((a) => a.method === "DELETE")?.url).toMatch(/\/my\/messaging\/channels\/40$/));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messaging"));
    await waitFor(() =>
      expect(screen.getAllByRole("status").map((x) => x.textContent)).toContain("Canal « Chat » supprimé. Il reste dans la corbeille, d'où il peut être restauré."),
    );
    expect(screen.getByRole("heading", { level: 1, name: "Messagerie" })).toHaveFocus();
  });

  it("les projets archivés : cachés dans la colonne, sauf pendant une recherche ou quand l'un est ouvert ; aucun geste de gestion", async () => {
    stub();
    renderPage("/messaging");
    const nav = await screen.findByRole("navigation", { name: "Conversations" });
    await within(nav).findByRole("link", { name: /Verger d'Erpent/ });
    expect(within(nav).queryByRole("heading", { name: "Archivés" })).toBeNull();
    fireEvent.change(within(nav).getByRole("searchbox"), { target: { value: "e" } });
    // Pendant une recherche, tous les canaux archivés qui correspondent.
    expect(within(nav).getByRole("link", { name: /Vieux potager/ })).toBeInTheDocument();
    fireEvent.change(within(nav).getByRole("searchbox"), { target: { value: "pepiniere" } });
    expect(within(nav).getByRole("heading", { name: "Archivés" })).toBeInTheDocument();
    expect(within(nav).getByRole("link", { name: /Ancienne pépinière.*archivé/ })).toBeInTheDocument();
    cleanup();

    renderPage("/messaging/channel/41");
    const nav2 = await screen.findByRole("navigation", { name: "Conversations" });
    expect(await within(nav2).findByRole("link", { name: /Ancienne pépinière/ })).toHaveAttribute("aria-current", "page");
    // Hors recherche, seulement celui qui est ouvert (v1).
    expect(within(nav2).queryByRole("link", { name: /Vieux potager/ })).toBeNull();
    await screen.findByRole("heading", { level: 2, name: /Ancienne pépinière/ });
    // Archivé : ni sourdine, ni renommer, ni supprimer ; la recherche reste.
    expect(screen.queryByRole("button", { name: "Options de la conversation" })).toBeNull();
    expect(screen.getByRole("button", { name: "Rechercher dans ce canal" })).toBeInTheDocument();
  });

  it("chercher dans un canal : les résultats, « De : », et un résultat ouvre la conversation sur le message", async () => {
    const calls = stub();
    const router = renderPage("/messaging/channel/40");
    await screen.findByRole("heading", { level: 2, name: /Verger d'Erpent/ });
    fireEvent.click(screen.getByRole("button", { name: "Rechercher dans ce canal" }));
    const box = await findDialog("Rechercher dans ce canal");
    expect(within(box).getByText("Tape un ou plusieurs mots. Les accents et les majuscules ne comptent pas.")).toBeInTheDocument();
    fireEvent.change(within(box).getByRole("searchbox", { name: "Mots à chercher" }), { target: { value: "pommes" } });
    const list = await within(box).findByRole("list", { name: "Résultats" });
    expect(within(list).getAllByRole("button")).toHaveLength(3);
    await waitFor(() => expect(within(box).getByRole("status")).toHaveTextContent("3 messages."));
    // L'extrait du serveur, les mots trouvés surlignés comme en v1 (casse gardée).
    expect([...list.querySelectorAll("mark")].map((m) => m.textContent)).toEqual(["Pommes", "pommes", "pommes"]);
    expect(within(list).getByRole("button", { name: /Des pommes dans le fil/ })).toHaveTextContent("dans un fil");
    expect(within(list).getByRole("button", { name: /Des pommes aussi au canal/ })).not.toHaveTextContent("dans un fil");
    expect(calls.some((a) => a.url.endsWith("/my/messaging/channels/40/search?q=pommes"))).toBe(true);

    fireEvent.change(within(box).getByRole("combobox", { name: "Auteur" }), { target: { value: "3" } });
    await waitFor(() => expect(within(within(box).getByRole("list", { name: "Résultats" })).getAllByRole("button")).toHaveLength(1));
    fireEvent.change(within(box).getByRole("combobox", { name: "Auteur" }), { target: { value: "" } });
    await waitFor(() => expect(within(within(box).getByRole("list", { name: "Résultats" })).getAllByRole("button")).toHaveLength(3));

    fireEvent.click(within(box).getByRole("button", { name: /récolte des Pommes/ }));
    expect(screen.queryByRole("dialog")).toBeNull();
    await waitFor(() => expect(router.state.location.search).toBe("?message=12"));
    await waitFor(() => expect(document.querySelector('[data-message="12"]')).toHaveFocus());

    // Une réponse dans un fil ouvre le fil, sur ce message.
    fireEvent.click(screen.getByRole("button", { name: "Rechercher dans ce canal" }));
    const still = await findDialog("Rechercher dans ce canal");
    fireEvent.change(within(still).getByRole("searchbox", { name: "Mots à chercher" }), { target: { value: "pommes" } });
    fireEvent.click(await within(still).findByRole("button", { name: /Des pommes dans le fil/ }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messaging/channel/40/thread/11"));
    expect(router.state.location.search).toBe("?message=99");

    // Une réponse envoyée aussi dans le canal s'ouvre dans le canal, au message.
    fireEvent.click(screen.getByRole("button", { name: "Rechercher dans ce canal" }));
    const also = await findDialog("Rechercher dans ce canal");
    fireEvent.change(within(also).getByRole("searchbox", { name: "Mots à chercher" }), { target: { value: "pommes" } });
    fireEvent.click(await within(also).findByRole("button", { name: /Des pommes aussi au canal/ }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messaging/channel/40"));
    expect(router.state.location.search).toBe("?message=13");
  });

  it("chercher depuis le champ de l'en-tête : les résultats tombent dessous, Échap les ferme, un résultat ouvre le message", async () => {
    stub();
    const router = renderPage("/messaging/channel/40");
    await screen.findByRole("heading", { level: 2, name: /Verger d'Erpent/ });
    const zone = screen.getByRole("search");
    const field = within(zone).getByRole("searchbox", { name: "Rechercher dans ce canal" });
    fireEvent.change(field, { target: { value: "pommes" } });
    expect(field).toHaveAttribute("aria-expanded", "true");
    const list = await within(zone).findByRole("list", { name: "Résultats" });
    expect(within(list).getAllByRole("button")).toHaveLength(3);
    fireEvent.keyDown(field, { key: "Escape" });
    expect(within(zone).queryByRole("list", { name: "Résultats" })).toBeNull();
    expect(field).toHaveValue("pommes");
    fireEvent.click(field);
    fireEvent.click(await within(zone).findByRole("button", { name: /récolte des Pommes/ }));
    await waitFor(() => expect(router.state.location.search).toBe("?message=12"));
    expect(within(zone).queryByRole("list", { name: "Résultats" })).toBeNull();
  });

  it("surligner : accents et casse ignorés, le texte gardé tel qu'il est écrit", () => {
    const rendered = (text: string, words: string[]) => {
      const { container } = render(<p>{highlight(text, words)}</p>);
      const marks = [...container.querySelectorAll("mark")].map((m) => m.textContent);
      const all = container.textContent;
      cleanup();
      return { marks, all: all };
    };
    expect(rendered("Voyage en Grèce, GRECE", ["grece"])).toEqual({ marks: ["Grèce", "GRECE"], all: "Voyage en Grèce, GRECE" });
    expect(rendered("Œufs et pépinière", ["pepiniere", "oeufs"]).marks).toEqual(["Œufs", "pépinière"]);
    expect(rendered("Rien", []).marks).toEqual([]);
    expect(rendered("<b>pas du HTML</b> pommes", ["pommes"])).toEqual({ marks: ["pommes"], all: "<b>pas du HTML</b> pommes" });
  });

  it("les membres du canal : visages et nombre dans l'en-tête, la liste en ligne d'abord, Échap referme", async () => {
    stub();
    renderPage("/messaging/channel/40");
    const button = await screen.findByRole("button", { name: "Membres du canal : 3 membres, dont 1 en ligne" });
    fireEvent.click(button);
    const box = screen.getByRole("dialog", { name: /3 membres/ });
    expect(within(box).getAllByRole("listitem").map((li) => li.textContent)).toEqual([
      expect.stringMatching(/Marc Exempleen ligne$/),
      expect.stringMatching(/Julie Exemple$/),
      expect.stringMatching(/Léa Martin \(toi\)$/),
    ]);
    fireEvent.keyDown(box, { key: "Escape" });
    expect(screen.queryByRole("dialog", { name: /3 membres/ })).not.toBeInTheDocument();
    expect(button).toHaveFocus();
  });

  it("une section de la liste se replie, garde la conversation ouverte, et s'en souvient", async () => {
    stub();
    renderPage("/messaging");
    const title = await screen.findByRole("button", { name: "Messages directs" });
    const section = (await screen.findByRole("link", { name: /Verger d'Erpent/ })).closest("section")!;
    const fold = within(section).getAllByRole("button")[0]!;
    expect(fold).toHaveAttribute("aria-expanded", "true");
    fireEvent.click(fold);
    expect(fold).toHaveAttribute("aria-expanded", "false");
    expect(within(section).queryByRole("link", { name: /Verger d'Erpent/ })).not.toBeInTheDocument();
    expect(JSON.parse(window.localStorage.getItem("messagerie-sections-repliees") ?? "[]")).toEqual(["x"]);
    // Une recherche déplie tout.
    fireEvent.change(screen.getByRole("searchbox", { name: "Rechercher un canal ou une personne" }), { target: { value: "verger" } });
    expect(await within(section).findByRole("link", { name: /Verger d'Erpent/ })).toBeInTheDocument();
    expect(title).toHaveAttribute("aria-expanded", "true");
  });
});
