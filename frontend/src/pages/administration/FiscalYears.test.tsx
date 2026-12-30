import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { fiscalYearQuery, type FiscalYearRecord, type FiscalYearList } from "../../api/administrationFiscalYears";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants,
  },
});

const LIST: FiscalYearList = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: { id: 1, nom: "Semisto ASBL" }, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: true },
  barre: { accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" }, groupes: [], reglages: [] },
  structure: { id: 1, nom: "Semisto ASBL" },
  sous_titre: "Les comptes de Semisto ASBL, exercice par exercice : on contrôle, puis on clôture.",
  aide: "Les exercices suivent l'année civile. Un exercice clôturé garde les chiffres figés le jour de sa clôture.",
  admin: true,
  exercices: [
    { id: 8, libelle: "Exercice 2026", periode: "Du 1 janvier 2026 au 31 décembre 2026", annee: 2026, etat: { cle: "current", libelle: "En cours" }, recettes_cents: 0, depenses_cents: 0, resultat_cents: 0 },
    { id: 7, libelle: "Exercice 2025", periode: "Du 1 janvier 2025 au 31 décembre 2025", annee: 2025, etat: { cle: "to_close", libelle: "À clôturer" }, recettes_cents: 50000, depenses_cents: 10000, resultat_cents: 40000 },
  ],
};

const RECORD: FiscalYearRecord = {
  ...LIST.exercices[1]!,
  structure: { id: 1, nom: "Semisto ASBL" },
  cloture: null,
  base: "Hors TVA, pièces numérotées",
  chiffres: { recettes_cents: 50000, depenses_cents: 10000, resultat_cents: 40000, tresorerie_cents: 120000, tresorerie_au: "Tous comptes, au 31 décembre 2025" },
  controles: [
    { cle: "missing_documents_expenses", bloquant: false, niveau: "à vérifier", libelle: "Dépenses sans justificatif", aide: "Chaque pièce devrait porter sa facture.", nombre: 1,
      elements: [{ libelle: "Terreau", detail: "02/03/2025 · 121,00 €", url: "/app/administration/expenses?fiscal_year=2025&record=3&structure_id=1" }], plus: null },
  ],
  cloturable: true,
  categories: { recettes: [{ categorie: "Formations", cents: 50000 }], depenses: [] },
  tresorerie: { ouverture_au: "Au 01/01/2025", cloture_au: "Au 31/12/2025", comptes: [{ nom: "Compte courant", ouverture_cents: 0, entrees_cents: 130000, sorties_cents: -10000, cloture_cents: 120000 }] },
  dettes_titre: "Dettes et créances au 31 décembre 2025",
  dettes: { titre: "1 dette", aide: "Dépenses pas encore payées.", total_cents: 12100, elements: [{ id: 3, reference: "D-2025-001", libelle: "Terreau", tiers: "Jardinerie Exemple", total_cents: 12100, url: "/app/administration/expenses?fiscal_year=2025&record=3&structure_id=1" }], plus: null },
  creances: { titre: "Aucune créance", aide: "Recettes pas encore encaissées.", total_cents: 0, elements: [], plus: null },
  pieces: [{ libelle: "Dépenses", texte: "1 pièce" }, { libelle: "Recettes", texte: "aucune pièce" }],
  comptes_annuels: {
    aide: "Au modèle d'une petite ASBL.",
    colonnes: { exercice: "2025", precedent: null },
    etats: [{ cle: "expenses", libelle: "Dépenses", lignes: [{ libelle: "Marchandises", cents: 10000, precedent_cents: null }], total: { libelle: "Total des dépenses", cents: 10000, precedent_cents: null } }],
    rubriques_aide: "La rubrique d'une recette se choisit sur la recette.",
    patrimoine: [{ cle: "avoirs", libelle: "Avoirs au 31/12/2025", total_cents: 120000, lignes: [{ libelle: "Liquidités", cents: 120000 }] }],
    pdf: { libelle: "Télécharger le projet de comptes (PDF)", url: "/administratio/fiscal-years/7/accounts" },
  },
  annexe: {
    titre: "Annexe de l'exercice 2025",
    figee: false,
    montant_au: "Montant en euros au 31 décembre 2025",
    patrimoine: [{ cle: "avoirs", libelle: "Avoirs", postes: [{ cle: "machines", libelle: "Machines", calcule: false, cents: 0 }, { cle: "liquidites", libelle: "Liquidités", calcule: true, cents: 120000 }] }],
    textes: [{ cle: "informations", libelle: "Informations complémentaires", valeur: null, aide: null }],
  },
  approbation: {
    etape: "to_close", en_retard: false, texte: "À clôturer, puis à faire approuver par l'AG avant le 30 juin 2026.", decharge: null,
    aide: "L'assemblée générale approuve les comptes dans les six mois.", assemblee_id: null, decharge_accordee: false, depose_le: null,
    assemblees: [], nouvelle_assemblee: "/app/administration/assemblies?record=new",
  },
  gestes: { cloturer: true, rouvrir: false, annexe: true, approbation: false },
  confirmations: { cloturer: "Clôturer l'exercice 2025 de Semisto ASBL ? Ses pièces ne pourront plus être modifiées ni supprimées.", rouvrir: "Rouvrir l'exercice 2025 ? Ses pièces redeviendront modifiables." },
  journal: [],
};

const CLOSED: FiscalYearRecord = {
  ...RECORD,
  etat: { cle: "closed", libelle: "Clôturé" },
  cloture: { texte: "Clôturé le 03/12/2026 à 10:00 par Léa Martin.", effet: "Les pièces ne se modifient plus.", sceau: "Sceau du journal des pièces : ligne n° 4" },
  controles: null,
  cloturable: false,
  annexe: { ...RECORD.annexe, figee: true },
  approbation: { ...RECORD.approbation, etape: "to_approve", texte: "Comptes clôturés : à faire approuver par l'AG avant le 30 juin 2026.",
    assemblees: [{ cle: "5", libelle: "AG ordinaire 2026" }] },
  gestes: { cloturer: false, rouvrir: true, annexe: false, approbation: true },
};

type Call = { url: string; method: string; body?: string };

function stub({ grants = ["administratio"], fiche: record = RECORD, geste: action }: { grants?: string[]; fiche?: FiscalYearRecord; geste?: (url: string, body: string) => Promise<Response> } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET") {
        if (action) return action(url, init.body as string);
        return ok({});
      }
      if (/\/my\/administration\/fiscal-years\/\d+/.test(url)) return ok({ exercice: record });
      if (url.includes("/my/administration/fiscal-years")) return ok({ administratif_exercices: LIST });
      return ok({});
    }),
  );
  return calls;
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const refusal = (code: string, message: string) => Promise.resolve(new Response(JSON.stringify({ error: { code, messages: [message] } }), { status: 422 }));
const answer = (fiscalYear: FiscalYearRecord, message: string) => Promise.resolve(new Response(JSON.stringify({ exercice: fiscalYear, message }), { status: 200 }));

describe("Administratif, exercices", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la requête garde la structure et l'exercice", () => {
    expect(fiscalYearQuery(new URLSearchParams("structure_id=2&fiscal_year=2025&record=7"))).toBe("/my/administration/fiscal-years?structure_id=2&fiscal_year=2025");
  });

  it("la liste, puis la fiche dans le tiroir : chiffres, contrôles, comptes annuels et leur PDF", async () => {
    stub();
    const router = renderPage("/administration/fiscal-years");
    const table = await screen.findByTestId("tableau");
    expect(within(table).getByText("À clôturer")).toBeInTheDocument();
    // Le sous-titre et la note de la liste v1.
    expect(screen.getByText(/exercice par exercice : on contrôle, puis on clôture/)).toBeInTheDocument();
    expect(screen.getByTestId("aide-exercices")).toHaveTextContent("Les exercices suivent l'année civile");
    fireEvent.click(within(table).getByRole("link", { name: "Exercice 2025" }));
    await waitFor(() => expect(router.state.location.search).toBe("?record=7"));
    const record = await screen.findByTestId("fiche-exercice");
    expect(within(record).getByRole("heading", { level: 2, name: "Exercice 2025" })).toBeInTheDocument();
    expect(within(record).getByText("Dépenses sans justificatif")).toBeInTheDocument();
    expect(within(within(record).getByTestId("controles")).getByRole("link", { name: "Terreau" })).toHaveAttribute("href", "/administration/expenses?fiscal_year=2025&record=3&structure_id=1");
    expect(within(record).getByTestId("dettes")).toHaveTextContent("Jardinerie Exemple");
    const pdf = within(record).getByRole("link", { name: /Télécharger le projet de comptes/ });
    expect(pdf).toHaveAttribute("href", "/administratio/fiscal-years/7/accounts");
    expect(pdf).toHaveAttribute("target", "_blank");
  });

  it("clôturer : bloqué par un contrôle, le bouton le dit et n'envoie rien", async () => {
    const calls = stub({ fiche: { ...RECORD, cloturable: false } });
    renderPage("/administration/fiscal-years?record=7");
    const record = await screen.findByTestId("fiche-exercice");
    const button = within(record).getByRole("button", { name: "Clôturer l'exercice 2025" });
    expect(button).toHaveAttribute("aria-disabled", "true");
    expect(button).toHaveAccessibleDescription("Règle d'abord les contrôles bloquants ci-dessus.");
    fireEvent.click(button);
    expect(within(record).queryByRole("button", { name: "Oui, clôturer" })).not.toBeInTheDocument();
    expect(calls.some((a) => a.method === "POST")).toBe(false);
  });

  it("clôturer : une confirmation, Annuler rend le focus, puis la clôture annoncée et le focus au titre", async () => {
    const calls = stub({ geste: () => answer(CLOSED, "Exercice 2025 clôturé : ses pièces sont figées.") });
    renderPage("/administration/fiscal-years?record=7");
    const record = await screen.findByTestId("fiche-exercice");
    fireEvent.click(within(record).getByRole("button", { name: "Clôturer l'exercice 2025" }));
    const yes = within(record).getByRole("button", { name: "Oui, clôturer" });
    await waitFor(() => expect(yes).toHaveFocus());
    expect(yes).toHaveAccessibleDescription(RECORD.confirmations.cloturer);
    fireEvent.click(within(record).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(within(record).getByRole("button", { name: "Clôturer l'exercice 2025" })).toHaveFocus());
    expect(calls.some((a) => a.method === "POST")).toBe(false);

    fireEvent.click(within(record).getByRole("button", { name: "Clôturer l'exercice 2025" }));
    fireEvent.click(within(record).getByRole("button", { name: "Oui, clôturer" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Exercice 2025 clôturé"));
    expect(calls.find((a) => a.method === "POST")!.url).toBe("/api/v1/my/administration/fiscal-years/7/close");
    expect(await within(record).findByTestId("cloture")).toHaveTextContent("Clôturé le 03/12/2026");
    await waitFor(() => expect(within(record).getByRole("heading", { level: 2, name: "Exercice 2025" })).toHaveFocus());
  });

  it("clôturer : un refus du serveur se lit dans la confirmation et prend le focus", async () => {
    stub({ geste: () => refusal("fiscal_year_not_closable", "L'exercice ne peut pas encore être clôturé : des contrôles bloquants restent ouverts.") });
    renderPage("/administration/fiscal-years?record=7");
    const record = await screen.findByTestId("fiche-exercice");
    fireEvent.click(within(record).getByRole("button", { name: "Clôturer l'exercice 2025" }));
    fireEvent.click(within(record).getByRole("button", { name: "Oui, clôturer" }));
    const alert = await within(record).findByRole("alert");
    expect(alert).toHaveTextContent("des contrôles bloquants restent ouverts");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("rouvrir : le motif est exigé, puis il part avec la confirmation", async () => {
    const calls = stub({ fiche: CLOSED, geste: () => answer({ ...RECORD }, "Exercice 2025 rouvert. La réouverture est au journal.") });
    renderPage("/administration/fiscal-years?record=7");
    const record = await screen.findByTestId("fiche-exercice");
    expect(within(record).queryByRole("button", { name: /Clôturer/ })).not.toBeInTheDocument();
    fireEvent.click(within(record).getByRole("button", { name: "Rouvrir l'exercice" }));
    const reason = within(record).getByLabelText("Motif de la réouverture");
    await waitFor(() => expect(reason).toHaveFocus());
    fireEvent.click(within(record).getByRole("button", { name: "Oui, rouvrir" }));
    expect(await within(record).findByRole("alert")).toHaveTextContent("Indique le motif");
    expect(calls.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(reason, { target: { value: "Facture oubliée" } });
    fireEvent.click(within(record).getByRole("button", { name: "Oui, rouvrir" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Exercice 2025 rouvert."));
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.url).toBe("/api/v1/my/administration/fiscal-years/7/reopen");
    expect(JSON.parse(post.body!)).toEqual({ motif: "Facture oubliée" });
    await waitFor(() => expect(within(record).getByRole("heading", { level: 2, name: "Exercice 2025" })).toHaveFocus());
  });

  it("l'annexe : se complète dans le tiroir, puis le focus revient au titre de la fiche", async () => {
    const calls = stub({ geste: () => answer(RECORD, "Annexe enregistrée.") });
    const router = renderPage("/administration/fiscal-years?record=7");
    const record = await screen.findByTestId("fiche-exercice");
    fireEvent.click(within(record).getByRole("link", { name: "Compléter l'annexe" }));
    const annex = await screen.findByTestId("annexe");
    expect(router.state.location.search).toBe("?record=7&mode=annex");
    expect(within(annex).getByText("Calculé depuis les comptes")).toBeInTheDocument();
    fireEvent.change(within(annex).getByLabelText("Machines"), { target: { value: "1.234,50" } });
    fireEvent.change(within(annex).getByLabelText("Informations complémentaires"), { target: { value: "Un bail de dix ans." } });
    fireEvent.click(within(annex).getByRole("button", { name: "Enregistrer l'annexe" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Annexe enregistrée."));
    const patch = calls.find((a) => a.method === "PATCH")!;
    expect(patch.url).toBe("/api/v1/my/administration/fiscal-years/7/annex");
    expect(JSON.parse(patch.body!)).toEqual({ annexe: { informations: "Un bail de dix ans.", patrimoine: { machines: "1.234,50" } } });
    await waitFor(() => expect(router.state.location.search).toBe("?record=7"));
    await waitFocus("heading", { level: 2, name: "Exercice 2025" });
  });

  it("l'approbation : l'AG se cherche, le refus se lit, l'enregistrement s'annonce", async () => {
    let n = 0;
    const calls = stub({
      fiche: CLOSED,
      geste: () => (++n === 1 ? refusal("invalid", "Déposés au greffe le ne peut pas précéder l'AG qui a approuvé les comptes") : answer(CLOSED, "Approbation des comptes enregistrée.")),
    });
    renderPage("/administration/fiscal-years?record=7");
    const record = await screen.findByTestId("fiche-exercice");
    const approval = within(record).getByTestId("approbation");
    const choice = within(approval).getByRole("combobox", { name: "Approuvés par l'AG du" });
    fireEvent.change(choice, { target: { value: "ordinaire" } });
    fireEvent.click(await within(approval).findByRole("option", { name: "AG ordinaire 2026" }));
    fireEvent.change(within(approval).getByLabelText("Déposés au greffe le"), { target: { value: "2026-06-01" } });
    fireEvent.click(within(approval).getByLabelText("Décharge accordée aux administrateurs"));
    fireEvent.click(within(approval).getByRole("button", { name: "Enregistrer" }));
    const alert = await within(approval).findByRole("alert");
    expect(alert).toHaveTextContent("ne peut pas précéder");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(JSON.parse(calls.find((a) => a.method === "PATCH")!.body!)).toEqual({ approbation: { assemblee_id: "5", decharge_accordee: true, depose_le: "2026-06-01" } });

    fireEvent.click(within(approval).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Approbation des comptes enregistrée."));
  });

  it("sans être admin : la fiche se lit, aucun geste", async () => {
    stub({ fiche: { ...RECORD, gestes: { cloturer: false, rouvrir: false, annexe: false, approbation: false } } });
    renderPage("/administration/fiscal-years?record=7");
    const record = await screen.findByTestId("fiche-exercice");
    expect(within(record).getByText("Seul un admin du hub clôture ou rouvre un exercice.")).toBeInTheDocument();
    expect(within(record).queryByRole("button", { name: /Clôturer|Rouvrir|Enregistrer/ })).not.toBeInTheDocument();
    expect(within(record).queryByRole("link", { name: "Compléter l'annexe" })).not.toBeInTheDocument();
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const calls = stub({ grants: [] });
    renderPage("/administration/fiscal-years");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/my/administration/fiscal-years"))).toBe(false);
  });
});
