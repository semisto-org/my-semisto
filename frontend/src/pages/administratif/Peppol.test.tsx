import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { requetePeppol, type FichePeppol, type LigneATraiter, type LigneTraitee, type ListePeppol } from "../../api/administratifPeppol";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { attendreFocus } from "../../test/attentes";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const colonnes = (table: string, ordre: string[], requises: string[]) => ({
  table, ordre, masquees: [], requises, defaut: true, libelles: Object.fromEntries(ordre.map((c) => [c, c === "ttc" ? "TTC" : c])),
});

const ligne = (id: number, fournisseur: string, extra: Partial<LigneATraiter> = {}): LigneATraiter => ({
  id, date: "2026-09-24", fournisseur, tva: null, numero: `F-00${id}`, objet: null, ttc_cents: 1399, note_de_credit: false,
  paiement: { payee: true, libelle: "Payée le 25/09/2026" }, pdf: true, ...extra,
});

const LISTE: ListePeppol = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }, { id: 2, nom: "Pépinière-école ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: true },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administratif" },
    groupes: [{ cle: "pieces", libelle: "Pièces", entrees: [{ cle: "peppol_invoices", libelle: "Factures Peppol", url: "/app/administratif/peppol?exercice=2026", badge: 2 }] }],
    reglages: [],
  },
  vue: "a_traiter",
  compteurs: { a_traiter: 2, traitees: 1 },
  colonnes: colonnes("peppol_a_traiter", ["date", "fournisseur", "numero", "paiement", "ttc"], ["fournisseur"]),
  lignes: [ligne(1, "Pépinière Exemple SRL"), ligne(2, "Outils Exemple SA", { ttc_cents: 6050, note_de_credit: true })],
  total: 2, plafond: 2000, tronque: false, totaux: { ttc_cents: 7449 }, liens: { v1: "/administratio/peppol-invoices" },
};

const TRAITEE: LigneTraitee = {
  id: 3, date: "2026-08-02", nom: "Énergie Exemple, facture 7", fournisseur: "Énergie Exemple", numero: "7",
  statut: { cle: "ignored", libelle: "Écartée" }, par: "Léa Martin", traitee_le: "2026-08-10", ttc_cents: 2500, note_de_credit: false,
  depense: null, remettre: true,
};

const proposition = (id: number, nom: string, extra: Record<string, unknown> = {}) => ({
  id, nom, date: "2026-09-25", ecart: "1 jour après la facture", fournisseur: "Pépinière Exemple SRL", reference: null,
  statut: { cle: "paid", libelle: "Payée" }, ttc_cents: 1399, ecart_cents: 0, justifiee: false,
  url: `/app/administratif/depenses?exercice=2026&piece=${id}`, verrou: null,
  niveau: { cle: "sur" as const, libelle: "sûr" }, raisons: ["montant exact", "même fournisseur"], alertes: [], meilleure: true, ...extra,
});

const FICHE: FichePeppol = {
  id: 1, nom: "Pépinière Exemple SRL, facture F-001", statut: { cle: "pending", libelle: "À traiter" }, date: "2026-09-24", numero: "F-001",
  objet: "Plants de haie", communication: null,
  fournisseur: { nom: "Pépinière Exemple SRL", tva: "BE0712345678", email: "factures@exemple.org", pays: "BE" },
  ht_cents: 1156, tva_cents: 243, ttc_cents: 1399, groupes_tva: [{ taux: "21 %", ht_cents: 1156, tva_cents: 243 }],
  note_de_credit: false, recue: "Reçue par Peppol (Recommand)", paiement: { payee: true, libelle: "Payée le 25/09/2026" },
  pdf: { nom: "F-001.pdf", url: "/rails/active_storage/blobs/x/F-001.pdf" },
  traitement: null, gestes: { creer: true, rattacher: true, ecarter: true, remettre: false },
  verrou_creation: null,
  propositions: [proposition(40, "Plants Pépinière Exemple, septembre")],
  recherche: { q: null, resultats: [] },
};

type Appel = { url: string; method: string; body?: string };

function stub({
  grants = ["administratio"],
  liste = LISTE,
  fiche = FICHE,
  geste,
}: { grants?: string[]; liste?: ListePeppol; fiche?: FichePeppol; geste?: (url: string) => Promise<Response> } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      appels.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method === "POST") {
        if (geste) return geste(url);
        if (url.endsWith("/relever")) return ok({ releve: { recuperees: 1, erreurs: 0, message: "1 nouvelle facture reçue.", a_traiter: 3 } });
        if (url.endsWith("/ecarter")) return ok({ facture: { ...fiche, statut: { cle: "ignored", libelle: "Écartée" } }, message: "Facture écartée. Tu la retrouves dans « Traitées »." });
        if (url.endsWith("/rattacher"))
          return ok({ facture: { ...fiche, statut: { cle: "attached", libelle: "Rattachée" } }, depense: { id: 40, nom: "x", url: "/app/administratif/depenses?piece=40" }, message: "Facture rattachée à « Plants Pépinière Exemple, septembre »." });
        if (url.endsWith("/creer"))
          return ok({ facture: { ...fiche, statut: { cle: "converted", libelle: "Dépense créée" } }, depense: { id: 77, nom: "x", url: "/app/administratif/depenses?exercice=2026&piece=77" }, message: "Dépense créée depuis la facture. Complète le pôle et la catégorie." }, 201);
        return ok({});
      }
      if (/\/my\/administratif\/peppol\/\d+/.test(url)) {
        const q = new URL(url, "http://x").searchParams.get("q");
        return ok({ facture: q ? { ...fiche, recherche: { q, resultats: [{ ...proposition(41, "Téléphonie du trimestre"), niveau: undefined }] } } : fiche });
      }
      if (url.includes("/my/administratif/peppol")) return ok({ administratif_peppol: liste });
      if (url.includes("/my/administratif/depenses")) return ok({});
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

describe("Administratif, factures Peppol", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'adresse : la vue, la structure et l'exercice passent ; la facture ouverte reste à l'écran", () => {
    expect(requetePeppol(new URLSearchParams("vue=traitees&facture=3&exercice=2026"))).toBe("/my/administratif/peppol?exercice=2026&vue=traitees");
    expect(requetePeppol(new URLSearchParams("vue=autre"))).toBe("/my/administratif/peppol");
  });

  it("la file : onglets comptés, tableau, total TTC, et une barre qui dit ne pas filtrer", async () => {
    stub();
    renderPage("/administratif/peppol");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent("Factures Peppol");
    expect(screen.getByRole("link", { name: "À traiter 2" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("link", { name: "Traitées 1" })).toBeInTheDocument();
    expect(tableau().getByRole("link", { name: "Pépinière Exemple SRL" })).toBeInTheDocument();
    expect(tableau().getByText("Note de crédit")).toBeInTheDocument();
    const pied = screen.getByTestId("pied");
    expect(pied).toHaveTextContent("Total à traiter (2)");
    expect(pied).toHaveTextContent(/74,49/);
    expect(screen.getByTestId("exercice")).toHaveTextContent("Non filtré ici");
    expect(screen.getByTestId("entree-peppol_invoices")).toHaveAttribute("aria-current", "page");
  });

  it("le tiroir : la facture, sa TVA, la dépense proposée ; rattacher envoie la dépense, annonce et ferme", async () => {
    const appels = stub();
    const router = renderPage("/administratif/peppol?facture=1");
    const fiche = await screen.findByTestId("fiche-peppol");
    expect(within(fiche).getByRole("heading", { level: 2, name: "Pépinière Exemple SRL" })).toBeInTheDocument();
    expect(within(fiche).getByText("TVA BE0712345678")).toBeInTheDocument();
    expect(within(within(fiche).getByTestId("groupes-tva")).getByText("21 %")).toBeInTheDocument();
    expect(within(fiche).getByRole("link", { name: /Ouvrir F-001\.pdf/ })).toHaveAttribute("target", "_blank");
    const p = within(fiche).getByTestId("proposition");
    expect(p).toHaveTextContent("montant exact");
    expect(p).toHaveTextContent("1 jour après la facture");

    fireEvent.click(within(p).getByRole("button", { name: "Rattacher la facture à « Plants Pépinière Exemple, septembre »" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Facture rattachée à « Plants Pépinière Exemple, septembre »."));
    const post = appels.find((a) => a.method === "POST")!;
    expect(post.url).toBe("/api/v1/my/administratif/peppol/1/rattacher");
    expect(JSON.parse(post.body!)).toEqual({ expense_id: 40 });
    await waitFor(() => expect(screen.queryByTestId("fiche-peppol")).toBeNull());
    expect(router.state.location.search).toBe("");
  });

  it("chercher une autre dépense : la recherche part au bouton, ses résultats se rattachent aussi", async () => {
    const appels = stub();
    renderPage("/administratif/peppol?facture=1");
    const fiche = await screen.findByTestId("fiche-peppol");
    const champ = within(fiche).getByRole("searchbox", { name: "Chercher une autre dépense" });
    fireEvent.change(champ, { target: { value: "Téléphonie" } });
    expect(appels.some((a) => a.url.includes("q="))).toBe(false);
    fireEvent.click(within(fiche).getByRole("button", { name: "Chercher" }));
    const resultat = await within(fiche).findByTestId("resultat");
    expect(resultat).toHaveTextContent("Téléphonie du trimestre");
    expect(appels.some((a) => a.url === "/api/v1/my/administratif/peppol/1?q=T%C3%A9l%C3%A9phonie")).toBe(true);
    expect(within(resultat).getByRole("button", { name: "Rattacher la facture à « Téléphonie du trimestre »" })).toBeInTheDocument();
  });

  it("créer la dépense : puis sa fiche à compléter dans la liste des dépenses", async () => {
    stub();
    const router = renderPage("/administratif/peppol?facture=1");
    const fiche = await screen.findByTestId("fiche-peppol");
    fireEvent.click(within(fiche).getByRole("button", { name: "Créer la dépense" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/administratif/depenses"));
    expect(router.state.location.search).toBe("?exercice=2026&piece=77&mode=modifier");
    // Dépenses dit le message de la création (état de navigation).
    expect(router.state.location.state).toEqual({ annonce: "Dépense créée depuis la facture. Complète le pôle et la catégorie." });
  });

  it("exercice clôturé : les gestes le disent et ne partent pas ; un refus du serveur s'affiche dans le tiroir", async () => {
    const verrou = "L'exercice 2026 de Semisto ASBL est clôturé : cette pièce ne se modifie plus.";
    const appels = stub({
      fiche: { ...FICHE, verrou_creation: verrou, propositions: [proposition(40, "Plants Pépinière Exemple, septembre", { verrou })] },
      geste: () => Promise.resolve(new Response(JSON.stringify({ error: { code: "already_processed", messages: ["Cette facture a déjà été traitée."] } }), { status: 422 })),
    });
    renderPage("/administratif/peppol?facture=1");
    const fiche = await screen.findByTestId("fiche-peppol");
    const creer = within(fiche).getByRole("button", { name: "Créer la dépense" });
    expect(creer).toHaveAttribute("aria-disabled", "true");
    expect(creer).toHaveAccessibleDescription(verrou);
    fireEvent.click(creer);
    const rattacher = within(fiche).getByRole("button", { name: /Rattacher la facture/ });
    expect(rattacher).toHaveAttribute("aria-disabled", "true");
    fireEvent.click(rattacher);
    expect(appels.some((a) => a.method === "POST")).toBe(false);

    fireEvent.click(within(fiche).getByRole("button", { name: "Écarter cette facture" }));
    const alerte = await within(fiche).findByRole("alert");
    expect(alerte).toHaveTextContent("Cette facture a déjà été traitée.");
    await waitFor(() => expect(alerte).toHaveFocus());
  });

  it("les traitées : écartée, elle se remet à traiter depuis sa rangée", async () => {
    const appels = stub({
      liste: { ...LISTE, vue: "traitees", colonnes: colonnes("peppol_traitees", ["date", "nom", "statut", "depense", "ttc"], ["nom"]), lignes: [TRAITEE], total: 1, totaux: { ttc_cents: 2500 } },
      geste: () => Promise.resolve(new Response(JSON.stringify({ facture: FICHE, message: "Facture remise à traiter." }), { status: 200 })),
    });
    renderPage("/administratif/peppol?vue=traitees");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("link", { name: "Traitées 1" })).toHaveAttribute("aria-current", "page");
    expect(tableau().getByText("Écartée")).toBeInTheDocument();
    fireEvent.click(tableau().getByRole("button", { name: "Remettre à traiter « Énergie Exemple, facture 7 »" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Facture remise à traiter."));
    expect(appels.find((a) => a.method === "POST")!.url).toBe("/api/v1/my/administratif/peppol/3/remettre");
  });

  it("remettre à traiter depuis une rangée : la rangée s'en va, le focus va à sa voisine, sinon au titre", async () => {
    const autre: LigneTraitee = { ...TRAITEE, id: 4, nom: "Eau Exemple, facture 9", fournisseur: "Eau Exemple" };
    const lignes: LigneTraitee[] = [TRAITEE, autre];
    const liste: ListePeppol = { ...LISTE, vue: "traitees", colonnes: colonnes("peppol_traitees", ["date", "nom", "statut", "depense", "ttc"], ["nom"]), lignes, total: 2, totaux: { ttc_cents: 5000 } };
    stub({
      liste,
      geste: (url) => {
        const id = Number(url.match(/peppol\/(\d+)\/remettre/)![1]);
        lignes.splice(lignes.findIndex((f) => f.id === id), 1);
        return Promise.resolve(new Response(JSON.stringify({ facture: FICHE, message: "Facture remise à traiter." }), { status: 200 }));
      },
    });
    renderPage("/administratif/peppol?vue=traitees");
    await screen.findByTestId("tableau");
    fireEvent.click(tableau().getByRole("button", { name: "Remettre à traiter « Énergie Exemple, facture 7 »" }));
    await waitFor(() => expect(tableau().queryByText("Énergie Exemple, facture 7")).not.toBeInTheDocument());
    await waitFor(() => expect(tableau().getByRole("link", { name: "Ouvrir la facture « Eau Exemple, facture 9 »" })).toHaveFocus());

    fireEvent.click(tableau().getByRole("button", { name: "Remettre à traiter « Eau Exemple, facture 9 »" }));
    await attendreFocus("heading", { level: 1 });
  });

  it("récupérer les factures : le bouton relève la boîte et annonce le résultat ; un refus se lit", async () => {
    stub();
    renderPage("/administratif/peppol");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getByTestId("relever"));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("1 nouvelle facture reçue."));
    cleanup();
    vi.unstubAllGlobals();

    stub({
      geste: () =>
        Promise.resolve(new Response(JSON.stringify({ error: { code: "recommand_unreachable", messages: ["Recommand ne répond pas : la boîte de réception n'a pas pu être relevée."] } }), { status: 502 })),
    });
    renderPage("/administratif/peppol");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getByTestId("relever"));
    expect(await screen.findByRole("alert")).toHaveTextContent("Recommand ne répond pas");
  });

  it("vide, puis sans la lentille : l'accès réservé, sans requête", async () => {
    stub({ liste: { ...LISTE, lignes: [], compteurs: { a_traiter: 0, traitees: 0 }, total: 0 } });
    renderPage("/administratif/peppol");
    expect(await screen.findByTestId("vide")).toHaveTextContent("Rien à traiter");
    cleanup();
    vi.unstubAllGlobals();

    const appels = stub({ grants: [] });
    renderPage("/administratif/peppol");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/my/administratif/peppol"))).toBe(false);
  });
});
