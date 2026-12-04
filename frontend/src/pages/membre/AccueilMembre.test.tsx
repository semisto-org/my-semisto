import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { AccueilMembre, Visage } from "../../api/memberHome";
import { attendreFocus } from "../../test/attentes";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { eprouverReessayer, stubEchecRetenu } from "../../test/echecRelance";

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const visage = (id: number, nom: string, extra: Partial<Visage> = {}): Visage => ({
  id,
  nom,
  prenom: nom.split(" ")[0] ?? nom,
  initiales: nom.slice(0, 2).toUpperCase(),
  couleur: "#5b5781",
  avatar_url: null,
  lien: `/app/member/directory/${id}`,
  ...extra,
});

const ACCUEIL: AccueilMembre = {
  moment: "matin",
  scene: {
    date: "Mercredi 4 novembre",
    salut: "Bonjour Léa.",
    saison: "Novembre : la saison des plantations est ouverte, chaque arbre planté fait grandir une forêt comestible.",
    prochain: "Demain, on se retrouve pour Welcome Day.",
    strates: [
      { cle: "canopee", nom: "Canopée", detail: "Transmettre ce que tu sais", lien: "/my/notebooks" },
      { cle: "arbustes", nom: "Arbustes", detail: "1 mission vécue", lien: "/app/member/missions" },
      { cle: "herbacees", nom: "Herbacées", detail: "2 activités vécues", lien: "/app/member/herbarium" },
    ],
    heures_de_jour: [8.4, 10.0, 11.9, 13.8, 15.5, 16.4, 16.0, 14.5, 12.6, 10.6, 8.9, 7.9],
    mois: 11,
    etoiles: [],
    racines: { principal: "Membre depuis mars 2019", details: ["Membre effectif", "Yvoir"], carte: true },
  },
  billets: [
    {
      activite_id: 12,
      nom: "Welcome Day",
      jour: "2026-11-05",
      heures: "9h à 16h",
      lieu: "Yvoir",
      visages: [visage(2, "Youssef Exemple"), visage(3, "Margot Exemple")],
      autres: 2,
      inscrits: 4,
      compte_a_rebours: "Demain",
      lien: "/my/academy/12",
    },
  ],
  sondages: [{ id: 5, titre: "Date du chantier d'hiver", jusqu_au: "2026-11-20", lien: "/sondages/abc" }],
  invitation_annuaire: false,
  vers_designs: false,
  quete: {
    etat: "en_cours",
    faits: 1,
    total: 3,
    pas: [
      { cle: "profile", titre: "Compléter ton profil", aide: "Une photo et ta ville.", fait: true, action: { libelle: "Mon profil", lien: "/my/profile" } },
      { cle: "interest", titre: "Lever la main", aide: "Sur une mission.", fait: false, action: { libelle: "Voir les missions", lien: "/app/member/missions" } },
      { cle: "met", titre: "Rencontrer l'équipe", aide: "Au Welcome Day.", fait: false, action: null },
    ],
  },
  activites: true,
  herbier: {
    vide: false,
    tampons: [
      {
        cle: "a-1",
        pole: "academy",
        titre: "Taille des fruitiers",
        date: "12 mars",
        annee: 2026,
        plante: "pommier",
        inclinaison: -3,
        a_cueillir: false,
        lien: "/my/academy/1",
      },
      {
        cle: "a-2",
        pole: "academy",
        titre: "Welcome Day",
        date: "à cueillir le 5 novembre",
        annee: 2026,
        plante: "oxalis",
        inclinaison: 2,
        a_cueillir: true,
        lien: "/my/academy/12",
      },
    ],
  },
  bocal: {
    ouvert: true,
    portefeuille: true,
    solde_cents: 1250,
    graines: [
      [62, 198, 10, 1],
      [77, 198, -20, 2],
    ],
    lignes: [{ libelle: "Transfert · Noé", montant_cents: -250 }],
  },
  mercis: [
    {
      de: visage(4, "Noé Fictif"),
      a: null,
      note: "Ta soupe nous a sauvé la matinée.",
      mission: { id: 9, titre: "Chantier de Rhisnes", lien: "/app/member/missions/9" },
    },
  ],
  nouvelles: null,
  nouveaux: [{ ...visage(6, "Inès Exemple"), ville: "Dinant" }],
};

type Appel = { method: string; url: string; origin: string | null };

function stub(reponse: AccueilMembre | number, apres: (geste: string) => AccueilMembre = () => ACCUEIL) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      appels.push({ method: init.method ?? "GET", url, origin: null });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init.method === "POST") return Promise.resolve(new Response(JSON.stringify({ member_home: apres(url) }), { status: 200 }));
      if (typeof reponse === "number") return Promise.resolve(new Response(JSON.stringify({ error: { code: "no_member" } }), { status: reponse }));
      return Promise.resolve(new Response(JSON.stringify({ member_home: structuredClone(reponse) }), { status: 200 }));
    }),
  );
  return appels;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/member"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

describe("Accueil de l'Espace Membre", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la scène : le salut prend le focus, la saison et le rendez-vous, les strates épinglées et en liste, les racines", async () => {
    stub(ACCUEIL);
    renderPage();
    await attendreFocus("heading", { name: "Bonjour Léa." });
    const scene = screen.getByTestId("accueil-scene");
    expect(scene.dataset.moment).toBe("matin");
    expect(screen.getByTestId("accueil-saison").textContent).toBe(`${ACCUEIL.scene.saison} Demain, on se retrouve pour Welcome Day.`);
    const herbacees = screen.getByTestId("accueil-strate-herbacees");
    expect(within(herbacees).getByRole("link").getAttribute("href")).toBe("/app/member/herbarium");
    expect(within(herbacees).getByRole("link").textContent).toBe("Herbacées2 activités vécues");
    expect(screen.getAllByRole("link", { name: /Canopée/ })).toHaveLength(2);
    const mois = screen.getByRole("list", { name: "La longueur des jours, mois par mois" });
    expect(within(mois).getAllByRole("listitem")).toHaveLength(12);
    expect(within(mois).getAllByRole("listitem")[10]?.getAttribute("aria-current")).toBe("date");
    expect(screen.getByText("Ce mois-ci, 8,9 h de lumière par jour.")).toBeTruthy();
    const racines = screen.getByTestId("accueil-racines");
    expect(racines.textContent).toContain("Membre depuis mars 2019");
    expect(racines.textContent).toContain("Membre effectif · Yvoir");
    expect(within(racines).getByRole("link", { name: "Ma carte de membre" }).getAttribute("href")).toBe("/member/card");
  });

  it("un billet : la souche, les heures et le lieu, les visages, les autres et le compte à rebours", async () => {
    stub(ACCUEIL);
    renderPage();
    const billet = await screen.findByTestId("accueil-billet");
    expect(billet.getAttribute("href")).toBe("/my/academy/12");
    // « Toutes mes activités » s'ouvre dans la v2.
    const toutes = within(screen.getByTestId("accueil-attend")).getByRole("link", { name: "Toutes mes activités" });
    expect(toutes.getAttribute("href")).toBe("/member/activities");
    expect(billet.querySelector(".mh-ticket__day")?.textContent).toBe("5");
    expect(billet.querySelector(".mh-ticket__month")?.textContent).toBe("nov");
    expect(billet.querySelector(".mh-ticket__weekday")?.textContent).toBe("jeudi");
    expect(billet.querySelector(".mh-ticket__meta")?.textContent).toBe("jeudi 5 novembre, 9h à 16h · Yvoir");
    expect(billet.querySelectorAll(".mh-face:not(.mh-face--more)")).toHaveLength(2);
    expect(billet.querySelector(".mh-face--more")?.textContent).toBe("+2");
    expect(within(billet).getByText("4 personnes inscrites")).toBeTruthy();
    expect(billet.querySelector(".mh-countdown")?.textContent).toBe("Demain");
    const sondage = screen.getByTestId("poll-awaiting-link");
    expect(sondage.textContent).toContain("Date du chantier d'hiver");
    expect(sondage.textContent).toContain("avant le 20 nov.");
    expect(screen.getByText("Un sondage attend ta réponse")).toBeTruthy();
  });

  it("la quête, l'herbier, le bocal et les mercis", async () => {
    stub(ACCUEIL);
    renderPage();
    const quete = await screen.findByTestId("welcome-quest");
    expect(within(quete).getByText(/1 sur 3\./)).toBeTruthy();
    expect(within(screen.getByTestId("quest-step-profile")).getByText("(fait)")).toBeTruthy();
    expect(within(screen.getByTestId("quest-step-interest")).getByRole("link", { name: "Voir les missions" }).getAttribute("href")).toBe("/app/member/missions");
    expect(within(screen.getByTestId("quest-step-met")).queryByRole("link")).toBeNull();

    expect(screen.getByTestId("herbier-tampon").getAttribute("href")).toBe("/my/academy/1");
    expect(screen.getByTestId("herbier-a-cueillir").textContent).toContain("à cueillir le 5 novembre");
    expect(screen.getByRole("link", { name: "Ouvrir mon herbier" }).getAttribute("href")).toBe("/member/herbarium");

    const bocal = screen.getByTestId("semos-wallet-card");
    expect(within(bocal).getByRole("link", { name: "12,5 Semos, ouvrir mon portefeuille" }).getAttribute("href")).toBe("/semos");
    expect(bocal.querySelectorAll(".mh-seed")).toHaveLength(2);
    expect(bocal.querySelector(".mh-jar__lines b")?.textContent).toBe("−2,5");
    expect(within(bocal).getByRole("link", { name: "Dépenser" }).getAttribute("href")).toBe("/marketplace?filter=semisto");
    expect(within(bocal).getByRole("link", { name: "Le guide" }).getAttribute("href")).toBe("/semos/guide");

    const merci = screen.getByTestId("accueil-merci");
    expect(merci.querySelector("figcaption")?.textContent).toContain("Noé à toi");
    expect(within(merci).getByText("« Ta soupe nous a sauvé la matinée. »")).toBeTruthy();
    expect(within(merci).getByRole("link", { name: "Chantier de Rhisnes" }).getAttribute("href")).toBe("/app/member/missions/9");
    // Avec des mercis, les nouveaux visages ont leur propre section (pas la version compacte).
    const nouveaux = screen.getByTestId("accueil-nouveaux");
    expect(nouveaux.classList.contains("mh-commu--compact")).toBe(false);
    expect(within(nouveaux).getByText("Un nouveau visage")).toBeTruthy();
    expect(within(nouveaux).getByTestId("accueil-nouveau").textContent).toContain("Dinant");
  });

  it("tout vide : billet, herbier et bocal pas encore ouverts (sa fenêtre), nouveaux visages à côté du bocal", async () => {
    stub({
      ...ACCUEIL,
      scene: { ...ACCUEIL.scene, prochain: null },
      billets: [],
      sondages: [],
      quete: null,
      herbier: { vide: true, tampons: [] },
      bocal: { ouvert: false },
      mercis: [],
      nouveaux: [],
    });
    renderPage();
    expect(await screen.findByTestId("accueil-billets-vide")).toBeTruthy();
    expect(screen.getByTestId("herbier-vide").textContent).toContain("Ton herbier attend son premier tampon");
    expect(screen.queryByTestId("polls-awaiting")).toBeNull();
    expect(screen.queryByTestId("welcome-quest")).toBeNull();
    const nouveaux = screen.getByTestId("accueil-nouveaux");
    expect(nouveaux.classList.contains("mh-commu--compact")).toBe(true);
    expect(within(nouveaux).getByText("Les membres de Semisto")).toBeTruthy();
    const bocal = screen.getByRole("button", { name: "En savoir plus sur les Semos" });
    const dialogue = document.querySelector("dialog") as HTMLDialogElement;
    dialogue.showModal = vi.fn(() => dialogue.setAttribute("open", ""));
    fireEvent.click(bocal);
    expect(dialogue.showModal).toHaveBeenCalled();
    expect(within(dialogue).getByRole("heading", { name: "Les Semos" })).toBeTruthy();
  });

  it("l'invitation à l'annuaire : m'y ajouter envoie le geste, et l'accueil relu la fait disparaître", async () => {
    const appels = stub({ ...ACCUEIL, invitation_annuaire: true });
    renderPage();
    const invitation = await screen.findByTestId("directory-invite");
    fireEvent.click(within(invitation).getByRole("button", { name: "M'ajouter à l'annuaire" }));
    await waitFor(() => expect(screen.queryByTestId("directory-invite")).toBeNull());
    expect(appels.filter((a) => a.method === "POST").map((a) => a.url)).toEqual(["/api/v1/my/member_home/directory_join"]);
    const retour = await screen.findByTestId("directory-invite-done");
    expect(retour.textContent).toContain("Tu apparais maintenant dans l'annuaire.");
    expect(within(retour).getByRole("link", { name: "Compléter ma fiche" }).getAttribute("href")).toBe("/member/profile");
    await waitFor(() => expect(document.activeElement).toBe(retour));
  });

  it("« Plus tard » fait taire l'invitation", async () => {
    const appels = stub({ ...ACCUEIL, invitation_annuaire: true });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Plus tard" }));
    await waitFor(() => expect(screen.queryByTestId("directory-invite")).toBeNull());
    expect(appels.filter((a) => a.method === "POST").map((a) => a.url)).toEqual(["/api/v1/my/member_home/directory_snooze"]);
    const retour = await screen.findByTestId("directory-invite-done");
    expect(retour.textContent).toBe("C'est noté, on te le reproposera dans un mois.");
    await waitFor(() => expect(document.activeElement).toBe(retour));
  });

  it("un porteur de jardin qui n'est pas membre de l'association part vers ses designs, comme en v1", async () => {
    const remplace = vi.fn();
    vi.stubGlobal("location", { ...window.location, replace: remplace });
    stub({ ...ACCUEIL, vers_designs: true });
    renderPage();
    await waitFor(() => expect(remplace).toHaveBeenCalledWith("/my/designs"));
    expect(screen.queryByTestId("accueil-membre")).toBeNull();
    vi.unstubAllGlobals();
  });

  it("la nuit : des étoiles et des lucioles", async () => {
    stub({ ...ACCUEIL, moment: "nuit", scene: { ...ACCUEIL.scene, salut: "Bonsoir Léa.", etoiles: [[10, 20, 1]] } });
    renderPage();
    await screen.findByRole("heading", { name: "Bonsoir Léa." });
    expect(screen.getByTestId("accueil-scene").dataset.moment).toBe("nuit");
    expect(document.querySelectorAll(".mh-star")).toHaveLength(1);
    expect(document.querySelectorAll(".mh-fly")).toHaveLength(7);
  });

  it("sans fiche membre : le dire, titre au focus", async () => {
    stub(404);
    renderPage();
    await attendreFocus("heading", { name: "Espace membre" });
    expect(screen.getByText("Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.")).toBeTruthy();
  });

  it("une panne : le dire et proposer de réessayer", async () => {
    stub(500);
    renderPage();
    await attendreFocus("heading", { name: "Espace membre" });
    expect(screen.getByRole("alert").textContent).toContain("Impossible de charger ton accueil.");
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeTruthy();
  });

  it("un échec garde « Réessayer » monté pendant le nouvel essai, et le focus dessus", async () => {
    const { relacher } = stubEchecRetenu(ME);
    renderPage();
    await eprouverReessayer({ alerte: "Impossible de charger ton accueil.", chargement: "Chargement de ton accueil…", relacher });
  });
});
