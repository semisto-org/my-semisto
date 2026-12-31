import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Pane, DiscussionThread, FollowedThread, Guard, Message } from "../../api/messaging";
import { waitFocus } from "../../test/waitFor";

// Les fils de discussion et les « Gardés de côté » : le panneau d'un fil, la
// vue « Fils », la vue « Gardés de côté » et la marque posée depuis le menu ···.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};
const TABLE_OF_CONTENTS = {
  hub: { id: 1, name: "Semisto Wallonie" }, unread: [], favorites: [], qg: null, sections: [],
  directs: [], no_channel: false, no_direct_message: false, guards_to_process: 1, unread_threads: 2,
};
const JULIE = { id: 2, name: "Julie Exemple" };
const LEA = { id: 1, name: "Léa Martin" };

const msg = (id: number, body: string, extra: Partial<Message> = {}): Message => ({
  id, body: body, body_html: `<p>${body}</p>`, edit_body: null, author: JULIE, mine: false, created_at: `2026-12-01T10:${String(id).padStart(2, "0")}:00Z`,
  replies: 0, thread_of: null, root_thread_id: null, last_responders: [], last_answer_at: null, guard_id: null, files: [], voice_note: null,
  boosts: [], reply_to: null, editable: false, destroyable: false, previews: [], preview_hideable: false, ...extra,
});

const CONVERSATION = { location: "canal" as const, id: 40, name: "Verger d'Erpent", project: { id: 4, name: "Verger d'Erpent" }, archive: false, read_only: false, mute: false};

const CHANNEL: Pane = {
  conversation: CONVERSATION,
  messages: [
    msg(11, "On plante samedi ?", { replies: 2, last_responders: [LEA, JULIE], last_answer_at: "2026-12-01T11:00:00Z" }),
    msg(12, "Je prends la bêche.", { thread_of: "Julie", root_thread_id: 11 }),
    msg(13, "Les tuteurs sont là."),
  ],
  older: false,
  boundary_id: null,
};

const DISCUSSION: DiscussionThread = {
  conversation: CONVERSATION,
  root: CHANNEL.messages[0]!,
  replies: [msg(12, "Je prends la bêche.", { thread_of: "Julie", root_thread_id: 11, author: LEA, mine: true }), msg(14, "Et moi les gants.", { root_thread_id: 11 })],
  tracked: true,
  concerned: true,
};

const THREADS: FollowedThread[] = [
  { location: "canal", conversation_id: 40, name: "Verger d'Erpent", root_id: 11, author: JULIE, short_author: "Julie", excerpt: "On plante samedi ?", replies: 2, latest: "2026-12-01T11:00:00Z", unread: 2 },
  { location: "direct", conversation_id: 9, name: "Julie", root_id: 31, author: LEA, short_author: "Léa", excerpt: "Le devis ?", replies: 1, latest: "2026-11-30T09:00:00Z", unread: 0 },
];

const guard = (id: number, extra: Partial<Guard> = {}): Guard => ({
  id, kind: "campfire", message_id: 13, channel_id: 40, channel_name: "Verger d'Erpent", thread_root_id: null, excerpt: "Les tuteurs sont là.",
  author: "Julie", message_created_at: "2026-12-01T10:13:00Z", completed: false, completed_at: null, personal_reminder_id: null, ...extra,
});

type Call = { url: string; method: string; body: unknown };

function stub({ discussion = DISCUSSION, saved_items: guards = [guard(5), guard(6, { message_id: 12, thread_root_id: 11, excerpt: "" })] } = {}) {
  const calls: Call[] = [];
  const state = { channel: structuredClone(CHANNEL), discussion: structuredClone(discussion), saved_items: structuredClone(guards) };
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, body });
      const ok = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      const empty = () => Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok({ messaging: TABLE_OF_CONTENTS });
      if (url.endsWith("/read")) return empty();
      if (url.endsWith("/my/messaging/threads")) return ok({ threads: THREADS });
      if (url.endsWith("/thread_unfollows")) {
        state.discussion.tracked = method === "DELETE";
        return method === "DELETE" ? empty() : ok({}, 201);
      }
      if (url.includes("/my/saved_messages?status=")) {
        const done = url.endsWith("completed");
        return ok({ saved_messages: state.saved_items.filter((g) => g.completed === done) });
      }
      if (url.endsWith("/my/saved_messages") && method === "POST") {
        state.channel.messages.find((m) => m.id === body.message_id)!.guard_id = 77;
        return ok({ saved_message: guard(77) }, 201);
      }
      const action = url.match(/\/my\/saved_messages\/(\d+)(\/task)?$/);
      if (action) {
        const id = Number(action[1]);
        const g = state.saved_items.find((x) => x.id === id);
        if (action[2]) Object.assign(g!, { personal_reminder_id: 300, completed: true, completed_at: "2026-12-02T09:00:00Z" });
        else if (method === "PATCH") g!.completed = body.saved_message.completed;
        else {
          state.saved_items = state.saved_items.filter((x) => x.id !== id);
          for (const m of state.channel.messages) if (m.guard_id === id) m.guard_id = null;
        }
        return method === "DELETE" ? empty() : ok({ saved_message: g }, action[2] ? 201 : 200);
      }
      if (url.includes("/threads/")) return ok(structuredClone(state.discussion));
      if (url.endsWith("/messages") && method === "POST") {
        const fresh = msg(20, body.rich_body.replace(/<[^>]+>/g, ""), { mine: true, author: LEA, root_thread_id: body.thread_parent_id ?? null });
        if (body.thread_parent_id) state.discussion.replies.push(fresh);
        if (!body.thread_parent_id || body.also_in_channel) state.channel.messages.push(fresh);
        return ok({ message: fresh }, 201);
      }
      return ok(structuredClone(state.channel));
    }),
  );
  return { calls, state: state };
}

let client = makeQueryClient();
function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  client = makeQueryClient();
  render(
    <QueryClientProvider client={client}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const type = (field: HTMLElement, html: string) => {
  field.innerHTML = html;
  fireEvent.input(field);
};
const row = async (text: string) => (await screen.findByText(text, { selector: "p" })).closest("li") as HTMLElement;
const panel = () => screen.findByRole("complementary", { name: "Fil" });

describe("Messagerie : les fils de discussion", () => {
  beforeEach(() => window.localStorage.clear());
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le résumé sous la racine (répondants, nombre, dernière) ouvre le panneau ; une réponse renvoie à son fil", async () => {
    stub();
    const router = renderPage("/messaging/channel/40");
    const root = await row("On plante samedi ?");
    const summary = within(root).getByRole("link", { name: /^2 réponses dans le fil, dernière / });
    expect(summary).toHaveAttribute("href", "/messaging/channel/40/thread/11");
    expect(summary).toHaveTextContent("Dernière réponse");
    expect(within(await row("Les tuteurs sont là.")).queryByRole("link", { name: /réponse/ })).toBeNull();
    const answer = screen.getByRole("link", { name: "A répondu dans le fil de Julie" });
    expect(answer).toHaveAttribute("href", "/messaging/channel/40/thread/11");
    fireEvent.click(summary);
    const p = await panel();
    await waitFor(() => expect(within(p).getByRole("heading", { name: "Fil" })).toHaveFocus());
    expect(router.state.location.pathname).toBe("/messaging/channel/40/thread/11");
    expect(within(p).getByText("Et moi les gants.")).toBeInTheDocument();
    // Dans le panneau : ni résumé, ni « A répondu dans le fil ».
    expect(within(p).queryByRole("link", { name: /^2 réponses/ })).toBeNull();
    expect(within(p).queryByRole("link", { name: /A répondu dans le fil/ })).toBeNull();
  });

  it("« Répondre dans le fil » (menu ···) ouvre le panneau ; il marque le fil lu ; fermer rend le focus à la racine", async () => {
    const { calls } = stub();
    const router = renderPage("/messaging/channel/40");
    const li = await row("Les tuteurs sont là.");
    fireEvent.click(within(li).getByRole("button", { name: /^Actions sur/ }));
    const item = within(screen.getByRole("menu")).getByRole("menuitem", { name: "Répondre dans le fil" });
    expect(item).toHaveAttribute("href", "/messaging/channel/40/thread/13");
    fireEvent.click(within(await row("On plante samedi ?")).getByRole("link", { name: /^2 réponses/ }));
    await panel();
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/channels/40/threads/11/read"))).toBe(true));
    fireEvent.click(screen.getByRole("link", { name: "Fermer le fil" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messaging/channel/40"));
    await waitFocus("link", { name: /^2 réponses/ });
  });

  it("répondre : aussi dans le canal par défaut, la case décochée le garde dans le fil ; le brouillon du fil est celui de la v1", async () => {
    window.localStorage.setItem("my-semisto:messaging-draft:1:thread-campfire_line:11", JSON.stringify({ html: "<p>Brouillon v1</p>", at: Date.now() }));
    const { calls } = stub();
    renderPage("/messaging/channel/40/thread/11");
    const p = await panel();
    const field = await within(p).findByRole("textbox", { name: "Répondre dans le fil" });
    expect(field.innerHTML).toBe("<p>Brouillon v1</p>");
    const alsoCheckbox = within(p).getByRole("checkbox", { name: "Envoyer aussi dans # Verger d'Erpent" });
    expect(alsoCheckbox).toBeChecked();
    expect(within(p).queryByRole("button", { name: /mise en forme/i })).toBeNull();
    type(field, "<p>Je viens.</p>");
    fireEvent.keyDown(field, { key: "Enter" });
    await waitFor(() =>
      expect(calls.find((a) => a.method === "POST" && a.url.endsWith("/channels/40/messages"))?.body).toEqual({ rich_body: "<p>Je viens.</p>", thread_parent_id: 11, also_in_channel: true }),
    );
    expect(await within(p).findByText("Réponse envoyée dans le fil et dans la conversation.")).toBeInTheDocument();
    expect(window.localStorage.getItem("my-semisto:messaging-draft:1:thread-campfire_line:11")).toBeNull();
    fireEvent.click(alsoCheckbox);
    type(field, "<p>Rien que le fil.</p>");
    fireEvent.click(within(p).getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(calls.filter((a) => a.method === "POST" && a.url.endsWith("/messages"))[1]?.body).toMatchObject({ thread_parent_id: 11, also_in_channel: false }));
    expect(await within(p).findByText("Réponse envoyée dans le fil.")).toBeInTheDocument();
  });

  it("ne plus suivre, puis suivre : la porte /thread_unfollows, le bandeau et l'annonce", async () => {
    const { calls } = stub();
    renderPage("/messaging/channel/40/thread/11");
    const p = await panel();
    fireEvent.click(await within(p).findByRole("button", { name: "Ne plus suivre" }));
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/thread_unfollows"))).toMatchObject({ method: "POST", body: { kind: "campfire", id: 40, message_id: 11 } }));
    expect(await within(p).findByText(/Tu ne suis plus ce fil\. Ses réponses ne te notifient plus/)).toBeInTheDocument();
    expect(within(p).getByText("Tu ne suis plus ce fil.", { selector: "[role=status]" })).toBeInTheDocument();
    fireEvent.click(await within(p).findByRole("button", { name: "Suivre le fil" }));
    await waitFor(() => expect(calls.filter((a) => a.url.endsWith("/thread_unfollows"))[1]?.method).toBe("DELETE"));
    await waitFor(() => expect(within(p).queryByText(/Ses réponses ne te notifient plus/)).toBeNull());
  });

  it("qui n'est pas concerné ne voit pas le bouton ; un fil introuvable le dit", async () => {
    stub({ discussion: { ...DISCUSSION, concerned: false } });
    renderPage("/messaging/channel/40/thread/11");
    const p = await panel();
    await within(p).findByText("Et moi les gants.");
    expect(within(p).queryByRole("button", { name: /suivre/i })).toBeNull();
    cleanup();
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME)));
      if (url.endsWith("/my/messaging")) return Promise.resolve(new Response(JSON.stringify({ messaging: TABLE_OF_CONTENTS })));
      if (url.includes("/threads/")) return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
      return Promise.resolve(new Response(JSON.stringify(CHANNEL)));
    }));
    renderPage("/messaging/channel/40/thread/999");
    expect(await screen.findByText("Ce fil n'existe plus, ou tu n'y as pas accès.")).toBeInTheDocument();
  });

  it("au téléphone, le panneau prend la place de la conversation, avec un retour", async () => {
    vi.stubGlobal("matchMedia", (q: string) => ({ matches: q === "(max-width: 767px)", media: q, addEventListener() {}, removeEventListener() {} }));
    stub();
    renderPage("/messaging/channel/40/thread/11");
    const p = await panel();
    const conversation = (await screen.findByRole("region", { name: "Messages de Verger d'Erpent", hidden: true })).closest("section")!.parentElement!;
    expect(conversation.className).toContain("hidden lg:flex");
    expect(within(p).getByRole("link", { name: "Retour" })).toHaveAttribute("href", "/messaging/channel/40");
    expect((await screen.findByRole("navigation", { name: "Conversations", hidden: true })).parentElement!.className).toContain("hidden md:flex");
  });

  it("la vue « Fils » : les fils suivis, leurs non-lus, chacun ouvre son panneau", async () => {
    stub();
    renderPage("/messaging/threads");
    expect(await screen.findByRole("heading", { name: "Fils de discussion" })).toBeInTheDocument();
    const nav = await screen.findByRole("navigation", { name: "Conversations", hidden: true });
    expect(within(nav).getByRole("link", { name: /Fils/, current: "page", hidden: true })).toHaveAttribute("href", "/messaging/threads");
    const link = await screen.findByRole("link", { name: /On plante samedi/ });
    expect(link).toHaveAttribute("href", "/messaging/channel/40/thread/11");
    expect(link).toHaveTextContent("2 réponses non lues");
    expect(link).toHaveTextContent("2 réponses · dernière");
    expect(screen.getByRole("link", { name: /Le devis/ })).toHaveAttribute("href", "/messaging/direct/9/thread/31");
  });
});

describe("Messagerie : gardés de côté", () => {
  beforeEach(() => window.localStorage.clear());
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le menu ··· garde un message de côté, le repère s'affiche, puis « Ne plus garder de côté » le retire", async () => {
    const { calls } = stub();
    renderPage("/messaging/channel/40");
    let li = await row("Les tuteurs sont là.");
    fireEvent.click(within(li).getByRole("button", { name: /^Actions sur/ }));
    fireEvent.click(within(screen.getByRole("menu")).getByRole("menuitem", { name: "Garder de côté" }));
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/my/saved_messages") && a.method === "POST")?.body).toEqual({ kind: "campfire", message_id: 13 }));
    expect(await screen.findByText("Message gardé de côté.")).toBeInTheDocument();
    li = await row("Les tuteurs sont là.");
    expect(await within(li).findByText("Gardé de côté")).toBeInTheDocument();
    await waitFor(() => expect(within(li).getByRole("button", { name: /^Actions sur/ })).toHaveFocus());
    fireEvent.click(within(li).getByRole("button", { name: /^Actions sur/ }));
    fireEvent.click(within(screen.getByRole("menu")).getByRole("menuitem", { name: "Ne plus garder de côté" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/my/saved_messages/77") && a.method === "DELETE")).toBe(true));
    expect(await screen.findByText("Message retiré des gardés de côté.")).toBeInTheDocument();
  });

  it("la vue : « Voir le message » (dans son fil si c'en est une réponse), « Créer une tâche », « Fait »", async () => {
    const { calls } = stub();
    renderPage("/messaging/saved");
    expect(await screen.findByRole("heading", { name: "Gardés de côté" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "À traiter", current: "page" })).toHaveAttribute("href", "/messaging/saved");
    const rows = await screen.findAllByRole("link", { name: "Voir le message" });
    expect(rows[0]).toHaveAttribute("href", "/messaging/channel/40?message=13");
    expect(rows[1]).toHaveAttribute("href", "/messaging/channel/40/thread/11?message=12");
    expect(screen.getByText(/un fichier/)).toBeInTheDocument();
    const [task] = screen.getAllByRole("button", { name: /Créer une tâche/ });
    fireEvent.click(task!);
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/my/saved_messages/5/task"))).toBe(true));
    expect(await screen.findByText("Tâche créée dans Mes tâches.")).toBeInTheDocument();
    // La marque devenue tâche est traitée : elle quitte l'onglet, le focus va à la voisine.
    await waitFor(() => expect(screen.getAllByRole("link", { name: "Voir le message" })).toHaveLength(1));
    await waitFocus("link", { name: "Voir le message" });
    fireEvent.click(screen.getByRole("button", { name: /Fait/ }));
    await waitFor(() => expect(calls.find((a) => a.method === "PATCH")).toMatchObject({ url: "/api/v1/my/saved_messages/6", body: { saved_message: { completed: true } } }));
    expect(await screen.findByText("Message rangé dans les traités.")).toBeInTheDocument();
    expect(await screen.findByText("Aucun message à traiter.")).toBeInTheDocument();
    await waitFocus("heading", { name: "Gardés de côté" });
  });

  it("l'onglet Traités : remettre à traiter, ne plus garder de côté ; vide, il le dit", async () => {
    const { calls } = stub({ saved_items: [guard(5, { completed: true, completed_at: "2026-12-01T12:00:00Z" }), guard(8, { completed: true, completed_at: "2026-12-01T12:00:00Z", personal_reminder_id: 4 })] });
    renderPage("/messaging/saved?status=completed");
    expect(await screen.findByText(/Traité le 1 décembre/)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Traités", current: "page" })).toBeInTheDocument();
    expect(screen.getByText("Devenu une tâche dans Mes tâches")).toBeInTheDocument();
    expect(screen.getByText("Tu es seul·e à les voir.", { exact: false })).toBeInTheDocument();
    fireEvent.click(screen.getAllByRole("button", { name: "Ne plus garder de côté" })[1]!);
    await waitFor(() => expect(calls.some((a) => a.method === "DELETE" && a.url.endsWith("/my/saved_messages/8"))).toBe(true));
    await waitFocus("link", { name: "Voir le message" });
    fireEvent.click(screen.getByRole("button", { name: "Ne plus garder de côté" }));
    await waitFor(() => expect(calls.some((a) => a.method === "DELETE" && a.url.endsWith("/my/saved_messages/5"))).toBe(true));
    expect(await screen.findByText("Aucun message traité pour l'instant.")).toBeInTheDocument();
    await waitFocus("heading", { name: "Gardés de côté" });
  });

  it("« Voir le message » ouvre la conversation sur ce message, focus posé", async () => {
    stub();
    renderPage("/messaging/channel/40?message=13");
    const li = await row("Les tuteurs sont là.");
    await waitFor(() => expect(li).toHaveFocus());
  });

  it("« Voir le message » d'une réponse gardée dans son fil la montre dans le panneau, focus posé", async () => {
    stub();
    renderPage("/messaging/channel/40/thread/11?message=14");
    const p = await panel();
    const answer = (await within(p).findByText("Et moi les gants.")).closest("[data-thread-message]");
    await waitFor(() => expect(answer).toHaveFocus());
  });
});

describe("Messagerie : le panneau du fil, au clavier et en direct", () => {
  beforeEach(() => window.localStorage.clear());
  afterEach(() => {
    cleanup();
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it("« Répondre dans le fil » pose le focus dans le composer ; Échap ferme le fil, sauf quand le menu le prend", async () => {
    stub();
    const router = renderPage("/messaging/channel/40");
    const li = await row("On plante samedi ?");
    fireEvent.click(within(li).getByRole("button", { name: /^Actions sur/ }));
    fireEvent.click(within(screen.getByRole("menu")).getByRole("menuitem", { name: "Répondre dans le fil" }));
    const p = await panel();
    await waitFor(() => expect(within(p).getByRole("textbox", { name: "Répondre dans le fil" })).toHaveFocus());
    expect(within(p).getByText("Verger d'Erpent").parentElement).toHaveTextContent("# Verger d'Erpent");
    expect(within(p).getByRole("button", { name: "Joindre un fichier" })).toBeInTheDocument();
    expect(within(p).queryByText(/restent dans l'ancienne version/)).toBeNull();
    // Le menu d'une réponse prend Échap pour lui : le fil reste ouvert.
    const button = within((await within(p).findByText("Et moi les gants.")).closest("[data-thread-message]") as HTMLElement).getByRole("button", { name: /^Actions sur/ });
    fireEvent.click(button);
    fireEvent.keyDown(screen.getByRole("menu"), { key: "Escape" });
    expect(router.state.location.pathname).toBe("/messaging/channel/40/thread/11");
    fireEvent.keyDown(button, { key: "Escape" });
    await waitFor(() => expect(router.state.location.pathname).toBe("/messaging/channel/40"));
  });

  it("une réponse d'autrui arrivée à la relecture est annoncée ; la sienne et celles du premier chargement se taisent", async () => {
    const { state: state } = stub();
    renderPage("/messaging/channel/40/thread/11");
    const p = await panel();
    await within(p).findByText("Et moi les gants.");
    const announcement = within(p).getByTestId("annonce-fil-nouvelles");
    expect(announcement).toBeEmptyDOMElement();
    state.discussion.replies.push(msg(15, "J'arrive.", { author: { id: 3, name: "Marc Exemple" } }), msg(16, "Moi aussi.", { author: LEA, mine: true }));
    // La relecture des 10 s, provoquée.
    await client.refetchQueries({ queryKey: ["messagerie"] });
    await waitFor(() => expect(announcement).toHaveTextContent("1 nouveau message de Marc Exemple."));
  });
});
