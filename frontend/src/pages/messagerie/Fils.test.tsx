import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Fenetre, FilDeDiscussion, FilSuivi, Garde, Message } from "../../api/messagerie";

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
const SOMMAIRE = {
  hub: { id: 1, name: "Semisto Wallonie" }, non_lus: [], favoris: [], qg: null, sections: [],
  directs: [], aucun_canal: false, aucun_direct: false, gardes_a_traiter: 1, fils_non_lus: 2,
};
const JULIE = { id: 2, name: "Julie Exemple" };
const LEA = { id: 1, name: "Léa Martin" };

const msg = (id: number, corps: string, extra: Partial<Message> = {}): Message => ({
  id, corps, corps_html: `<p>${corps}</p>`, corps_edition: null, auteur: JULIE, mien: false, created_at: `2026-12-01T10:${String(id).padStart(2, "0")}:00Z`,
  reponses: 0, fil_de: null, fil_racine_id: null, derniers_repondants: [], derniere_reponse_at: null, garde_id: null, fichiers: [], note_vocale: null,
  boosts: [], reponse_a: null, editable: false, destroyable: false, apercus: [], apercu_masquable: false, ...extra,
});

const CONVERSATION = { lieu: "canal" as const, id: 40, nom: "Verger d'Erpent", projet: { id: 4, name: "Verger d'Erpent" }, archive: false, lecture_seule: false, sourdine: false, v1: "/ouvrir/salon/40" };

const CANAL: Fenetre = {
  conversation: CONVERSATION,
  messages: [
    msg(11, "On plante samedi ?", { reponses: 2, derniers_repondants: [LEA, JULIE], derniere_reponse_at: "2026-12-01T11:00:00Z" }),
    msg(12, "Je prends la bêche.", { fil_de: "Julie", fil_racine_id: 11 }),
    msg(13, "Les tuteurs sont là."),
  ],
  plus_anciens: false,
  frontiere_id: null,
};

const DISCUSSION: FilDeDiscussion = {
  conversation: CONVERSATION,
  racine: CANAL.messages[0]!,
  reponses: [msg(12, "Je prends la bêche.", { fil_de: "Julie", fil_racine_id: 11, auteur: LEA, mien: true }), msg(14, "Et moi les gants.", { fil_racine_id: 11 })],
  suivi: true,
  concerne: true,
};

const FILS: FilSuivi[] = [
  { lieu: "canal", conversation_id: 40, nom: "Verger d'Erpent", racine_id: 11, auteur: JULIE, auteur_court: "Julie", extrait: "On plante samedi ?", reponses: 2, derniere: "2026-12-01T11:00:00Z", non_lus: 2 },
  { lieu: "direct", conversation_id: 9, nom: "Julie", racine_id: 31, auteur: LEA, auteur_court: "Léa", extrait: "Le devis ?", reponses: 1, derniere: "2026-11-30T09:00:00Z", non_lus: 0 },
];

const garde = (id: number, extra: Partial<Garde> = {}): Garde => ({
  id, kind: "campfire", message_id: 13, channel_id: 40, channel_name: "Verger d'Erpent", thread_root_id: null, excerpt: "Les tuteurs sont là.",
  author: "Julie", message_created_at: "2026-12-01T10:13:00Z", completed: false, completed_at: null, personal_reminder_id: null, ...extra,
});

type Appel = { url: string; method: string; body: unknown };

function stub({ discussion = DISCUSSION, gardes = [garde(5), garde(6, { message_id: 12, thread_root_id: 11, excerpt: "" })] } = {}) {
  const appels: Appel[] = [];
  const etat = { canal: structuredClone(CANAL), discussion: structuredClone(discussion), gardes: structuredClone(gardes) };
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
      if (url.endsWith("/my/messaging/threads")) return ok({ fils: FILS });
      if (url.endsWith("/thread_unfollows")) {
        etat.discussion.suivi = method === "DELETE";
        return method === "DELETE" ? vide() : ok({}, 201);
      }
      if (url.includes("/my/saved_messages?status=")) {
        const fait = url.endsWith("completed");
        return ok({ saved_messages: etat.gardes.filter((g) => g.completed === fait) });
      }
      if (url.endsWith("/my/saved_messages") && method === "POST") {
        etat.canal.messages.find((m) => m.id === body.message_id)!.garde_id = 77;
        return ok({ saved_message: garde(77) }, 201);
      }
      const geste = url.match(/\/my\/saved_messages\/(\d+)(\/task)?$/);
      if (geste) {
        const id = Number(geste[1]);
        const g = etat.gardes.find((x) => x.id === id);
        if (geste[2]) Object.assign(g!, { personal_reminder_id: 300, completed: true, completed_at: "2026-12-02T09:00:00Z" });
        else if (method === "PATCH") g!.completed = body.saved_message.completed;
        else {
          etat.gardes = etat.gardes.filter((x) => x.id !== id);
          for (const m of etat.canal.messages) if (m.garde_id === id) m.garde_id = null;
        }
        return method === "DELETE" ? vide() : ok({ saved_message: g }, geste[2] ? 201 : 200);
      }
      if (url.includes("/threads/")) return ok(structuredClone(etat.discussion));
      if (url.endsWith("/messages") && method === "POST") {
        const nouveau = msg(20, body.rich_body.replace(/<[^>]+>/g, ""), { mien: true, auteur: LEA, fil_racine_id: body.thread_parent_id ?? null });
        if (body.thread_parent_id) etat.discussion.reponses.push(nouveau);
        if (!body.thread_parent_id || body.also_in_channel) etat.canal.messages.push(nouveau);
        return ok({ message: nouveau }, 201);
      }
      return ok(structuredClone(etat.canal));
    }),
  );
  return { appels, etat };
}

let client = makeQueryClient();
function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  client = makeQueryClient();
  render(
    <QueryClientProvider client={client}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const taper = (champ: HTMLElement, html: string) => {
  champ.innerHTML = html;
  fireEvent.input(champ);
};
const ligne = async (texte: string) => (await screen.findByText(texte, { selector: "p" })).closest("li") as HTMLElement;
const panneau = () => screen.findByRole("complementary", { name: "Fil" });

describe("Messagerie : les fils de discussion", () => {
  beforeEach(() => window.localStorage.clear());
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le résumé sous la racine (répondants, nombre, dernière) ouvre le panneau ; une réponse renvoie à son fil", async () => {
    stub();
    const router = renderPage("/messagerie/canal/40");
    const racine = await ligne("On plante samedi ?");
    const resume = within(racine).getByRole("link", { name: /^2 réponses dans le fil, dernière / });
    expect(resume).toHaveAttribute("href", "/messagerie/canal/40/fil/11");
    expect(resume).toHaveTextContent("dernière");
    expect(within(await ligne("Les tuteurs sont là.")).queryByRole("link", { name: /réponse/ })).toBeNull();
    const reponse = screen.getByRole("link", { name: "A répondu dans le fil de Julie" });
    expect(reponse).toHaveAttribute("href", "/messagerie/canal/40/fil/11");
    fireEvent.click(resume);
    const p = await panneau();
    await waitFor(() => expect(within(p).getByRole("heading", { name: "Fil" })).toHaveFocus());
    expect(router.state.location.pathname).toBe("/messagerie/canal/40/fil/11");
    expect(within(p).getByText("Et moi les gants.")).toBeInTheDocument();
    // Dans le panneau : ni résumé, ni « A répondu dans le fil ».
    expect(within(p).queryByRole("link", { name: /^2 réponses/ })).toBeNull();
    expect(within(p).queryByRole("link", { name: /A répondu dans le fil/ })).toBeNull();
  });

  it("« Répondre dans le fil » (menu ···) ouvre le panneau ; il marque le fil lu ; fermer rend le focus à la racine", async () => {
    const { appels } = stub();
    const router = renderPage("/messagerie/canal/40");
    const li = await ligne("Les tuteurs sont là.");
    fireEvent.click(within(li).getByRole("button", { name: /^Actions sur/ }));
    const item = within(screen.getByRole("menu")).getByRole("menuitem", { name: "Répondre dans le fil" });
    expect(item).toHaveAttribute("href", "/messagerie/canal/40/fil/13");
    fireEvent.click(within(await ligne("On plante samedi ?")).getByRole("link", { name: /^2 réponses/ }));
    await panneau();
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/channels/40/threads/11/read"))).toBe(true));
    fireEvent.click(screen.getByRole("link", { name: "Fermer le fil" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messagerie/canal/40"));
    await waitFor(() => expect(screen.getByRole("link", { name: /^2 réponses/ })).toHaveFocus());
  });

  it("répondre : aussi dans le canal par défaut, la case décochée le garde dans le fil ; le brouillon du fil est celui de la v1", async () => {
    window.localStorage.setItem("my-semisto:messaging-draft:1:thread-campfire_line:11", JSON.stringify({ html: "<p>Brouillon v1</p>", at: Date.now() }));
    const { appels } = stub();
    renderPage("/messagerie/canal/40/fil/11");
    const p = await panneau();
    const champ = await within(p).findByRole("textbox", { name: "Répondre dans le fil" });
    expect(champ.innerHTML).toBe("<p>Brouillon v1</p>");
    const caseAussi = within(p).getByRole("checkbox", { name: "Envoyer aussi dans # Verger d'Erpent" });
    expect(caseAussi).toBeChecked();
    expect(within(p).queryByRole("button", { name: /mise en forme/i })).toBeNull();
    taper(champ, "<p>Je viens.</p>");
    fireEvent.keyDown(champ, { key: "Enter" });
    await waitFor(() =>
      expect(appels.find((a) => a.method === "POST" && a.url.endsWith("/channels/40/messages"))?.body).toEqual({ rich_body: "<p>Je viens.</p>", thread_parent_id: 11, also_in_channel: true }),
    );
    expect(await within(p).findByText("Réponse envoyée dans le fil et dans la conversation.")).toBeInTheDocument();
    expect(window.localStorage.getItem("my-semisto:messaging-draft:1:thread-campfire_line:11")).toBeNull();
    fireEvent.click(caseAussi);
    taper(champ, "<p>Rien que le fil.</p>");
    fireEvent.click(within(p).getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(appels.filter((a) => a.method === "POST" && a.url.endsWith("/messages"))[1]?.body).toMatchObject({ thread_parent_id: 11, also_in_channel: false }));
    expect(await within(p).findByText("Réponse envoyée dans le fil.")).toBeInTheDocument();
  });

  it("ne plus suivre, puis suivre : la porte /thread_unfollows, le bandeau et l'annonce", async () => {
    const { appels } = stub();
    renderPage("/messagerie/canal/40/fil/11");
    const p = await panneau();
    fireEvent.click(await within(p).findByRole("button", { name: "Ne plus suivre" }));
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/thread_unfollows"))).toMatchObject({ method: "POST", body: { kind: "campfire", id: 40, message_id: 11 } }));
    expect(await within(p).findByText(/Tu ne suis plus ce fil\. Ses réponses ne te notifient plus/)).toBeInTheDocument();
    expect(within(p).getByText("Tu ne suis plus ce fil.", { selector: "[role=status]" })).toBeInTheDocument();
    fireEvent.click(await within(p).findByRole("button", { name: "Suivre le fil" }));
    await waitFor(() => expect(appels.filter((a) => a.url.endsWith("/thread_unfollows"))[1]?.method).toBe("DELETE"));
    await waitFor(() => expect(within(p).queryByText(/Ses réponses ne te notifient plus/)).toBeNull());
  });

  it("qui n'est pas concerné ne voit pas le bouton ; un fil introuvable le dit", async () => {
    stub({ discussion: { ...DISCUSSION, concerne: false } });
    renderPage("/messagerie/canal/40/fil/11");
    const p = await panneau();
    await within(p).findByText("Et moi les gants.");
    expect(within(p).queryByRole("button", { name: /suivre/i })).toBeNull();
    cleanup();
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME)));
      if (url.endsWith("/my/messaging")) return Promise.resolve(new Response(JSON.stringify({ messagerie: SOMMAIRE })));
      if (url.includes("/threads/")) return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
      return Promise.resolve(new Response(JSON.stringify(CANAL)));
    }));
    renderPage("/messagerie/canal/40/fil/999");
    expect(await screen.findByText("Ce fil n'existe plus, ou tu n'y as pas accès.")).toBeInTheDocument();
  });

  it("au téléphone, le panneau prend la place de la conversation, avec un retour", async () => {
    vi.stubGlobal("matchMedia", (q: string) => ({ matches: q === "(max-width: 767px)", media: q, addEventListener() {}, removeEventListener() {} }));
    stub();
    renderPage("/messagerie/canal/40/fil/11");
    const p = await panneau();
    const conversation = (await screen.findByRole("region", { name: "Messages de Verger d'Erpent", hidden: true })).closest("section")!.parentElement!;
    expect(conversation.className).toContain("hidden lg:block");
    expect(within(p).getByRole("link", { name: "Retour" })).toHaveAttribute("href", "/messagerie/canal/40");
    expect((await screen.findByRole("navigation", { name: "Conversations", hidden: true })).parentElement!.className).toContain("hidden md:flex");
  });

  it("la vue « Fils » : les fils suivis, leurs non-lus, chacun ouvre son panneau", async () => {
    stub();
    renderPage("/messagerie/fils");
    expect(await screen.findByRole("heading", { name: "Fils de discussion" })).toBeInTheDocument();
    const nav = await screen.findByRole("navigation", { name: "Conversations", hidden: true });
    expect(within(nav).getByRole("link", { name: /Fils/, current: "page", hidden: true })).toHaveAttribute("href", "/messagerie/fils");
    const lien = await screen.findByRole("link", { name: /On plante samedi/ });
    expect(lien).toHaveAttribute("href", "/messagerie/canal/40/fil/11");
    expect(lien).toHaveTextContent("2 réponses non lues");
    expect(lien).toHaveTextContent("2 réponses · dernière");
    expect(screen.getByRole("link", { name: /Le devis/ })).toHaveAttribute("href", "/messagerie/direct/9/fil/31");
  });
});

describe("Messagerie : gardés de côté", () => {
  beforeEach(() => window.localStorage.clear());
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le menu ··· garde un message de côté, le repère s'affiche, puis « Ne plus garder de côté » le retire", async () => {
    const { appels } = stub();
    renderPage("/messagerie/canal/40");
    let li = await ligne("Les tuteurs sont là.");
    fireEvent.click(within(li).getByRole("button", { name: /^Actions sur/ }));
    fireEvent.click(within(screen.getByRole("menu")).getByRole("menuitem", { name: "Garder de côté" }));
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/my/saved_messages") && a.method === "POST")?.body).toEqual({ kind: "campfire", message_id: 13 }));
    expect(await screen.findByText("Message gardé de côté.")).toBeInTheDocument();
    li = await ligne("Les tuteurs sont là.");
    expect(await within(li).findByText("Gardé de côté")).toBeInTheDocument();
    await waitFor(() => expect(within(li).getByRole("button", { name: /^Actions sur/ })).toHaveFocus());
    fireEvent.click(within(li).getByRole("button", { name: /^Actions sur/ }));
    fireEvent.click(within(screen.getByRole("menu")).getByRole("menuitem", { name: "Ne plus garder de côté" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/my/saved_messages/77") && a.method === "DELETE")).toBe(true));
    expect(await screen.findByText("Message retiré des gardés de côté.")).toBeInTheDocument();
  });

  it("la vue : « Voir le message » (dans son fil si c'en est une réponse), « Créer une tâche », « Fait »", async () => {
    const { appels } = stub();
    renderPage("/messagerie/gardes");
    expect(await screen.findByRole("heading", { name: "Gardés de côté" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "À traiter", current: "page" })).toHaveAttribute("href", "/messagerie/gardes");
    const lignes = await screen.findAllByRole("link", { name: "Voir le message" });
    expect(lignes[0]).toHaveAttribute("href", "/messagerie/canal/40?message=13");
    expect(lignes[1]).toHaveAttribute("href", "/messagerie/canal/40/fil/11?message=12");
    expect(screen.getByText(/un fichier/)).toBeInTheDocument();
    const [tache] = screen.getAllByRole("button", { name: /Créer une tâche/ });
    fireEvent.click(tache!);
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/my/saved_messages/5/task"))).toBe(true));
    expect(await screen.findByText("Tâche créée dans Mes tâches.")).toBeInTheDocument();
    // La marque devenue tâche est traitée : elle quitte l'onglet, le focus va à la voisine.
    await waitFor(() => expect(screen.getAllByRole("link", { name: "Voir le message" })).toHaveLength(1));
    await waitFor(() => expect(screen.getByRole("link", { name: "Voir le message" })).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: /Fait/ }));
    await waitFor(() => expect(appels.find((a) => a.method === "PATCH")).toMatchObject({ url: "/api/v1/my/saved_messages/6", body: { saved_message: { completed: true } } }));
    expect(await screen.findByText("Message rangé dans les traités.")).toBeInTheDocument();
    expect(await screen.findByText("Aucun message à traiter.")).toBeInTheDocument();
    await waitFor(() => expect(screen.getByRole("heading", { name: "Gardés de côté" })).toHaveFocus());
  });

  it("l'onglet Traités : remettre à traiter, ne plus garder de côté ; vide, il le dit", async () => {
    const { appels } = stub({ gardes: [garde(5, { completed: true, completed_at: "2026-12-01T12:00:00Z" }), garde(8, { completed: true, completed_at: "2026-12-01T12:00:00Z", personal_reminder_id: 4 })] });
    renderPage("/messagerie/gardes?statut=traites");
    expect(await screen.findByText(/Traité le 1 décembre/)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Traités", current: "page" })).toBeInTheDocument();
    expect(screen.getByText("Devenu une tâche dans Mes tâches")).toBeInTheDocument();
    expect(screen.getByText("Tu es seul·e à les voir.", { exact: false })).toBeInTheDocument();
    fireEvent.click(screen.getAllByRole("button", { name: "Ne plus garder de côté" })[1]!);
    await waitFor(() => expect(appels.some((a) => a.method === "DELETE" && a.url.endsWith("/my/saved_messages/8"))).toBe(true));
    await waitFor(() => expect(screen.getByRole("link", { name: "Voir le message" })).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Ne plus garder de côté" }));
    await waitFor(() => expect(appels.some((a) => a.method === "DELETE" && a.url.endsWith("/my/saved_messages/5"))).toBe(true));
    expect(await screen.findByText("Aucun message traité pour l'instant.")).toBeInTheDocument();
    await waitFor(() => expect(screen.getByRole("heading", { name: "Gardés de côté" })).toHaveFocus());
  });

  it("« Voir le message » ouvre la conversation sur ce message, focus posé", async () => {
    stub();
    renderPage("/messagerie/canal/40?message=13");
    const li = await ligne("Les tuteurs sont là.");
    await waitFor(() => expect(li).toHaveFocus());
  });

  it("« Voir le message » d'une réponse gardée dans son fil la montre dans le panneau, focus posé", async () => {
    stub();
    renderPage("/messagerie/canal/40/fil/11?message=14");
    const p = await panneau();
    const reponse = (await within(p).findByText("Et moi les gants.")).closest("[data-message-fil]");
    await waitFor(() => expect(reponse).toHaveFocus());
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
    const router = renderPage("/messagerie/canal/40");
    const li = await ligne("On plante samedi ?");
    fireEvent.click(within(li).getByRole("button", { name: /^Actions sur/ }));
    fireEvent.click(within(screen.getByRole("menu")).getByRole("menuitem", { name: "Répondre dans le fil" }));
    const p = await panneau();
    await waitFor(() => expect(within(p).getByRole("textbox", { name: "Répondre dans le fil" })).toHaveFocus());
    expect(within(p).getByText("Verger d'Erpent").parentElement).toHaveTextContent("# Verger d'Erpent");
    expect(within(p).getByRole("button", { name: "Joindre un fichier" })).toBeInTheDocument();
    expect(within(p).queryByText(/restent dans l'ancienne version/)).toBeNull();
    // Le menu d'une réponse prend Échap pour lui : le fil reste ouvert.
    const bouton = within((await within(p).findByText("Et moi les gants.")).closest("[data-message-fil]") as HTMLElement).getByRole("button", { name: /^Actions sur/ });
    fireEvent.click(bouton);
    fireEvent.keyDown(screen.getByRole("menu"), { key: "Escape" });
    expect(router.state.location.pathname).toBe("/messagerie/canal/40/fil/11");
    fireEvent.keyDown(bouton, { key: "Escape" });
    await waitFor(() => expect(router.state.location.pathname).toBe("/messagerie/canal/40"));
  });

  it("une réponse d'autrui arrivée à la relecture est annoncée ; la sienne et celles du premier chargement se taisent", async () => {
    const { etat } = stub();
    renderPage("/messagerie/canal/40/fil/11");
    const p = await panneau();
    await within(p).findByText("Et moi les gants.");
    const annonce = within(p).getByTestId("annonce-fil-nouvelles");
    expect(annonce).toBeEmptyDOMElement();
    etat.discussion.reponses.push(msg(15, "J'arrive.", { auteur: { id: 3, name: "Marc Exemple" } }), msg(16, "Moi aussi.", { auteur: LEA, mien: true }));
    // La relecture des 10 s, provoquée.
    await client.refetchQueries({ queryKey: ["messagerie"] });
    await waitFor(() => expect(annonce).toHaveTextContent("1 nouveau message de Marc Exemple."));
  });
});
