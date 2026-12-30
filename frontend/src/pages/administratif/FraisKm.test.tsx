import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { type FicheNoteKm, type LigneNoteKm, type ListeFraisKm } from "../../api/administratifFraisKm";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants,
  },
});

const LIBELLES: Record<string, string> = {
  reference: "Référence", requester: "Demandeur", period: "Période", journey: "Trajet / motif", kilometers: "Kilomètres", rate: "Tarif par km",
  amount: "Montant", status: "Statut", expense: "Pièce comptable", created: "Créée le",
};

const STATUT = {
  submitted: { cle: "submitted", libelle: "À valider" },
  approved: { cle: "approved", libelle: "Approuvée" },
};

const ligne = (id: number, extra: Partial<LigneNoteKm> = {}): LigneNoteKm => ({
  id, reference: `KM-${id}`, requester: "Tom Exemple", period: "01-03/2026", journey: "Ciney vers Namur", kilometers: 95.5, rate_cents: 42,
  amount_cents: 4_011, status: STATUT.submitted, expense: null, created: "2026-03-31", amount_locked: false,
  edit_fields: ["period", "journey", "kilometers"], ...extra,
});

const LISTE: ListeFraisKm = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: true },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" },
    groupes: [{ cle: "pieces", libelle: "Pièces", entrees: [{ cle: "mileage_claims", libelle: "Frais km", url: "/app/administration/mileage?fiscal_year=2026", badge: 1 }] }],
    reglages: [],
  },
  filtres: { status: null },
  onglets: [
    { cle: null, libelle: "Toutes", nombre: 2 },
    { cle: "submitted", libelle: "À valider", nombre: 1 },
    { cle: "approved", libelle: "Approuvée", nombre: 1 },
    { cle: "paid", libelle: "Payée", nombre: 0 },
    { cle: "rejected", libelle: "Refusée", nombre: 0 },
  ],
  colonnes: {
    table: "mileage_claims",
    ordre: ["reference", "requester", "period", "journey", "kilometers", "rate", "amount", "status", "expense", "created"],
    masquees: ["journey", "rate", "expense", "created"],
    requises: ["reference"],
    defaut: true,
    libelles: LIBELLES,
  },
  lignes: [ligne(1), ligne(2, { status: STATUT.approved, kilometers: 120, amount_cents: 5_040, edit_fields: ["period", "journey", "kilometers"] })],
  total: 2,
  plafond: 5000,
  tronque: false,
  totaux: { amount: 9_051, kilometers: 215.5 },
  admin: true,
  aucune: false,
  avis: "Le remboursement des kilomètres suit le circuit habituel.",
};

const fiche = (extra: Partial<FicheNoteKm> = {}): FicheNoteKm => ({
  id: 1, reference: "KM-1", requester: "Tom Exemple", requester_display_name: "Tom Exemple", period: "01-03/2026", journey: "Ciney vers Namur\nNamur vers Ciney",
  kilometers: 95.5, rate_cents: 42, amount_cents: 4_011, status: "submitted", decision_reason: null, decided_at: null, decided_by_name: null,
  decided_by_system: false, paid_on: null, amount_locked: false, expense: null,
  journal: [{ id: 7, action: "updated", libelle: "Modifiée", quand: "2026-11-21T10:15:00Z", qui: "Léa Martin", source: "Écran", changements: [{ champ: "Kilomètres", avant: "100", apres: "95,5" }], motif: null, documents: [] }],
  can: { edit: true, decide: true, pay: false, delete: true, edit_fields: ["period", "kilometers"] }, ...extra,
});

type Appel = { url: string; method: string; body?: string };

function stub({ grants = ["administratio"], liste = LISTE, note = fiche(), refus }: { grants?: string[]; liste?: ListeFraisKm; note?: FicheNoteKm; refus?: { code: string; messages?: string[] } } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, body: init?.body as string | undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/administration/columns/")) return ok({ colonnes: liste.colonnes });
      if (url.includes("/administratio/mileage_claims/") && method === "DELETE" && !refus) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.includes("/administratio/mileage_claims/") && method !== "GET") return refus ? ok({ error: refus }, 422) : ok({ mileage_claim: note });
      if (/\/administratio\/mileage_claims\/\d+/.test(url)) return ok({ mileage_claim: note });
      if (url.includes("/my/administration/mileage")) return ok({ administratif_frais_km: liste });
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

const entetes = () => within(screen.getByTestId("tableau")).getAllByRole("columnheader").map((h) => h.textContent);
const ecritures = (appels: Appel[]) => appels.filter((a) => a.method !== "GET");

describe("Administratif, Frais kilométriques", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le tableau : onglets, colonnes choisies, totaux en pied, l'avis de la v1", async () => {
    stub();
    const router = renderPage("/administration/mileage");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("heading", { level: 1, name: "Frais kilométriques" })).toBeInTheDocument();
    expect(screen.getByText(/circuit habituel/)).toBeInTheDocument();
    expect(entetes()).toEqual(["Référence", "Demandeur", "Période", "Kilomètres", "Montant", "Statut"]);
    const [premiere] = screen.getAllByTestId("rangee");
    expect(within(premiere!).getByRole("link", { name: "KM-1" })).toHaveAttribute("href", "/administration/mileage?record=1");
    expect(within(premiere!).getByText("95,5 km")).toBeInTheDocument();
    const pied = screen.getByTestId("pied");
    expect(pied).toHaveTextContent("Total · 2 notes");
    expect(pied).toHaveTextContent("215,5 km");
    expect(pied.textContent).toMatch(/90,51\s?€/);
    fireEvent.click(within(screen.getByRole("navigation", { name: "Statut des notes" })).getByRole("link", { name: "À valider 1" }));
    await waitFor(() => expect(router.state.location.search).toBe("?status=submitted"));
  });

  it("une note décidée ne se corrige pas sur place : la cellule figée dit pourquoi au survol", async () => {
    stub({ liste: { ...LISTE, lignes: [ligne(1, { edit_fields: [] }), ligne(2, { edit_fields: ["period"] })] } });
    renderPage("/administration/mileage");
    await screen.findByTestId("tableau");
    const [decidee, liee] = screen.getAllByTestId("rangee");
    expect(within(decidee!).queryByRole("button", { name: /modifier/i })).toBeNull();
    expect(within(decidee!).getAllByTitle("Note déjà décidée : seul un admin la corrige").length).toBeGreaterThan(0);
    expect(within(liee!).getByTitle(/liée à une dépense/)).toBeInTheDocument();
  });

  it("une cellule se corrige sur place, par le geste de la v1, et c'est annoncé", async () => {
    const appels = stub();
    renderPage("/administration/mileage");
    await screen.findByTestId("tableau");
    fireEvent.click(within(screen.getAllByTestId("rangee")[0]!).getByRole("button", { name: /modifier kilomètres/ }));
    const panneau = screen.getByRole("group", { name: "Modifier kilomètres" });
    fireEvent.change(within(panneau).getByRole("textbox"), { target: { value: "96,5" } });
    fireEvent.submit(panneau);
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(ecritures(appels)[0]!.url).toContain("/administratio/mileage_claims/1/field");
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({ field: "kilometers", value: "96,5" });
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Modification enregistrée (kilomètres) pour KM-1."));
  });

  it("une cellule refusée par le serveur garde le panneau ouvert et dit pourquoi", async () => {
    stub({ refus: { code: "invalid", messages: ["Kilomètres ne se lisent pas (par exemple 95,5 : une décimale au plus)."] } });
    renderPage("/administration/mileage");
    await screen.findByTestId("tableau");
    fireEvent.click(within(screen.getAllByTestId("rangee")[0]!).getByRole("button", { name: /modifier kilomètres/ }));
    const panneau = screen.getByRole("group", { name: "Modifier kilomètres" });
    fireEvent.change(within(panneau).getByRole("textbox"), { target: { value: "1.234" } });
    fireEvent.submit(panneau);
    expect(await within(panneau).findByText(/une décimale au plus/)).toBeInTheDocument();
  });

  it("le tiroir : la note, le calcul ; un admin approuve, et la liste se relit", async () => {
    const appels = stub();
    renderPage("/administration/mileage?record=1");
    const f = await screen.findByTestId("fiche-note-km");
    expect(screen.getByRole("dialog", { name: "KM-1" })).toBeInTheDocument();
    expect(within(f).getByText(/95,5 km × 0,42\s?€ par km/)).toBeInTheDocument();
    expect(within(f).getByText(/Namur vers Ciney/)).toBeInTheDocument();
    // Le journal de la note (v1 `_piece_journal`) : le geste, son auteur, ce qui a changé.
    expect(within(within(f).getByTestId("journal")).getByText("Modifiée")).toBeInTheDocument();
    const avant = appels.filter((a) => a.url.includes("/my/administration/mileage")).length;
    fireEvent.click(within(f).getByRole("button", { name: "Approuver" }));
    await waitFor(() => expect(ecritures(appels).map((a) => a.url)).toEqual(["/api/v1/administratio/mileage_claims/1/approve"]));
    expect(await within(f).findByText("Note approuvée.")).toBeInTheDocument();
    expect(appels.filter((a) => a.url.includes("/my/administration/mileage")).length).toBeGreaterThan(avant);
  });

  it("refuser avec un motif ; payer avec une date", async () => {
    const appels = stub();
    renderPage("/administration/mileage?record=1");
    let f = await screen.findByTestId("fiche-note-km");
    fireEvent.click(within(f).getByRole("button", { name: "Refuser" }));
    const refus = within(f).getByRole("form", { name: "Refuser la note" });
    fireEvent.change(within(refus).getByRole("textbox", { name: /Motif/ }), { target: { value: "Trajet en double" } });
    fireEvent.click(within(refus).getByRole("button", { name: "Refuser la note" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({ decision_reason: "Trajet en double" });

    cleanup();
    vi.unstubAllGlobals();
    const appels2 = stub({ note: fiche({ status: "approved", can: { edit: true, decide: false, pay: true, delete: false, edit_fields: [] } }) });
    renderPage("/administration/mileage?record=1");
    f = await screen.findByTestId("fiche-note-km");
    expect(within(f).queryByRole("button", { name: "Approuver" })).toBeNull();
    fireEvent.click(within(f).getByRole("button", { name: "Marquer payée" }));
    const paiement = within(f).getByRole("form", { name: "Marquer la note payée" });
    fireEvent.change(within(paiement).getByLabelText("Date du paiement"), { target: { value: "2026-11-30" } });
    fireEvent.click(within(paiement).getByRole("button", { name: "Confirmer le paiement" }));
    await waitFor(() => expect(ecritures(appels2)).toHaveLength(1));
    expect(ecritures(appels2)[0]!.url).toContain("/mark_paid");
    expect(JSON.parse(ecritures(appels2)[0]!.body!)).toEqual({ paid_on: "2026-11-30" });
  });

  it("supprimer : l'auteur retire sa note à valider ; le focus va à la rangée voisine, et c'est annoncé", async () => {
    const appels = stub();
    renderPage("/administration/mileage?record=1");
    const f = await screen.findByTestId("fiche-note-km");
    fireEvent.click(within(f).getByRole("button", { name: "Supprimer" }));
    const form = within(f).getByRole("form", { name: "Retirer la note" });
    expect(within(form).queryByRole("textbox")).toBeNull();
    fireEvent.click(within(form).getByRole("button", { name: "Retirer la note" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(ecritures(appels)[0]).toMatchObject({ url: "/api/v1/administratio/mileage_claims/1", method: "DELETE" });
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({});
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    expect(screen.getByTestId("annonce")).toHaveTextContent("Note KM-1 supprimée.");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "KM-2" })));
  });

  it("supprimer une note décidée : un admin donne un motif, exigé avant l'envoi", async () => {
    const appels = stub({ note: fiche({ status: "approved", can: { edit: true, decide: false, pay: true, delete: true, edit_fields: [] } }) });
    renderPage("/administration/mileage?record=1");
    const f = await screen.findByTestId("fiche-note-km");
    fireEvent.click(within(f).getByRole("button", { name: "Supprimer" }));
    const form = within(f).getByRole("form", { name: "Supprimer la note" });
    const motif = within(form).getByRole("textbox", { name: /Motif de la suppression/ });
    fireEvent.click(within(form).getByRole("button", { name: "Supprimer définitivement" }));
    expect(motif).toHaveAttribute("aria-invalid", "true");
    expect(document.activeElement).toBe(motif);
    expect(ecritures(appels)).toHaveLength(0);
    fireEvent.change(motif, { target: { value: "Saisie en double" } });
    fireEvent.click(within(form).getByRole("button", { name: "Supprimer définitivement" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({ reason: "Saisie en double" });
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
  });

  it("supprimer refusé par le serveur : le tiroir reste ouvert et dit pourquoi", async () => {
    stub({ note: fiche({ status: "approved", can: { edit: false, decide: false, pay: false, delete: true, edit_fields: [] } }), refus: { code: "undeletable", messages: ["Une note liée à une dépense ne se supprime pas."] } });
    renderPage("/administration/mileage?record=1");
    const f = await screen.findByTestId("fiche-note-km");
    fireEvent.click(within(f).getByRole("button", { name: "Supprimer" }));
    const form = within(f).getByRole("form", { name: "Supprimer la note" });
    fireEvent.change(within(form).getByRole("textbox"), { target: { value: "Erreur" } });
    fireEvent.click(within(form).getByRole("button", { name: "Supprimer définitivement" }));
    expect(await within(f).findByRole("alert")).toHaveTextContent("Une note liée à une dépense ne se supprime pas.");
    expect(screen.getByRole("dialog")).toBeInTheDocument();
  });

  it("les anciennes pages « Modifier » et « Marquer payée » ouvrent le tiroir sur le geste, quand la personne peut le faire", async () => {
    stub();
    renderPage("/administration/mileage?record=1&intent=corriger");
    let f = await screen.findByTestId("fiche-note-km");
    expect(within(f).getByRole("form", { name: "Corriger la note" })).toBeInTheDocument();

    cleanup();
    vi.unstubAllGlobals();
    stub({ note: fiche({ status: "approved", can: { edit: false, decide: false, pay: true, delete: false, edit_fields: [] } }) });
    renderPage("/administration/mileage?record=1&intent=payer");
    f = await screen.findByTestId("fiche-note-km");
    expect(within(f).getByRole("form", { name: "Marquer la note payée" })).toBeInTheDocument();

    // Sans le droit de payer, le geste du lien n'ouvre rien : la note s'ouvre seule.
    cleanup();
    vi.unstubAllGlobals();
    stub({ note: fiche({ can: { edit: false, decide: false, pay: false, delete: false, edit_fields: [] } }) });
    renderPage("/administration/mileage?record=1&intent=payer");
    f = await screen.findByTestId("fiche-note-km");
    expect(within(f).queryByRole("form")).toBeNull();
  });

  it("le geste du lien est retiré de l'adresse une fois pris : recharger ne rouvre pas le formulaire", async () => {
    stub();
    const router = renderPage("/administration/mileage?record=1&intent=corriger");
    const f = await screen.findByTestId("fiche-note-km");
    expect(within(f).getByRole("form", { name: "Corriger la note" })).toBeInTheDocument();
    await waitFor(() => expect(router.state.location.search).toBe("?record=1"));
    // Le formulaire reste ouvert (l'état est pris), mais l'adresse ne porte plus le geste.
    expect(within(screen.getByTestId("fiche-note-km")).getByRole("form", { name: "Corriger la note" })).toBeInTheDocument();
    // Remplacée, pas ajoutée : « Retour » ne ramène pas au lien du geste.
    expect(router.state.historyAction).toBe("REPLACE");
  });

  it("un membre sans décision : ni Approuver ni Refuser ni Payer", async () => {
    stub({ note: fiche({ can: { edit: false, decide: false, pay: false, delete: false, edit_fields: [] } }) });
    renderPage("/administration/mileage?record=1");
    const f = await screen.findByTestId("fiche-note-km");
    for (const nom of ["Approuver", "Refuser", "Marquer payée", "Corriger"]) expect(within(f).queryByRole("button", { name: nom })).toBeNull();
  });

  it("corriger : une saisie illisible est signalée avant l'envoi ; seuls les champs changés partent", async () => {
    const appels = stub();
    renderPage("/administration/mileage?record=1");
    const f = await screen.findByTestId("fiche-note-km");
    fireEvent.click(within(f).getByRole("button", { name: "Corriger" }));
    const form = within(f).getByRole("form", { name: "Corriger la note" });
    const kms = within(form).getByRole("textbox", { name: /Kilomètres/ });
    fireEvent.change(kms, { target: { value: "1.234" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    expect(kms).toHaveAttribute("aria-invalid", "true");
    expect(within(form).getByText(/une décimale au plus/)).toBeInTheDocument();
    expect(document.activeElement).toBe(kms);
    expect(ecritures(appels)).toHaveLength(0);

    fireEvent.change(kms, { target: { value: "1 234,5" } });
    fireEvent.change(within(form).getByRole("textbox", { name: /Tarif/ }), { target: { value: "0,4246" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    expect(within(form).getByText(/deux décimales au plus/)).toBeInTheDocument();
    fireEvent.change(within(form).getByRole("textbox", { name: /Tarif/ }), { target: { value: "0,43" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({ kilometers: "1 234,5", rate_euros: "0,43" });
  });

  it("corriger : une note liée à sa dépense garde ses kilomètres et son tarif", async () => {
    stub({ note: fiche({ amount_locked: true, expense: { id: 7, name: "Remboursement KM-1", total_incl_vat_cents: 4_011, status: "ready_for_payment" } }) });
    renderPage("/administration/mileage?record=1");
    const f = await screen.findByTestId("fiche-note-km");
    expect(within(f).getByRole("link", { name: "Remboursement KM-1" })).toHaveAttribute("href", "/administration/expenses?record=7");
    fireEvent.click(within(f).getByRole("button", { name: "Corriger" }));
    const form = within(f).getByRole("form", { name: "Corriger la note" });
    expect(within(form).queryByRole("textbox", { name: /Kilomètres/ })).toBeNull();
    expect(within(form).queryByRole("textbox", { name: /Tarif/ })).toBeNull();
  });

  it("le paiement dans un exercice clôturé : le refus est dit en clair", async () => {
    stub({ note: fiche({ status: "approved", can: { edit: true, decide: false, pay: true, delete: false, edit_fields: [] } }), refus: { code: "fiscal_year_closed" } });
    renderPage("/administration/mileage?record=1");
    const f = await screen.findByTestId("fiche-note-km");
    fireEvent.click(within(f).getByRole("button", { name: "Marquer payée" }));
    fireEvent.click(within(f).getByRole("button", { name: "Confirmer le paiement" }));
    const alerte = await within(f).findByRole("alert");
    expect(alerte).toHaveTextContent("Cet exercice est clôturé");
    await waitFor(() => expect(document.activeElement).toBe(alerte));
    const date = within(f).getByLabelText("Date du paiement");
    expect(date).toHaveAttribute("aria-invalid", "true");
    expect(date).toHaveAttribute("aria-describedby", alerte.id);
  });

  it("le focus ne tombe jamais sur la page : Annuler le rend au bouton du geste, un geste abouti au titre ou au bouton", async () => {
    stub();
    renderPage("/administration/mileage?record=1");
    const f = await screen.findByTestId("fiche-note-km");
    const refuser = within(f).getByRole("button", { name: "Refuser" });
    fireEvent.click(refuser);
    fireEvent.click(within(f).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(refuser));
    fireEvent.click(refuser);
    fireEvent.click(within(within(f).getByRole("form", { name: "Refuser la note" })).getByRole("button", { name: "Refuser la note" }));
    await within(f).findByText("Note refusée.");
    await waitFor(() => expect(document.activeElement).toBe(refuser));
    // Une confirmation sans champ : le focus va à son bouton.
    fireEvent.click(within(f).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(document.activeElement).toBe(within(f).getByRole("button", { name: "Retirer la note" })));
    expect(within(f).getByRole("button", { name: "Approuver" })).not.toHaveAttribute("disabled");
    expect(within(f).getByRole("heading", { level: 2, name: "KM-1" })).toHaveAttribute("tabindex", "-1");
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administration/mileage");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(appels.some((a) => a.url.includes("/my/administration"))).toBe(false);
  });
});
