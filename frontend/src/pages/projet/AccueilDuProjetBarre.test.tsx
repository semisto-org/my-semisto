import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { AccueilDuProjet, OutilAccueil } from "../../api/projectHome";
import type { ReglagesDuProjet } from "../../api/projectSettings";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { OUTILS_SANS_ECRAN } from "./AccueilDuProjet";

// La barre permanente de la page d'un projet (v1 `projects/show`) : l'étoile du titre, les personnes et
// l'accès, « Inviter », le bouton Chat, « Ajouter un outil », et les gestes du ··· (copier le lien,
// enregistrer comme modèle, quitter). Et la règle des cartes : aucune ne mène à /ouvrir/projet (la page
// redirigée y bouclerait).

const ME = (role: string) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role, default: true }],
    grants: [],
  },
});

const outil = (id: number, kind: string, name: string, extra: Partial<OutilAccueil> = {}): OutilAccueil => ({
  id, kind, name, description: null, racine: id * 10, url: null, apercu: [], ...extra,
});

const BASE: AccueilDuProjet = {
  projet: {
    id: 7, name: "Verger des Sources", hub_id: 1, kind: "Cercle", pole: null, description: null, archived: false, read_only: false,
    access: "invite_only", demande_acces: null, gerer: true,
    etoile: false, membre: true, moi: 1, peut_quitter: true, peut_modele: true, hq: false,
  },
  chat: { offert: true, actif: true, peut_gerer: true, salons: [{ id: 500, nom: "Général", non_lus: 3 }] },
  outils: [outil(1, "message_board", "Messages"), outil(2, "plan", "Conception"), outil(3, "palette", "Palette"), outil(4, "participant_list", "Participants")],
  mis_en_avant: [],
  membres: [{ id: 2, name: "Julie Dupont" }, { id: 3, name: "Tom Lambert" }],
};

const REGLAGES = {
  projet: { id: 7, hub_id: 1, name: "Verger des Sources" },
  outils: [],
  outils_hors_onglets: [],
  ajoutables: [
    { kind: "vault", label: "Docs et fichiers", url_required: false },
    { kind: "external_link", label: "Lien externe", url_required: true },
  ],
} as unknown as ReglagesDuProjet;

type Appel = { url: string; method: string; hub: string | null; body?: Record<string, unknown> };

type Surcharge = (url: string, methode: string) => Response | undefined;

function stub(donnees: AccueilDuProjet = BASE, role = "member", surcharge?: Surcharge) {
  const appels: Appel[] = [];
  const etat = structuredClone(donnees);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const methode = init.method ?? "GET";
      appels.push({ url, method: methode, hub: headers["X-Hub-Id"] ?? null, body: init.body ? JSON.parse(String(init.body)) : undefined });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME(role)), { status: 200 }));
      const force = surcharge?.(url, methode);
      if (force) return Promise.resolve(force);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.endsWith("/my/projects/7/settings")) return Promise.resolve(new Response(JSON.stringify({ project_settings: REGLAGES }), { status: 200 }));
      if (url.endsWith("/projects/7/star")) {
        etat.projet.etoile = methode === "PATCH";
        return Promise.resolve(new Response("{}", { status: 200 }));
      }
      if (url.endsWith("/projects/7/chat")) {
        const actif = Boolean((JSON.parse(String(init.body)) as { enabled: boolean }).enabled);
        etat.chat.actif = actif;
        etat.chat.salons = actif ? [{ id: 500, nom: "Général", non_lus: 0 }] : [];
        return Promise.resolve(new Response("{}", { status: 200 }));
      }
      if (url.endsWith("/projects/7/template")) return Promise.resolve(new Response(JSON.stringify({ project: { id: 99, name: "Verger des Sources (modèle)" } }), { status: 201 }));
      if (url.endsWith("/projects/7/people/1")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/projects/7/tools")) return Promise.resolve(new Response("{}", { status: 201 }));
      return Promise.resolve(new Response(JSON.stringify({ project_home: etat }), { status: 200 }));
    }),
  );
  return appels;
}

function renderPage(entree = "/projets/7") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

async function ouvrirGestes() {
  const bouton = await screen.findByRole("button", { name: "Plus d'actions" });
  fireEvent.click(bouton);
  return within(await screen.findByRole("menu", { name: "Plus d'actions" }));
}

describe("Accueil d'un projet : la barre permanente", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les personnes et l'accès mènent à Personnes ; « Inviter » aussi pour un admin du hub, un membre lit « Personnes du projet »", async () => {
    stub(BASE, "admin");
    renderPage();
    const barre = await screen.findByTestId("perma-toolbar");
    const gens = within(barre).getByTestId("pt-project-people");
    expect(gens).toHaveAttribute("href", "/projets/7/personnes");
    expect(within(gens).getByText("Sur invitation")).toBeInTheDocument();
    expect(within(barre).getByRole("link", { name: "Inviter des personnes" })).toHaveAttribute("href", "/projets/7/personnes");
    cleanup();

    stub(BASE, "member");
    renderPage();
    const barreMembre = await screen.findByTestId("perma-toolbar");
    expect(await within(barreMembre).findByRole("link", { name: "Personnes du projet" })).toHaveAttribute("href", "/projets/7/personnes");
    expect(within(barreMembre).queryByRole("link", { name: "Inviter des personnes" })).not.toBeInTheDocument();
  });

  it("l'étoile du titre épingle avec le hub du projet, garde le focus et l'annonce", async () => {
    const appels = stub();
    renderPage();
    const etoile = await screen.findByRole("button", { name: "Ajouter aux favoris" });
    etoile.focus();
    fireEvent.click(etoile);
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/projects/7/star") && a.method === "PATCH" && a.hub === "1")).toBe(true));
    const retirer = await screen.findByRole("button", { name: "Retirer des favoris" });
    expect(retirer).toBe(etoile);
    expect(etoile).toHaveFocus();
    expect(screen.getByRole("status")).toHaveTextContent("Verger des Sources ajouté aux favoris.");
    fireEvent.click(retirer);
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/projects/7/star") && a.method === "DELETE")).toBe(true));
  });

  it("l'étoile qui échoue le dit à l'écran, sous le titre, et le message part quand un nouvel essai réussit (#375)", async () => {
    let refus = true;
    const appels = stub(BASE, "member", (url, methode) =>
      url.endsWith("/projects/7/star") && methode === "PATCH" && refus
        ? new Response(JSON.stringify({ error: { code: "cross_origin" } }), { status: 403 })
        : undefined,
    );
    renderPage();
    const etoile = await screen.findByRole("button", { name: "Ajouter aux favoris" });
    fireEvent.click(etoile);
    const erreur = await screen.findByTestId("project-header-star-error");
    expect(erreur).toBeVisible();
    expect(erreur).toHaveAttribute("role", "alert");
    expect(erreur).toHaveTextContent("Le projet n'a pas pu être ajouté aux favoris. Réessaie.");
    // Le bouton n'a pas changé d'état, et il est décrit par le message.
    expect(screen.getByRole("button", { name: "Ajouter aux favoris" })).toBe(etoile);
    expect(etoile).toHaveAttribute("aria-describedby", erreur.id);
    // Une seule annonce : l'alerte ; la région d'état de l'écran reste vide.
    expect(screen.getByRole("status")).toHaveTextContent("");

    refus = false;
    fireEvent.click(etoile);
    await screen.findByRole("button", { name: "Retirer des favoris" });
    expect(screen.queryByTestId("project-header-star-error")).not.toBeInTheDocument();
    expect(etoile).not.toHaveAttribute("aria-describedby");
    expect(appels.filter((a) => a.url.endsWith("/projects/7/star") && a.method === "PATCH")).toHaveLength(2);
  });

  it("le Chat allumé : pas de liens vers les salons dans la barre permanente ; « Désactiver le chat » est dans ···", async () => {
    const donnees = structuredClone(BASE);
    donnees.chat.salons = [{ id: 500, nom: "Général", non_lus: 3 }, { id: 501, nom: "Chantier", non_lus: 0 }];
    stub(donnees);
    renderPage();
    await screen.findByTestId("perma-toolbar");
    expect(screen.queryByTestId("project-chat")).not.toBeInTheDocument();
    expect(screen.queryByTestId("project-chat-open")).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /Chat ·/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Désactiver le chat" })).not.toBeInTheDocument();
    const menu = await ouvrirGestes();
    expect(menu.getByRole("menuitem", { name: "Désactiver le chat" })).toBeInTheDocument();
  });

  it("le Chat éteint s'allume d'un clic pour qui règle le projet, et un lecteur n'en lit que l'état", async () => {
    const eteint = structuredClone(BASE);
    eteint.chat = { offert: true, actif: false, peut_gerer: true, salons: [] };
    const appels = stub(eteint);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Chat désactivé : l'activer" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/projects/7/chat") && a.method === "PATCH" && a.body?.enabled === true && a.hub === "1")).toBe(true));
    expect(screen.getByRole("status")).toHaveTextContent("Chat activé.");
    // The activate button disappeared: focus returns to the ··· that holds « Désactiver le chat ».
    await waitFor(() => expect(screen.getByTestId("project-gestes-trigger")).toHaveFocus());
    cleanup();

    const lecteur = structuredClone(BASE);
    lecteur.chat = { offert: true, actif: false, peut_gerer: false, salons: [] };
    stub(lecteur);
    renderPage();
    expect(await screen.findByText("Chat désactivé")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /l'activer/ })).not.toBeInTheDocument();
  });

  it("un hub qui n'offre pas le Chat : aucun bouton", async () => {
    const donnees = structuredClone(BASE);
    donnees.chat = { offert: false, actif: false, peut_gerer: false, salons: [] };
    stub(donnees);
    renderPage();
    await screen.findByTestId("perma-toolbar");
    expect(screen.queryByTestId("project-chat")).not.toBeInTheDocument();
  });

  it("« Désactiver le chat » l'éteint sans rien détruire", async () => {
    const appels = stub();
    renderPage();
    const menu = await ouvrirGestes();
    fireEvent.click(menu.getByRole("menuitem", { name: "Désactiver le chat" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/projects/7/chat") && a.body?.enabled === false)).toBe(true));
    const rallumer = await screen.findByRole("button", { name: "Chat désactivé : l'activer" });
    // « Désactiver le chat » left the menu: focus returns to the button that turns Chat back on.
    await waitFor(() => expect(rallumer).toHaveFocus());
  });

  it("« Ajouter un outil » ouvre le formulaire des réglages et pose l'outil avec le hub du projet", async () => {
    const appels = stub();
    renderPage();
    const declencheur = await screen.findByRole("button", { name: "Ajouter un outil" });
    expect(declencheur).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(declencheur);
    const formulaire = await screen.findByTestId("add-tool-form");
    expect(declencheur).toHaveAttribute("aria-expanded", "true");
    expect(await within(formulaire).findByRole("combobox", { name: "Outil" })).toBeInTheDocument();
    fireEvent.click(within(formulaire).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/projects/7/tools") && a.method === "POST" && a.body?.kind === "vault" && a.hub === "1")).toBe(true));
    fireEvent.keyDown(formulaire, { key: "Escape" });
    expect(screen.queryByTestId("add-tool-form")).not.toBeInTheDocument();
    expect(declencheur).toHaveFocus();
  });

  it("sans droit de régler le projet : ni « Ajouter un outil », ni modèle ; un membre simple peut encore quitter", async () => {
    const donnees = structuredClone(BASE);
    donnees.projet = { ...donnees.projet, gerer: false, peut_modele: false };
    donnees.chat = { ...donnees.chat, peut_gerer: false };
    stub(donnees);
    renderPage();
    await screen.findByTestId("perma-toolbar");
    expect(screen.queryByRole("button", { name: "Ajouter un outil" })).not.toBeInTheDocument();
    const menu = await ouvrirGestes();
    expect(menu.queryByRole("menuitem", { name: "Enregistrer comme modèle" })).not.toBeInTheDocument();
    expect(menu.queryByRole("menuitem", { name: "Désactiver le chat" })).not.toBeInTheDocument();
    expect(menu.queryByRole("menuitem", { name: "Réglages du projet" })).not.toBeInTheDocument();
    expect(menu.getByRole("menuitem", { name: "Quitter ce projet" })).toBeInTheDocument();
  });

  it("« Enregistrer comme modèle » demande confirmation, copie, annonce et ne bouge pas le projet", async () => {
    const appels = stub(BASE, "admin");
    renderPage();
    const trigger = await screen.findByTestId("project-gestes-trigger");
    fireEvent.click((await ouvrirGestes()).getByRole("menuitem", { name: "Enregistrer comme modèle" }));
    const groupe = await screen.findByRole("group", { name: /Créer un modèle à partir de/ });
    fireEvent.click(within(groupe).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(trigger).toHaveFocus());
    expect(appels.some((a) => a.url.endsWith("/projects/7/template"))).toBe(false);

    fireEvent.click((await ouvrirGestes()).getByRole("menuitem", { name: "Enregistrer comme modèle" }));
    fireEvent.click(within(await screen.findByRole("group", { name: /Créer un modèle à partir de/ })).getByRole("button", { name: "Enregistrer le modèle" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/projects/7/template") && a.method === "POST" && a.hub === "1")).toBe(true));
    expect(await screen.findByTestId("project-template-saved")).toHaveTextContent("Modèle « Verger des Sources (modèle) » enregistré.");
    expect(screen.getByRole("link", { name: "Voir les modèles du hub" })).toHaveAttribute("href", "/hub/reglages/modeles");
    expect(screen.getByRole("heading", { level: 1, name: "Verger des Sources" })).toBeInTheDocument();
  });

  it("« Quitter ce projet » : confirmation, puis retour à la liste avec l'annonce", async () => {
    const appels = stub();
    const router = renderPage();
    fireEvent.click((await ouvrirGestes()).getByRole("menuitem", { name: "Quitter ce projet" }));
    fireEvent.click(within(await screen.findByRole("group", { name: "Te retirer de ce projet ?" })).getByRole("button", { name: "Me retirer" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/projects/7/people/1") && a.method === "DELETE" && a.hub === "1")).toBe(true));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets"));
    expect(router.state.location.state).toEqual({ annonce: "Tu as quitté « Verger des Sources »." });
  });

  it.each([
    ["last_member", {}, "Tu es la dernière personne sur ce projet : invite quelqu'un avant de partir, sinon plus personne ne saura qu'il existe."],
    ["last_project_admin", {}, "C'est le dernier admin de ce projet : nomme d'abord quelqu'un d'autre admin du projet."],
    ["carried_by_groups", { groups: ["Équipe verger", "Bénévoles"] }, "Tu as accès à ce projet par Équipe verger et Bénévoles. Sors-toi du groupe, ou délie le groupe du projet."],
  ])("« Quitter ce projet » refusé (%s) : la règle de la v1, sans « Réessaie »", async (code, extra, message) => {
    stub(BASE, "member", (url, methode) =>
      url.endsWith("/projects/7/people/1") && methode === "DELETE"
        ? new Response(JSON.stringify({ error: { code, ...extra } }), { status: 422 })
        : undefined,
    );
    renderPage();
    fireEvent.click((await ouvrirGestes()).getByRole("menuitem", { name: "Quitter ce projet" }));
    fireEvent.click(within(await screen.findByRole("group", { name: "Te retirer de ce projet ?" })).getByRole("button", { name: "Me retirer" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent(message);
    expect(alerte).not.toHaveTextContent("Réessaie");
  });

  it("« Quitter ce projet » : une erreur inconnue dit « Réessaie »", async () => {
    stub(BASE, "member", (url, methode) => (url.endsWith("/projects/7/people/1") && methode === "DELETE" ? new Response("{}", { status: 500 }) : undefined));
    renderPage();
    fireEvent.click((await ouvrirGestes()).getByRole("menuitem", { name: "Quitter ce projet" }));
    fireEvent.click(within(await screen.findByRole("group", { name: "Te retirer de ce projet ?" })).getByRole("button", { name: "Me retirer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Tu n'as pas pu quitter ce projet. Réessaie.");
  });

  it("projet design : « Conception (ancien) » et les outils déplacés sont des liens de la rangée de gestes", async () => {
    const donnees = structuredClone(BASE);
    donnees.projet = {
      ...donnees.projet, design: true, conception_url: "/projects/7/conception",
      outils_anciens: [{ nom: "Tâches (ancien)", url: "/todosets/70" }, { nom: "Docs et fichiers (ancien)", url: "/vaults/71" }],
    };
    stub(donnees);
    renderPage();
    const gestes = await screen.findByTestId("project-gestes");
    expect(within(gestes).getByRole("link", { name: "Conception (ancien)" })).toHaveAttribute("href", "/projects/7/conception");
    expect(within(gestes).getByRole("link", { name: "Tâches (ancien)" })).toHaveAttribute("href", "/todosets/70");
    expect(within(gestes).getByRole("link", { name: "Docs et fichiers (ancien)" })).toHaveAttribute("href", "/vaults/71");
  });

  it("hors projet design : aucun lien ancien", async () => {
    stub();
    renderPage();
    await screen.findByTestId("project-gestes");
    expect(screen.queryByTestId("project-design-anciens")).not.toBeInTheDocument();
  });

  it("« Partager au réseau Nova » : réservé à l'admin du hub, confirmé, annoncé, focus gardé", async () => {
    const appels = stub(BASE, "member");
    renderPage();
    const menuMembre = await ouvrirGestes();
    expect(menuMembre.queryByRole("menuitem", { name: /réseau Nova/ })).not.toBeInTheDocument();
    cleanup();

    const appelsAdmin = stub(BASE, "admin");
    renderPage();
    const trigger = await screen.findByTestId("project-gestes-trigger");
    fireEvent.click((await ouvrirGestes()).getByRole("menuitem", { name: "Partager au réseau Nova" }));
    const groupe = await screen.findByRole("group", { name: "Exposer les données de ce projet à Nova pour les autres hubs ?" });
    fireEvent.click(within(groupe).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(trigger).toHaveFocus());
    expect(appelsAdmin.some((a) => a.url.endsWith("/nova_sharing"))).toBe(false);

    fireEvent.click((await ouvrirGestes()).getByRole("menuitem", { name: "Partager au réseau Nova" }));
    fireEvent.click(within(await screen.findByRole("group", { name: /Exposer les données/ })).getByRole("button", { name: "Partager au réseau Nova" }));
    await waitFor(() => expect(appelsAdmin.some((a) => a.url.endsWith("/projects/7/nova_sharing") && a.method === "POST" && a.hub === "1")).toBe(true));
    expect(await screen.findByRole("status")).toHaveTextContent("Projet partagé au réseau Nova.");
    await waitFor(() => expect(trigger).toHaveFocus());
    expect(appels.some((a) => a.url.endsWith("/nova_sharing"))).toBe(false);
  });

  it("projet déjà partagé : « Partagé au réseau Nova ✓ », retrait confirmé par DELETE", async () => {
    const donnees = structuredClone(BASE);
    donnees.projet.nova_partage = true;
    const appels = stub(donnees, "admin");
    renderPage();
    fireEvent.click((await ouvrirGestes()).getByRole("menuitem", { name: "Partagé au réseau Nova ✓" }));
    fireEvent.click(within(await screen.findByRole("group", { name: "Retirer ce projet du réseau Nova ?" })).getByRole("button", { name: "Retirer du réseau Nova" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/projects/7/nova_sharing") && a.method === "DELETE" && a.hub === "1")).toBe(true));
    expect(await screen.findByRole("status")).toHaveTextContent("Projet retiré du réseau Nova.");
  });

  it("projet archivé : « Désarchiver » sur la pastille pour qui règle le projet, le focus va au nom", async () => {
    const donnees = structuredClone(BASE);
    donnees.projet.archived = true;
    const appels = stub(donnees);
    renderPage();
    expect(await screen.findByText("Archivé")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Désarchiver" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/projects/7") && a.method === "PATCH" && a.body?.status === "active" && a.hub === "1")).toBe(true));
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Verger des Sources" })).toHaveFocus());
    expect(screen.getByRole("status")).toHaveTextContent("Verger des Sources désarchivé.");
    cleanup();

    const sansDroit = structuredClone(BASE);
    sansDroit.projet = { ...sansDroit.projet, archived: true, gerer: false };
    stub(sansDroit);
    renderPage();
    expect(await screen.findByText("Archivé")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Désarchiver" })).not.toBeInTheDocument();
  });

  it("« Copier le lien » copie l'adresse de l'écran du projet", async () => {
    const ecrire = vi.fn().mockResolvedValue(undefined);
    vi.stubGlobal("navigator", { ...navigator, clipboard: { writeText: ecrire } });
    stub();
    renderPage();
    fireEvent.click((await ouvrirGestes()).getByRole("menuitem", { name: "Copier le lien" }));
    await waitFor(() => expect(ecrire).toHaveBeenCalledWith(`${window.location.origin}/app/projets/7`));
    expect(screen.getByRole("status")).toHaveTextContent("Lien copié.");
  });

  it("le ··· regroupe réglages, corbeille, archives et gestes ; Escape le ferme et rend le focus", async () => {
    stub();
    renderPage();
    const trigger = await screen.findByRole("button", { name: "Plus d'actions" });
    expect(screen.queryByRole("link", { name: "Réglages du projet" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Copier le lien" })).not.toBeInTheDocument();
    const menu = await ouvrirGestes();
    expect(menu.getByRole("menuitem", { name: "Réglages du projet" })).toHaveAttribute("href", "/projets/7/reglages");
    expect(menu.getByRole("menuitem", { name: "Corbeille" })).toHaveAttribute("href", "/projets/7/corbeille");
    expect(menu.getByRole("menuitem", { name: "Éléments archivés" })).toHaveAttribute("href", "/projets/7/elements-archives");
    expect(menu.getByRole("menuitem", { name: "Copier le lien" })).toBeInTheDocument();
    expect(menu.getByRole("menuitem", { name: "Quitter ce projet" })).toHaveClass("text-alerte");
    fireEvent.keyDown(screen.getByRole("menu", { name: "Plus d'actions" }), { key: "Escape" });
    expect(screen.queryByRole("menu", { name: "Plus d'actions" })).not.toBeInTheDocument();
    expect(trigger).toHaveFocus();
  });

  it("aucune carte, aucun lien de la page ne mène à /ouvrir/projet : les outils sans écran React ouvrent leur page v1", async () => {
    const donnees = structuredClone(BASE);
    donnees.outils.push(outil(9, "message_board", "Sans racine", { racine: null }));
    stub(donnees);
    renderPage();
    const outils = await screen.findByRole("region", { name: "Outils" });
    for (const kind of OUTILS_SANS_ECRAN.filter((k) => donnees.outils.some((o) => o.kind === k))) {
      const o = donnees.outils.find((x) => x.kind === kind)!;
      expect(within(outils).getByRole("link", { name: new RegExp(`^${o.name}`) })).toHaveAttribute("href", `/ouvrir/recording/${o.racine}`);
    }
    // Un outil sans racine ni adresse n'est pas un lien, et le dit.
    expect(within(outils).queryByRole("link", { name: /Sans racine/ })).not.toBeInTheDocument();
    expect(within(outils).getByText("Sans racine")).toBeInTheDocument();
    expect(within(outils).getByText("Cet outil n'a pas encore d'écran dans cette version.")).toBeInTheDocument();
    for (const lien of screen.getAllByRole("link")) expect(lien.getAttribute("href") ?? "").not.toMatch(/\/ouvrir\/projet\//);
  });
});
