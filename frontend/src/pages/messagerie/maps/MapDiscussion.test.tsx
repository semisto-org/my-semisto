import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { MapDiscussion, MapMessage, MapRoom, MapRooms } from "../../../api/mapRooms";
import { SOMMAIRE_VIDE } from "../../../test/sommaireVide";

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
  id, name, address: null, open: true, outline: FIELD, unread: 0, mentions: 0, last: null, url: `https://terranova.exemple.org/messages/maps/${id}`, ...o,
});
const ROOMS: MapRooms = {
  state: "ready", team: "Semisto Demo",
  rooms: [room(8, "Jardin de l'Abbaye"), room(7, "Verger du Moulin", { unread: 2, mentions: 1, last: { author: "Lou Demo", mine: false, excerpt: "Oui", at: "2026-12-01T10:00:00Z" } })],
};

const message = (id: number, body: string, o: Partial<MapMessage> = {}): MapMessage => ({
  id, parent_id: null, deleted: false, body, author: { id: 2, name: "Lou Demo" }, mine: false, created_at: `2026-12-01T10:${String(id).padStart(2, "0")}:00Z`,
  edited: false, mentions: [], elements: [], location: null, applause: { count: 0, mine: false, names: [] }, voice: null, photo: null, document: null, to_check_on_site: null, ...o,
});
const DISCUSSION: MapDiscussion = {
  map: { id: 7, name: "Verger du Moulin", open: true, url: URL_7 }, last_read_at: "2026-12-01T10:15:00Z", older: false,
  messages: [
    message(10, "L'eau stagne **encore** ici.", { location: [4.905, 50.302], elements: [{ id: 3, name: "Le bas du pré", url: "https://terranova.exemple.org/maps/7?feature=3" }] }),
    message(11, "Merci !", { mine: true, author: { id: 1, name: "Léa Martin" }, applause: { count: 2, mine: false, names: ["Lou Demo", "Sam Demo"] } }),
    message(12, "Bonne idée", { parent_id: 11 }),
    message(13, "Je regarde demain", { parent_id: 11 }),
    message(20, "", { voice: { seconds: 65, peaks: [10, 80, 40] } }),
  ],
};

type Answers = { maps?: MapRooms; discussion?: MapDiscussion | { status: number; code: string }; older?: MapDiscussion };
function stub({ maps = ROOMS, discussion = DISCUSSION, older }: Answers = {}) {
  const calls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push(`${init?.method ?? "GET"} ${url}`);
      const ok = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok(SOMMAIRE_VIDE);
      if (url.endsWith("/my/messaging/maps")) return ok({ map_rooms: maps });
      if (url.endsWith("/read")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.includes("?before=")) return ok(older);
      if (url.endsWith("/voice")) return ok({ url: "https://fichiers.exemple.org/voix.m4a" });
      if (url.includes("/my/messaging/maps/7/messages")) return "status" in discussion ? ok({ error: { code: discussion.code } }, discussion.status) : ok(discussion);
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
    open("/messagerie");
    const section = await screen.findByTestId("map-rooms");
    const rows = within(section).getAllByRole("link");
    expect(rows.map((r) => r.getAttribute("title"))).toEqual(["Verger du Moulin", "Jardin de l'Abbaye"]);
    expect(rows[0]).toHaveAttribute("href", "/messagerie/maps/7");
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
    open("/messagerie");
    const section = within(await screen.findByTestId("map-rooms"));
    expect(section.getAllByRole("link")).toHaveLength(30);
    fireEvent.click(section.getByRole("button", { name: "Voir les 40 projets" }));
    expect(section.getAllByRole("link")).toHaveLength(40);
  });

  it("says nothing to a hub without a team, and why to a member Terranova does not know", async () => {
    stub({ maps: { state: "off", rooms: [] } });
    open("/messagerie");
    await screen.findByText("Aucun message direct pour l'instant.");
    expect(screen.queryByTestId("map-rooms")).toBeNull();
    cleanup();

    stub({ maps: { state: "unknown_member", rooms: [] } });
    open("/messagerie");
    const section = within(await screen.findByTestId("map-rooms"));
    expect(section.getByText(/Terranova ne te reconnaît pas/)).toBeInTheDocument();
    expect(section.getByRole("link", { name: "Voir mes adresses" })).toHaveAttribute("href", "/account/password");
    cleanup();

    stub({ maps: { state: "unknown_member", email_unproven: true, rooms: [] } });
    open("/messagerie");
    expect(await screen.findByText(/n'est pas encore confirmée/)).toBeInTheDocument();
  });

  it("shows the discussion, its places and where to answer, and marks it read", async () => {
    const calls = stub();
    open("/messagerie/maps/7");
    const talk = within(await screen.findByRole("region", { name: "Messages de Verger du Moulin" }));
    expect(talk.getByText("encore").tagName).toBe("STRONG");
    expect(talk.getByRole("link", { name: /Le bas du pré/ })).toHaveAttribute("href", `${URL_7}?message=10`);
    expect(talk.getByText("Toi")).toBeInTheDocument();
    expect(talk.getByText(/Applaudi par Lou Demo, Sam Demo/)).toBeInTheDocument();
    expect(talk.queryByText("Bonne idée")).toBeNull();
    expect(talk.getByText("Nouveaux messages")).toBeInTheDocument();
    expect(await talk.findByRole("button", { name: "Écouter la note vocale de Lou Demo, 1:05" })).toBeInTheDocument();
    expect(screen.getByRole("complementary", { name: "On parle de ces endroits" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Répondre dans Terranova" })).toHaveAttribute("href", URL_7);
    expect(screen.getByRole("link", { name: "Ouvrir la carte" })).toHaveAttribute("href", "https://terranova.exemple.org/maps/7");
    await waitFor(() => expect(calls).toContain("POST /api/v1/my/messaging/maps/7/read"));
    // Read: nothing left on its row.
    await waitFor(() => expect(screen.queryByText("2 messages non lus, 1 mention")).toBeNull());
  });

  it("opens a thread beside it, and gives the focus back when it closes", async () => {
    stub();
    const router = open("/messagerie/maps/7");
    fireEvent.click(await screen.findByRole("link", { name: /2 réponses/ }));
    expect(router.state.location.pathname).toBe("/messagerie/maps/7/thread/11");
    const thread = await screen.findByRole("complementary", { name: "Fil" });
    expect(within(thread).getByRole("heading", { name: "Fil" })).toHaveFocus();
    expect(within(thread).getByText("Je regarde demain")).toBeInTheDocument();
    expect(within(thread).getByRole("link", { name: "Répondre dans Terranova" })).toHaveAttribute("href", `${URL_7}?message=11`);
    fireEvent.keyDown(thread, { key: "Escape" });
    await waitFor(() => expect(router.state.location.pathname).toBe("/messagerie/maps/7"));
    await waitFor(() => expect(screen.getByRole("link", { name: /2 réponses/ })).toHaveFocus());
  });

  it("goes further back on demand, and reads a closed project only", async () => {
    stub({
      discussion: { ...DISCUSSION, older: true, map: { ...DISCUSSION.map, open: false } },
      older: { ...DISCUSSION, older: false, messages: [message(1, "Le tout premier")] },
    });
    open("/messagerie/maps/7");
    fireEvent.click(await screen.findByRole("button", { name: "Afficher les messages plus anciens" }));
    expect(await screen.findByText("Le tout premier")).toBeInTheDocument();
    expect(screen.getByText("Début de la discussion.")).toBeInTheDocument();
    expect(screen.getByText(/Ce projet est clos/)).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Répondre dans Terranova" })).toBeNull();
  });

  it("says when the discussion is not theirs", async () => {
    stub({ discussion: { status: 404, code: "not_found" } });
    open("/messagerie/maps/7");
    expect(await screen.findByRole("heading", { name: "Discussion introuvable" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
  });

  it("opens in the side panel of any page", async () => {
    stub();
    open("/nulle-part");
    fireEvent.click((await screen.findAllByRole("link", { name: "Messagerie, 2 non lus" }))[0]!);
    const panel = within(await screen.findByRole("dialog", { name: "Messagerie" }));
    expect(await panel.findByRole("heading", { name: "Verger du Moulin" })).toBeInTheDocument();
    expect(panel.getByRole("link", { name: "Ouvrir en grand" })).toHaveAttribute("href", "/messagerie/maps/7");
    fireEvent.click(panel.getByRole("button", { name: /Conversations/ }));
    expect(await panel.findByTestId("map-rooms")).toBeInTheDocument();
  });
});
