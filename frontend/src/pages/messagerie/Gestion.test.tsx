import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Fenetre, Sommaire } from "../../api/messagerie";
import { attendreFocus, trouverDialogue } from "../../test/attentes";

// Gérer ses conversations : nouveau message direct (sélecteur de personnes),
// le menu ··· (sourdine, renommer, ajouter, quitter), la pastille « En ligne ».

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};
const JULIE = { id: 2, name: "Julie Exemple" };
const SOMMAIRE: Sommaire = {
  hub: { id: 1, name: "Semisto Wallonie" },
  non_lus: [],
  favoris: [],
  qg: null,
  sections: [{ cle: "x", titre: null, couleur: null, canaux: [{ lieu: "canal", id: 40, nom: "Verger d'Erpent", projet_id: 4, non_lus: 0, sourdine: false }] }],
  directs: [
    { lieu: "direct", id: 9, nom: "Julie Exemple", groupe: false, participants: [JULIE], non_lus: 0, sourdine: false },
    { lieu: "direct", id: 10, nom: "Équipe verger", groupe: true, participants: [JULIE, { id: 3, name: "Marc Exemple" }], non_lus: 0, sourdine: true },
  ],
  aucun_canal: false,
  aucun_direct: false,
  gardes_a_traiter: 0,
  fils_non_lus: null,
};
const PERSONNES = [
  { id: 2, name: "Julie Exemple", en_ligne: true },
  { id: 3, name: "Marc Exemple", en_ligne: false },
  { id: 4, name: "Élodie Exemple", en_ligne: false },
];
const conversation = (lieu: "canal" | "direct", id: number, extra: Partial<Fenetre["conversation"]> = {}): Fenetre => ({
  conversation: {
    lieu, id, nom: lieu === "canal" ? "Verger d'Erpent" : "Équipe verger", projet: lieu === "canal" ? { id: 4, name: "Verger d'Erpent" } : null,
    archive: false, lecture_seule: false, sourdine: false, ...extra,
  },
  messages: [],
  plus_anciens: false,
  frontiere_id: null,
});

const plat = (t: string) => t.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();
type Appel = { url: string; method: string; body: Record<string, unknown> | undefined };

function stub({ enLigne = [] as number[], refus = false, personnesEnEchec = false } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, body });
      const ok = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      const vide = () => Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok({ messagerie: structuredClone(SOMMAIRE) });
      if (url.endsWith("/read") || url.endsWith("/mute") || url.endsWith("/favorite") || url.endsWith("/membership")) return vide();
      if (url.endsWith("/presence")) return ok({ en_ligne: enLigne.filter((id) => (body?.ids as number[]).includes(id)) });
      if (url.includes("/my/messaging/people") && personnesEnEchec) return ok({ error: { code: "forbidden" } }, 403);
      if (url.includes("/my/messaging/people")) {
        // Le serveur filtre par `q`, accents et casse ignorés.
        const q = plat(new URL(url, "http://exemple.org").searchParams.get("q") ?? "");
        return ok({ personnes: PERSONNES.filter((p) => plat(p.name).includes(q)) });
      }
      if (url.endsWith("/my/messaging/pings") && method === "POST")
        return refus ? ok({ error: { code: "users_not_pingable" } }, 403) : ok({ conversation: { lieu: "direct", id: 9 } }, 201);
      if (url.endsWith("/name") || url.endsWith("/members")) return ok({ ping: {} });
      if (url.includes("/my/messaging/pings/10")) return ok(conversation("direct", 10, { groupe: true, nom_du_groupe: "Équipe verger", participants: SOMMAIRE.directs[1]!.participants, sourdine: true }));
      if (url.includes("/my/messaging/pings/9")) return ok(conversation("direct", 9, { nom: "Julie Exemple", groupe: false, nom_du_groupe: "", participants: [{ ...JULIE, en_ligne: false }] }));
      if (url.includes("/my/messaging/channels/41")) return ok(conversation("canal", 41, { archive: true, lecture_seule: true }));
      return ok(conversation("canal", 40));
    }),
  );
  return appels;
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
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

describe("Messagerie : gérer ses conversations", () => {
  beforeEach(() => window.localStorage.clear());
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("nouveau message direct : chercher (accents ignorés), choisir, et la conversation s'ouvre", async () => {
    const appels = stub();
    const router = renderPage("/messagerie");
    const ouvrir = await screen.findByRole("button", { name: "Nouveau message direct" });
    ouvrir.focus();
    fireEvent.click(ouvrir);
    const boite = await trouverDialogue("Nouveau message direct");
    expect(boite).toHaveAttribute("aria-modal", "true");
    const recherche = within(boite).getByRole("searchbox", { name: "Chercher une personne" });
    expect(recherche).toHaveFocus();
    await within(boite).findByRole("checkbox", { name: /Julie Exemple/ });
    // La pastille « en ligne » accompagne la personne.
    expect(within(boite).getByRole("checkbox", { name: /Julie Exemple.*en ligne/ })).toBeInTheDocument();
    fireEvent.change(recherche, { target: { value: "elodie" } });
    expect(within(boite).queryByRole("checkbox", { name: /Julie/ })).toBeNull();
    // Le compte se dit une fois la réponse du serveur arrivée, et `q` y est parti.
    await waitFor(() => expect(within(boite).getAllByRole("status").map((x) => x.textContent)).toContain("1 personne trouvée."));
    expect(appels.some((a) => a.url.endsWith("/my/messaging/people?q=elodie"))).toBe(true);
    fireEvent.click(within(boite).getByRole("checkbox", { name: /Élodie Exemple/ }));
    expect(within(boite).getByRole("button", { name: "Retirer Élodie Exemple" })).toBeInTheDocument();
    fireEvent.change(recherche, { target: { value: "" } });
    fireEvent.click(await within(boite).findByRole("checkbox", { name: /Julie Exemple/ }));
    // À plusieurs, le groupe peut se nommer.
    fireEvent.change(within(boite).getByRole("textbox", { name: "Nom du groupe (facultatif)" }), { target: { value: "Semis" } });
    fireEvent.click(within(boite).getByRole("button", { name: "Écrire" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST" && a.url.endsWith("/my/messaging/pings"))?.body).toEqual({ user_ids: [4, 2], name: "Semis" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messagerie/direct/9"));
    expect(screen.queryByRole("dialog")).toBeNull();
    // Le focus ne revient pas au bouton : il va au titre de la conversation
    // ouverte, et l'historique oublie la demande.
    const titre = await screen.findByRole("heading", { level: 2, name: /Julie Exemple/ });
    await waitFor(() => expect(titre).toHaveFocus());
    expect(titre).toHaveAttribute("id", "fil-titre");
    await waitFor(() => expect(router.state.location.state).toBeNull());
  });

  it("retirer un jeton : le focus va au suivant, sinon au précédent, sinon à la recherche, et c'est annoncé", async () => {
    stub();
    renderPage("/messagerie");
    fireEvent.click(await screen.findByRole("button", { name: "Nouveau message direct" }));
    const boite = await trouverDialogue("Nouveau message direct");
    for (const nom of [/Julie Exemple/, /Marc Exemple/, /Élodie Exemple/]) fireEvent.click(await within(boite).findByRole("checkbox", { name: nom }));
    const annonces = () => within(boite).getAllByRole("status").map((x) => x.textContent);

    fireEvent.click(within(boite).getByRole("button", { name: "Retirer Marc Exemple" }));
    expect(within(boite).getByRole("button", { name: "Retirer Élodie Exemple" })).toHaveFocus();
    expect(annonces()).toContain("Marc Exemple retiré.");

    fireEvent.click(within(boite).getByRole("button", { name: "Retirer Élodie Exemple" }));
    expect(within(boite).getByRole("button", { name: "Retirer Julie Exemple" })).toHaveFocus();
    expect(annonces()).toContain("Élodie Exemple retiré.");

    fireEvent.click(within(boite).getByRole("button", { name: "Retirer Julie Exemple" }));
    expect(within(boite).getByRole("searchbox", { name: "Chercher une personne" })).toHaveFocus();
    expect(annonces()).toContain("Julie Exemple retiré.");
    expect(within(boite).queryByRole("list", { name: "Personnes choisies" })).toBeNull();
  });

  it("au doigt, le dialogue s'ouvre sur son titre (pas de clavier d'emblée) ; une liste en échec le dit en alerte", async () => {
    stub({ personnesEnEchec: true });
    vi.stubGlobal("matchMedia", (q: string) => ({ matches: q === "(pointer: coarse)", media: q, addEventListener() {}, removeEventListener() {} }));
    renderPage("/messagerie");
    fireEvent.click(await screen.findByRole("button", { name: "Nouveau message direct" }));
    const boite = await trouverDialogue("Nouveau message direct");
    expect(within(boite).getByRole("heading", { name: "Nouveau message direct" })).toHaveFocus();
    expect(await within(boite).findByRole("alert")).toHaveTextContent("Impossible de charger les personnes.");
  });

  it("nouveau message direct : sans personne, rien ne part ; un refus le dit ; Échap rend le focus", async () => {
    const appels = stub({ refus: true });
    renderPage("/messagerie");
    const ouvrir = await screen.findByRole("button", { name: "Nouveau message direct" });
    ouvrir.focus();
    fireEvent.click(ouvrir);
    const boite = await trouverDialogue("Nouveau message direct");
    fireEvent.click(within(boite).getByRole("button", { name: "Écrire" }));
    expect(within(boite).getByRole("alert")).toHaveTextContent("Choisis au moins une personne à qui écrire.");
    expect(appels.filter((a) => a.url.endsWith("/my/messaging/pings"))).toHaveLength(0);
    fireEvent.click(await within(boite).findByRole("checkbox", { name: /Marc Exemple/ }));
    fireEvent.click(within(boite).getByRole("button", { name: "Écrire" }));
    expect(await within(boite).findByText("Tu ne peux pas écrire à l'une de ces personnes.")).toBeInTheDocument();
    fireEvent.keyDown(boite, { key: "Escape" });
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(ouvrir).toHaveFocus();
  });

  it("le menu ··· d'un groupe : sourdine, renommer, ajouter quelqu'un, quitter", async () => {
    const appels = stub();
    const router = renderPage("/messagerie/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });
    expect(screen.getByText("En sourdine")).toBeInTheDocument();
    let m = await menu();
    expect(within(m).getAllByRole("menuitem").map((i) => i.textContent)).toEqual([
      "Ajouter aux favoris",
      "Réactiver les notifications",
      "Voir tous les fichiers",
      "Renommer",
      "Image de couverture",
      "Ajouter quelqu'un",
      "Quitter la conversation",
      "Archiver",
    ]);
    expect(within(m).getAllByRole("menuitem")[0]).toHaveFocus();
    fireEvent.click(within(m).getByRole("menuitem", { name: "Réactiver les notifications" }));
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/my/messaging/pings/10/mute"))?.method).toBe("DELETE"));
    expect(await screen.findByText("Notifications réactivées.")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Options de la conversation" })).toHaveFocus();

    m = await menu();
    fireEvent.click(within(m).getByRole("menuitem", { name: "Renommer" }));
    const renommer = screen.getByRole("dialog", { name: "Renommer la conversation" });
    const champ = within(renommer).getByRole("textbox", { name: "Nom du groupe" });
    expect(champ).toHaveValue("Équipe verger");
    fireEvent.change(champ, { target: { value: "Semis d'hiver" } });
    fireEvent.click(within(renommer).getByRole("button", { name: "Renommer" }));
    await waitFor(() => expect(appels.find((a) => a.method === "PATCH" && a.url.endsWith("/pings/10/name"))?.body).toEqual({ name: "Semis d'hiver" }));
    expect(await screen.findByText("Conversation renommée « Semis d'hiver ».")).toBeInTheDocument();
    await attendreFocus("button", { name: "Options de la conversation" });

    m = await menu();
    fireEvent.click(within(m).getByRole("menuitem", { name: "Ajouter quelqu'un" }));
    const ajouter = screen.getByRole("dialog", { name: "Ajouter quelqu'un" });
    // Les participants ne sont pas proposés.
    await within(ajouter).findByRole("radio", { name: /Élodie Exemple/ });
    expect(within(ajouter).queryByRole("radio", { name: /Julie/ })).toBeNull();
    fireEvent.click(within(ajouter).getByRole("radio", { name: /Élodie Exemple/ }));
    fireEvent.click(within(ajouter).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/pings/10/members"))?.body).toEqual({ user_id: 4 }));
    expect(await screen.findByText("Élodie Exemple rejoint la conversation.")).toBeInTheDocument();

    vi.spyOn(window, "confirm").mockReturnValue(true);
    m = await menu();
    fireEvent.click(within(m).getByRole("menuitem", { name: "Quitter la conversation" }));
    expect(window.confirm).toHaveBeenCalledWith("Quitter cette conversation ?");
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/pings/10/membership"))?.method).toBe("DELETE"));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messagerie"));
    // Une seule annonce, celle de la Messagerie, qui reste (le fil démonté
    // n'en porte pas : c'était la source d'un test instable), et le titre
    // garde le focus. L'historique oublie l'annonce.
    await waitFor(() => expect(screen.getAllByRole("status").filter((x) => x.textContent === "Tu as quitté cette conversation.")).toHaveLength(1));
    expect(screen.getByRole("heading", { level: 1, name: "Messagerie" })).toHaveFocus();
    await waitFor(() => expect(router.state.location.state).toBeNull());
    expect(screen.getByText("Tu as quitté cette conversation.")).toBeInTheDocument();
  });

  it("au téléphone, après « Quitter », le focus reste au titre « Messagerie » et non sur la conversation quittée", async () => {
    stub();
    vi.stubGlobal("matchMedia", (q: string) => ({ matches: q === "(max-width: 767px)" || q === "(max-width: 639px)", media: q, addEventListener() {}, removeEventListener() {} }));
    vi.spyOn(window, "confirm").mockReturnValue(true);
    const router = renderPage("/messagerie/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });
    const m = await menu();
    fireEvent.click(within(m).getByRole("menuitem", { name: "Quitter la conversation" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messagerie"));
    await waitFor(() => expect(router.state.location.state).toBeNull());
    expect(screen.getByRole("heading", { level: 1, name: "Messagerie" })).toHaveFocus();
    expect(await screen.findByText("Tu as quitté cette conversation.")).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 1, name: "Messagerie" })).toHaveFocus();
  });

  it("un message direct à deux ne se renomme ni ne se quitte (v1 : `if group?`) ; un canal n'a que la sourdine ; un canal archivé, rien", async () => {
    const appels = stub();
    renderPage("/messagerie/direct/9");
    await screen.findByRole("heading", { level: 2, name: /Julie Exemple/ });
    let m = await menu();
    expect(within(m).getAllByRole("menuitem").map((i) => i.textContent)).toEqual(["Ajouter aux favoris", "Mettre en sourdine", "Voir tous les fichiers", "Ajouter quelqu'un", "Archiver"]);
    expect(within(m).queryByRole("menuitem", { name: "Quitter la conversation" })).toBeNull();
    fireEvent.keyDown(m, { key: "Escape" });
    cleanup();

    renderPage("/messagerie/canal/40");
    await screen.findByRole("heading", { level: 2, name: /Verger d'Erpent/ });
    m = await menu();
    expect(within(m).getAllByRole("menuitem").map((i) => i.textContent)).toEqual(["Ajouter aux favoris", "Mettre en sourdine"]);
    fireEvent.click(within(m).getByRole("menuitem", { name: "Mettre en sourdine" }));
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/my/messaging/channels/40/mute"))?.method).toBe("POST"));
    cleanup();

    renderPage("/messagerie/canal/41");
    await screen.findByRole("heading", { level: 2, name: /Verger d'Erpent/ });
    expect(screen.queryByRole("button", { name: "Options de la conversation" })).toBeNull();
  });

  it("les favoris : l'étoile à côté du nom ajoute ou retire ; la colonne montre canaux et messages directs favoris en haut ; rien sur un canal archivé", async () => {
    const appels = stub();
    renderPage("/messagerie/direct/9");
    await screen.findByRole("heading", { level: 2, name: /Julie Exemple/ });
    const etoile = screen.getByRole("button", { name: "Favori" });
    expect(etoile).toHaveAttribute("aria-pressed", "false");
    expect(etoile).toHaveAttribute("title", "Ajouter aux favoris");
    fireEvent.click(etoile);
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/my/messaging/pings/9/favorite"))?.method).toBe("POST"));
    expect(await screen.findByText("Ajouté aux favoris : tu le retrouves tout en haut de la liste.")).toBeInTheDocument();
    cleanup();

    // Déjà favori : l'étoile est pleine et retire.
    vi.unstubAllGlobals();
    const appels2 = stub();
    const avant = SOMMAIRE.favoris;
    SOMMAIRE.favoris = [{ ...SOMMAIRE.directs[0]!, favori: true }, { lieu: "canal", id: 42, nom: "Pépinière", projet_id: 6, non_lus: 0, sourdine: false, favori: true }];
    try {
      renderPage("/messagerie/canal/40");
      const nav = await screen.findByRole("navigation", { name: "Conversations" });
      const favoris = await within(nav).findByRole("region", { name: /Favoris/ });
      expect(within(favoris).getAllByRole("link").map((l) => l.textContent)).toEqual([expect.stringContaining("Julie Exemple"), expect.stringContaining("Pépinière")]);
    } finally {
      SOMMAIRE.favoris = avant;
    }
    expect(appels2.length).toBeGreaterThan(0);
    cleanup();

    renderPage("/messagerie/canal/41");
    await screen.findByRole("heading", { level: 2, name: /Verger d'Erpent/ });
    expect(screen.queryByRole("button", { name: "Favori" })).toBeNull();
  });

  it("la pastille « En ligne » : dans la colonne pour un message direct à deux, et dans l'en-tête", async () => {
    const appels = stub({ enLigne: [2] });
    renderPage("/messagerie/direct/9");
    const nav = await screen.findByRole("navigation", { name: "Conversations" });
    await waitFor(() => expect(within(nav).getByRole("link", { name: /Julie Exemple.*\(en ligne\)/ })).toBeInTheDocument());
    // Un groupe n'a pas « une » personne en ligne ; il dit sa sourdine.
    expect(within(nav).getByRole("link", { name: /Équipe verger/ })).not.toHaveTextContent("(en ligne)");
    expect(within(nav).getByRole("link", { name: /Équipe verger/ })).toHaveTextContent("(en sourdine)");
    // Dans l'en-tête, « en ligne » s'écrit en clair sous le nom, à côté de la pastille.
    const titre = await screen.findByRole("heading", { level: 2, name: /Julie Exemple/ });
    await waitFor(() => expect(within(titre.closest("header")!).getByText("en ligne")).toBeVisible());
    expect(appels.find((a) => a.url.endsWith("/presence"))?.body).toEqual({ ids: [2] });
  });
});
