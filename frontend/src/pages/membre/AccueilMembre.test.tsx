import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { AccueilMembre, Visage } from "../../api/memberHome";
import { attendreFocus } from "../../test/attentes";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { eprouverReessayer, stubEchecRetenu } from "../../test/echecRelance";

// #377, the « Membre » profile of the single home on /member. Fictional people.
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
  avatar_url: null,
  lien: `/app/member/directory/${id}`,
  ...extra,
});

const ilYaTroisJours = () => new Date(Date.now() - 3 * 24 * 3600 * 1000).toISOString();

const ACCUEIL: AccueilMembre = {
  first_name: "Léa",
  today: "2026-11-04",
  member_since: "2019-03-12",
  invitation_annuaire: false,
  vers_designs: false,
  news: {
    id: 12,
    hub: "Semisto Wallonie",
    title: "Nouvelles de novembre : un verger planté",
    author: "Noé Fictif",
    published_at: ilYaTroisJours(),
    lead: "Merci aux planteurs venus sous la pluie. On te raconte la journée.",
    url: "/app/news/12",
  },
  activity: { id: 7, name: "Stage « Focus sur mon jardin »", dates: "14 déc. – 18 déc. 2026", place: "Yvoir", carpooling: true, documents: 4, url: "/app/member/activities/7" },
  semos: { state: "wallet", balance_cents: 1200, month_gain_cents: 300, month_gain_reason: "Mission · Chantier de Rhisnes" },
  notebooks: [
    { id: 3, title: "Greffer ses fruitiers", authors: "Par Inès Exemple", cover: "/my/notebooks/3/cover", url: "/app/member/notebooks/3" },
    { id: 4, title: "Une haie nourricière en trois ans", authors: null, cover: null, url: "/app/member/notebooks/4" },
  ],
  herbarium: {
    lived: 3,
    stamps: [
      { cle: "a-1", pole: "academy", titre: "Greffe", date: "12 mars", annee: 2025, plante: "pommier", inclinaison: -2, a_cueillir: false, lien: "/app/member/activities/1" },
      { cle: "a-2", pole: "academy", titre: "Taille", date: "2 février", annee: 2026, plante: "alisma", inclinaison: 1, a_cueillir: false, lien: "/app/member/activities/2" },
      { cle: "m-3", pole: "heroes", titre: "Chantier", date: "9 mai", annee: 2026, plante: "oxalis", inclinaison: 2, a_cueillir: false, lien: null },
    ],
  },
  mercis: [{ de: visage(4, "Noé Fictif"), a: null, note: "Ta soupe nous a sauvé la matinée.", mission: { id: 9, titre: "Chantier de Rhisnes", lien: "/app/member/missions/9" } }],
};

const VIDE: AccueilMembre = { ...ACCUEIL, member_since: null, news: null, activity: null, semos: null, notebooks: [], herbarium: null, mercis: [] };

type Appel = { method: string; url: string };

function stub(reponse: AccueilMembre | number, apres: () => AccueilMembre = () => ACCUEIL) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      appels.push({ method: init.method ?? "GET", url });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init.method === "POST") return Promise.resolve(new Response(JSON.stringify({ member_home: apres() }), { status: 200 }));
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
  return router;
}

const lien = (racine: HTMLElement, nom: string | RegExp) => within(racine).getByRole("link", { name: nom }).getAttribute("href");

describe("Accueil membre (profil Membre)", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("the header: « Bonjour <prénom> » takes the focus, then the long date and « membre depuis »", async () => {
    stub(ACCUEIL);
    renderPage();
    await attendreFocus("heading", { level: 1, name: "Bonjour Léa" });
    expect(screen.getByTestId("accueil-date").textContent).toBe("Mercredi 4 novembre · membre depuis mars 2019");
  });

  it("the hub card: the hub, the title, the author and age, the lead, « Lire la suite » to the news page", async () => {
    stub(ACCUEIL);
    renderPage();
    const carte = await screen.findByTestId("accueil-nouvelle");
    expect(within(carte).getByText("Semisto Wallonie")).toBeTruthy();
    expect(within(carte).getByRole("heading", { level: 2, name: "Nouvelles de novembre : un verger planté" })).toBeTruthy();
    expect(within(carte).getByText("Par Noé Fictif · il y a 3 jours")).toBeTruthy();
    expect(within(carte).getByText("Merci aux planteurs venus sous la pluie. On te raconte la journée.")).toBeTruthy();
    expect(lien(carte, /Lire la suite/)).toBe("/news/12");
  });

  it("Ton espace: Academy with carpooling and documents, My Semos with this month's gain, two notebooks", async () => {
    stub(ACCUEIL);
    renderPage();
    await screen.findByRole("heading", { level: 2, name: "Ton espace" });

    const academy = screen.getByTestId("accueil-activite");
    expect(within(academy).getByText("Academy")).toBeTruthy();
    expect(lien(academy, "Stage « Focus sur mon jardin »")).toBe("/member/activities/7");
    expect(within(academy).getByText("14 déc. – 18 déc. 2026 · Yvoir")).toBeTruthy();
    expect(lien(academy, "Covoiturage")).toBe("/member/activities/7#covoiturage");
    expect(lien(academy, "Documents (4)")).toBe("/member/activities/7#documents");
    expect(lien(academy, "Toutes mes activités")).toBe("/member/activities");

    const semos = screen.getByTestId("accueil-semos");
    expect(semos.textContent).toContain("12 Semos");
    expect(within(semos).getByText("+3 ce mois-ci, dernier gain : Mission · Chantier de Rhisnes")).toBeTruthy();
    expect(lien(semos, "Dépenser mes Semos")).toBe("/marketplace?filter=semisto");
    expect(lien(semos, "Envoyer")).toBe("/semos/send");
    expect(lien(semos, "Le guide")).toBe("/semos/guide");

    const carnets = screen.getByTestId("accueil-carnets");
    const lignes = within(carnets).getAllByTestId("accueil-carnet");
    expect(lignes.map((l) => l.getAttribute("href"))).toEqual(["/member/notebooks/3", "/member/notebooks/4"]);
    expect(lignes[0]!.textContent).toContain("Par Inès Exemple");
    expect(lien(carnets, "Tous les Carnets")).toBe("/member/notebooks");
    // Card titles sit under the section's h2.
    expect(within(academy).getByRole("heading", { level: 3 })).toBeTruthy();
    expect(within(semos).getByRole("heading", { level: 3, name: "Mes Semos" })).toBeTruthy();
    expect(within(carnets).getByRole("heading", { level: 3, name: "Nouveaux Carnets" })).toBeTruthy();
  });

  it("Academy without carpooling nor documents: no button, the title still opens the activity; no gain this month: no gain line", async () => {
    stub({
      ...ACCUEIL,
      activity: { ...ACCUEIL.activity!, carpooling: false, documents: 0, place: null },
      semos: { state: "wallet", balance_cents: 50, month_gain_cents: 0, month_gain_reason: null },
    });
    renderPage();
    const academy = await screen.findByTestId("accueil-activite");
    expect(within(academy).queryByRole("link", { name: "Covoiturage" })).toBeNull();
    expect(within(academy).queryByRole("link", { name: /Documents/ })).toBeNull();
    expect(within(academy).getByText("14 déc. – 18 déc. 2026")).toBeTruthy();
    const semos = screen.getByTestId("accueil-semos");
    expect(semos.textContent).toContain("0,5 Semos");
    expect(semos.textContent).not.toContain("ce mois-ci");
  });

  it("My Semos without a wallet: activate it through the charter, or read the guide", async () => {
    stub({ ...ACCUEIL, semos: { state: "activate" } });
    renderPage();
    const semos = await screen.findByTestId("accueil-semos");
    expect(semos.textContent).toContain("Accepte la charte");
    expect(lien(semos, "Activer mon portefeuille")).toBe("/semos/charter");
    expect(lien(semos, "Le guide")).toBe("/semos/guide");
    expect(within(semos).queryByRole("link", { name: "Dépenser mes Semos" })).toBeNull();
  });

  it("a notebook cover that fails to load gives way to the pastel tile", async () => {
    stub(ACCUEIL);
    renderPage();
    const carnets = await screen.findByTestId("accueil-carnets");
    // The second notebook has no cover: the tile from the start.
    expect(within(carnets).getAllByTestId("carnet-tuile")).toHaveLength(1);
    const image = carnets.querySelector("img")!;
    fireEvent.error(image);
    await waitFor(() => expect(within(carnets).getAllByTestId("carnet-tuile")).toHaveLength(2));
    expect(carnets.querySelector("img")).toBeNull();
    // The tile carries the notebook's initial, at the size of the cover.
    const tiles = within(carnets).getAllByTestId("carnet-tuile");
    expect(tiles.map((t) => t.textContent)).toEqual(ACCUEIL.notebooks.map((n) => n.title.charAt(0).toUpperCase()));
    expect(tiles[0]!.className).toContain("h-14 w-14");
  });

  it("the herbarium: the lived count, the stamps grouped by year, « Ouvrir l'herbier »", async () => {
    stub(ACCUEIL);
    renderPage();
    const herbier = await screen.findByTestId("accueil-herbier");
    expect(within(herbier).getByRole("heading", { level: 2, name: "Ton herbier · 3 activités vécues" })).toBeTruthy();
    const annees = within(herbier).getAllByRole("group");
    expect(annees.map((g) => g.getAttribute("aria-label"))).toEqual(["2025", "2026"]);
    expect(within(annees[1]!).getAllByTestId("herbier-tampon")).toHaveLength(2);
    expect(lien(herbier, "Ouvrir l'herbier")).toBe("/member/herbarium");
  });

  it("the thank-yous of the week, and the volunteer missions link at the foot", async () => {
    stub(ACCUEIL);
    renderPage();
    const mercis = await screen.findByTestId("accueil-mercis");
    const merci = within(mercis).getByTestId("accueil-merci");
    expect(merci.textContent).toContain("Noé à toi");
    expect(merci.textContent).toContain("« Ta soupe nous a sauvé la matinée. »");
    expect(lien(merci, "Chantier de Rhisnes")).toBe("/member/missions/9");
    expect(lien(screen.getByTestId("accueil-missions"), "Découvre les missions bénévoles")).toBe("/member/missions");
  });

  it("nothing to show: no empty block, only the greeting and the missions link", async () => {
    stub(VIDE);
    renderPage();
    await attendreFocus("heading", { level: 1, name: "Bonjour Léa" });
    expect(screen.getByTestId("accueil-date").textContent).toBe("Mercredi 4 novembre");
    for (const id of ["accueil-nouvelle", "accueil-mercis", "accueil-activite", "accueil-semos", "accueil-carnets", "accueil-herbier", "directory-invite"]) {
      expect(screen.queryByTestId(id), id).toBeNull();
    }
    expect(screen.queryByRole("heading", { name: "Ton espace" })).toBeNull();
    expect(screen.getByTestId("accueil-missions")).toBeTruthy();
  });

  it("only one block: Ton espace shows the Semos card alone", async () => {
    stub({ ...VIDE, semos: ACCUEIL.semos });
    renderPage();
    await screen.findByRole("heading", { level: 2, name: "Ton espace" });
    expect(screen.getByTestId("accueil-semos")).toBeTruthy();
    expect(screen.queryByTestId("accueil-activite")).toBeNull();
    expect(screen.queryByTestId("accueil-carnets")).toBeNull();
  });

  it("the directory invitation: joining sends the gesture, and the home read again hides it", async () => {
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

  it("« Plus tard » silences the invitation", async () => {
    const appels = stub({ ...ACCUEIL, invitation_annuaire: true });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Plus tard" }));
    await waitFor(() => expect(screen.queryByTestId("directory-invite")).toBeNull());
    expect(appels.filter((a) => a.method === "POST").map((a) => a.url)).toEqual(["/api/v1/my/member_home/directory_snooze"]);
    const retour = await screen.findByTestId("directory-invite-done");
    expect(retour.textContent).toBe("C'est noté, on te le reproposera dans un mois.");
    await waitFor(() => expect(document.activeElement).toBe(retour));
  });

  it("a garden holder who is not an association member leaves for their designs, as in v1", async () => {
    const remplace = vi.fn();
    vi.stubGlobal("location", { ...window.location, replace: remplace });
    stub({ ...ACCUEIL, vers_designs: true });
    renderPage();
    await waitFor(() => expect(remplace).toHaveBeenCalledWith("/my/designs"));
    expect(screen.queryByTestId("accueil-membre")).toBeNull();
    vi.unstubAllGlobals();
  });

  it("without a member record: say so, title focused", async () => {
    stub(404);
    renderPage();
    await attendreFocus("heading", { name: "Espace membre" });
    expect(screen.getByText("Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.")).toBeTruthy();
  });

  it("an outage: say so and offer to retry", async () => {
    stub(500);
    renderPage();
    await attendreFocus("heading", { name: "Espace membre" });
    expect(screen.getByRole("alert").textContent).toContain("Impossible de charger ton accueil.");
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeTruthy();
  });

  it("a failure keeps « Réessayer » mounted during the new attempt, and the focus on it", async () => {
    const { relacher } = stubEchecRetenu(ME);
    renderPage();
    await eprouverReessayer({ alerte: "Impossible de charger ton accueil.", chargement: "Chargement de ton accueil…", relacher });
  });
});
