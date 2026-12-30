import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Pane, Message } from "../../api/messaging";

// Agir sur un message : le menu ···, réagir, répondre en citant, modifier,
// supprimer, masquer l'aperçu ; les droits viennent du serveur.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};
const TABLE_OF_CONTENTS = {
  hub: { id: 1, name: "Semisto Wallonie" }, non_lus: [], favoris: [], qg: null, sections: [], directs: [],
  aucun_canal: false, aucun_direct: false, gardes_a_traiter: 0, fils_non_lus: null,
};
const JULIE = { id: 2, name: "Julie Exemple" };
const LEA = { id: 1, name: "Léa Martin" };

const msg = (id: number, body: string, extra: Partial<Message> = {}): Message => ({
  id, corps: body, corps_html: body ? `<p>${body.replace(/&/g, "&amp;").replace(/</g, "&lt;")}</p>` : null, corps_edition: null, auteur: JULIE, mien: false, created_at: `2026-12-01T10:${String(id).padStart(2, "0")}:00Z`,
  reponses: 0, fil_de: null, fil_racine_id: null, derniers_repondants: [], derniere_reponse_at: null, garde_id: null, fichiers: [], note_vocale: null,
  boosts: [], reponse_a: null, editable: false, destroyable: false, apercus: [], apercu_masquable: false, ...extra,
});

const CHANNEL: Pane = {
  conversation: { lieu: "canal", id: 40, nom: "Verger d'Erpent", projet: { id: 4, name: "Verger d'Erpent" }, archive: false, lecture_seule: false, sourdine: false},
  messages: [
    msg(11, "On plante samedi ?", { boosts: [{ id: 70, contenu: "👍", auteur: JULIE, mien: false }] }),
    msg(12, "Oui, à 9 h.", { auteur: LEA, mien: true, editable: true, destroyable: true }),
    msg(13, "J'apporte les tuteurs.", { reponse_a: { id: 11, auteur: "Julie Exemple", extrait: "On plante samedi ?" } }),
  ],
  plus_anciens: false,
  frontiere_id: null,
};

type Call = { url: string; method: string; body: unknown };

function stub(thread: Pane = CHANNEL, { echec: failure = false } = {}) {
  const calls: Call[] = [];
  const state = { data: structuredClone(thread) };
  const find = (id: number) => state.data.messages.find((m) => m.id === id)!;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, body });
      const ok = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      const empty = () => Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok({ messagerie: TABLE_OF_CONTENTS });
      if (url.endsWith("/read")) return empty();
      const action = url.match(/\/(?:lines|messages)\/(\d+)(\/boost|\/preview)?$/);
      if (action && method !== "GET") {
        if (failure) return ok({ error: { code: "read_only_project" } }, 403);
        const m = find(Number(action[1]));
        if (action[2] === "/boost" && method === "POST") m.boosts.push({ id: 99, contenu: body.content, auteur: LEA, mien: true });
        else if (action[2] === "/boost") m.boosts = m.boosts.filter((b) => b.id !== body.boost_id);
        else if (action[2] === "/preview") m.apercus = [];
        else if (method === "PATCH") {
          m.corps = body.rich_body.replace(/<[^>]+>/g, "");
          m.corps_html = body.rich_body;
          m.corps_edition = body.rich_body;
        }
        else state.data.messages = state.data.messages.filter((x) => x.id !== m.id);
        return method === "DELETE" && action[2] !== "/boost" ? empty() : ok({}, method === "POST" ? 201 : 200);
      }
      if (url.endsWith("/messages") && method === "POST") {
        const fresh = msg(20, body.rich_body.replace(/<[^>]+>/g, ""), { mien: true, auteur: LEA, reponse_a: body.reply_to_id ? { id: body.reply_to_id, auteur: "Julie Exemple", extrait: "…" } : null });
        state.data.messages.push(fresh);
        return ok({ message: fresh }, 201);
      }
      return ok(structuredClone(state.data));
    }),
  );
  return { calls, etat: state };
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

const type = (field: HTMLElement, html: string) => {
  field.innerHTML = html;
  fireEvent.input(field);
};

const row = async (text: string) => (await screen.findByText(text, { selector: "p" })).closest("li") as HTMLElement;
const openMenu = async (text: string) => {
  const li = await row(text);
  const button = within(li).getByRole("button", { name: /^Actions sur/ });
  fireEvent.click(button);
  return { li, bouton: button, menu: screen.getByRole("menu") };
};

describe("Messagerie : agir sur un message", () => {
  beforeEach(() => window.localStorage.clear());
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le menu ··· se tient au clavier : focus au premier item, flèches, Échap rend le focus au bouton", async () => {
    stub();
    renderPage("/messaging/channel/40");
    const { bouton: button, menu } = await openMenu("On plante samedi ?");
    expect(button).toHaveAttribute("aria-expanded", "true");
    expect(button).toHaveAccessibleName("Actions sur le message de Julie Exemple");
    const items = within(menu).getAllByRole("menuitem");
    expect(document.activeElement).toBe(items[0]);
    fireEvent.keyDown(menu, { key: "ArrowDown" });
    expect(document.activeElement).toBe(items[1]);
    fireEvent.keyDown(menu, { key: "End" });
    expect(document.activeElement).toBe(items[items.length - 1]);
    fireEvent.keyDown(menu, { key: "ArrowDown" });
    expect(document.activeElement).toBe(items[0]);
    fireEvent.keyDown(menu, { key: "Escape" });
    expect(screen.queryByRole("menu")).toBeNull();
    expect(document.activeElement).toBe(button);
  });

  it("le menu d'autrui : la grille de réaction et Répondre, ni Modifier ni Supprimer", async () => {
    stub();
    renderPage("/messaging/channel/40");
    const { menu } = await openMenu("On plante samedi ?");
    expect(within(menu).getByRole("menuitem", { name: "Répondre" })).toBeInTheDocument();
    expect(within(menu).getAllByRole("menuitem", { name: /^Réagir avec/ })).toHaveLength(8);
    expect(within(menu).getByRole("menuitem", { name: "Ajouter une réaction…" })).toBeInTheDocument();
    expect(within(menu).queryByRole("menuitem", { name: "Modifier" })).toBeNull();
    expect(within(menu).queryByRole("menuitem", { name: "Supprimer" })).toBeNull();
  });

  it("réagir : la réaction part, la pastille apparaît, l'annonce le dit et le focus revient au menu du message", async () => {
    const { calls } = stub();
    renderPage("/messaging/channel/40");
    const { menu } = await openMenu("On plante samedi ?");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Réagir avec 🎉" }));
    expect(await screen.findByText("Réaction 🎉 ajoutée.")).toBeInTheDocument();
    expect(calls.find((a) => a.method === "POST" && a.url.endsWith("/api/v1/recordings/40/lines/11/boost"))?.body).toEqual({ content: "🎉" });
    const li = await row("On plante samedi ?");
    await waitFor(() => expect(within(li).getByRole("button", { name: "1 réaction 🎉 de toi. Retirer la tienne" })).toHaveAttribute("aria-pressed", "true"));
    await waitFor(() => expect(document.activeElement).toBe(within(li).getByRole("button", { name: /^Actions sur/ })));
  });

  it("les pastilles regroupent par emoji, disent qui ; un clic ajoute la sienne ou la retire", async () => {
    const thread = structuredClone(CHANNEL);
    thread.messages[0]!.boosts.push({ id: 71, contenu: "👍", auteur: LEA, mien: true }, { id: 72, contenu: "🌱", auteur: JULIE, mien: false });
    const { calls } = stub(thread);
    renderPage("/messaging/channel/40");
    const li = await row("On plante samedi ?");
    const reactions = within(li).getByRole("list", { name: "Réactions" });
    fireEvent.click(within(reactions).getByRole("button", { name: "2 réactions 👍 de Julie Exemple et toi. Retirer la tienne" }));
    expect(await screen.findByText("Réaction 👍 retirée.")).toBeInTheDocument();
    expect(calls.find((a) => a.method === "DELETE" && a.url.endsWith("/lines/11/boost"))?.body).toEqual({ boost_id: 71 });
    await waitFor(() => expect(within(li).getByRole("button", { name: "1 réaction 👍 de Julie Exemple. Réagir aussi" })).toBeInTheDocument());
    fireEvent.click(within(li).getByRole("button", { name: "1 réaction 🌱 de Julie Exemple. Réagir aussi" }));
    expect(await screen.findByText("Réaction 🌱 ajoutée.")).toBeInTheDocument();
    expect(calls.find((a) => a.method === "POST" && a.url.endsWith("/lines/11/boost"))?.body).toEqual({ content: "🌱" });
  });

  it("ajouter une réaction : le sélecteur complet cherche par nom, comme sur Slack", async () => {
    const { calls } = stub();
    renderPage("/messaging/channel/40");
    const li = await row("On plante samedi ?");
    fireEvent.click(within(li).getByRole("button", { name: "Ajouter une réaction" }));
    const choice = screen.getByRole("dialog", { name: "Choisir une réaction" });
    const field = within(choice).getByRole("searchbox", { name: "Chercher un emoji" });
    expect(field).toHaveFocus();
    fireEvent.change(field, { target: { value: "avocado" } });
    fireEvent.click(await within(choice).findByRole("button", { name: "Réagir avec 🥑" }));
    expect(await screen.findByText("Réaction 🥑 ajoutée.")).toBeInTheDocument();
    expect(calls.find((a) => a.method === "POST" && a.url.endsWith("/lines/11/boost"))?.body).toEqual({ content: "🥑" });
    expect(screen.queryByRole("dialog", { name: "Choisir une réaction" })).toBeNull();
  });

  it("répondre en citant : le bandeau, l'envoi porte la citation, Annuler la retire", async () => {
    const { calls } = stub();
    renderPage("/messaging/channel/40");
    let { menu } = await openMenu("On plante samedi ?");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Répondre" }));
    const field = screen.getByRole("textbox", { name: "Message à Verger d'Erpent" });
    expect(document.activeElement).toBe(field);
    expect(document.getElementById("reponse-a")).toHaveTextContent("En réponse à Julie Exemple : On plante samedi ?");
    expect(field).toHaveAccessibleDescription(/En réponse à Julie Exemple/);
    fireEvent.click(screen.getByRole("button", { name: "Annuler la réponse" }));
    expect(document.getElementById("reponse-a")).toBeNull();

    ({ menu } = await openMenu("On plante samedi ?"));
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Répondre" }));
    type(field, "<p>Oui !</p>");
    fireEvent.keyDown(field, { key: "Enter" });
    await screen.findByText("Message envoyé.");
    expect(calls.find((a) => a.method === "POST" && a.url.endsWith("/channels/40/messages"))?.body).toEqual({ rich_body: "<p>Oui !</p>", reply_to_id: 11 });
    expect(screen.queryByRole("button", { name: "Annuler la réponse" })).toBeNull();
  });

  it("une citation s'affiche et mène au message cité", async () => {
    stub();
    renderPage("/messaging/channel/40");
    const li = await row("J'apporte les tuteurs.");
    const quote = within(li).getByRole("link", { name: /Julie Exemple · On plante samedi \?/ });
    fireEvent.click(quote);
    expect(document.activeElement).toBe(await row("On plante samedi ?"));
  });

  it("modifier son message : le champ prérempli, Enregistrer, le fil rechargé, le focus revient", async () => {
    const { calls } = stub();
    renderPage("/messaging/channel/40");
    const { menu, li } = await openMenu("Oui, à 9 h.");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Modifier" }));
    const field = within(li).getByRole("textbox", { name: "Modifier ton message" });
    // Un message en texte simple s'ouvre en paragraphes, comme `chat_edit_prefill`.
    expect(field.innerHTML).toBe("<p>Oui, à 9 h.</p>");
    expect(document.activeElement).toBe(field);
    type(field, "<p>Oui, à 10 h.</p>");
    fireEvent.click(within(li).getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByText("Message modifié.")).toBeInTheDocument();
    expect(calls.find((a) => a.method === "PATCH")).toMatchObject({ url: "/api/v1/recordings/40/lines/12", body: { rich_body: "<p>Oui, à 10 h.</p>" } });
    const reloaded = await row("Oui, à 10 h.");
    await waitFor(() => expect(document.activeElement).toBe(within(reloaded).getByRole("button", { name: "Actions sur ton message" })));
  });

  it("modifier un message riche garde sa mise en forme ; inchangé, rien ne part", async () => {
    const rich = structuredClone(CHANNEL);
    Object.assign(rich.messages[1]!, {
      corps: "Rendez-vous 9 h ici",
      corps_html: '<div class="trix-content"><p>Rendez-vous <strong>9 h</strong> <a href="https://exemple.org" target="_blank" rel="noopener noreferrer">ici</a></p></div>',
      corps_edition: '<p>Rendez-vous <strong>9 h</strong> <a href="https://exemple.org">ici</a></p>',
    });
    const { calls } = stub(rich);
    renderPage("/messaging/channel/40");
    const li = (await screen.findByText("9 h", { selector: "strong" })).closest("li") as HTMLElement;
    expect(within(li).getByRole("link", { name: "ici" })).toHaveAttribute("target", "_blank");
    fireEvent.click(within(li).getByRole("button", { name: /^Actions sur/ }));
    fireEvent.click(within(screen.getByRole("menu")).getByRole("menuitem", { name: "Modifier" }));
    const field = within(li).getByRole("textbox", { name: "Modifier ton message" });
    expect(field.innerHTML).toBe('<p>Rendez-vous <strong>9 h</strong> <a href="https://exemple.org">ici</a></p>');
    fireEvent.click(within(li).getByRole("button", { name: "Enregistrer" }));
    expect(within(li).queryByRole("textbox")).toBeNull();
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.click(within(li).getByRole("button", { name: /^Actions sur/ }));
    fireEvent.click(within(screen.getByRole("menu")).getByRole("menuitem", { name: "Modifier" }));
    type(within(li).getByRole("textbox", { name: "Modifier ton message" }), "<p>Rendez-vous <strong>10 h</strong></p>");
    fireEvent.click(within(li).getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByText("Message modifié.")).toBeInTheDocument();
    expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ rich_body: "<p>Rendez-vous <strong>10 h</strong></p>" });
    expect(await screen.findByText("10 h", { selector: "strong" })).toBeInTheDocument();
  });

  it("flèche haut dans le champ vide ouvre la modification de sa dernière ligne", async () => {
    stub();
    renderPage("/messaging/channel/40");
    const li = await row("Oui, à 9 h.");
    const sending = screen.getByRole("textbox", { name: "Message à Verger d'Erpent" });
    fireEvent.keyDown(sending, { key: "ArrowUp" });
    const field = await within(li).findByRole("textbox", { name: "Modifier ton message" });
    expect(field.innerHTML).toBe("<p>Oui, à 9 h.</p>");
    await waitFor(() => expect(document.activeElement).toBe(field));
    // Échap ferme : le focus revient au champ d'envoi, pas au menu.
    fireEvent.keyDown(field, { key: "Escape" });
    expect(within(li).queryByRole("textbox")).toBeNull();
    expect(document.activeElement).toBe(sending);

    // Enregistrer aussi.
    fireEvent.keyDown(sending, { key: "ArrowUp" });
    const still = await within(li).findByRole("textbox", { name: "Modifier ton message" });
    type(still, "<p>Oui, à 10 h.</p>");
    fireEvent.click(within(li).getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByText("Message modifié.")).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("textbox", { name: "Message à Verger d'Erpent" })));
  });

  it("Échap annule la modification et rend le focus au menu", async () => {
    const { calls } = stub();
    renderPage("/messaging/channel/40");
    const { menu, li, bouton: button } = await openMenu("Oui, à 9 h.");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Modifier" }));
    fireEvent.keyDown(within(li).getByRole("textbox", { name: "Modifier ton message" }), { key: "Escape" });
    expect(within(li).queryByRole("textbox")).toBeNull();
    expect(document.activeElement).toBe(button);
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("supprimer : la confirmation, puis le message part et le focus va au suivant", async () => {
    const confirm = vi.fn().mockReturnValueOnce(false).mockReturnValue(true);
    vi.stubGlobal("confirm", confirm);
    const { calls } = stub();
    renderPage("/messaging/channel/40");
    let { menu } = await openMenu("Oui, à 9 h.");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Supprimer" }));
    expect(confirm).toHaveBeenCalledWith("Supprimer ce message pour tout le monde ?");
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);

    ({ menu } = await openMenu("Oui, à 9 h."));
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Supprimer" }));
    expect(await screen.findByText("Message supprimé.")).toBeInTheDocument();
    expect(calls.some((a) => a.method === "DELETE" && a.url.endsWith("/api/v1/recordings/40/lines/12"))).toBe(true);
    expect(screen.queryByText("Oui, à 9 h.")).toBeNull();
    await waitFor(() => expect(document.activeElement).toBe(screen.getByText("J'apporte les tuteurs.").closest("li")));
  });

  it("supprimer le dernier message : l'annonce, et le focus au message d'avant", async () => {
    vi.stubGlobal("confirm", vi.fn().mockReturnValue(true));
    const thread = structuredClone(CHANNEL);
    Object.assign(thread.messages[2]!, { auteur: LEA, mien: true, destroyable: true });
    stub(thread);
    renderPage("/messaging/channel/40");
    const { menu } = await openMenu("J'apporte les tuteurs.");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Supprimer" }));
    expect(await screen.findByText("Message supprimé.")).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toBe(screen.getByText("Oui, à 9 h.", { selector: "p" }).closest("li")));
  });

  it("le menu sort de la zone qui défile ; au petit écran, c'est une feuille en bas", async () => {
    stub();
    renderPage("/messaging/channel/40");
    const { menu } = await openMenu("J'apporte les tuteurs.");
    const region = screen.getByRole("region", { name: "Messages de Verger d'Erpent" });
    expect(region.contains(menu)).toBe(false);
    expect(menu.style.position).toBe("fixed");
    fireEvent.keyDown(menu, { key: "Tab" });
    expect(screen.queryByRole("menu")).toBeNull();
    expect(document.activeElement).toHaveAccessibleName("Actions sur le message de Julie Exemple");

    vi.stubGlobal("matchMedia", (q: string) => ({ matches: q === "(max-width: 639px)", media: q, addEventListener() {}, removeEventListener() {} }));
    const { menu: sheet, bouton: button } = await openMenu("J'apporte les tuteurs.");
    expect(sheet).toHaveAttribute("data-sheet");
    expect(sheet.className).toContain("bottom-0");
    expect(document.activeElement).toBe(within(sheet).getAllByRole("menuitem")[0]);
    expect(within(sheet).getByRole("menuitem", { name: "Répondre" })).toBeInTheDocument();

    // Toucher le fond ferme la feuille sans que le geste retombe sur la page.
    const background = document.querySelector<HTMLElement>("[data-menu-background]")!;
    fireEvent.touchStart(background);
    fireEvent.pointerDown(background);
    fireEvent.mouseDown(background);
    expect(screen.getByRole("menu")).toBeInTheDocument();
    fireEvent.click(background);
    expect(screen.queryByRole("menu")).toBeNull();
    expect(document.activeElement).toBe(button);
    expect(screen.getByRole("region", { name: "Messages de Verger d'Erpent" })).toBeInTheDocument();
  });

  it("hors feuille, le focus va au premier item une fois le menu visible, et Tab le ferme", async () => {
    stub();
    renderPage("/messaging/channel/40");
    const { menu, bouton: button } = await openMenu("On plante samedi ?");
    expect(menu).not.toHaveAttribute("data-sheet");
    expect(menu.style.visibility).not.toBe("hidden");
    expect(document.activeElement).toBe(within(menu).getAllByRole("menuitem")[0]);
    fireEvent.keyDown(document.activeElement!, { key: "ArrowDown" });
    expect(document.activeElement).toBe(within(menu).getAllByRole("menuitem")[1]);
    fireEvent.keyDown(document.activeElement!, { key: "Tab" });
    expect(screen.queryByRole("menu")).toBeNull();
    expect(document.activeElement).toBe(button);
  });

  it("l'admin du hub supprime le message d'autrui : la confirmation dit le prix", async () => {
    const confirm = vi.fn().mockReturnValue(true);
    vi.stubGlobal("confirm", confirm);
    const thread = structuredClone(CHANNEL);
    thread.messages[0]!.destroyable = true;
    stub(thread);
    renderPage("/messaging/channel/40");
    const { menu } = await openMenu("On plante samedi ?");
    expect(within(menu).queryByRole("menuitem", { name: "Modifier" })).toBeNull();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Supprimer" }));
    expect(confirm).toHaveBeenCalledWith(
      "Supprimer définitivement le message de Julie Exemple ? Il disparaîtra pour tout le monde, sans corbeille ni rattrapage.",
    );
    expect(await screen.findByText("Message supprimé.")).toBeInTheDocument();
  });

  it("retirer l'aperçu de son lien", async () => {
    vi.stubGlobal("confirm", vi.fn().mockReturnValue(true));
    const thread = structuredClone(CHANNEL);
    Object.assign(thread.messages[1]!, {
      corps: "Regarde https://exemple.org/verger",
      apercus: [{ url: "https://exemple.org/verger", titre: "Le verger", site: "Exemple", description: "Un verger.", image: null }],
      apercu_masquable: true,
    });
    const { calls } = stub(thread);
    renderPage("/messaging/channel/40");
    const title = await screen.findByRole("link", { name: "Le verger" });
    expect(title).toHaveAttribute("target", "_blank");
    expect(screen.getAllByRole("button", { name: "Retirer l'aperçu" })).toHaveLength(1);
    fireEvent.click(screen.getByRole("button", { name: "Retirer l'aperçu" }));
    expect(await screen.findByText("Aperçu retiré.")).toBeInTheDocument();
    expect(calls.some((a) => a.method === "DELETE" && a.url.endsWith("/lines/12/preview"))).toBe(true);
    await waitFor(() => expect(screen.queryByRole("link", { name: "Le verger" })).toBeNull());
  });

  it("un message direct passe par /pings/:id/messages/:id", async () => {
    const thread = structuredClone(CHANNEL);
    thread.conversation = { lieu: "direct", id: 9, nom: "Julie", projet: null, archive: false, lecture_seule: false, sourdine: false};
    thread.messages[0]!.editable = true;
    thread.messages[0]!.mien = true;
    const { calls } = stub(thread);
    renderPage("/messaging/direct/9");
    const { menu } = await openMenu("On plante samedi ?");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Modifier" }));
    const field = await screen.findByRole("textbox", { name: /Modifier/ });
    field.innerHTML = "<p>On plante dimanche ?</p>";
    fireEvent.input(field);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await screen.findByText("Message modifié.");
    expect(calls.some((a) => a.method === "PATCH" && a.url.endsWith("/api/v1/pings/9/messages/11"))).toBe(true);
  });

  it("en lecture seule : ni réponse ; garder de côté et supprimer le sien restent offerts, comme en v1", async () => {
    const thread = structuredClone(CHANNEL);
    thread.conversation = { ...thread.conversation, archive: true, lecture_seule: true };
    thread.messages[1]!.editable = false;
    stub(thread);
    renderPage("/messaging/channel/40");
    // Le message d'autrui garde son menu, réduit à « Garder de côté » (toujours offert en v1).
    const other = await openMenu("On plante samedi ?");
    // Les réactions se lisent, sans bouton : on ne réagit plus dans un canal archivé.
    expect(within(other.li).getByText("1 réaction 👍 de Julie Exemple")).toBeInTheDocument();
    expect(within(other.li).queryByRole("button", { name: /réaction/ })).toBeNull();
    expect(within(other.menu).getAllByRole("menuitem").map((i) => i.textContent)).toEqual(["Garder de côté"]);
    fireEvent.keyDown(other.menu, { key: "Escape" });
    const { menu } = await openMenu("Oui, à 9 h.");
    expect(within(menu).queryByRole("menuitem", { name: "Répondre dans le fil" })).toBeNull();
    expect(within(menu).queryByRole("menuitem", { name: "Répondre" })).toBeNull();
    expect(within(menu).getByRole("menuitem", { name: "Supprimer" })).toBeInTheDocument();
  });

  it("un geste refusé le dit, sans rien changer", async () => {
    const thread = structuredClone(CHANNEL);
    thread.messages[0]!.apercus = [{ url: "https://exemple.org", site: "exemple.org", titre: "Le verger", description: null, image: null }];
    thread.messages[0]!.apercu_masquable = true;
    vi.stubGlobal("confirm", vi.fn().mockReturnValue(true));
    stub(thread, { echec: true });
    renderPage("/messaging/channel/40");
    fireEvent.click(await screen.findByRole("button", { name: "Retirer l'aperçu" }));
    expect(await screen.findByText("Ce canal est en lecture seule : rien n'a changé.")).toBeInTheDocument();
  });
});
