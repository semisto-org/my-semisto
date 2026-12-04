import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Annuaire, CarteMembre, FicheMembre } from "../../api/directory";
import { attendreFocus } from "../../test/attentes";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { eprouverReessayer, stubEchecRetenu } from "../../test/echecRelance";

const ME = (espace_membre: boolean) => ({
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
    espace_membre,
  },
});

const carte = (id: number, nom: string, extra: Partial<CarteMembre> = {}): CarteMembre => ({
  id,
  nom,
  lettre: nom[0]!.toUpperCase(),
  ville: null,
  commune: null,
  cle_commune: null,
  bio: null,
  competences: [],
  couleur: "#5b5781",
  initiales: nom.slice(0, 2).toUpperCase(),
  avatar_url: null,
  position: null,
  ...extra,
});

const ANNUAIRE: Annuaire = {
  stats: { membres: 3, communes: 2 },
  invitation_annuaire: false,
  moi: { id: 1, commune: "Namur", cle_commune: "namur", position: [50.46, 4.87] },
  populaires: [
    { libelle: "Greffe", nombre: 2, cle: "greffe" },
    { libelle: "Mares", nombre: 1, cle: "mares" },
  ],
  membres: [
    carte(2, "Ali Exemple", { ville: "Les 4 Sources, Yvoir", commune: "Yvoir", competences: ["Greffe", "Mares", "Haies", "Taille"], bio: "Je greffe tout." }),
    carte(3, "Bea Fictive", { ville: "Namur", commune: "Namur", competences: ["greffe"] }),
    carte(4, "Zoé Essai", { ville: "Liège", commune: "Liège" }),
  ],
};

const FICHE: FicheMembre = {
  ...ANNUAIRE.membres[0]!,
  bio_html: "<p>Je greffe tout.</p>",
  email: "ali@exemple.org",
  telephone: "0470 12 34 56",
  tel: "0470123456",
  linkedin: "https://linkedin.com/in/ali",
  activites: [{ id: 9, nom: "Taille douce des fruitiers", dates: "4 nov. 2026", couleur: "#b01a19" }],
  semos: true,
};

type Appel = { method: string; url: string };

function stub({ annuaire = ANNUAIRE as Annuaire | number, fiche = FICHE as FicheMembre | number, espace = true } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      appels.push({ method: init.method ?? "GET", url });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME(espace)), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const repondre = (corps: unknown, cleJson: string) =>
        typeof corps === "number"
          ? Promise.resolve(new Response(JSON.stringify({ error: { code: corps === 403 ? "not_a_member" : "not_found" } }), { status: corps }))
          : Promise.resolve(new Response(JSON.stringify({ [cleJson]: structuredClone(corps) }), { status: 200 }));
      if (/\/my\/directory\/\d+$/.test(url)) return repondre(fiche, "member");
      if (url.endsWith("/my/directory")) return repondre(annuaire, "directory");
      return Promise.resolve(new Response(JSON.stringify({}), { status: 200 }));
    }),
  );
  return appels;
}

function renderPage(chemin = "/member/directory") {
  const router = createMemoryRouter(routes, { initialEntries: [chemin] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const noms = () => screen.queryAllByTestId("dir-card").map((c) => c.querySelector(".an-card__name")?.textContent);

describe("Annuaire de l'Espace Membre", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'en-tête, les visages A→Z groupés par lettre, et le titre prend le focus", async () => {
    stub();
    renderPage();
    await attendreFocus("heading", { level: 1, name: "Notre annuaire de la forêt comestible" });
    expect(screen.getByTestId("dir-stat-members").textContent).toBe("3 membres");
    expect(screen.getByTestId("dir-stat-cities").textContent).toBe("2 communes");
    expect(screen.getAllByTestId("dir-group").map((g) => g.getAttribute("aria-label"))).toEqual(["Lettre A", "Lettre B", "Lettre Z"]);
    expect(noms()).toEqual(["Ali Exemple", "Bea Fictive", "Zoé Essai"]);
    const ali = screen.getAllByTestId("dir-card")[0]!;
    expect(
      within(ali)
        .getByRole("link", { name: /^Ali Exemple ?, ouvrir sa fiche$/ })
        .getAttribute("href"),
    ).toBe("/member/directory/2");
    // Trois compétences au plus, puis « +1 ».
    expect(
      within(ali)
        .getAllByRole("button")
        .map((b) => b.textContent),
    ).toEqual(["Greffe", "Mares", "Haies"]);
    expect(within(ali).getByText("+1").textContent).toBe("+1 autre compétence");
  });

  it("la recherche porte sur le nom, la ville, la bio et les compétences, et dit quand rien ne répond", async () => {
    stub();
    renderPage();
    const champ = await screen.findByRole("searchbox", { name: "Rechercher un membre" });
    fireEvent.change(champ, { target: { value: "liège" } });
    await waitFor(() => expect(noms()).toEqual(["Zoé Essai"]));
    expect(screen.getByTestId("dir-count").textContent).toBe("1 membre pour « liège »");
    fireEvent.change(champ, { target: { value: "greffe" } });
    await waitFor(() => expect(noms()).toEqual(["Ali Exemple", "Bea Fictive"]));
    fireEvent.change(champ, { target: { value: "personne" } });
    expect((await screen.findByTestId("dir-no-results")).textContent).toBe("Aucun résultat pour « personne »");
  });

  it("une compétence (populaire ou sur un visage) filtre, se combine à la recherche, et se retire", async () => {
    stub();
    renderPage();
    const populaires = await screen.findByTestId("dir-popular-skills");
    const greffe = within(populaires).getByRole("button", { name: /Greffe/ });
    fireEvent.click(greffe);
    expect(greffe.getAttribute("aria-pressed")).toBe("true");
    await waitFor(() => expect(noms()).toEqual(["Ali Exemple", "Bea Fictive"]));
    // Le tag « greffe » de Bea (casse différente) est aussi pressé.
    expect(within(screen.getAllByTestId("dir-card")[1]!).getByRole("button", { name: "greffe" }).getAttribute("aria-pressed")).toBe("true");
    fireEvent.change(screen.getByRole("searchbox"), { target: { value: "namur" } });
    await waitFor(() => expect(noms()).toEqual(["Bea Fictive"]));
    fireEvent.change(screen.getByRole("searchbox"), { target: { value: "" } });
    await waitFor(() => expect(screen.getByTestId("dir-count").textContent).toBe("2 membres pour « Greffe »"));
    // Le bouton retiré disparaît : le focus revient à la compétence populaire.
    fireEvent.click(screen.getByRole("button", { name: "Retirer le filtre : Greffe" }));
    await waitFor(() => expect(noms()).toHaveLength(3));
    await waitFor(() => expect(document.activeElement).toBe(greffe));

    // Depuis un visage : « Mares » ne garde qu'Ali.
    fireEvent.click(within(screen.getAllByTestId("dir-card")[0]!).getByRole("button", { name: "Mares" }));
    await waitFor(() => expect(noms()).toEqual(["Ali Exemple"]));
  });

  it("la fiche s'ouvre par-dessus : coordonnées, Semos, LinkedIn, compétences, activités ; Fermer revient à la liste", async () => {
    const appels = stub();
    const router = renderPage("/member/directory/2");
    const fiche = await screen.findByTestId("dir-fiche");
    await within(fiche).findByRole("heading", { level: 2, name: "Ali Exemple" });
    await attendreFocus("heading", { level: 2, name: "Ali Exemple" });
    expect(appels.some((a) => a.url.endsWith("/api/v1/my/directory/2"))).toBe(true);
    expect(within(fiche).getByTestId("dir-fiche-email").getAttribute("href")).toBe("mailto:ali@exemple.org");
    expect(within(fiche).getByTestId("dir-fiche-phone").getAttribute("href")).toBe("tel:0470123456");
    expect(within(fiche).getByRole("link", { name: "Envoyer des Semos" }).getAttribute("href")).toBe("/semos/send?to=2");
    expect(within(fiche).getByTestId("dir-fiche-linkedin").getAttribute("target")).toBe("_blank");
    expect(within(fiche).getByTestId("dir-fiche-linkedin").textContent).toBe("LinkedIn (nouvel onglet)");
    expect(within(fiche).getByTestId("dir-fiche-activities").textContent).toContain("Taille douce des fruitiers");
    fireEvent.click(within(fiche).getByRole("button", { name: "Fermer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/member/directory"));
    expect(screen.queryByTestId("dir-fiche")).toBeNull();
  });

  it("une compétence de la fiche ferme la fiche et filtre la liste", async () => {
    stub();
    const router = renderPage("/member/directory/2");
    const fiche = await screen.findByTestId("dir-fiche");
    fireEvent.click(await within(fiche).findByRole("button", { name: "Mares" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/member/directory"));
    await waitFor(() => expect(noms()).toEqual(["Ali Exemple"]));
    expect(screen.getByTestId("dir-active-filter").textContent).toContain("Mares");
    // Le focus revient à « Mares » parmi les compétences populaires.
    fireEvent.click(screen.getByRole("button", { name: "Retirer le filtre : Mares" }));
    await waitFor(() => expect(document.activeElement).toBe(within(screen.getByTestId("dir-popular-skills")).getByRole("button", { name: /Mares/ })));
    // « Haies » ne l'est pas : le focus revient au champ de recherche.
    fireEvent.click(within(screen.getAllByTestId("dir-card")[0]!).getByRole("button", { name: "Haies" }));
    fireEvent.click(await screen.findByRole("button", { name: "Retirer le filtre : Haies" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("searchbox")));
  });

  it("sans Semos ni téléphone ni activités, la fiche le dit ; un membre hors annuaire répond 404", async () => {
    stub({ fiche: { ...FICHE, semos: false, telephone: null, tel: null, linkedin: null, activites: [] } });
    renderPage("/member/directory/2");
    const fiche = await screen.findByTestId("dir-fiche");
    await within(fiche).findByRole("heading", { name: "Ali Exemple" });
    expect(within(fiche).queryByTestId("dir-fiche-semos")).toBeNull();
    expect(within(fiche).queryByTestId("dir-fiche-phone")).toBeNull();
    expect(within(fiche).getByTestId("dir-fiche-no-activities").textContent).toBe("Aucune activité enregistrée pour le moment.");
    cleanup();
    vi.unstubAllGlobals();

    stub({ fiche: 404 });
    renderPage("/member/directory/77");
    expect(await screen.findByRole("heading", { name: "Ce membre n'est pas dans l'annuaire" })).toBeTruthy();
  });

  it("réservé aux membres de l'association ; une invitation pour qui n'y figure pas", async () => {
    stub({ annuaire: 403 });
    renderPage();
    expect((await screen.findByTestId("dir-reserve")).textContent).toContain("L'annuaire est réservé aux membres de l'association.");
    cleanup();
    vi.unstubAllGlobals();

    stub({ annuaire: { ...ANNUAIRE, invitation_annuaire: true } });
    renderPage();
    expect(await screen.findByTestId("directory-invite")).toBeTruthy();
  });

  it("un annuaire vide le dit", async () => {
    stub({ annuaire: { ...ANNUAIRE, stats: { membres: 0, communes: 0 }, populaires: [], membres: [] } });
    renderPage();
    expect((await screen.findByTestId("dir-empty")).textContent).toContain("Aucun contact pour le moment");
    expect(screen.queryByRole("searchbox")).toBeNull();
  });

  it("le shell montre « Espace membre » à qui a une porte sur le portail, seulement", async () => {
    stub();
    renderPage();
    await screen.findByTestId("annuaire");
    const entrees = await screen.findAllByRole("link", { name: "Espace membre" });
    expect(entrees[0]!.getAttribute("href")).toBe("/member");
    cleanup();
    vi.unstubAllGlobals();

    stub({ espace: false });
    renderPage();
    await screen.findByTestId("annuaire");
    expect(screen.queryByRole("link", { name: "Espace membre" })).toBeNull();
  });

  it("un échec garde « Réessayer » monté pendant le nouvel essai, et le focus dessus", async () => {
    const { relacher } = stubEchecRetenu(ME(true));
    renderPage();
    await eprouverReessayer({ alerte: "Impossible de charger l'annuaire.", chargement: "Chargement de l'annuaire…", relacher });
  });
});
