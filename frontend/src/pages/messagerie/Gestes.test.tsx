import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Fenetre, Message } from "../../api/messagerie";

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
const SOMMAIRE = {
  hub: { id: 1, name: "Semisto Wallonie" }, non_lus: [], favoris: [], qg: null, sections: [], directs: [],
  aucun_canal: false, aucun_direct: false, gardes_a_traiter: 0, fils_non_lus: null,
};
const JULIE = { id: 2, name: "Julie Exemple" };
const LEA = { id: 1, name: "Léa Martin" };

const msg = (id: number, corps: string, extra: Partial<Message> = {}): Message => ({
  id, corps, corps_html: corps ? `<p>${corps.replace(/&/g, "&amp;").replace(/</g, "&lt;")}</p>` : null, corps_edition: null, auteur: JULIE, mien: false, created_at: `2026-12-01T10:${String(id).padStart(2, "0")}:00Z`,
  reponses: 0, fil_de: null, fil_racine_id: null, derniers_repondants: [], derniere_reponse_at: null, garde_id: null, fichiers: [], note_vocale: null,
  boosts: [], reponse_a: null, editable: false, destroyable: false, apercus: [], apercu_masquable: false, ...extra,
});

const CANAL: Fenetre = {
  conversation: { lieu: "canal", id: 40, nom: "Verger d'Erpent", projet: { id: 4, name: "Verger d'Erpent" }, archive: false, lecture_seule: false, sourdine: false},
  messages: [
    msg(11, "On plante samedi ?", { boosts: [{ id: 70, contenu: "👍", auteur: JULIE, mien: false }] }),
    msg(12, "Oui, à 9 h.", { auteur: LEA, mien: true, editable: true, destroyable: true }),
    msg(13, "J'apporte les tuteurs.", { reponse_a: { id: 11, auteur: "Julie Exemple", extrait: "On plante samedi ?" } }),
  ],
  plus_anciens: false,
  frontiere_id: null,
};

type Appel = { url: string; method: string; body: unknown };

function stub(fil: Fenetre = CANAL, { echec = false } = {}) {
  const appels: Appel[] = [];
  const etat = { donnees: structuredClone(fil) };
  const trouver = (id: number) => etat.donnees.messages.find((m) => m.id === id)!;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, body });
      const ok = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      const vide = () => Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok({ messagerie: SOMMAIRE });
      if (url.endsWith("/read")) return vide();
      const geste = url.match(/\/(?:lines|messages)\/(\d+)(\/boost|\/preview)?$/);
      if (geste && method !== "GET") {
        if (echec) return ok({ error: { code: "read_only_project" } }, 403);
        const m = trouver(Number(geste[1]));
        if (geste[2] === "/boost" && method === "POST") m.boosts.push({ id: 99, contenu: body.content, auteur: LEA, mien: true });
        else if (geste[2] === "/boost") m.boosts = m.boosts.filter((b) => b.id !== body.boost_id);
        else if (geste[2] === "/preview") m.apercus = [];
        else if (method === "PATCH") {
          m.corps = body.rich_body.replace(/<[^>]+>/g, "");
          m.corps_html = body.rich_body;
          m.corps_edition = body.rich_body;
        }
        else etat.donnees.messages = etat.donnees.messages.filter((x) => x.id !== m.id);
        return method === "DELETE" && geste[2] !== "/boost" ? vide() : ok({}, method === "POST" ? 201 : 200);
      }
      if (url.endsWith("/messages") && method === "POST") {
        const nouveau = msg(20, body.rich_body.replace(/<[^>]+>/g, ""), { mien: true, auteur: LEA, reponse_a: body.reply_to_id ? { id: body.reply_to_id, auteur: "Julie Exemple", extrait: "…" } : null });
        etat.donnees.messages.push(nouveau);
        return ok({ message: nouveau }, 201);
      }
      return ok(structuredClone(etat.donnees));
    }),
  );
  return { appels, etat };
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

const taper = (champ: HTMLElement, html: string) => {
  champ.innerHTML = html;
  fireEvent.input(champ);
};

const ligne = async (texte: string) => (await screen.findByText(texte, { selector: "p" })).closest("li") as HTMLElement;
const ouvrirMenu = async (texte: string) => {
  const li = await ligne(texte);
  const bouton = within(li).getByRole("button", { name: /^Actions sur/ });
  fireEvent.click(bouton);
  return { li, bouton, menu: screen.getByRole("menu") };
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
    const { bouton, menu } = await ouvrirMenu("On plante samedi ?");
    expect(bouton).toHaveAttribute("aria-expanded", "true");
    expect(bouton).toHaveAccessibleName("Actions sur le message de Julie Exemple");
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
    expect(document.activeElement).toBe(bouton);
  });

  it("le menu d'autrui : la grille de réaction et Répondre, ni Modifier ni Supprimer", async () => {
    stub();
    renderPage("/messaging/channel/40");
    const { menu } = await ouvrirMenu("On plante samedi ?");
    expect(within(menu).getByRole("menuitem", { name: "Répondre" })).toBeInTheDocument();
    expect(within(menu).getAllByRole("menuitem", { name: /^Réagir avec/ })).toHaveLength(8);
    expect(within(menu).getByRole("menuitem", { name: "Ajouter une réaction…" })).toBeInTheDocument();
    expect(within(menu).queryByRole("menuitem", { name: "Modifier" })).toBeNull();
    expect(within(menu).queryByRole("menuitem", { name: "Supprimer" })).toBeNull();
  });

  it("réagir : la réaction part, la pastille apparaît, l'annonce le dit et le focus revient au menu du message", async () => {
    const { appels } = stub();
    renderPage("/messaging/channel/40");
    const { menu } = await ouvrirMenu("On plante samedi ?");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Réagir avec 🎉" }));
    expect(await screen.findByText("Réaction 🎉 ajoutée.")).toBeInTheDocument();
    expect(appels.find((a) => a.method === "POST" && a.url.endsWith("/api/v1/recordings/40/lines/11/boost"))?.body).toEqual({ content: "🎉" });
    const li = await ligne("On plante samedi ?");
    await waitFor(() => expect(within(li).getByRole("button", { name: "1 réaction 🎉 de toi. Retirer la tienne" })).toHaveAttribute("aria-pressed", "true"));
    await waitFor(() => expect(document.activeElement).toBe(within(li).getByRole("button", { name: /^Actions sur/ })));
  });

  it("les pastilles regroupent par emoji, disent qui ; un clic ajoute la sienne ou la retire", async () => {
    const fil = structuredClone(CANAL);
    fil.messages[0]!.boosts.push({ id: 71, contenu: "👍", auteur: LEA, mien: true }, { id: 72, contenu: "🌱", auteur: JULIE, mien: false });
    const { appels } = stub(fil);
    renderPage("/messaging/channel/40");
    const li = await ligne("On plante samedi ?");
    const reactions = within(li).getByRole("list", { name: "Réactions" });
    fireEvent.click(within(reactions).getByRole("button", { name: "2 réactions 👍 de Julie Exemple et toi. Retirer la tienne" }));
    expect(await screen.findByText("Réaction 👍 retirée.")).toBeInTheDocument();
    expect(appels.find((a) => a.method === "DELETE" && a.url.endsWith("/lines/11/boost"))?.body).toEqual({ boost_id: 71 });
    await waitFor(() => expect(within(li).getByRole("button", { name: "1 réaction 👍 de Julie Exemple. Réagir aussi" })).toBeInTheDocument());
    fireEvent.click(within(li).getByRole("button", { name: "1 réaction 🌱 de Julie Exemple. Réagir aussi" }));
    expect(await screen.findByText("Réaction 🌱 ajoutée.")).toBeInTheDocument();
    expect(appels.find((a) => a.method === "POST" && a.url.endsWith("/lines/11/boost"))?.body).toEqual({ content: "🌱" });
  });

  it("ajouter une réaction : le sélecteur complet cherche par nom, comme sur Slack", async () => {
    const { appels } = stub();
    renderPage("/messaging/channel/40");
    const li = await ligne("On plante samedi ?");
    fireEvent.click(within(li).getByRole("button", { name: "Ajouter une réaction" }));
    const choix = screen.getByRole("dialog", { name: "Choisir une réaction" });
    const champ = within(choix).getByRole("searchbox", { name: "Chercher un emoji" });
    expect(champ).toHaveFocus();
    fireEvent.change(champ, { target: { value: "avocado" } });
    fireEvent.click(await within(choix).findByRole("button", { name: "Réagir avec 🥑" }));
    expect(await screen.findByText("Réaction 🥑 ajoutée.")).toBeInTheDocument();
    expect(appels.find((a) => a.method === "POST" && a.url.endsWith("/lines/11/boost"))?.body).toEqual({ content: "🥑" });
    expect(screen.queryByRole("dialog", { name: "Choisir une réaction" })).toBeNull();
  });

  it("répondre en citant : le bandeau, l'envoi porte la citation, Annuler la retire", async () => {
    const { appels } = stub();
    renderPage("/messaging/channel/40");
    let { menu } = await ouvrirMenu("On plante samedi ?");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Répondre" }));
    const champ = screen.getByRole("textbox", { name: "Message à Verger d'Erpent" });
    expect(document.activeElement).toBe(champ);
    expect(document.getElementById("reponse-a")).toHaveTextContent("En réponse à Julie Exemple : On plante samedi ?");
    expect(champ).toHaveAccessibleDescription(/En réponse à Julie Exemple/);
    fireEvent.click(screen.getByRole("button", { name: "Annuler la réponse" }));
    expect(document.getElementById("reponse-a")).toBeNull();

    ({ menu } = await ouvrirMenu("On plante samedi ?"));
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Répondre" }));
    taper(champ, "<p>Oui !</p>");
    fireEvent.keyDown(champ, { key: "Enter" });
    await screen.findByText("Message envoyé.");
    expect(appels.find((a) => a.method === "POST" && a.url.endsWith("/channels/40/messages"))?.body).toEqual({ rich_body: "<p>Oui !</p>", reply_to_id: 11 });
    expect(screen.queryByRole("button", { name: "Annuler la réponse" })).toBeNull();
  });

  it("une citation s'affiche et mène au message cité", async () => {
    stub();
    renderPage("/messaging/channel/40");
    const li = await ligne("J'apporte les tuteurs.");
    const citation = within(li).getByRole("link", { name: /Julie Exemple · On plante samedi \?/ });
    fireEvent.click(citation);
    expect(document.activeElement).toBe(await ligne("On plante samedi ?"));
  });

  it("modifier son message : le champ prérempli, Enregistrer, le fil rechargé, le focus revient", async () => {
    const { appels } = stub();
    renderPage("/messaging/channel/40");
    const { menu, li } = await ouvrirMenu("Oui, à 9 h.");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Modifier" }));
    const champ = within(li).getByRole("textbox", { name: "Modifier ton message" });
    // Un message en texte simple s'ouvre en paragraphes, comme `chat_edit_prefill`.
    expect(champ.innerHTML).toBe("<p>Oui, à 9 h.</p>");
    expect(document.activeElement).toBe(champ);
    taper(champ, "<p>Oui, à 10 h.</p>");
    fireEvent.click(within(li).getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByText("Message modifié.")).toBeInTheDocument();
    expect(appels.find((a) => a.method === "PATCH")).toMatchObject({ url: "/api/v1/recordings/40/lines/12", body: { rich_body: "<p>Oui, à 10 h.</p>" } });
    const recharge = await ligne("Oui, à 10 h.");
    await waitFor(() => expect(document.activeElement).toBe(within(recharge).getByRole("button", { name: "Actions sur ton message" })));
  });

  it("modifier un message riche garde sa mise en forme ; inchangé, rien ne part", async () => {
    const riche = structuredClone(CANAL);
    Object.assign(riche.messages[1]!, {
      corps: "Rendez-vous 9 h ici",
      corps_html: '<div class="trix-content"><p>Rendez-vous <strong>9 h</strong> <a href="https://exemple.org" target="_blank" rel="noopener noreferrer">ici</a></p></div>',
      corps_edition: '<p>Rendez-vous <strong>9 h</strong> <a href="https://exemple.org">ici</a></p>',
    });
    const { appels } = stub(riche);
    renderPage("/messaging/channel/40");
    const li = (await screen.findByText("9 h", { selector: "strong" })).closest("li") as HTMLElement;
    expect(within(li).getByRole("link", { name: "ici" })).toHaveAttribute("target", "_blank");
    fireEvent.click(within(li).getByRole("button", { name: /^Actions sur/ }));
    fireEvent.click(within(screen.getByRole("menu")).getByRole("menuitem", { name: "Modifier" }));
    const champ = within(li).getByRole("textbox", { name: "Modifier ton message" });
    expect(champ.innerHTML).toBe('<p>Rendez-vous <strong>9 h</strong> <a href="https://exemple.org">ici</a></p>');
    fireEvent.click(within(li).getByRole("button", { name: "Enregistrer" }));
    expect(within(li).queryByRole("textbox")).toBeNull();
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.click(within(li).getByRole("button", { name: /^Actions sur/ }));
    fireEvent.click(within(screen.getByRole("menu")).getByRole("menuitem", { name: "Modifier" }));
    taper(within(li).getByRole("textbox", { name: "Modifier ton message" }), "<p>Rendez-vous <strong>10 h</strong></p>");
    fireEvent.click(within(li).getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByText("Message modifié.")).toBeInTheDocument();
    expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ rich_body: "<p>Rendez-vous <strong>10 h</strong></p>" });
    expect(await screen.findByText("10 h", { selector: "strong" })).toBeInTheDocument();
  });

  it("flèche haut dans le champ vide ouvre la modification de sa dernière ligne", async () => {
    stub();
    renderPage("/messaging/channel/40");
    const li = await ligne("Oui, à 9 h.");
    const envoi = screen.getByRole("textbox", { name: "Message à Verger d'Erpent" });
    fireEvent.keyDown(envoi, { key: "ArrowUp" });
    const champ = await within(li).findByRole("textbox", { name: "Modifier ton message" });
    expect(champ.innerHTML).toBe("<p>Oui, à 9 h.</p>");
    await waitFor(() => expect(document.activeElement).toBe(champ));
    // Échap ferme : le focus revient au champ d'envoi, pas au menu.
    fireEvent.keyDown(champ, { key: "Escape" });
    expect(within(li).queryByRole("textbox")).toBeNull();
    expect(document.activeElement).toBe(envoi);

    // Enregistrer aussi.
    fireEvent.keyDown(envoi, { key: "ArrowUp" });
    const encore = await within(li).findByRole("textbox", { name: "Modifier ton message" });
    taper(encore, "<p>Oui, à 10 h.</p>");
    fireEvent.click(within(li).getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByText("Message modifié.")).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("textbox", { name: "Message à Verger d'Erpent" })));
  });

  it("Échap annule la modification et rend le focus au menu", async () => {
    const { appels } = stub();
    renderPage("/messaging/channel/40");
    const { menu, li, bouton } = await ouvrirMenu("Oui, à 9 h.");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Modifier" }));
    fireEvent.keyDown(within(li).getByRole("textbox", { name: "Modifier ton message" }), { key: "Escape" });
    expect(within(li).queryByRole("textbox")).toBeNull();
    expect(document.activeElement).toBe(bouton);
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("supprimer : la confirmation, puis le message part et le focus va au suivant", async () => {
    const confirmer = vi.fn().mockReturnValueOnce(false).mockReturnValue(true);
    vi.stubGlobal("confirm", confirmer);
    const { appels } = stub();
    renderPage("/messaging/channel/40");
    let { menu } = await ouvrirMenu("Oui, à 9 h.");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Supprimer" }));
    expect(confirmer).toHaveBeenCalledWith("Supprimer ce message pour tout le monde ?");
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);

    ({ menu } = await ouvrirMenu("Oui, à 9 h."));
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Supprimer" }));
    expect(await screen.findByText("Message supprimé.")).toBeInTheDocument();
    expect(appels.some((a) => a.method === "DELETE" && a.url.endsWith("/api/v1/recordings/40/lines/12"))).toBe(true);
    expect(screen.queryByText("Oui, à 9 h.")).toBeNull();
    await waitFor(() => expect(document.activeElement).toBe(screen.getByText("J'apporte les tuteurs.").closest("li")));
  });

  it("supprimer le dernier message : l'annonce, et le focus au message d'avant", async () => {
    vi.stubGlobal("confirm", vi.fn().mockReturnValue(true));
    const fil = structuredClone(CANAL);
    Object.assign(fil.messages[2]!, { auteur: LEA, mien: true, destroyable: true });
    stub(fil);
    renderPage("/messaging/channel/40");
    const { menu } = await ouvrirMenu("J'apporte les tuteurs.");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Supprimer" }));
    expect(await screen.findByText("Message supprimé.")).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toBe(screen.getByText("Oui, à 9 h.", { selector: "p" }).closest("li")));
  });

  it("le menu sort de la zone qui défile ; au petit écran, c'est une feuille en bas", async () => {
    stub();
    renderPage("/messaging/channel/40");
    const { menu } = await ouvrirMenu("J'apporte les tuteurs.");
    const region = screen.getByRole("region", { name: "Messages de Verger d'Erpent" });
    expect(region.contains(menu)).toBe(false);
    expect(menu.style.position).toBe("fixed");
    fireEvent.keyDown(menu, { key: "Tab" });
    expect(screen.queryByRole("menu")).toBeNull();
    expect(document.activeElement).toHaveAccessibleName("Actions sur le message de Julie Exemple");

    vi.stubGlobal("matchMedia", (q: string) => ({ matches: q === "(max-width: 639px)", media: q, addEventListener() {}, removeEventListener() {} }));
    const { menu: feuille, bouton } = await ouvrirMenu("J'apporte les tuteurs.");
    expect(feuille).toHaveAttribute("data-feuille");
    expect(feuille.className).toContain("bottom-0");
    expect(document.activeElement).toBe(within(feuille).getAllByRole("menuitem")[0]);
    expect(within(feuille).getByRole("menuitem", { name: "Répondre" })).toBeInTheDocument();

    // Toucher le fond ferme la feuille sans que le geste retombe sur la page.
    const fond = document.querySelector<HTMLElement>("[data-fond-menu]")!;
    fireEvent.touchStart(fond);
    fireEvent.pointerDown(fond);
    fireEvent.mouseDown(fond);
    expect(screen.getByRole("menu")).toBeInTheDocument();
    fireEvent.click(fond);
    expect(screen.queryByRole("menu")).toBeNull();
    expect(document.activeElement).toBe(bouton);
    expect(screen.getByRole("region", { name: "Messages de Verger d'Erpent" })).toBeInTheDocument();
  });

  it("hors feuille, le focus va au premier item une fois le menu visible, et Tab le ferme", async () => {
    stub();
    renderPage("/messaging/channel/40");
    const { menu, bouton } = await ouvrirMenu("On plante samedi ?");
    expect(menu).not.toHaveAttribute("data-feuille");
    expect(menu.style.visibility).not.toBe("hidden");
    expect(document.activeElement).toBe(within(menu).getAllByRole("menuitem")[0]);
    fireEvent.keyDown(document.activeElement!, { key: "ArrowDown" });
    expect(document.activeElement).toBe(within(menu).getAllByRole("menuitem")[1]);
    fireEvent.keyDown(document.activeElement!, { key: "Tab" });
    expect(screen.queryByRole("menu")).toBeNull();
    expect(document.activeElement).toBe(bouton);
  });

  it("l'admin du hub supprime le message d'autrui : la confirmation dit le prix", async () => {
    const confirmer = vi.fn().mockReturnValue(true);
    vi.stubGlobal("confirm", confirmer);
    const fil = structuredClone(CANAL);
    fil.messages[0]!.destroyable = true;
    stub(fil);
    renderPage("/messaging/channel/40");
    const { menu } = await ouvrirMenu("On plante samedi ?");
    expect(within(menu).queryByRole("menuitem", { name: "Modifier" })).toBeNull();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Supprimer" }));
    expect(confirmer).toHaveBeenCalledWith(
      "Supprimer définitivement le message de Julie Exemple ? Il disparaîtra pour tout le monde, sans corbeille ni rattrapage.",
    );
    expect(await screen.findByText("Message supprimé.")).toBeInTheDocument();
  });

  it("retirer l'aperçu de son lien", async () => {
    vi.stubGlobal("confirm", vi.fn().mockReturnValue(true));
    const fil = structuredClone(CANAL);
    Object.assign(fil.messages[1]!, {
      corps: "Regarde https://exemple.org/verger",
      apercus: [{ url: "https://exemple.org/verger", titre: "Le verger", site: "Exemple", description: "Un verger.", image: null }],
      apercu_masquable: true,
    });
    const { appels } = stub(fil);
    renderPage("/messaging/channel/40");
    const titre = await screen.findByRole("link", { name: "Le verger" });
    expect(titre).toHaveAttribute("target", "_blank");
    expect(screen.getAllByRole("button", { name: "Retirer l'aperçu" })).toHaveLength(1);
    fireEvent.click(screen.getByRole("button", { name: "Retirer l'aperçu" }));
    expect(await screen.findByText("Aperçu retiré.")).toBeInTheDocument();
    expect(appels.some((a) => a.method === "DELETE" && a.url.endsWith("/lines/12/preview"))).toBe(true);
    await waitFor(() => expect(screen.queryByRole("link", { name: "Le verger" })).toBeNull());
  });

  it("un message direct passe par /pings/:id/messages/:id", async () => {
    const fil = structuredClone(CANAL);
    fil.conversation = { lieu: "direct", id: 9, nom: "Julie", projet: null, archive: false, lecture_seule: false, sourdine: false};
    fil.messages[0]!.editable = true;
    fil.messages[0]!.mien = true;
    const { appels } = stub(fil);
    renderPage("/messaging/direct/9");
    const { menu } = await ouvrirMenu("On plante samedi ?");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Modifier" }));
    const champ = await screen.findByRole("textbox", { name: /Modifier/ });
    champ.innerHTML = "<p>On plante dimanche ?</p>";
    fireEvent.input(champ);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await screen.findByText("Message modifié.");
    expect(appels.some((a) => a.method === "PATCH" && a.url.endsWith("/api/v1/pings/9/messages/11"))).toBe(true);
  });

  it("en lecture seule : ni réponse ; garder de côté et supprimer le sien restent offerts, comme en v1", async () => {
    const fil = structuredClone(CANAL);
    fil.conversation = { ...fil.conversation, archive: true, lecture_seule: true };
    fil.messages[1]!.editable = false;
    stub(fil);
    renderPage("/messaging/channel/40");
    // Le message d'autrui garde son menu, réduit à « Garder de côté » (toujours offert en v1).
    const autre = await ouvrirMenu("On plante samedi ?");
    // Les réactions se lisent, sans bouton : on ne réagit plus dans un canal archivé.
    expect(within(autre.li).getByText("1 réaction 👍 de Julie Exemple")).toBeInTheDocument();
    expect(within(autre.li).queryByRole("button", { name: /réaction/ })).toBeNull();
    expect(within(autre.menu).getAllByRole("menuitem").map((i) => i.textContent)).toEqual(["Garder de côté"]);
    fireEvent.keyDown(autre.menu, { key: "Escape" });
    const { menu } = await ouvrirMenu("Oui, à 9 h.");
    expect(within(menu).queryByRole("menuitem", { name: "Répondre dans le fil" })).toBeNull();
    expect(within(menu).queryByRole("menuitem", { name: "Répondre" })).toBeNull();
    expect(within(menu).getByRole("menuitem", { name: "Supprimer" })).toBeInTheDocument();
  });

  it("un geste refusé le dit, sans rien changer", async () => {
    const fil = structuredClone(CANAL);
    fil.messages[0]!.apercus = [{ url: "https://exemple.org", site: "exemple.org", titre: "Le verger", description: null, image: null }];
    fil.messages[0]!.apercu_masquable = true;
    vi.stubGlobal("confirm", vi.fn().mockReturnValue(true));
    stub(fil, { echec: true });
    renderPage("/messaging/channel/40");
    fireEvent.click(await screen.findByRole("button", { name: "Retirer l'aperçu" }));
    expect(await screen.findByText("Ce canal est en lecture seule : rien n'a changé.")).toBeInTheDocument();
  });
});
