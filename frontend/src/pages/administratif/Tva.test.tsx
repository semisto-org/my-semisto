import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { requeteTva, type PieceDepense, type PieceRecette, type Tva } from "../../api/administratifTva";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const depense = (id: number, libelle: string, extra: Partial<PieceDepense> = {}): PieceDepense => ({
  sorte: "depense", id, date: "2026-08-03", libelle, contrepartie: "Pépinière Exemple", numero_tva: null,
  taux: { valeur: "21", libelle: "21 %", multi: false }, zone: "belgium", zone_libelle: "Belgique", nature: null, nature_libelle: null,
  autoliquidation: null, type: "services_and_goods", type_libelle: "Biens et services", categorie: "Plants", poles: [], statut: "paid", statut_libelle: "Payée",
  documents: [], justificatif_requis: true, origine_interne: null, origine_interne_libelle: null, ht: 10_000, tva: 2_100, tva_autoliquidee: 0, ttc: 12_100,
  numero: `D-2026-000${id}`, manques: [], verrouillee: false,
  champs: ["invoice_date", "contrepartie", "vat_number", "category", "pole_ids", "expense_type", "vat_rate", "billing_zone", "eu_vat_rate", "status"],
  url: `/app/administration/expenses?piece=${id}`, ...extra,
});

const recette = (id: number, libelle: string, extra: Partial<PieceRecette> = {}): PieceRecette => ({
  sorte: "recette", id, date: "2026-08-10", libelle, contrepartie: null, numero_tva: null, taux: { valeur: "0", libelle: "0 %", multi: false },
  rubrique: "cotisations", rubrique_libelle: "Cotisations", categorie: null, pole: null, statut: "received", statut_libelle: "Encaissée",
  documents: [], justificatif_requis: false, origine_interne: "inscription", origine_interne_libelle: "Pièce interne : paiement d'inscription",
  ht: 5_000, tva: 0, ttc: 5_000, numero: null, manques: [], verrouillee: false,
  champs: ["date", "contrepartie", "vat_number", "category", "pole_id", "legal_rubric", "vat_rate", "status"], url: `/app/administration/revenues?piece=${id}`, ...extra,
});
import { trouverDialogue } from "../../test/attentes";

const choix = (...v: [string, string][]) => v.map(([valeur, libelle]) => ({ valeur, libelle }));

const TVA: Tva = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }, { id: 2, nom: "Pépinière-école ASBL" }], structure: { id: 1, nom: "Semisto ASBL" }, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: true },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" },
    groupes: [{ cle: "rapports", libelle: "Rapports", entrees: [{ cle: "tva", libelle: "TVA", url: "/app/administration/vat?exercice=2026&structure_id=1" }] }],
    reglages: [],
  },
  sous_titre: "",
  filtres: {
    structures: [{ id: 1, nom: "Semisto ASBL" }, { id: 2, nom: "Pépinière-école ASBL" }], structure_id: 1, exercice: 2026, exercices: [{ annee: 2026, cloture: false }],
    trimestres: [{ cle: "2026-T4", libelle: "T4 2026" }, { cle: "2026-T3", libelle: "T3 2026" }],
    trimestre: { cle: "2026-T3", libelle: "T3 2026", debut: "2026-07-01", fin: "2026-09-30", echeance: "2026-10-25" },
  },
  franchise: null,
  verrou: null,
  synthese: {
    recettes_ht: 25_001, recettes_ttc: 26_201, depenses_ht: 15_144, depenses_ttc: 17_736, resultat_ht: 9_857, solde: -1_392, sens: "a_recuperer",
    solde_libelle: "TVA due par l'État [72]", verdict: { texte: "TVA à récupérer pour T3 2026 : 13,92 €", compte: null },
  },
  completude: {
    prete: false, message: null,
    controles: [{ cle: "missing_documents", libelle: "Dépenses sans justificatif joint", nombre: 1, elements: [{ sorte: "depense", id: 1, libelle: "Plants de haie", montant: 12_100, url: "/app/administration/expenses?mode=modifier&piece=1" }], autres: 0 }],
  },
  grilles: {
    sorties: [{ code: "01", libelle: "Opérations à 6 %", montant: 20_001, total: false }, { code: "54", libelle: "TVA due sur les sorties", montant: 1_200, total: true }],
    entrees: [{ code: "82", libelle: "Services et biens divers", montant: 15_144, total: false }, { code: "59", libelle: "TVA déductible", montant: 2_802, total: true }],
    hors_champ: { libelle: "Hors champ, non déclaré", montant: 5_000 },
    soldes: [{ code: "71", libelle: "Taxe due à l'État", montant: 0, total: true }, { code: "72", libelle: "Somme due par l'État", montant: 1_392, total: true }],
    note: "Autoliquidation : le taux saisi sur la dépense fait foi.",
  },
  ventilation: {
    lignes: [{ taux: "21", libelle: "21 %", depenses_ht: 12_345, depenses_tva: 2_592, recettes_ht: 0, recettes_tva: 0 }, { taux: "non_deductible", libelle: "TVA non déductible", depenses_ht: 1_799, depenses_tva: 0, recettes_ht: 0, recettes_tva: 0 }],
    total: { depenses_ht: 14_144, depenses_tva: 2_592, recettes_ht: 0, recettes_tva: 0 }, vide: null,
  },
  depot: {
    echeance: "2026-10-25", echeance_passee: true,
    regularisations: { lignes: [{ id: 7, grille: "61", libelle: "Régularisations en faveur de l'État", montant: 2_950, motif: "Écart du T2" }], grilles: [{ code: "61", libelle: "En faveur de l'État" }, { code: "62", libelle: "En faveur du déclarant" }], modifiables: true },
    declaration: null,
    intervat: { pret: true, manques: [], url: "/api/v1/administratio/vat/intervat?quarter=2026-T3&structure_id=1" },
  },
  pieces: {
    onglet: "depenses", a_corriger: false,
    colonnes: {
      table: "tva_depenses",
      ordre: ["repere", "date", "name", "contrepartie", "vat_number", "vat_rate", "billing_zone", "supply_nature", "eu_vat_rate", "expense_type", "category", "poles", "status", "piece", "ht", "tva", "ttc", "numero"],
      masquees: [], requises: ["repere", "name"], defaut: true,
      libelles: { repere: "État", date: "Date", name: "Libellé", contrepartie: "Fournisseur", vat_number: "N° TVA", vat_rate: "Taux TVA", billing_zone: "Zone", supply_nature: "Nature", eu_vat_rate: "Autoliquidation", expense_type: "Type", category: "Catégorie", poles: "Pôles", status: "Statut", piece: "Pièce", ht: "HT", tva: "TVA", ttc: "TTC", numero: "N° pièce" },
    },
    onglets: [{ cle: "depenses", libelle: "Dépenses", nombre: 2, a_corriger: 1 }, { cle: "recettes", libelle: "Recettes", nombre: 1, a_corriger: 0 }, { cle: "shop", libelle: "Ventes shop", nombre: 0, a_corriger: 0 }],
    lignes: [
      depense(1, "Plants de haie", { manques: [{ cle: "missing_document", niveau: "bloque", libelle: "Sans justificatif", aide: "Aucun justificatif joint : ouvre la pièce pour l'ajouter.", champs: [] }] }),
      depense(2, "Google Workspace", {
        zone: "intra_eu", zone_libelle: "Intra-UE", nature: "services", nature_libelle: "Services", taux: { valeur: "0", libelle: "0 %", multi: false },
        documents: [{ id: 3, nom: "facture.pdf", url: "/rails/active_storage/blobs/x/facture.pdf" }], justificatif_requis: true,
        champs: ["invoice_date", "contrepartie", "vat_number", "category", "pole_ids", "expense_type", "vat_rate", "billing_zone", "supply_nature", "eu_vat_rate", "status"],
      }),
    ],
    vide: null,
  },
  options: {
    taux_depense: choix(["0", "0 %"], ["6", "6 %"], ["21", "21 %"], ["non_deductible", "TVA non déductible"]),
    taux_recette: choix(["0", "0 %"], ["21", "21 %"]),
    zones: choix(["belgium", "Belgique"], ["intra_eu", "Intra-UE"], ["extra_eu", "Hors UE"]),
    natures: choix(["services", "Services"], ["goods", "Biens"]),
    autoliquidation: choix(["", "À vérifier"], ["0", "0 %"], ["21", "21 %"]),
    autoliquidation_belgique: choix(["", "Aucune"], ["0", "0 %"], ["21", "21 %"]),
    types: choix(["services_and_goods", "Biens et services"], ["other", "Autre"]),
    statuts_depense: choix(["planned", "Planifiée"], ["paid", "Payée"]),
    statuts_recette: choix(["draft", "Brouillon"], ["received", "Encaissée"]),
    rubriques: choix(["cotisations", "Cotisations"], ["autres", "Autres recettes"]),
    poles: [{ id: 4, libelle: "Academy" }],
    categories_depense: ["Plants"], categories_recette: [], contacts: ["Pépinière Exemple"],
  },
  gestes: { corriger_pieces: true, deposer: true },
  liens: {
    depenses: "/app/administration/expenses?quarter=2026-T3", recettes: "/app/administration/revenues?quarter=2026-T3", listing: "/app/administration/vat/listing?structure_id=1",
    intervat: "/api/v1/administratio/vat/intervat?quarter=2026-T3&structure_id=1", intervat_restitution: "/api/v1/administratio/vat/intervat?quarter=2026-T3&restitution=1&structure_id=1", structures: "/app/administration/structures",
  },
};

type Appel = { url: string; method: string; body?: string };

function stub({ grants = ["administratio"], tva = TVA, patch, apres }: { grants?: string[]; tva?: Tva; patch?: () => Promise<Response>; apres?: Tva } = {}) {
  const appels: Appel[] = [];
  let ecrit = false;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      appels.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/administration/vat/records/")) {
        if (patch) return patch();
        const corps = JSON.parse(init!.body as string);
        const piece = { ...tva.pieces.lignes[0]!, taux: { valeur: corps.valeur, libelle: `${corps.valeur} %`, multi: false } };
        return ok({ piece, tva: { ...tva, pieces: { ...tva.pieces, lignes: [piece, ...tva.pieces.lignes.slice(1)] } }, message: "Enregistré." });
      }
      if (url.includes("/administratio/vat-adjustments")) return init?.method === "DELETE" ? Promise.resolve(new Response(null, { status: 204 })) : ok({}, 201);
      if (url.includes("/administratio/vat-declarations")) {
        ecrit = true;
        return init?.method === "DELETE" ? Promise.resolve(new Response(null, { status: 204 })) : ok({}, init?.method === "POST" ? 201 : 200);
      }
      if (url.includes("/my/administration/vat")) return ok({ tva: (ecrit && apres) || tva });
      return ok({});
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

const tableau = () => within(screen.getByTestId("tableau"));
const rangee = (libelle: string) => tableau().getByRole("link", { name: libelle }).closest("tr")!;

describe("Administratif, TVA du trimestre", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'adresse garde les noms de la v1 ; l'API lit `trimestre`", () => {
    expect(requeteTva(new URLSearchParams("quarter=2026-T3&structure_id=1&exercice=2026&piece=depense-1&onglet=recettes"))).toBe(
      "/my/administration/vat?structure_id=1&exercice=2026&trimestre=2026-T3&onglet=recettes",
    );
  });

  it("la page : trimestres, synthèse, complétude, pièces, grilles, ventilation et dépôt ; une seule structure déclarante", async () => {
    const appels = stub();
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    expect(screen.getByRole("heading", { level: 1, name: "TVA" })).toBeInTheDocument();
    expect(screen.getByText("T3 2026 · Semisto ASBL · à déposer au plus tard le 25/10/2026")).toBeInTheDocument();
    expect(appels.some((a) => a.url.endsWith("/my/administration/vat?structure_id=1&trimestre=2026-T3"))).toBe(true);

    const trimestres = screen.getByRole("navigation", { name: "Trimestre" });
    expect(within(trimestres).getByRole("link", { name: "T3 2026" })).toHaveAttribute("aria-current", "page");
    expect(within(trimestres).getByRole("link", { name: "T4 2026" })).toHaveAttribute("href", "/administration/vat?quarter=2026-T4&structure_id=1");

    const synthese = screen.getByTestId("synthese");
    expect(within(synthese).getByText("TVA due par l'État [72]")).toBeInTheDocument();
    expect(within(synthese).getByText("13,92 €")).toBeInTheDocument();
    expect(screen.getByText("Dépenses sans justificatif joint")).toBeInTheDocument();

    // La TVA regarde toujours UNE structure : pas de « Toutes les structures ».
    fireEvent.click(within(screen.getByTestId("structure")).getByRole("button"));
    expect(within(screen.getByTestId("structure")).queryByRole("link", { name: /Toutes les structures/ })).toBeNull();
    expect(within(screen.getByTestId("structure")).getByRole("link", { name: /Pépinière-école ASBL/ })).toBeInTheDocument();

    const sorties = screen.getByTestId("grilles-sorties");
    expect(within(sorties).getByRole("rowheader", { name: /\[54\] TVA due sur les sorties/ })).toBeInTheDocument();
    expect(within(sorties).getByText("12,00 €")).toBeInTheDocument();
    expect(within(screen.getByTestId("ventilation")).getByRole("rowheader", { name: "TVA non déductible" })).toBeInTheDocument();
    expect(screen.getByTestId("echeance")).toHaveTextContent("L'échéance du 25 octobre 2026 est passée");
    const fichier = screen.getByRole("link", { name: "Télécharger le fichier Intervat" });
    expect(fichier).toHaveAttribute("href", "/api/v1/administratio/vat/intervat?quarter=2026-T3&structure_id=1");
    // Un crédit : la case de la v1 demande la restitution dans le fichier.
    fireEvent.click(screen.getByRole("checkbox", { name: "Demander la restitution du crédit" }));
    expect(fichier).toHaveAttribute("href", "/api/v1/administratio/vat/intervat?quarter=2026-T3&restitution=1&structure_id=1");
    expect(screen.getByRole("button", { name: "Inscrire le dépôt" })).toBeInTheDocument();
  });

  it("le tableau des pièces : repère, cellule Pièce de la v1, autoliquidation belge « Aucune », totaux du pied", async () => {
    stub();
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const plants = rangee("Plants de haie");
    expect(within(plants).getByTestId("repere")).toHaveTextContent("Sans justificatif");
    expect(within(plants).getByRole("link", { name: /Manquant/ })).toHaveAttribute("href", "/administration/expenses?piece=1");
    expect(within(plants).getByRole("button", { name: /Aucune, Autoliquidation de « Plants de haie », modifier/ })).toBeInTheDocument();
    const google = rangee("Google Workspace");
    expect(within(google).getByRole("link", { name: /Justificatif/ })).toHaveAttribute("href", "/rails/active_storage/blobs/x/facture.pdf");
    expect(within(google).getByRole("button", { name: /À vérifier, Autoliquidation/ })).toBeInTheDocument();
    expect(within(google).getByText("Complète")).toBeInTheDocument();
    const pied = screen.getByTestId("pied");
    expect(within(pied).getByText("Total des pièces affichées (2)")).toBeInTheDocument();
    expect(within(pied).getByText("242,00 €")).toBeInTheDocument();
  });

  it("corriger une cellule : le contrôle prend la place, parcourir la liste n'envoie rien, Entrée enregistre, la page suit et le focus revient", async () => {
    const appels = stub();
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    fireEvent.click(within(rangee("Plants de haie")).getByRole("button", { name: /Taux TVA de « Plants de haie », modifier/ }));
    const select = screen.getByRole("combobox", { name: "Taux TVA de « Plants de haie »" });
    await waitFor(() => expect(select).toHaveFocus());
    // Les flèches du clavier changent la valeur, une à une : rien ne part.
    fireEvent.change(select, { target: { value: "0" } });
    fireEvent.change(select, { target: { value: "6" } });
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);
    expect(select).toBeInTheDocument();
    fireEvent.keyDown(select, { key: "Enter" });

    await waitFor(() => expect(screen.getByText("Enregistré.")).toBeInTheDocument());
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toBe("/api/v1/my/administration/vat/records/expense/1");
    expect(JSON.parse(patch.body!)).toEqual({ structure_id: "1", trimestre: "2026-T3", champ: "vat_rate", valeur: "6" });
    const bouton = await within(rangee("Plants de haie")).findByRole("button", { name: /^6 %, Taux TVA/ });
    await waitFor(() => expect(bouton).toHaveFocus());
  });

  it("Échap annule sans rien envoyer ; un refus du serveur s'affiche et se lit sur la cellule", async () => {
    const appels = stub({
      patch: () => Promise.resolve(new Response(JSON.stringify({ error: { code: "fiscal_year_closed", champ: "vat_rate", message: "L'exercice 2026 est clôturé." } }), { status: 422 })),
    });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const cellule = () => within(rangee("Plants de haie")).getByRole("button", { name: /Taux TVA de « Plants de haie »/ });
    fireEvent.click(cellule());
    fireEvent.keyDown(screen.getByRole("combobox", { name: "Taux TVA de « Plants de haie »" }), { key: "Escape" });
    await waitFor(() => expect(cellule()).toHaveFocus());
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.click(cellule());
    const select = screen.getByRole("combobox", { name: "Taux TVA de « Plants de haie »" });
    fireEvent.change(select, { target: { value: "6" } });
    fireEvent.blur(select);
    expect(await screen.findByRole("alert")).toHaveTextContent("Plants de haie, Taux TVA : L'exercice 2026 est clôturé.");
    await waitFor(() => expect(cellule()).toHaveAccessibleDescription("L'exercice 2026 est clôturé."));
    // Fini en sortant du champ (et non au clavier) : le focus n'est pas ramené à la cellule.
    expect(cellule()).not.toHaveFocus();
  });

  it("le tiroir d'une pièce : ses manques et ses champs, chacun labellisé ; Fermer rend le focus au lien", async () => {
    const appels = stub();
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const lienPiece = tableau().getByRole("link", { name: "Plants de haie" });
    lienPiece.focus();
    fireEvent.click(lienPiece);
    const tiroir = await trouverDialogue("Plants de haie");
    expect(within(tiroir).getByTestId("manques")).toHaveTextContent("Sans justificatif. Aucun justificatif joint : ouvre la pièce pour l'ajouter.");
    expect(within(tiroir).getByRole("combobox", { name: "Autoliquidation" })).toHaveValue("");
    expect(within(tiroir).getByRole("option", { name: "Aucune" })).toBeInTheDocument();
    expect(within(tiroir).getByRole("combobox", { name: "Fournisseur" })).toHaveValue("Pépinière Exemple");
    expect(within(tiroir).getByRole("checkbox", { name: "Academy" })).not.toBeChecked();
    // Dans le tiroir aussi, parcourir une liste n'envoie rien ; quitter le champ enregistre.
    const statut = within(tiroir).getByRole("combobox", { name: "Statut" });
    fireEvent.change(statut, { target: { value: "planned" } });
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);
    fireEvent.blur(statut);
    await waitFor(() => expect(appels.filter((a) => a.method === "PATCH").map((a) => JSON.parse(a.body!).champ)).toEqual(["status"]));
    fireEvent.click(within(tiroir).getByRole("button", { name: "Fermer" }));
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    await waitFor(() => expect(tableau().getByRole("link", { name: "Plants de haie" })).toHaveFocus());
  });

  it("une régularisation : montant en texte décimal, refusé s'il n'en est pas un, sinon envoyé en cents", async () => {
    const appels = stub();
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const bloc = screen.getByTestId("regularisations");
    expect(within(bloc).getByTestId("regularisation")).toHaveTextContent("[61]29,50 €Écart du T2");
    const montant = within(bloc).getByRole("textbox", { name: /Montant/ });
    expect(montant).toHaveAttribute("type", "text");
    expect(montant).toHaveAttribute("inputmode", "decimal");

    fireEvent.change(montant, { target: { value: "abc" } });
    fireEvent.change(within(bloc).getByRole("textbox", { name: /Motif/ }), { target: { value: "Écart du T2 après dépôt" } });
    fireEvent.click(within(bloc).getByRole("button", { name: "Ajouter" }));
    expect(montant).toHaveFocus();
    expect(montant).toHaveAttribute("aria-invalid", "true");
    expect(montant).toHaveAccessibleDescription("Indique un montant positif, par exemple 29,50.");
    expect(appels.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(within(bloc).getByRole("combobox", { name: "Grille" }), { target: { value: "62" } });
    fireEvent.change(montant, { target: { value: "1 234,5" } });
    fireEvent.click(within(bloc).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST")).toBe(true));
    const post = appels.find((a) => a.method === "POST")!;
    expect(post.url).toBe("/api/v1/administratio/vat-adjustments");
    expect(JSON.parse(post.body!)).toEqual({ structure_id: 1, quarter: "2026-T3", grid: "62", amount_cents: 123_450, reason: "Écart du T2 après dépôt" });
    await waitFor(() => expect(within(bloc).getByText("Régularisation ajoutée.")).toBeInTheDocument());

    fireEvent.click(within(bloc).getByRole("button", { name: /Retirer la régularisation « Écart du T2 » de 29,50\s€ en grille 61/ }));
    await waitFor(() => expect(within(bloc).getByRole("button", { name: /Confirmer le retrait de la régularisation « Écart du T2 » \(29,50\s€, grille 61\)/ })).toHaveFocus());
    fireEvent.click(within(bloc).getByRole("button", { name: "Garder" }));
    await waitFor(() => expect(within(bloc).getByRole("button", { name: /Retirer la régularisation/ })).toHaveFocus());
    fireEvent.click(within(bloc).getByRole("button", { name: /Retirer la régularisation/ }));
    fireEvent.click(within(bloc).getByRole("button", { name: /Confirmer le retrait de la régularisation « Écart du T2 » \(29,50\s€, grille 61\)/ }));
    await waitFor(() => expect(appels.some((a) => a.method === "DELETE" && a.url.endsWith("/administratio/vat-adjustments/7"))).toBe(true));
  });

  it("après le dépôt, le fichier retéléchargé reprend la restitution demandée ; sans crédit, pas de case", async () => {
    stub({
      tva: {
        ...TVA,
        depot: { ...TVA.depot!, declaration: { id: 1, filed_on: "2026-10-20", paid_on: null, balance_cents: -1392, restitution_requested: true, notes: null, due_on: "2026-10-25", en_retard: false, a_payer: false, payee: false, ecarts: [] } },
        liens: { ...TVA.liens, intervat: "/api/v1/administratio/vat/intervat?quarter=2026-T3&restitution=1&structure_id=1", intervat_restitution: null },
      },
    });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    expect(screen.getByRole("link", { name: "Retélécharger le fichier Intervat" })).toHaveAttribute("href", "/api/v1/administratio/vat/intervat?quarter=2026-T3&restitution=1&structure_id=1");
    expect(screen.queryByRole("checkbox", { name: "Demander la restitution du crédit" })).toBeNull();
    expect(screen.getByTestId("depot")).toHaveTextContent("en ta faveur · restitution demandée");
  });

  it("inscrire le dépôt dans la page : la date et les notes partent à l'API, sans quitter l'écran, et l'inscription s'annonce", async () => {
    const appels = stub({ tva: { ...TVA, depot: { ...TVA.depot!, declaration: null } } });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const formulaire = screen.getByRole("form", { name: "Inscrire le dépôt" });
    fireEvent.change(within(formulaire).getByLabelText("Déposée le"), { target: { value: "2026-10-20" } });
    fireEvent.change(within(formulaire).getByLabelText("Notes"), { target: { value: "Dépôt en ligne" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Inscrire le dépôt" }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/administratio/vat-declarations"))).toBe(true));
    const post = appels.find((a) => a.method === "POST" && a.url.endsWith("/administratio/vat-declarations"))!;
    expect(JSON.parse(post.body!)).toMatchObject({ structure_id: 1, quarter: "2026-T3", filed_on: "2026-10-20", notes: "Dépôt en ligne" });
    await waitFor(() => expect(within(screen.getByTestId("gestes-depot")).getByText("Dépôt du T3 2026 inscrit.")).toBeInTheDocument());
  });

  it("après l'inscription du dépôt, « Payée le » est vide (jamais la date de dépôt) et enregistrer des notes seules n'envoie pas paid_on", async () => {
    const declaration = { id: 7, filed_on: "2026-10-20", paid_on: null, balance_cents: 1_000, restitution_requested: false, notes: null, due_on: "2026-10-25", en_retard: false, a_payer: true, payee: false, ecarts: [] };
    const appels = stub({
      tva: { ...TVA, depot: { ...TVA.depot!, declaration: null } },
      apres: { ...TVA, depot: { ...TVA.depot!, declaration } },
    });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const inscription = screen.getByRole("form", { name: "Inscrire le dépôt" });
    fireEvent.change(within(inscription).getByLabelText("Déposée le"), { target: { value: "2026-10-20" } });
    fireEvent.click(within(inscription).getByRole("button", { name: "Inscrire le dépôt" }));
    const suivi = await screen.findByRole("form", { name: "Suivre le dépôt" });
    expect(within(suivi).getByLabelText("Payée le")).toHaveValue("");
    expect(within(screen.getByTestId("gestes-depot")).getByText("Dépôt du T3 2026 inscrit.")).toBeInTheDocument();
    fireEvent.change(within(suivi).getByLabelText("Notes"), { target: { value: "Reçu par e-mail" } });
    fireEvent.click(within(suivi).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH" && a.url.endsWith("/administratio/vat-declarations/7"))).toBe(true));
    const patch = appels.find((a) => a.method === "PATCH" && a.url.endsWith("/administratio/vat-declarations/7"))!;
    expect(JSON.parse(patch.body!)).toEqual({ notes: "Reçu par e-mail" });
  });

  it("retirer l'inscription du dépôt : une confirmation d'abord, rien n'est envoyé avant elle", async () => {
    const declaration = { id: 5, filed_on: "2026-10-20", paid_on: "2026-10-22", balance_cents: 1_000, restitution_requested: false, notes: null, due_on: "2026-10-25", en_retard: false, a_payer: false, payee: true, ecarts: [] };
    const appels = stub({ tva: { ...TVA, depot: { ...TVA.depot!, declaration } } });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    fireEvent.click(screen.getByRole("button", { name: "Retirer l'inscription du dépôt" }));
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Confirmer le retrait" }));
    await waitFor(() => expect(appels.some((a) => a.method === "DELETE" && a.url.endsWith("/administratio/vat-declarations/5"))).toBe(true));
  });

  it("un membre voit les régularisations sans les gestes ; une recette interne porte son badge", async () => {
    const tva: Tva = {
      ...TVA,
      gestes: { corriger_pieces: true, deposer: false },
      depot: { ...TVA.depot!, regularisations: { ...TVA.depot!.regularisations, modifiables: false } },
      pieces: {
        ...TVA.pieces, onglet: "recettes",
        colonnes: { ...TVA.pieces.colonnes, table: "tva_recettes", ordre: ["repere", "date", "name", "contrepartie", "legal_rubric", "pole", "status", "piece", "ttc"] },
        lignes: [recette(5, "Inscription atelier")],
      },
    };
    stub({ tva });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1&onglet=recettes");
    await screen.findByTestId("synthese");
    const bloc = screen.getByTestId("regularisations");
    expect(within(bloc).queryByRole("button", { name: /Retirer/ })).toBeNull();
    expect(within(bloc).queryByRole("form")).toBeNull();
    expect(screen.queryByRole("button", { name: "Inscrire le dépôt" })).toBeNull();
    const r = rangee("Inscription atelier");
    expect(within(r).getByTestId("interne")).toHaveTextContent("Interne, Pièce interne : paiement d'inscription");
    expect(within(r).getByRole("button", { name: /Cotisations, Rubrique/ })).toBeInTheDocument();
  });

  it("exercice clôturé : un admin voit le verrou et les régularisations, sans pouvoir en ajouter ni en retirer", async () => {
    const tva: Tva = {
      ...TVA,
      verrou: { exercice: "2026", message: "L'exercice 2026 de Semisto ASBL est clôturé." },
      depot: { ...TVA.depot!, regularisations: { ...TVA.depot!.regularisations, modifiables: false } },
    };
    stub({ tva });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    expect(screen.getByText(/exercice 2026 de Semisto ASBL est clôturé/)).toBeInTheDocument();
    const bloc = screen.getByTestId("regularisations");
    expect(within(bloc).getByText(/Écart du T2/)).toBeInTheDocument();
    expect(within(bloc).queryByRole("button", { name: /Retirer/ })).toBeNull();
    expect(within(bloc).queryByRole("button", { name: /Ajouter/ })).toBeNull();
  });

  it("avant le dépôt : l'aide pour Intervat, l'échéance à venir, et ce qui manque au fichier avec le lien vers la structure", async () => {
    stub({
      tva: {
        ...TVA,
        depot: { ...TVA.depot!, echeance_passee: false, intervat: { pret: false, manques: ["Le numéro d'entreprise de Semisto ASBL manque."], url: "" } },
      },
    });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    expect(screen.getByTestId("echeance")).toHaveTextContent("À déposer et à payer au plus tard le 25 octobre 2026.");
    expect(screen.getByTestId("aide-depot")).toHaveTextContent("charge-le sur Intervat");
    expect(screen.getByTestId("intervat-manques")).toHaveTextContent("Le numéro d'entreprise de Semisto ASBL manque.");
    expect(screen.getByRole("link", { name: "Compléter la structure" })).toHaveAttribute("href", "/administration/structures");
    expect(screen.queryByRole("link", { name: "Télécharger le fichier Intervat" })).toBeNull();
    // Les contrôles ouverts sont rappelés au moment de déposer.
    expect(screen.getByText("Des contrôles restent ouverts : à regarder avant de déposer.")).toBeInTheDocument();
  });

  it("un dépôt inscrit, payé, dont les pièces ont changé : l'écart par grille, la date de paiement et le retard", async () => {
    const declaration = {
      id: 3, filed_on: "2026-10-30", paid_on: "2026-10-31", balance_cents: 21_000, restitution_requested: false, notes: "Accusé 123", due_on: "2026-10-25",
      en_retard: true, a_payer: true, payee: true,
      ecarts: [{ code: "03", libelle: "Opérations à 21 %", depose: 100_000, calcule: 110_000 }],
    };
    stub({ tva: { ...TVA, depot: { ...TVA.depot!, declaration } } });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const depot = screen.getByTestId("depot");
    expect(depot).toHaveTextContent("Déposée le 30 octobre 2026, après l'échéance du 25 octobre 2026.");
    expect(depot).toHaveTextContent("Solde déposé : 210,00 € à payer · payée le 31 octobre 2026");
    expect(within(screen.getByTestId("ecarts")).getByText(/\[03\] Opérations à 21 % : 1[  ]000,00 € déposés, 1[  ]100,00 € aujourd'hui/)).toBeInTheDocument();
    // Pas de bouton de téléchargement « avant dépôt » : le fichier se retélécharge.
    expect(screen.getByRole("link", { name: "Retélécharger le fichier Intervat" })).toBeInTheDocument();
  });

  it("à payer : le verdict rappelle le compte du SPF Finances ; en franchise, ni grilles ni dépôt", async () => {
    stub({
      tva: {
        ...TVA,
        synthese: { ...TVA.synthese, solde: 21_000, sens: "a_payer", solde_libelle: "TVA due à l'État [71]", verdict: { texte: "TVA à payer pour T3 2026 : 210,00 €", compte: "Compte SPF Finances : BE00 0000 0000 0000" } },
      },
    });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const verdict = screen.getByTestId("verdict");
    expect(verdict).toHaveTextContent("TVA à payer pour T3 2026 : 210,00 €");
    expect(verdict).toHaveTextContent("Solde en faveur de l'État (grille 71)");
    expect(verdict).toHaveTextContent("Compte SPF Finances : BE00 0000 0000 0000");
    cleanup();
    vi.unstubAllGlobals();

    stub({ tva: { ...TVA, franchise: { titre: "Pépinière-école ASBL est en franchise de TVA.", aide: "Pas de déclaration périodique." }, grilles: null, depot: null } });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=2");
    await screen.findByTestId("franchise");
    expect(screen.getByTestId("franchise")).toHaveTextContent("Pas de déclaration périodique.");
    expect(screen.queryByTestId("grilles-sorties")).toBeNull();
    expect(screen.queryByTestId("verdict")).toBeNull();
    expect(screen.queryByTestId("depot")).toBeNull();
    expect(screen.queryByTestId("regularisations")).toBeNull();
    // La ventilation par taux reste.
    expect(screen.getByTestId("ventilation")).toBeInTheDocument();
  });

  it("les onglets et le filtre « À corriger » gardent l'adresse ; un onglet vide dit pourquoi ; les listes du trimestre sont à un lien", async () => {
    const vide = { ...TVA.pieces, onglet: "shop" as const, lignes: [], vide: "Aucune vente shop dans ce trimestre." };
    stub({ tva: { ...TVA, pieces: vide } });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1&onglet=shop");
    await screen.findByTestId("synthese");
    expect(screen.getByTestId("pieces-vide")).toHaveTextContent("Aucune vente shop dans ce trimestre.");
    const onglets = screen.getByRole("navigation", { name: "Sorte de pièces" });
    expect(within(onglets).getByRole("link", { name: /Dépenses/ })).toHaveAttribute("href", "/administration/vat?quarter=2026-T3&structure_id=1");
    expect(within(onglets).getByRole("link", { name: /Recettes/ })).toHaveAttribute("href", "/administration/vat?quarter=2026-T3&structure_id=1&onglet=recettes");
    expect(screen.getByRole("link", { name: "À corriger seulement" })).toHaveAttribute("href", "/administration/vat?quarter=2026-T3&structure_id=1&onglet=shop&a_corriger=1");
    const liste = screen.getByRole("navigation", { name: "Listes du trimestre" });
    expect(within(liste).getByRole("link", { name: "Dépenses du trimestre" })).toHaveAttribute("href", "/administration/expenses?quarter=2026-T3");
    expect(within(liste).getByRole("link", { name: "Listing clients annuel" })).toBeInTheDocument();
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administration/vat");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/my/administration/vat"))).toBe(false);
  });
});
