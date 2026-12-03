import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { requeteEcheancier, type ContenuEcheancier, type Echeance, type Echeancier } from "../../api/administratifEcheancier";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const gestesOuverts = { fait: true, sans_objet: true, ecarter: false, rouvrir: false, supprimer: false, modifier: false };

const ech = (id: string, titre: string, extra: Partial<Echeance> = {}): Echeance => ({
  id,
  cle: id.split("-")[0]!,
  periode: id.includes("-") ? id.split("-").slice(1).join("-") : "",
  titre,
  detail: null,
  aide: null,
  echeance: "2026-04-25",
  etat: "todo",
  etat_libelle: "À faire",
  source: null,
  provenance: null,
  fait_le: null,
  fait_par: null,
  note: null,
  propre: false,
  ligne_id: null,
  lien: null,
  gestes: gestesOuverts,
  ...extra,
});

const T1 = ech("vat_return-T1", "Déclaration TVA T1 2026", {
  etat: "late",
  etat_libelle: "En retard",
  aide: "À déposer sur Intervat.",
  lien: "/app/administratif/tva?exercice=2026&quarter=2026-T1&structure_id=1",
});
const PATRIMOINE = ech("patrimony_tax", "Taxe sur le patrimoine 2027", { echeance: "2027-03-31", gestes: { ...gestesOuverts, ecarter: true } });
const LISTING = ech("client_listing", "Listing clients TVA 2026", {
  echeance: "2027-03-31",
  etat: "done",
  etat_libelle: "Fait",
  source: "manual",
  provenance: "Coché le 02/03/2027 par Léa Martin",
  ligne_id: 4,
  note: "Déposé sur Intervat",
  gestes: { fait: false, sans_objet: false, ecarter: false, rouvrir: true, supprimer: false, modifier: false },
});
const PROPRE = ech("custom-9", "Déposer les statuts modifiés", {
  cle: "custom",
  periode: "",
  echeance: "2026-05-15",
  propre: true,
  ligne_id: 9,
  detail: "Au greffe",
  gestes: { ...gestesOuverts, supprimer: true, modifier: true },
});

const contenu = (echeances: Echeance[], extra: Partial<ContenuEcheancier> = {}): ContenuEcheancier => ({
  structure: { id: 1, nom: "Semisto ASBL" },
  exercice: { annee: 2026, libelle: "2026", du: "2026-01-01", au: "2026-12-31" },
  sous_titre: "Les obligations administratives de Semisto ASBL pour l'exercice 2026.",
  aucune_structure: null,
  franchise: null,
  compteurs: { faites: 1, a_faire: 3, en_retard: 1, sans_objet: 0, progression: 25 },
  prochaine: { id: T1.id, titre: T1.titre, echeance: T1.echeance },
  mois: [
    { cle: "2026-04", libelle: "Avril 2026", echeances: echeances.filter((x) => x.echeance?.startsWith("2026-04")) },
    { cle: "2026-05", libelle: "Mai 2026", echeances: echeances.filter((x) => x.echeance?.startsWith("2026-05")) },
    { cle: "2027-03", libelle: "Mars 2027", echeances: echeances.filter((x) => x.echeance?.startsWith("2027-03")) },
  ].filter((m) => m.echeances.length),
  ecartees: [],
  ...extra,
});

const COQUILLE: Pick<Echeancier, "contexte" | "barre"> = {
  contexte: {
    structures: [
      { id: 1, nom: "Semisto ASBL" },
      { id: 2, nom: "Pépinière-école ASBL" },
    ],
    structure: { id: 1, nom: "Semisto ASBL" },
    exercice: 2026,
    exercices: [{ annee: 2026, cloture: false }],
    admin: true,
  },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administratif" },
    groupes: [
      {
        cle: "rapports",
        libelle: "Rapports",
        entrees: [{ cle: "deadlines", libelle: "Échéancier", url: "/app/administratif/echeancier?exercice=2026&structure_id=1" }],
      },
    ],
    reglages: [],
  },
};

const BASE = contenu([T1, PROPRE, PATRIMOINE, LISTING]);

type Appel = { url: string; method: string; body?: string };
type Ecriture = (url: string, method: string, corps: Record<string, unknown>) => Promise<Response> | null;

const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));

function stub({ grants = ["administratio"], donnees = BASE, ecrire }: { grants?: string[]; donnees?: ContenuEcheancier; ecrire?: Ecriture } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, body: init?.body as string | undefined });
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/administratif/echeancier") && method !== "GET") {
        const corps = init?.body ? (JSON.parse(init.body as string) as Record<string, unknown>) : {};
        return ecrire?.(url, method, corps) ?? ok({ echeancier: donnees, message: "Enregistré." });
      }
      if (url.includes("/my/administratif/echeancier")) return ok({ echeancier: { ...COQUILLE, ...donnees } });
      return ok({});
    }),
  );
  return appels;
}

const ecritures = (appels: Appel[]) => appels.filter((a) => a.method !== "GET" && a.url.includes("/echeancier"));

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const lienDeLigne = (titre: string) => within(screen.getByTestId("echeances")).getByRole("link", { name: new RegExp(`^${titre}`) });
const ligne = (titre: string) => lienDeLigne(titre).closest("li")!;
const fiche = () => within(screen.getByTestId("fiche-echeance"));

describe("Administratif, Échéancier", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'adresse de l'API ne garde que la structure et l'exercice", () => {
    expect(requeteEcheancier(new URLSearchParams("structure_id=1&exercice=2026&echeance=custom-9&nouvelle=1"))).toBe(
      "/my/administratif/echeancier?structure_id=1&exercice=2026",
    );
  });

  it("sans la lentille, l'accès est réservé et rien n'est demandé", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administratif/echeancier");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/my/administratif/echeancier"))).toBe(false);
  });

  it("les échéances mois par mois, leur état, d'où il vient, et le lien vers l'écran v2 de la TVA", async () => {
    stub({ donnees: { ...BASE, franchise: null, ecartees: [{ cle: "budget_approval", libelle: "Vote du budget", ligne_id: 12 }] } });
    renderPage("/administratif/echeancier?structure_id=1&exercice=2026");
    expect(await screen.findByRole("heading", { level: 1, name: "Échéancier" })).toBeInTheDocument();
    await screen.findByTestId("echeances");
    expect(screen.getByRole("heading", { level: 2, name: "Avril 2026" })).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 2, name: "Mars 2027" })).toBeInTheDocument();
    expect(screen.getByTestId("compteur-retard")).toHaveTextContent("dont 1 en retard");
    expect(screen.getByRole("progressbar", { name: "Part de l'exercice faite" })).toHaveAttribute("aria-valuenow", "25");

    const t1 = within(ligne("Déclaration TVA T1 2026"));
    expect(t1.getByTestId("etat")).toHaveTextContent("En retard");
    expect(t1.getByRole("link", { name: "Ouvrir : Déclaration TVA T1 2026" })).toHaveAttribute(
      "href",
      "/administratif/tva?exercice=2026&quarter=2026-T1&structure_id=1",
    );
    expect(t1.getByRole("button", { name: /Fait : Déclaration TVA T1 2026/ })).toBeInTheDocument();

    const listing = within(ligne("Listing clients TVA 2026"));
    expect(listing.getByTestId("provenance")).toHaveTextContent("Coché le 02/03/2027 par Léa Martin");
    expect(listing.queryByRole("button", { name: /Fait/ })).toBeNull();

    const ecartees = within(screen.getByTestId("ecartees"));
    expect(ecartees.getByRole("heading", { name: "Ne concerne pas Semisto ASBL" })).toBeInTheDocument();
    expect(ecartees.getByRole("button", { name: "Réactiver : Vote du budget" })).toBeInTheDocument();
    expect(document.body.textContent).not.toContain("\u2014");
  });

  it("une structure en franchise le dit ; un hub sans structure aussi", async () => {
    stub({ donnees: { ...BASE, franchise: "Yggdrasil ASBL est en franchise de TVA : ni déclarations trimestrielles, ni listing clients." } });
    renderPage("/administratif/echeancier");
    expect(await screen.findByTestId("franchise")).toHaveTextContent("franchise de TVA");
    cleanup();
    vi.unstubAllGlobals();
    stub({ donnees: { ...contenu([]), structure: null, aucune_structure: "Ce hub n'a encore aucune structure." } });
    renderPage("/administratif/echeancier");
    expect(await screen.findByTestId("aucune-structure")).toBeInTheDocument();
    expect(screen.queryByTestId("ajouter")).toBeNull();
  });

  it("« Fait » d'un clic : l'état part pour l'exercice, c'est annoncé, et le focus va au titre de la ligne", async () => {
    const T1fait = { ...T1, etat: "done" as const, etat_libelle: "Fait", source: "manual" as const, gestes: { ...LISTING.gestes } };
    const appels = stub({ ecrire: () => ok({ echeancier: contenu([T1fait, PROPRE, PATRIMOINE, LISTING]), message: "Échéance marquée faite." }, 201) });
    renderPage("/administratif/echeancier?structure_id=1&exercice=2026");
    fireEvent.click(await screen.findByRole("button", { name: /Fait : Déclaration TVA T1 2026/ }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Échéance marquée faite."));
    expect(ecritures(appels)).toHaveLength(1);
    expect(ecritures(appels)[0]).toMatchObject({ url: "/api/v1/my/administratif/echeancier", method: "POST" });
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({ structure_id: 1, key: "vat_return", year: 2026, period: "T1", status: "done" });
    await waitFor(() => expect(document.activeElement).toBe(lienDeLigne("Déclaration TVA T1 2026")));
    expect(within(ligne("Déclaration TVA T1 2026")).getByTestId("etat")).toHaveTextContent("Fait");
  });

  it("un refus d'un clic se dit dans une alerte qui prend le focus", async () => {
    stub({ ecrire: () => ok({ error: { code: "invalid", messages: ["Statut n'est pas inclus dans la liste"] } }, 422) });
    renderPage("/administratif/echeancier");
    fireEvent.click(await screen.findByRole("button", { name: /Fait : Déclaration TVA T1 2026/ }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Statut n'est pas inclus dans la liste");
    await waitFor(() => expect(document.activeElement).toBe(alerte));
  });

  it("le tiroir : titre focalisé, fait à une date avec une note ; Annuler rend le focus au bouton", async () => {
    const appels = stub();
    renderPage("/administratif/echeancier?structure_id=1&exercice=2026&echeance=vat_return-T1");
    const titre = await screen.findByRole("heading", { level: 2, name: "Déclaration TVA T1 2026" });
    await waitFor(() => expect(document.activeElement).toBe(titre));
    expect(fiche().getByText("À déposer sur Intervat.")).toBeInTheDocument();

    const marquer = fiche().getByRole("button", { name: "Marquer fait" });
    fireEvent.click(marquer);
    expect(marquer).toHaveAttribute("aria-expanded", "true");
    await waitFor(() => expect(document.activeElement).toBe(fiche().getByLabelText("Fait le")));
    fireEvent.click(fiche().getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(fiche().getByRole("button", { name: "Marquer fait" })));

    fireEvent.click(fiche().getByRole("button", { name: "Marquer fait" }));
    fireEvent.change(fiche().getByLabelText("Fait le"), { target: { value: "2026-04-20" } });
    fireEvent.change(fiche().getByLabelText("Note"), { target: { value: "Déposée par la trésorière" } });
    fireEvent.click(fiche().getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({
      structure_id: 1,
      key: "vat_return",
      year: 2026,
      period: "T1",
      status: "done",
      done_on: "2026-04-20",
      notes: "Déposée par la trésorière",
    });
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 2, name: "Déclaration TVA T1 2026" })));
  });

  it("« Ne concerne pas la structure » : l'exclusion part pour toujours, le tiroir se ferme sur la voisine", async () => {
    const appels = stub({
      ecrire: () => ok({ echeancier: contenu([T1, PROPRE, LISTING]), message: "Cette obligation ne s'affichera plus pour la structure." }, 201),
    });
    const router = renderPage("/administratif/echeancier?structure_id=1&exercice=2026&echeance=patrimony_tax");
    fireEvent.click(await screen.findByRole("button", { name: "Ne concerne pas Semisto ASBL" }));
    await waitFor(() => expect(router.state.location.search).not.toContain("echeance="));
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({
      structure_id: 1,
      key: "patrimony_tax",
      year: 0,
      period: "",
      status: "not_applicable",
      exercice: 2026,
    });
    await waitFor(() => expect(document.activeElement).toBe(lienDeLigne("Listing clients TVA 2026")));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Cette obligation ne s'affichera plus pour la structure.");
  });

  it("remettre à faire : une obligation retire sa ligne, une échéance propre repasse à faire", async () => {
    const appels = stub();
    renderPage("/administratif/echeancier?structure_id=1&exercice=2026&echeance=client_listing");
    fireEvent.click(await screen.findByRole("button", { name: "Remettre à faire" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(ecritures(appels)[0]).toMatchObject({ url: "/api/v1/my/administratif/echeancier/4?exercice=2026", method: "DELETE" });
  });

  it("une échéance propre : modifier, puis supprimer après confirmation (le bouton prend le focus)", async () => {
    const appels = stub();
    const router = renderPage("/administratif/echeancier?structure_id=1&exercice=2026&echeance=custom-9");
    fireEvent.click(await screen.findByRole("button", { name: "Modifier" }));
    const intitule = fiche().getByLabelText("Intitulé");
    expect(intitule).toHaveValue("Déposer les statuts modifiés");
    fireEvent.change(intitule, { target: { value: "Statuts au greffe" } });
    fireEvent.click(fiche().getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(ecritures(appels)[0]).toMatchObject({ url: "/api/v1/my/administratif/echeancier/9", method: "PATCH" });
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({ title: "Statuts au greffe", due_on: "2026-05-15", notes: "Au greffe" });
    await waitFor(() => expect(document.activeElement).toBe(fiche().getByRole("button", { name: "Modifier" })));

    fireEvent.click(fiche().getByRole("button", { name: "Supprimer" }));
    const confirmer = fiche().getByRole("button", { name: "Supprimer cette échéance" });
    await waitFor(() => expect(document.activeElement).toBe(confirmer));
    expect(fiche().getByText("« Déposer les statuts modifiés » quittera l'échéancier de cet exercice.")).toBeInTheDocument();
    fireEvent.click(confirmer);
    await waitFor(() => expect(ecritures(appels)).toHaveLength(2));
    expect(ecritures(appels)[1]).toMatchObject({ url: "/api/v1/my/administratif/echeancier/9?exercice=2026", method: "DELETE" });
    await waitFor(() => expect(router.state.location.search).not.toContain("echeance="));
  });

  it("ajouter une échéance : les champs manquants sont dits et focalisés après le rendu, puis l'ajout part", async () => {
    const NOUVELLE = ech("custom-15", "Rapport d'agrément", { cle: "custom", periode: "", echeance: "2026-05-30", propre: true, ligne_id: 15 });
    const appels = stub({ ecrire: () => ok({ echeancier: contenu([T1, PROPRE, NOUVELLE, PATRIMOINE, LISTING]), message: "Échéance ajoutée." }, 201) });
    const router = renderPage("/administratif/echeancier?structure_id=1&exercice=2026");
    fireEvent.click(await screen.findByRole("link", { name: "Ajouter une échéance" }));
    const tiroir = within(await screen.findByTestId("fiche-nouvelle"));
    await waitFor(() => expect(document.activeElement).toBe(tiroir.getByLabelText("Intitulé")));
    fireEvent.click(tiroir.getByRole("button", { name: "Ajouter" }));
    const intitule = tiroir.getByLabelText("Intitulé");
    expect(intitule).toHaveAttribute("aria-invalid", "true");
    expect(intitule).toHaveAccessibleDescription("Indique l'intitulé de l'échéance.");
    expect(tiroir.getByLabelText("Échéance")).toHaveAccessibleDescription("Indique la date de l'échéance.");
    expect(tiroir.getByTestId("annonce-refus").textContent).toMatch(/Indique l'intitulé/);
    await waitFor(() => expect(document.activeElement).toBe(intitule));
    expect(ecritures(appels)).toHaveLength(0);

    fireEvent.change(intitule, { target: { value: "  Rapport d'agrément " } });
    fireEvent.change(tiroir.getByLabelText("Échéance"), { target: { value: "2026-05-30" } });
    fireEvent.click(tiroir.getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({
      structure_id: 1,
      key: "custom",
      year: 2026,
      title: "Rapport d'agrément",
      due_on: "2026-05-30",
      notes: "",
    });
    await waitFor(() => expect(router.state.location.search).not.toContain("nouvelle="));
    await waitFor(() => expect(document.activeElement).toBe(lienDeLigne("Rapport d'agrément")));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Échéance ajoutée.");
  });

  it("réactiver une obligation écartée retire l'exclusion", async () => {
    const appels = stub({ donnees: { ...BASE, ecartees: [{ cle: "budget_approval", libelle: "Vote du budget", ligne_id: 12 }] } });
    renderPage("/administratif/echeancier?structure_id=1&exercice=2026");
    fireEvent.click(await screen.findByRole("button", { name: "Réactiver : Vote du budget" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(ecritures(appels)[0]).toMatchObject({ url: "/api/v1/my/administratif/echeancier/12?exercice=2026", method: "DELETE" });
  });
});
