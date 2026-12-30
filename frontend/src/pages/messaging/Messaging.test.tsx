import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Pane, Message, TableOfContents } from "../../api/messaging";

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
  non_lus: [{ lieu: "canal", id: 40, nom: "Verger d'Erpent", projet_id: 4, non_lus: 3, sourdine: false }],
  favoris: [{ lieu: "canal", id: 41, nom: "Forêt comestible de Namur", projet_id: 5, non_lus: 0, sourdine: false }],
  qg: { titre: "Semisto HQ", canaux: [{ lieu: "canal", id: 42, nom: "général", projet_id: 6, non_lus: 0, sourdine: false }] },
  sections: [{ cle: "sans_dossier", titre: null, couleur: null, canaux: [{ lieu: "canal", id: 43, nom: "Compta", projet_id: 7, non_lus: 0, sourdine: true }] }],
  directs: [{ lieu: "direct", id: 9, nom: "Julie", groupe: false, participants: [{ id: 2, name: "Julie Exemple" }], non_lus: 0, sourdine: false }],
  aucun_canal: false,
  aucun_direct: false,
  gardes_a_traiter: 2,
  fils_non_lus: null,
};

const msg = (id: number, body: string, extra: Partial<Message> = {}): Message => ({
  id, corps: body, corps_html: body ? `<p>${body.replace(/&/g, "&amp;").replace(/</g, "&lt;")}</p>` : null, corps_edition: null, auteur: { id: 2, name: "Julie Exemple" }, mien: false, created_at: `2026-12-01T10:${String(id % 60).padStart(2, "0")}:00Z`,
  reponses: 0, fil_de: null, fil_racine_id: null, derniers_repondants: [], derniere_reponse_at: null, garde_id: null, fichiers: [], note_vocale: null,
  boosts: [], reponse_a: null, editable: false, destroyable: false, apercus: [], apercu_masquable: false, ...extra,
});

const THREAD: Pane = {
  conversation: { lieu: "canal", id: 40, nom: "Verger d'Erpent", projet: { id: 4, name: "Verger d'Erpent" }, archive: false, lecture_seule: false, sourdine: false},
  messages: [msg(11, "On plante samedi ?"), msg(12, "Oui, à 9 h.", { reponses: 2 }), msg(13, "J'apporte les tuteurs.", { fichiers: [{ id: 90, nom: "plan.pdf", type: "application/pdf", taille: 2048, genre: "pdf", url: "/rails/active_storage/blobs/x/plan.pdf?disposition=inline", telechargement: "/rails/active_storage/blobs/x/plan.pdf?disposition=attachment" }] })],
  plus_anciens: true,
  frontiere_id: 12,
};

// L'éditeur est un contentEditable : on y pose du HTML, comme le ferait la frappe.
const type = (field: HTMLElement, html: string) => {
  field.innerHTML = html;
  fireEvent.input(field);
};

// Pose le curseur en fin de texte, comme après une frappe, puis signale la saisie.
const typeToCursor = (field: HTMLElement, html: string) => {
  field.innerHTML = html;
  const text = field.querySelector("p")!.firstChild!;
  const r = document.createRange();
  r.setStart(text, text.textContent!.length);
  act(() => {
    document.getSelection()!.removeAllRanges();
    document.getSelection()!.addRange(r);
  });
  fireEvent.input(field);
};

const ORCHARD_KEY = "my-semisto:messaging-draft:1:campfire:40";

const FORMER: Pane = { ...THREAD, messages: [msg(5, "Premier message")], plus_anciens: false, frontiere_id: null };

type Call = { url: string; method: string; body: unknown };

type State = { calls: Call[]; data: Pane; posterLentement?: () => void };

function stub({ fil: thread = THREAD, statusThread = 200, slow = false }: { fil?: Pane; statusThread?: number; slow?: boolean } = {}) {
  const calls: Call[] = [];
  const state: State = { calls, data: structuredClone(thread) };
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      calls.push({ url, method, body: init.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok({ messagerie: structuredClone(TABLE_OF_CONTENTS) });
      if (url.endsWith("/read")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/mentionables"))
        return ok({ mentionnables: [{ nom: "Julie Exemple", inserer: "Julie", cherche: "julie exemple", nombre: null, etiquette: null, genre: "personne" }] });
      if (url.endsWith("/messages") && method === "POST") {
        const rich = (JSON.parse(String(init.body)) as { rich_body: string }).rich_body;
        const body = rich.replace(/<[^>]+>/g, "");
        const fresh = msg(14, body, { mien: true, auteur: { id: 1, name: "Léa Martin" } });
        state.data.messages.push(fresh);
        if (!slow) return ok({ message: fresh }, 201);
        return new Promise((resolve) => {
          state.posterLentement = () => resolve(new Response(JSON.stringify({ message: fresh }), { status: 201 }));
        });
      }
      if (url.includes("before=")) return ok(structuredClone(FORMER));
      if (statusThread !== 200) return ok({ error: { code: statusThread === 404 ? "not_found" : "x" } }, statusThread);
      return ok(structuredClone(state.data));
    }),
  );
  return state;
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

describe("Messagerie", () => {
  beforeEach(() => window.localStorage.clear());
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la colonne : non lus en gras avec leur nombre, favoris, QG, autres canaux, messages directs, entrées v1", async () => {
    stub();
    renderPage("/messaging");
    const nav = await screen.findByRole("navigation", { name: "Conversations" });
    const unread = within(nav).getByRole("region", { name: "Non lus" });
    const link = within(unread).getByRole("link", { name: /Verger d'Erpent/ });
    expect(link).toHaveAttribute("href", "/messaging/channel/40");
    expect(link).toHaveTextContent("3 messages non lus");
    expect(link.className).toContain("font-bold");
    expect(within(nav).getByRole("region", { name: "Favoris" })).toHaveTextContent("Forêt comestible de Namur");
    expect(within(nav).getByRole("region", { name: "Semisto HQ" })).toHaveTextContent("général");
    expect(within(nav).getByRole("region", { name: "Autres canaux" })).toHaveTextContent(/Compta.*\(en sourdine\)/);
    expect(within(within(nav).getByRole("region", { name: "Messages directs" })).getByRole("link", { name: /Julie/ })).toHaveAttribute("href", "/messaging/direct/9");
    expect(within(nav).getByRole("link", { name: /Gardés de côté/ })).toHaveAttribute("href", "/messaging/saved");
    expect(within(nav).getByRole("link", { name: /Gardés de côté/ })).toHaveTextContent("2 à traiter");
    expect(within(nav).getByRole("button", { name: "Nouveau message direct" })).toHaveAttribute("aria-haspopup", "dialog");
    expect(screen.getByRole("heading", { level: 2, name: "Choisis un canal ou une conversation" })).toBeInTheDocument();
  });

  it("« Aller à » filtre la colonne, accents ignorés", async () => {
    stub();
    renderPage("/messaging");
    const nav = await screen.findByRole("navigation", { name: "Conversations" });
    fireEvent.change(within(nav).getByRole("searchbox", { name: "Rechercher un canal ou une personne" }), { target: { value: "foret" } });
    expect(within(nav).getByRole("link", { name: /Forêt comestible de Namur/ })).toBeInTheDocument();
    expect(within(nav).queryByRole("link", { name: /Compta/ })).toBeNull();
    fireEvent.change(within(nav).getByRole("searchbox"), { target: { value: "zzz" } });
    expect(await screen.findAllByText("Aucune conversation ne correspond à « zzz ».")).not.toHaveLength(0);
  });

  it("ouvrir un canal : les messages, le trait « Nouveaux messages », le fil et le fichier joint, et le canal marqué lu", async () => {
    const { calls } = stub();
    renderPage("/messaging/channel/40");
    const region = await screen.findByRole("region", { name: "Messages de Verger d'Erpent" });
    expect(within(region).getByText("On plante samedi ?")).toBeInTheDocument();
    const items = within(region).getAllByRole("listitem");
    expect(items[1]).toHaveTextContent("Nouveaux messages");
    expect(within(region).getByRole("link", { name: /^2 réponses/ })).toHaveAttribute("href", "/messaging/channel/40/thread/12");
    expect(within(region).getByRole("link", { name: /plan\.pdf.*télécharger/ })).toHaveAttribute("href", "/rails/active_storage/blobs/x/plan.pdf?disposition=attachment");
    expect(within(region).getByRole("button", { name: "Aperçu rapide de plan.pdf" })).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
    expect(screen.getByRole("link", { name: /Verger d'Erpent/, current: "page" })).toBeInTheDocument();
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/api/v1/my/messaging/channels/40/read"))).toBe(true));
  });

  it("remonter dans l'historique charge les messages plus anciens", async () => {
    const { calls } = stub();
    renderPage("/messaging/channel/40");
    fireEvent.click(await screen.findByRole("button", { name: "Afficher les messages plus anciens" }));
    expect(await screen.findByText("Premier message")).toBeInTheDocument();
    expect(calls.some((a) => a.url.endsWith("/api/v1/my/messaging/channels/40?before=11"))).toBe(true);
    expect(screen.getByText("Début de la conversation.")).toBeInTheDocument();
  });

  it("envoyer : Entrée poste le texte, le champ se vide, le brouillon s'efface", async () => {
    const { calls } = stub();
    renderPage("/messaging/channel/40");
    const field = await screen.findByRole("textbox", { name: "Message à Verger d'Erpent" });
    type(field, "<p>Je viens <strong>aussi</strong>.</p>");
    expect(JSON.parse(window.localStorage.getItem(ORCHARD_KEY) ?? "{}").html).toBe("<p>Je viens <strong>aussi</strong>.</p>");
    fireEvent.keyDown(field, { key: "Enter" });
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/channels/40/messages"))).toBe(true));
    expect(calls.find((a) => a.url.endsWith("/channels/40/messages"))?.body).toEqual({ rich_body: "<p>Je viens <strong>aussi</strong>.</p>" });
    expect(await screen.findByText("Message envoyé.")).toBeInTheDocument();
    expect(field).toBeEmptyDOMElement();
    expect(window.localStorage.getItem(ORCHARD_KEY)).toBeNull();
    expect(await screen.findByText("Je viens aussi.")).toBeInTheDocument();
  });

  it("citer quelqu'un : la liste arrive au premier « @ », Entrée cite, Entrée envoie", async () => {
    const { calls } = stub();
    renderPage("/messaging/channel/40");
    const field = await screen.findByRole("textbox", { name: "Message à Verger d'Erpent" });
    await screen.findByText("On plante samedi ?");
    expect(calls.some((a) => a.url.endsWith("/mentionables"))).toBe(false);
    typeToCursor(field, "<p>@ju</p>");
    const option = await screen.findByRole("option", { name: "Julie Exemple" });
    expect(calls.find((a) => a.url.endsWith("/mentionables"))?.url).toBe("/api/v1/my/messaging/channels/40/mentionables");
    expect(field).toHaveAttribute("aria-activedescendant", option.id);
    fireEvent.keyDown(field, { key: "Enter" });
    expect(screen.queryByRole("listbox")).toBeNull();
    expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/messages"))).toBe(false);
    fireEvent.keyDown(field, { key: "Enter" });
    await waitFor(() => expect(calls.find((a) => a.method === "POST" && a.url.endsWith("/messages"))?.body).toEqual({ rich_body: "<p>@Julie&nbsp;</p>" }));
  });

  it("le brouillon revient à la réouverture ; Maj + Entrée n'envoie pas", async () => {
    // Le HTML que Lexxy écrit en v1, script compris : il revient, assaini.
    window.localStorage.setItem("my-semisto:messaging-draft:1:ping:9", JSON.stringify({ html: "<p>À <b>demain</b></p><p>&lt;3</p><script>alert(1)</script><img src=x onerror=alert(2)>", at: Date.now() }));
    const { calls } = stub({ fil: { ...THREAD, conversation: { ...THREAD.conversation, lieu: "direct", id: 9, nom: "Julie", projet: null} } });
    renderPage("/messaging/direct/9");
    const field = await screen.findByRole("textbox", { name: "Message à Julie" });
    expect(field.innerHTML).toBe("<p>À <b>demain</b></p><p>&lt;3</p>");
    fireEvent.keyDown(field, { key: "Enter", shiftKey: true });
    expect(calls.some((a) => a.url.endsWith("/messages"))).toBe(false);
  });

  it("un canal en lecture seule n'offre pas d'écrire", async () => {
    stub({ fil: { ...THREAD, conversation: { ...THREAD.conversation, archive: true, lecture_seule: true } } });
    renderPage("/messaging/channel/40");
    expect(await screen.findByText(/Ce projet est archivé, son canal est en lecture seule/)).toBeInTheDocument();
    expect(screen.queryByRole("textbox")).toBeNull();
    expect(screen.queryByRole("button", { name: "Envoyer" })).toBeNull();
  });

  it("une conversation inaccessible dit introuvable, sans marquer quoi que ce soit", async () => {
    const { calls } = stub({ statusThread: 404 });
    renderPage("/messaging/channel/40");
    expect(await screen.findByRole("heading", { level: 2, name: "Conversation introuvable" })).toBeInTheDocument();
    expect(calls.some((a) => a.url.endsWith("/read"))).toBe(false);
  });

  it("une relecture plus courte ne fait rien disparaître : la fenêtre de 40 reste, le trait aussi", async () => {
    const forty = Array.from({ length: 40 }, (_, i) => msg(100 + i, `Message ${i}`));
    const state = stub({ fil: { ...THREAD, messages: forty, frontiere_id: 105, plus_anciens: false } });
    const { client } = renderPage("/messaging/channel/40");
    const region = await screen.findByRole("region", { name: "Messages de Verger d'Erpent" });
    expect(within(region).getAllByRole("article")).toHaveLength(40);
    state.data = { ...state.data, messages: forty.slice(10), frontiere_id: null };
    await client.refetchQueries({ queryKey: ["messagerie"] });
    await waitFor(() => expect(state.calls.filter((a) => a.url.endsWith("/channels/40")).length).toBeGreaterThan(1));
    expect(within(region).getAllByRole("article")).toHaveLength(40);
    expect(within(region).getByText("Message 0")).toBeInTheDocument();
    expect(within(region).getByText("Nouveaux messages")).toBeInTheDocument();
  });

  it("annonce les nouveaux messages d'autrui à la relecture, pas au premier chargement", async () => {
    const state = stub();
    const { client } = renderPage("/messaging/channel/40");
    await screen.findByText("On plante samedi ?");
    const zone = screen.getByTestId("annonce-nouveaux");
    expect(zone).toHaveTextContent("");
    state.data = { ...state.data, messages: [...state.data.messages, msg(20, "Il pleut"), msg(21, "On reporte ?")] };
    await client.refetchQueries({ queryKey: ["messagerie"] });
    await waitFor(() => expect(zone).toHaveTextContent("2 nouveaux messages de Julie Exemple."));
  });

  it("charger l'historique annonce combien et met le focus sur le dernier message chargé", async () => {
    stub();
    renderPage("/messaging/channel/40");
    fireEvent.click(await screen.findByRole("button", { name: "Afficher les messages plus anciens" }));
    await screen.findByText("1 message plus ancien chargé.");
    expect(document.activeElement).toHaveTextContent("Premier message");
  });

  it("ce qui a été tapé pendant l'envoi reste dans le champ", async () => {
    const state = stub({ slow: true });
    renderPage("/messaging/channel/40");
    const field = await screen.findByRole("textbox", { name: "Message à Verger d'Erpent" });
    type(field, "<p>Premier</p>");
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(state.posterLentement).toBeDefined());
    type(field, "<p>Premier et la suite</p>");
    state.posterLentement?.();
    expect(await screen.findByText("Message envoyé.")).toBeInTheDocument();
    expect(field.innerHTML).toBe("<p>Premier et la suite</p>");
    expect(document.activeElement).toBe(field);
  });

  it("un brouillon de plus de 30 jours est oublié", async () => {
    window.localStorage.setItem(ORCHARD_KEY, JSON.stringify({ html: "<p>Vieux</p>", at: Date.now() - 31 * 24 * 3600 * 1000 }));
    stub();
    renderPage("/messaging/channel/40");
    expect(await screen.findByRole("textbox", { name: "Message à Verger d'Erpent" })).toBeEmptyDOMElement();
    expect(window.localStorage.getItem(ORCHARD_KEY)).toBeNull();
  });

  it("au doigt, Entrée passe à la ligne et l'aide le dit", async () => {
    vi.stubGlobal("matchMedia", (q: string) => ({ matches: q === "(pointer: coarse)", media: q, addEventListener() {}, removeEventListener() {} }));
    const { calls } = stub();
    renderPage("/messaging/channel/40");
    const field = await screen.findByRole("textbox", { name: "Message à Verger d'Erpent" });
    expect(field).toHaveAccessibleDescription(/^Le bouton Envoyer envoie ton message ; Entrée passe à la ligne\./);
    type(field, "<p>Bonjour</p>");
    fireEvent.keyDown(field, { key: "Enter" });
    expect(calls.some((a) => a.url.endsWith("/messages"))).toBe(false);
  });

  it("l'entrée Messagerie de la barre reste allumée dans une conversation", async () => {
    stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("On plante samedi ?");
    const entries = screen.getAllByRole("link", { name: /^Messagerie/ });
    expect(entries.every((e) => e.getAttribute("aria-current") === "page")).toBe(true);
  });

  it("plus rien ne renvoie à l'ancienne version pour les fichiers ; l'aide dit « @ »", async () => {
    stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("On plante samedi ?");
    expect(screen.queryByText(/restent dans l'ancienne version/)).toBeNull();
    expect(screen.getByRole("textbox", { name: "Message à Verger d'Erpent" })).toHaveAccessibleDescription(
      "Entrée envoie, Maj + Entrée passe à la ligne ou ajoute un élément dans une liste ; \u2191 dans un champ vide modifie ton dernier message. \u00ab\u00a0@\u00a0\u00bb cite quelqu'un, \u00ab\u00a0@canal\u00a0\u00bb tout le salon.",
    );
  });

  it("l'espace d'écriture est un seul cadre : barre, champ, envoi par icône", async () => {
    const { calls } = stub();
    renderPage("/messaging/channel/40");
    const field = await screen.findByRole("textbox", { name: "Message à Verger d'Erpent" });
    const frame = field.closest("[data-composer=conversation]");
    expect(frame).not.toBeNull();
    const inside = within(frame as HTMLElement);
    // One line at first: the format bar waits behind « Aa ».
    const shape = inside.getByRole("button", { name: "Mise en forme" });
    expect(shape).toHaveAttribute("aria-expanded", "false");
    expect(inside.queryByRole("toolbar", { name: "Mise en forme" })).toBeNull();
    fireEvent.click(shape);
    expect(shape).toHaveAttribute("aria-expanded", "true");
    const bar = inside.getByRole("toolbar", { name: "Mise en forme" });
    expect(within(bar).getAllByRole("button").map((o) => o.getAttribute("aria-label") ?? o.textContent?.trim())).toEqual([
      "Gras", "Italique", "Souligné", "Barré", "Titres", "Lien", "Liste à puces", "Liste numérotée", "Citer", "Code",
    ]);
    const titles = within(bar).getByRole("button", { name: "Titres" });
    expect(titles).toHaveTextContent("¶");
    expect(titles).not.toHaveTextContent("Titres");
    const send = inside.getByRole("button", { name: "Envoyer" });
    expect(send).not.toHaveTextContent("Envoyer");
    expect(inside.getByRole("button", { name: "Joindre un fichier" })).toBeInTheDocument();
    expect(inside.getByRole("button", { name: "Emoji" })).toBeInTheDocument();
    expect(inside.getByRole("button", { name: "Citer quelqu'un" })).toBeInTheDocument();
    fireEvent.click(shape);
    expect(inside.queryByRole("toolbar", { name: "Mise en forme" })).toBeNull();
    expect(shape).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(inside.getByRole("button", { name: "Citer quelqu'un" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/mentionables"))).toBe(true));
    expect(await screen.findByRole("option", { name: "Julie Exemple" })).toBeInTheDocument();
  });

  it("plus de 30 messages entre deux lectures : pas de trou, le fil repart de la fenêtre et l'historique suit", async () => {
    const pane = (de: number, a: number) => Array.from({ length: a - de + 1 }, (_, i) => msg(de + i, `M${de + i}`, { created_at: `2026-12-01T${String(Math.floor((de + i) / 60)).padStart(2, "0")}:${String((de + i) % 60).padStart(2, "0")}:00Z` }));
    const state = stub({ fil: { ...THREAD, messages: pane(71, 100), frontiere_id: null, plus_anciens: true } });
    const { client } = renderPage("/messaging/channel/40");
    const region = await screen.findByRole("region", { name: "Messages de Verger d'Erpent" });
    expect(within(region).getByText("M71")).toBeInTheDocument();
    state.data = { ...state.data, messages: pane(111, 140) };
    await client.refetchQueries({ queryKey: ["messagerie"] });
    await waitFor(() => expect(within(region).queryByText("M71")).toBeNull());
    expect(within(region).getAllByRole("article")).toHaveLength(30);
    expect(within(region).getByText("M111")).toBeInTheDocument();
    expect(within(region).getByRole("button", { name: "Afficher les messages plus anciens" })).toBeInTheDocument();
  });

  it("un message supprimé ailleurs disparaît à la relecture", async () => {
    const state = stub();
    const { client } = renderPage("/messaging/channel/40");
    await screen.findByText("Oui, à 9 h.");
    state.data = { ...state.data, messages: state.data.messages.filter((m) => m.id !== 12) };
    await client.refetchQueries({ queryKey: ["messagerie"] });
    await waitFor(() => expect(screen.queryByText("Oui, à 9 h.")).toBeNull());
    expect(screen.getByText("On plante samedi ?")).toBeInTheDocument();
  });
});
