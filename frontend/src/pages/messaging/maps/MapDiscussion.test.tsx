import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { MapDiscussion, MapMessage, MapRoom, MapRooms } from "../../../api/mapRooms";
import { EMPTY_TABLE_OF_CONTENTS } from "../../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};
const URL_7 = "https://terranova.exemple.org/messages/maps/7";
const FIELD = { type: "Polygon", coordinates: [[[4.9, 50.3], [4.91, 50.3], [4.91, 50.31], [4.9, 50.3]]] };

const room = (id: number, name: string, o: Partial<MapRoom> = {}): MapRoom => ({
  id, name, address: null, open: true, outline: FIELD, unread: 0, mentions: 0, last: null, client: null, url: `https://terranova.exemple.org/messages/maps/${id}`, ...o,
});
const ROOMS: MapRooms = {
  state: "ready", team: "Semisto Demo",
  rooms: [room(8, "Jardin de l'Abbaye"), room(7, "Verger du Moulin", { unread: 2, mentions: 1, last: { author: "Lou Demo", mine: false, excerpt: "Oui", at: "2026-12-01T10:00:00Z" } })],
};

const message = (id: number, body: string, o: Partial<MapMessage> = {}): MapMessage => ({
  id, parent_id: null, deleted: false, body, author: { id: 2, name: "Lou Demo" }, mine: false, client: false, by_email: false, can_edit: false, can_delete: false, created_at: `2026-12-01T10:${String(id).padStart(2, "0")}:00Z`,
  edited: false, mentions: [], elements: [], location: null, applause: { count: 0, mine: false, names: [] }, voice: null, photo: null, document: null, to_check_on_site: null, ...o,
});
const DISCUSSION: MapDiscussion = {
  map: { id: 7, name: "Verger du Moulin", open: true, files: true, url: URL_7 }, people: [{ name: "Lou Demo", handle: "lou", agent: false }], guests: null, level: "all", last_read_at: "2026-12-01T10:15:00Z", older: false,
  messages: [
    message(10, "L'eau stagne **encore** ici.", { location: [4.905, 50.302], elements: [{ id: 3, name: "Le bas du pré", url: "https://terranova.exemple.org/maps/7?feature=3" }] }),
    message(11, "Merci !", { mine: true, can_edit: true, can_delete: true, author: { id: 1, name: "Léa Martin" }, applause: { count: 2, mine: false, names: ["Lou Demo", "Sam Demo"] } }),
    message(12, "Bonne idée", { parent_id: 11 }),
    message(13, "Je regarde demain", { parent_id: 11 }),
    message(20, "", { voice: { seconds: 65, peaks: [10, 80, 40] } }),
  ],
};

type Answers = { maps?: MapRooms; discussion?: MapDiscussion | { status: number; code: string }; older?: MapDiscussion; write?: (request: { method: string; url: string; body: Record<string, unknown> }) => [unknown, number] };
function stub({ maps = ROOMS, discussion = DISCUSSION, older, write }: Answers = {}) {
  const calls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push(`${init?.method ?? "GET"} ${url}`);
      const ok = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok(EMPTY_TABLE_OF_CONTENTS);
      if (url.endsWith("/my/messaging/maps")) return ok({ map_rooms: maps });
      if (write && init?.method && init.method !== "GET" && /\/maps\/7(\/client)?\/messages/.test(url)) {
        const [body, status] = write({ method: init.method, url, body: init.body ? JSON.parse(String(init.body)) : {} });
        return status === 204 ? Promise.resolve(new Response(null, { status })) : ok(body, status);
      }
      if (url.endsWith("/read")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.includes("?before=")) return ok(older);
      if (url.endsWith("/voice")) return ok({ url: "https://fichiers.exemple.org/voix.m4a" });
      if (/\/my\/messaging\/maps\/7(\/client)?\/messages/.test(url)) return "status" in discussion ? ok({ error: { code: discussion.code } }, discussion.status) : ok(discussion);
      return ok({});
    }),
  );
  return calls;
}

function open(at: string) {
  const router = createMemoryRouter(routes, { initialEntries: [at] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Projets de design, dans la Messagerie", () => {
  beforeEach(() => window.localStorage.clear());
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("lists the maps, the unread ones on top too, counted on the entry of the Messagerie", async () => {
    stub();
    open("/messaging");
    const section = await screen.findByTestId("map-rooms");
    const rows = within(section).getAllByRole("link");
    expect(rows.map((r) => r.getAttribute("title"))).toEqual(["Verger du Moulin", "Jardin de l'Abbaye"]);
    expect(rows[0]).toHaveAttribute("href", "/messaging/maps/7");
    expect(within(rows[0]!).getByText("2 messages non lus, 1 mention")).toBeInTheDocument();
    const unread = screen.getByRole("region", { name: "Non lus" });
    expect(within(unread).getByTitle("Verger du Moulin")).toBeInTheDocument();
    expect(within(unread).queryByTitle("Jardin de l'Abbaye")).toBeNull();
    expect((await screen.findAllByRole("link", { name: "Messagerie, 2 non lus" })).length).toBeGreaterThan(0);

    fireEvent.change(screen.getByRole("searchbox", { name: "Rechercher un canal ou une personne" }), { target: { value: "abbaye" } });
    expect(within(screen.getByTestId("map-rooms")).getAllByRole("link")).toHaveLength(1);
  });

  it("folds a long list after thirty", async () => {
    stub({ maps: { state: "ready", rooms: Array.from({ length: 40 }, (_, i) => room(i + 1, `Projet ${String(i + 1).padStart(2, "0")}`)) } });
    open("/messaging");
    const section = within(await screen.findByTestId("map-rooms"));
    expect(section.getAllByRole("link")).toHaveLength(30);
    fireEvent.click(section.getByRole("button", { name: "Voir les 40 projets" }));
    expect(section.getAllByRole("link")).toHaveLength(40);
  });

  it("says nothing to a hub without a team, and why to a member Terranova does not know", async () => {
    stub({ maps: { state: "off", rooms: [] } });
    open("/messaging");
    await screen.findByText("Aucun message direct pour l'instant.");
    expect(screen.queryByTestId("map-rooms")).toBeNull();
    cleanup();

    stub({ maps: { state: "unknown_member", rooms: [] } });
    open("/messaging");
    const section = within(await screen.findByTestId("map-rooms"));
    expect(section.getByText(/Terranova ne te reconnaît pas/)).toBeInTheDocument();
    expect(section.getByRole("link", { name: "Voir mes adresses" })).toHaveAttribute("href", "/account/password");
    cleanup();

    stub({ maps: { state: "unknown_member", email_unproven: true, rooms: [] } });
    open("/messaging");
    expect(await screen.findByText(/n'est pas encore confirmée/)).toBeInTheDocument();
  });

  it("shows the discussion, its places and the field to answer, and marks it read", async () => {
    const calls = stub();
    open("/messaging/maps/7");
    const talk = within(await screen.findByRole("region", { name: "Messages de Verger du Moulin" }));
    expect(talk.getByText("encore").tagName).toBe("STRONG");
    expect(talk.getByRole("link", { name: /Le bas du pré/ })).toHaveAttribute("href", `${URL_7}?message=10`);
    expect(talk.getByText("Toi")).toBeInTheDocument();
    expect(talk.getByRole("button", { name: "Applaudi par Lou Demo, Sam Demo. Applaudir" })).toBeInTheDocument();
    expect(talk.queryByText("Bonne idée")).toBeNull();
    expect(talk.getByText("Nouveaux messages")).toBeInTheDocument();
    expect(await talk.findByRole("button", { name: "Écouter la note vocale de Lou Demo, 1:05" })).toBeInTheDocument();
    expect(screen.getByRole("complementary", { name: "On parle de ces endroits" })).toBeInTheDocument();
    expect(screen.getByRole("textbox", { name: "Message sur Verger du Moulin" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Ouvrir la carte" })).toHaveAttribute("href", "https://terranova.exemple.org/maps/7");
    await waitFor(() => expect(calls).toContain("POST /api/v1/my/messaging/maps/7/read"));
    // Read: nothing left on its row.
    await waitFor(() => expect(screen.queryByText("2 messages non lus, 1 mention")).toBeNull());
  });

  it("opens a thread beside it, and gives the focus back when it closes", async () => {
    stub();
    const router = open("/messaging/maps/7");
    fireEvent.click(await screen.findByRole("link", { name: /2 réponses/ }));
    expect(router.state.location.pathname).toBe("/messaging/maps/7/thread/11");
    const thread = await screen.findByRole("complementary", { name: "Fil" });
    expect(within(thread).getByRole("heading", { name: "Fil" })).toHaveFocus();
    expect(within(thread).getByText("Je regarde demain")).toBeInTheDocument();
    expect(within(thread).getByRole("textbox", { name: "Répondre dans le fil" })).toBeInTheDocument();
    fireEvent.keyDown(thread, { key: "Escape" });
    await waitFor(() => expect(router.state.location.pathname).toBe("/messaging/maps/7"));
    await waitFor(() => expect(screen.getByRole("link", { name: /2 réponses/ })).toHaveFocus());
  });

  const type = (field: HTMLElement, html: string) => {
    field.innerHTML = html;
    fireEvent.input(field);
  };

  it("writes on the map, and keeps the words when Terranova refuses them", async () => {
    const sent: Record<string, unknown>[] = [];
    stub({
      write: ({ body }) => {
        sent.push(body);
        return sent.length === 1 ? [{ error: { code: "unreachable" } }, 502] : [{ message: message(30, String(body.body), { mine: true }) }, 201];
      },
    });
    open("/messaging/maps/7");
    const field = await screen.findByRole("textbox", { name: "Message sur Verger du Moulin" });
    type(field, "<p>On plante <strong>samedi</strong></p>");
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    expect(await screen.findByText(/Ton message n'est pas parti. Terranova ne répond pas/)).toBeInTheDocument();
    expect(field).toHaveTextContent("On plante samedi");
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    expect((await screen.findByText("samedi", { selector: "ol strong" })).tagName).toBe("STRONG");
    expect(field).toHaveTextContent("");
    expect(sent[0]).toMatchObject({ body: "On plante **samedi**", parent_id: null });
    // The same message sent again: Terranova recognises it.
    expect(sent[1]).toEqual(sent[0]);
  });

  it("answers in the thread of any message, applauds, edits and deletes", async () => {
    vi.stubGlobal("confirm", () => true);
    const asked: string[] = [];
    stub({
      write: ({ method, url, body }) => {
        asked.push(`${method} ${url.split("/maps/7")[1]} ${JSON.stringify({ ...body, key: undefined })}`);
        if (method === "DELETE" && !url.endsWith("applause")) return [null, 204];
        if (url.endsWith("applause")) return [{ message: message(10, "L'eau stagne", { applause: { count: 1, mine: true, names: ["Léa Martin"] } }) }, 200];
        return [{ message: message(method === "PATCH" ? 11 : 31, String(body.body), { mine: true, parent_id: method === "PATCH" ? null : 10, can_edit: true, can_delete: true }) }, 200];
      },
    });
    const router = open("/messaging/maps/7");
    const choose = async (menu: string, item: string) => {
      fireEvent.click(await screen.findByRole("button", { name: menu }));
      fireEvent.click(screen.getByRole("menuitem", { name: item }));
    };
    await screen.findAllByRole("button", { name: "Actions sur le message de Lou Demo" });
    fireEvent.click(screen.getAllByRole("button", { name: "Actions sur le message de Lou Demo" })[0]!);
    // Someone else's message is neither edited nor deleted.
    expect(screen.queryByRole("menuitem", { name: "Modifier" })).toBeNull();
    fireEvent.click(screen.getByRole("menuitem", { name: "Applaudir" }));
    expect(await screen.findByRole("button", { name: "Applaudi par Léa Martin. Retirer ton applaudissement" })).toHaveAttribute("aria-pressed", "true");

    await choose("Actions sur ton message", "Modifier");
    const editor = screen.getByRole("textbox", { name: "Modifier ton message" });
    type(editor, "<p>Merci à toi</p>");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.queryByRole("textbox", { name: "Modifier ton message" })).toBeNull());
    await choose("Actions sur ton message", "Supprimer");
    await waitFor(() => expect(asked.at(-1)).toBe("DELETE /messages/11 {}"));

    fireEvent.click(screen.getAllByRole("button", { name: "Actions sur le message de Lou Demo" })[0]!);
    fireEvent.click(screen.getByRole("menuitem", { name: "Répondre dans le fil" }));
    expect(router.state.location.pathname).toBe("/messaging/maps/7/thread/10");
    const thread = within(await screen.findByRole("complementary", { name: "Fil" }));
    const field = thread.getByRole("textbox", { name: "Répondre dans le fil" });
    expect(field).toHaveFocus();
    type(field, "<p>@lou\u00a0je passe</p>");
    fireEvent.click(thread.getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(asked.at(-1)).toBe('POST /messages {"body":"@lou je passe","parent_id":10}'));
    expect(asked.slice(0, 2)).toEqual(["POST /messages/10/applause {}", 'PATCH /messages/11 {"body":"Merci à toi"}']);
  });

  it("says what reaches me, for both apps, with the arrows of the keyboard too", async () => {
    const calls = stub();
    open("/messaging/maps/7");
    const bell = await screen.findByRole("button", { name: "Notifications de Verger du Moulin : tous les messages" });
    fireEvent.click(bell);
    const choices = await screen.findAllByRole("menuitemradio");
    expect(choices.map((c) => c.getAttribute("aria-checked"))).toEqual(["true", "false", "false"]);
    expect(choices[0]).toHaveFocus();
    fireEvent.keyDown(choices[0]!, { key: "ArrowDown" });
    expect(choices[1]).toHaveFocus();
    fireEvent.click(choices[1]!);
    expect(await screen.findByRole("button", { name: "Notifications de Verger du Moulin : seulement mes mentions" })).toBeInTheDocument();
    expect(calls).toContain("PUT /api/v1/my/messaging/maps/7/level");
  });

  it("offers no file to who may not join any", async () => {
    stub({ discussion: { ...DISCUSSION, map: { ...DISCUSSION.map, files: false } } });
    open("/messaging/maps/7");
    await screen.findByRole("textbox", { name: "Message sur Verger du Moulin" });
    expect(screen.queryByRole("button", { name: "Joindre un fichier" })).toBeNull();
  });

  it("goes further back on demand, and reads a closed project only", async () => {
    stub({
      discussion: { ...DISCUSSION, older: true, map: { ...DISCUSSION.map, open: false } },
      older: { ...DISCUSSION, older: false, messages: [message(1, "Le tout premier")] },
    });
    open("/messaging/maps/7");
    fireEvent.click(await screen.findByRole("button", { name: "Afficher les messages plus anciens" }));
    expect(await screen.findByText("Le tout premier")).toBeInTheDocument();
    expect(screen.getByText("Début de la discussion.")).toBeInTheDocument();
    expect(screen.getByText(/Ce projet est clos/)).toBeInTheDocument();
    expect(screen.queryByRole("textbox", { name: "Message sur Verger du Moulin" })).toBeNull();
    expect(screen.queryByRole("button", { name: /^Actions sur/ })).toBeNull();
  });

  it("says when the discussion is not theirs", async () => {
    stub({ discussion: { status: 404, code: "not_found" } });
    open("/messaging/maps/7");
    expect(await screen.findByRole("heading", { name: "Discussion introuvable" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
  });

  it("opens in the side panel of any page", async () => {
    stub();
    open("/nulle-part");
    fireEvent.click((await screen.findAllByRole("link", { name: "Messagerie, 2 non lus" }))[0]!);
    const panel = within(await screen.findByRole("dialog", { name: "Messagerie" }));
    expect(await panel.findByRole("heading", { name: "Verger du Moulin" })).toBeInTheDocument();
    expect(panel.getByRole("link", { name: "Ouvrir en grand" })).toHaveAttribute("href", "/messaging/maps/7");
    fireEvent.click(panel.getByRole("button", { name: /Conversations/ }));
    expect(await panel.findByTestId("map-rooms")).toBeInTheDocument();
  });

  describe("« Avec le client »", () => {
    const CLIENT_URL = `${URL_7}/client`;
    const WITH_CLIENT: MapRooms = {
      state: "ready", team: "Semisto Demo",
      rooms: [room(7, "Verger du Moulin", { client: { people: ["Nora Exemple"], open: true, unread: 1, mentions: 0, last: { author: "Nora Exemple", mine: false, excerpt: "Oui", at: "2026-12-02T10:00:00Z" }, url: CLIENT_URL } })],
    };
    const EXCHANGE: MapDiscussion = {
      ...DISCUSSION, map: { ...DISCUSSION.map, url: CLIENT_URL },
      guests: [{ id: 3, name: "Nora Exemple", emails: true, last_read_at: null }],
      messages: [message(30, "Oui, chaque hiver", { author: { id: -3, name: "Nora Exemple" }, client: true, by_email: true })],
    };

    it("gives a client's words their own line, and keeps the project on its team", async () => {
      stub({ maps: WITH_CLIENT });
      open("/messaging");
      const unread = await screen.findByRole("region", { name: "Non lus" });
      const line = within(unread).getByTitle("Verger du Moulin");
      expect(line).toHaveAttribute("href", "/messaging/maps/7/client");
      expect(within(line).getByText("Client")).toBeInTheDocument();
      expect(within(screen.getByTestId("map-rooms")).getByTitle("Verger du Moulin")).toHaveAttribute("href", "/messaging/maps/7");
    });

    it("says who reads, on its own address", async () => {
      const calls = stub({ maps: WITH_CLIENT, discussion: EXCHANGE });
      open("/messaging/maps/7/client");
      expect(await screen.findByTestId("client-banner")).toHaveTextContent("Nora lit cette conversation.");
      const sides = screen.getByRole("navigation", { name: "Avec qui" });
      expect(within(sides).getByRole("link", { name: "Avec le client" })).toHaveAttribute("aria-current", "page");
      expect(within(sides).getByRole("link", { name: "Équipe" })).toHaveAttribute("href", "/messaging/maps/7");
      expect(screen.getByText("Répondu par e-mail")).toBeInTheDocument();
      expect(screen.getByRole("textbox", { name: "Message à Nora, sur Verger du Moulin" })).toBeInTheDocument();
      expect(screen.getAllByRole("link", { name: /Ouvrir la carte/ })[0]).toHaveAttribute("href", "https://terranova.exemple.org/maps/7");
      await waitFor(() => expect(calls.some((c) => c.startsWith("POST") && c.endsWith("/my/messaging/maps/7/client/read"))).toBe(true));
      expect(calls.some((c) => c.endsWith("/my/messaging/maps/7/messages"))).toBe(false);
    });

    it("takes back what was just sent, and gives the words back", async () => {
      const wrote: string[] = [];
      stub({
        maps: WITH_CLIENT, discussion: EXCHANGE,
        write: ({ method, url, body }) => {
          wrote.push(`${method} ${url.replace(/^.*\/my\//, "")}`);
          return method === "DELETE" ? [null, 204] : [{ message: message(31, String(body.body), { mine: true, can_delete: true, author: { id: 1, name: "Léa Martin" } }) }, 201];
        },
      });
      open("/messaging/maps/7/client");
      const field = await screen.findByRole("textbox", { name: "Message à Nora, sur Verger du Moulin" });
      field.innerHTML = "Trop vite";
      fireEvent.input(field);
      fireEvent.click(screen.getByRole("button", { name: "Envoyer à Nora" }));
      const undo = await screen.findByRole("button", { name: /Annuler l'envoi/ });
      expect(field).toHaveTextContent("");
      fireEvent.click(undo);
      await waitFor(() => expect(field).toHaveTextContent("Trop vite"));
      expect(wrote).toEqual(["POST messaging/maps/7/client/messages", "DELETE messaging/maps/7/client/messages/31"]);
      expect(screen.queryByRole("button", { name: /Annuler l'envoi/ })).toBeNull();
    });

    it("offers no field while nobody reads there", async () => {
      stub({ maps: WITH_CLIENT, discussion: { ...EXCHANGE, guests: [], messages: [] } });
      open("/messaging/maps/7/client");
      expect(await screen.findByRole("link", { name: "Invite le client dans Terranova" })).toHaveAttribute("href", CLIENT_URL);
      expect(screen.queryByRole("textbox", { name: /Message/ })).toBeNull();
    });
  });
});
