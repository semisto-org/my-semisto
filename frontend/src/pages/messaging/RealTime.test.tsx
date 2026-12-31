import { QueryClientProvider, type QueryClient } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, renderHook, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { COLUMN_IN_DIRECT, REFRESH, type Pane, type Message, type TableOfContents } from "../../api/messaging";
import { replaceConsumer, type Consumer, type Reminders } from "../../lib/cable";
import { WRITTEN_DURING, noteWriting, forgetWritings, writtenSentence, REPEAT_AFTER, useWrittenAnnouncement, useTyping } from "./RealTime";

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
  favorites: [{ location: "canal", id: 40, name: "Verger d'Erpent", project_id: 4, unread: 0, mute: false }],
  qg: null,
  sections: [],
  directs: [{ location: "direct", id: 9, name: "Julie", group: false, participants: [{ id: 2, name: "Julie Exemple" }], unread: 0, mute: false }],
  no_channel: false,
  no_direct_message: false,
  guards_to_process: 0,
  unread_threads: null,
};

const msg = (id: number, body: string): Message => ({
  id, body: body, body_html: `<p>${body}</p>`, edit_body: null, author: { id: 2, name: "Julie Exemple" }, mine: false, created_at: `2026-12-01T10:${String(id).padStart(2, "0")}:00Z`,
  replies: 0, thread_of: null, root_thread_id: null, last_responders: [], last_answer_at: null, guard_id: null, files: [], voice_note: null,
  boosts: [], reply_to: null, editable: false, destroyable: false, previews: [], preview_hideable: false,
});

const THREAD: Pane = {
  conversation: { location: "canal", id: 40, name: "Verger d'Erpent", project: { id: 4, name: "Verger d'Erpent" }, archive: false, read_only: false, mute: false},
  messages: [msg(11, "On plante samedi ?")],
  older: false,
  boundary_id: null,
};

// Un faux consommateur Action Cable : il garde les abonnements, et le test
// joue le serveur en appelant leurs rappels.
type Abo = { identifier: Record<string, unknown>; reminders: Reminders; closed: boolean };
class False implements Consumer {
  subscriptions: Abo[] = [];
  subscribe(identifier: Record<string, unknown>, reminders: Reminders) {
    const a: Abo = { identifier, reminders: reminders, closed: false };
    this.subscriptions.push(a);
    return { close: () => void (a.closed = true) };
  }
  get opened() {
    return this.subscriptions.filter((a) => !a.closed);
  }
  get current() {
    const o = this.opened;
    expect(o).toHaveLength(1);
    return o[0]!;
  }
}

type Call = { url: string; method: string };

// Ce que le serveur rend de la conversation (un test y ajoute un message).
const CURRENT_THREAD: Pane = { ...THREAD };

function stub(thread: Pane = CURRENT_THREAD, status = 200) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      calls.push({ url, method });
      const ok = (body: unknown) => Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok({ messaging: structuredClone(TABLE_OF_CONTENTS) });
      if (url.endsWith("/read") || url.endsWith("/typing")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/mentionables")) return ok({ mentionables: [] });
      if (status !== 200) return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: status }));
      return ok(structuredClone(thread));
    }),
  );
  return calls;
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  const client = makeQueryClient();
  render(
    <QueryClientProvider client={client}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return { router, client };
}

// Le relevé périodique d'une requête, tel que TanStack Query l'applique.
const statement = (client: QueryClient, key: unknown[]) => client.getQueryCache().find({ queryKey: key, exact: true })?.observers[0]?.options.refetchInterval;
const read = (calls: Call[], end: string) => calls.filter((a) => a.method === "GET" && a.url.split("?")[0]!.endsWith(end)).length;

describe("Messagerie : le temps réel", () => {
  let isFalse: False;
  beforeEach(() => {
    window.localStorage.clear();
    isFalse = new False();
    replaceConsumer(isFalse);
  });
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    forgetWritings();
    replaceConsumer({ subscribe: () => ({ close: () => {} }) });
  });

  it("s'abonne à la colonne du hub et à la conversation ouverte ; changer de conversation change d'abonnement", async () => {
    stub();
    const { router } = renderPage("/messaging/channel/40");
    await screen.findByRole("heading", { level: 2, name: /Verger d'Erpent/ });
    await waitFor(() => expect(isFalse.current.identifier).toEqual({ channel: "MessagingChannel", hub_id: 1, location: "canal", id: 40 }));

    await act(() => router.navigate("/messaging/direct/9"));
    await waitFor(() => expect(isFalse.current.identifier).toEqual({ channel: "MessagingChannel", hub_id: 1, location: "direct", id: 9 }));
    expect(isFalse.subscriptions[0]!.closed).toBe(true);

    await act(() => router.navigate("/messaging"));
    await waitFor(() => expect(isFalse.current.identifier).toEqual({ channel: "MessagingChannel", hub_id: 1 }));
  });

  it("le relevé toutes les 10 s s'arrête à la connexion, repart à la coupure, s'arrête de nouveau à la reconnexion", async () => {
    stub();
    const { client } = renderPage("/messaging/channel/40");
    await screen.findByRole("heading", { level: 2, name: /Verger d'Erpent/ });
    const thread = ["messagerie", "session", "fil", "canal", 40];
    const tableOfContents = ["messagerie", "session", "sommaire"];
    await waitFor(() => expect(isFalse.opened).toHaveLength(1));
    expect(statement(client, thread)).toBe(REFRESH);

    act(() => isFalse.current.reminders.connecte?.());
    await waitFor(() => expect(statement(client, thread)).toBe(false));
    // La colonne garde un relevé lent : canaux créés ou renommés par d'autres.
    expect(statement(client, tableOfContents)).toBe(COLUMN_IN_DIRECT);

    act(() => isFalse.current.reminders.disconnected?.());
    await waitFor(() => expect(statement(client, thread)).toBe(REFRESH));
    expect(statement(client, tableOfContents)).toBe(REFRESH);

    act(() => isFalse.current.reminders.connecte?.());
    await waitFor(() => expect(statement(client, thread)).toBe(false));
  });

  it("un refus du serveur laisse le relevé périodique en place", async () => {
    stub();
    const { client } = renderPage("/messaging/channel/40");
    await screen.findByRole("heading", { level: 2, name: /Verger d'Erpent/ });
    await waitFor(() => expect(isFalse.opened).toHaveLength(1));
    act(() => isFalse.current.reminders.refuse?.());
    expect(statement(client, ["messagerie", "session", "fil", "canal", 40])).toBe(REFRESH);
  });

  it("un signal « message » relit la conversation ; un signal « colonne » relit la colonne ; la reconnexion rattrape tout", async () => {
    const calls = stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("On plante samedi ?");
    await waitFor(() => expect(isFalse.opened).toHaveLength(1));
    act(() => isFalse.current.reminders.connecte?.());
    await waitFor(() => expect(read(calls, "/channels/40")).toBeGreaterThanOrEqual(2));

    const thread0 = read(calls, "/channels/40");
    const tableOfContents0 = read(calls, "/my/messaging");
    act(() => isFalse.current.reminders.received({ type: "message", what: "cree", id: 12, root_id: null, in_flow: true }));
    await waitFor(() => expect(read(calls, "/channels/40")).toBe(thread0 + 1));
    expect(read(calls, "/my/messaging")).toBe(tableOfContents0);

    act(() => isFalse.current.reminders.received({ type: "colonne" }));
    await waitFor(() => expect(read(calls, "/my/messaging")).toBe(tableOfContents0 + 1));
  });

  it("« … écrit » : affiché à l'écran, annoncé une fois par personne, pas à chaque signal", async () => {
    stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("On plante samedi ?");
    await waitFor(() => expect(isFalse.opened).toHaveLength(1));
    const received = (who: { id: number; name: string }, id = 40) => act(() => isFalse.current.reminders.received({ type: "ecrit", location: "canal", id, who: who }));

    // Une autre conversation : rien ici.
    received({ id: 2, name: "Julie Exemple" }, 41);
    // La ligne n'existe que pendant qu'on écrit.
    expect(screen.queryByTestId("ecrit")).toBeNull();

    received({ id: 2, name: "Julie Exemple" });
    expect(screen.getByTestId("ecrit")).toHaveTextContent("Julie Exemple écrit…");
    expect(screen.getByTestId("ecrit")).toHaveAttribute("aria-hidden", "true");
    await waitFor(() => expect(screen.getByTestId("annonce-ecrit")).toHaveTextContent("Julie Exemple écrit un message."));

    received({ id: 3, name: "Malik Exemple" });
    expect(screen.getByTestId("ecrit")).toHaveTextContent("Julie Exemple et Malik Exemple écrivent…");
    await waitFor(() => expect(screen.getByTestId("annonce-ecrit")).toHaveTextContent("Malik Exemple écrit un message."));

    // Julie continue : l'écran le montre, le lecteur d'écran n'est pas relancé.
    received({ id: 2, name: "Julie Exemple" });
    expect(screen.getByTestId("annonce-ecrit")).toHaveTextContent("Malik Exemple écrit un message.");
  });

  it("taper dans le champ signale « écrit » au serveur, au plus une fois toutes les 3 s", async () => {
    const calls = stub();
    renderPage("/messaging/channel/40");
    const field = await screen.findByRole("textbox", { name: "Message à Verger d'Erpent" });
    field.innerHTML = "<p>On</p>";
    fireEvent.input(field);
    field.innerHTML = "<p>On y va</p>";
    fireEvent.input(field);
    await waitFor(() => expect(calls.filter((a) => a.method === "POST" && a.url.endsWith("/my/messaging/channels/40/typing"))).toHaveLength(1));
  });

  it("onglet caché : le signal marque la conversation à relire sans la relire ; au retour, elle se relit et annonce", async () => {
    const calls = stub();
    let visibility: DocumentVisibilityState = "visible";
    Object.defineProperty(document, "visibilityState", { configurable: true, get: () => visibility });
    try {
      const { client } = renderPage("/messaging/channel/40");
      await screen.findByText("On plante samedi ?");
      await waitFor(() => expect(isFalse.opened).toHaveLength(1));
      act(() => isFalse.current.reminders.connecte?.());
      await waitFor(() => expect(read(calls, "/channels/40")).toBeGreaterThanOrEqual(2));
      await waitFor(() => expect(client.isFetching()).toBe(0));
      const before = read(calls, "/channels/40");

      visibility = "hidden";
      act(() => isFalse.current.reminders.received({ type: "message", what: "cree", id: 12, root_id: null, in_flow: true }));
      await new Promise((r) => setTimeout(r, 50));
      expect(read(calls, "/channels/40")).toBe(before);
      expect(client.getQueryCache().find({ queryKey: ["messagerie", "session", "fil", "canal", 40] })?.state.isInvalidated).toBe(true);

      CURRENT_THREAD.messages = [...THREAD.messages, msg(12, "Je viens aussi.")];
      visibility = "visible";
      act(() => {
        // TanStack Query écoute `visibilitychange` sur window.
        window.dispatchEvent(new Event("visibilitychange"));
      });
      await waitFor(() => expect(read(calls, "/channels/40")).toBe(before + 1));
      await waitFor(() => expect(screen.getByTestId("annonce-nouveaux")).toHaveTextContent("1 nouveau message de Julie Exemple."));
    } finally {
      delete (document as { visibilityState?: unknown }).visibilityState;
      CURRENT_THREAD.messages = THREAD.messages;
    }
  });

  it("une conversation introuvable (404) : l'abonnement ne suit plus que la colonne", async () => {
    stub(THREAD, 404);
    renderPage("/messaging/channel/40");
    await waitFor(() => expect(isFalse.opened.length).toBeGreaterThanOrEqual(1));
    await waitFor(() => expect(isFalse.current.identifier).toEqual({ channel: "MessagingChannel", hub_id: 1 }));
  });

  it("la colonne : un point « écrit » sur la ligne de la conversation où l'on écrit", async () => {
    stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("On plante samedi ?");
    await waitFor(() => expect(isFalse.opened).toHaveLength(1));
    const nav = screen.getByRole("navigation", { name: "Conversations" });
    expect(within(nav).queryByTestId("ecrit-colonne")).toBeNull();
    act(() => isFalse.current.reminders.received({ type: "ecrit", location: "direct", id: 9, who: { id: 2, name: "Julie Exemple" } }));
    expect(within(nav).getByRole("link", { name: /Julie.*\(Julie Exemple écrit…\)/ })).toBeInTheDocument();
  });
});

describe("« … écrit » : l'échéance", () => {
  afterEach(() => {
    forgetWritings();
    vi.useRealTimers();
  });

  it("s'éteint 6 s après le dernier signal", () => {
    vi.useFakeTimers();
    const { result } = renderHook(() => useTyping("direct", 9));
    act(() => noteWriting("direct", 9, { id: 2, name: "Julie Exemple" }));
    expect(result.current).toEqual(["Julie Exemple"]);
    act(() => vi.advanceTimersByTime(WRITTEN_DURING - 1_000));
    act(() => noteWriting("direct", 9, { id: 2, name: "Julie Exemple" }));
    act(() => vi.advanceTimersByTime(WRITTEN_DURING - 1_000));
    expect(result.current).toEqual(["Julie Exemple"]);
    act(() => vi.advanceTimersByTime(1_000));
    expect(result.current).toEqual([]);
  });

  it("l'annonce : la même personne qui écrit encore 30 s plus tard est annoncée de nouveau", () => {
    vi.useFakeTimers();
    const { result } = renderHook(() => useWrittenAnnouncement("direct", 9));
    act(() => noteWriting("direct", 9, { id: 2, name: "Julie Exemple" }));
    act(() => vi.advanceTimersByTime(60));
    expect(result.current).toBe("Julie Exemple écrit un message.");
    act(() => vi.advanceTimersByTime(WRITTEN_DURING + 1_000));
    act(() => noteWriting("direct", 9, { id: 2, name: "Julie Exemple" }));
    act(() => vi.advanceTimersByTime(60));
    expect(result.current).toBe("Julie Exemple écrit un message.");
    act(() => vi.advanceTimersByTime(REPEAT_AFTER));
    act(() => noteWriting("direct", 9, { id: 2, name: "Julie Exemple" }));
    // Vidée d'abord, puis la même phrase : le lecteur d'écran la redit.
    expect(result.current).toBe("");
    act(() => vi.advanceTimersByTime(60));
    expect(result.current).toBe("Julie Exemple écrit un message.");
  });

  it("la phrase visible", () => {
    expect(writtenSentence([])).toBe("");
    expect(writtenSentence(["Julie"])).toBe("Julie écrit…");
    expect(writtenSentence(["Julie", "Malik"])).toBe("Julie et Malik écrivent…");
    expect(writtenSentence(["Julie", "Malik", "Sam"])).toBe("Plusieurs personnes écrivent…");
  });
});
