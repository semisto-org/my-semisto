import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { FinancesAcademy, RemplissageAcademy } from "../../../api/academyReporting";
import { repondreSommaireVide } from "../../../test/sommaireVide";
import { euros, taux } from "./Commun";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const onglet = (cle: string, libelle: string, url: string) => ({ cle, libelle, url });
const ONGLETS = [
  onglet("activities", "Activités", "/app/academy"),
  onglet("tasks", "Tâches", "/academio/tasks"),
  onglet("reporting", "Reporting", "/app/academy/reporting/finances"),
];
const SOUS = [onglet("finances", "Finances", "/app/academy/reporting/finances"), onglet("filling", "Remplissage", "/app/academy/reporting/occupancy")];

const NOTHING = { activities: 0, revenue_cents: 0, expenses_cents: 0, shared_cents: 0, available_cents: 0 };
const LONG_COURSE = { activities: 1, revenue_cents: 1_455_000, expenses_cents: 412_000, shared_cents: 521_500, available_cents: 521_500 };

const FINANCES: FinancesAcademy = {
  onglets: ONGLETS,
  sous_onglets: SOUS,
  statut: { encaisse_cents: 1_425_000, attendu_cents: 680_000, en_retard_cents: 72_500, en_retard_personnes: 1 },
  totaux: {
    recettes_cents: 1_455_000, inscriptions_cents: 1_425_000, depenses_cents: 412_000, solde_cents: 1_043_000,
    attendu_cents: 2_105_000, remises_cents: 5_000, reste_a_encaisser_cents: 680_000,
  },
  pot_commun: { verse_cents: 0, bilans_clotures: 0, estime_cents: 521_500, bilans_ouverts: 1 },
  reste_a_encaisser: [
    { id: 10, nom: "Concevoir sa forêt comestible", url: "/participant_lists/3", attendu_cents: 2_105_000, encaisse_cents: 1_425_000, reste_cents: 680_000, en_retard_cents: 72_500, en_retard_personnes: 1 },
  ],
  argent_a_circule: true,
  vide: false,
  par_type: [
    { type: { id: 1, nom: "Formation longue", couleur: "#EF4444" }, activites: 1, recettes_cents: 1_455_000, depenses_cents: 412_000, solde_cents: 1_043_000 },
    { type: null, activites: 1, recettes_cents: 0, depenses_cents: 0, solde_cents: 0 },
  ],
  par_activite: [
    {
      id: 10, nom: "Concevoir sa forêt comestible", url: "/participant_lists/3", type: "Formation longue",
      inscriptions_cents: 1_425_000, en_attente_cents: 65_300, autres_recettes_cents: 30_000, depenses_cents: 412_000, solde_cents: 1_043_000,
      pot_commun: { cents: 521_500, cloture: false },
      season: 2025, finished: true, shared_cents: 521_500, available_cents: 521_500,
    },
    {
      id: 11, nom: "Visite d'Erpent", url: "/projects/11", type: null,
      inscriptions_cents: 0, en_attente_cents: 0, autres_recettes_cents: 0, depenses_cents: 0, solde_cents: 0, pot_commun: null,
      season: 2025, finished: true, shared_cents: 0, available_cents: 0,
    },
    {
      id: 12, nom: "Focus mars", url: "/app/academy/sessions/12", type: "Focus",
      inscriptions_cents: 600_000, en_attente_cents: 0, autres_recettes_cents: 0, depenses_cents: 0, solde_cents: 600_000, pot_commun: { cents: 300_000, cloture: false },
      season: 2026, finished: false, shared_cents: 300_000, available_cents: 300_000,
    },
  ],
  seasons: [
    { year: 2026, label: "2026-2027", over: false, default: false, finished: NOTHING, upcoming: { activities: 1, revenue_cents: 600_000, expenses_cents: 0, shared_cents: 300_000, available_cents: 300_000 }, by_type: [] },
    {
      year: 2025, label: "2025-2026", over: true, default: true, finished: LONG_COURSE, upcoming: NOTHING,
      by_type: [
        { type: { id: 1, nom: "Formation longue", couleur: "#EF4444" }, ...LONG_COURSE },
        { type: null, ...NOTHING, activities: 1 },
      ],
    },
  ],
  liens: { administratif_depenses: "/administratio/expenses" },
};

const VIDE: FinancesAcademy = {
  ...FINANCES,
  statut: { encaisse_cents: 0, attendu_cents: 0, en_retard_cents: 0, en_retard_personnes: 0 },
  totaux: { recettes_cents: 0, inscriptions_cents: 0, depenses_cents: 0, solde_cents: 0, attendu_cents: 0, remises_cents: 0, reste_a_encaisser_cents: 0 },
  pot_commun: { verse_cents: 0, bilans_clotures: 0, estime_cents: 0, bilans_ouverts: 0 },
  reste_a_encaisser: [],
  argent_a_circule: false,
  vide: true,
  par_type: [],
  par_activite: [],
  seasons: [],
};

const REMPLISSAGE: RemplissageAcademy = {
  onglets: ONGLETS,
  sous_onglets: SOUS,
  totaux: { activites: 3, inscrits: 16, remplissage: 16 / 30, presence: 0.75 },
  groupes: [
    {
      type: { id: 1, nom: "Taille", couleur: "#EF4444" }, activites: 2, inscrits: 16, places: 26, remplissage: 16 / 26,
      lignes: [
        {
          id: 20, nom: "Taille douce", url: "/participant_lists/5", du: "2027-01-09", au: "2027-01-10", dates: "9 – 10 jan. 2027",
          lieu: "Les 4 Sources", annulee: false, inscrits: 14, en_attente_acompte: 2, places: 16, remplissage: 14 / 16, seances: 2, presence: 0.75,
        },
        {
          id: 21, nom: "Taille d'été", url: "/participant_lists/6", du: null, au: null, dates: null,
          lieu: "https://visio.exemple.org/salle", annulee: true, inscrits: 2, en_attente_acompte: 0, places: 10, remplissage: 0.2, seances: 0, presence: null,
        },
      ],
    },
    {
      type: null, activites: 1, inscrits: 0, places: 0, remplissage: null,
      lignes: [
        {
          id: 22, nom: "Atelier libre", url: "/projects/22", du: null, au: null, dates: null,
          lieu: null, annulee: false, inscrits: 0, en_attente_acompte: 0, places: 0, remplissage: null, seances: 0, presence: null,
        },
      ],
    },
  ],
  liens: { finances: "/app/academy/reporting/finances" },
};

function stub({ grants = ["academio"], finances = FINANCES, remplissage = REMPLISSAGE, statut = 200 }: { grants?: string[]; finances?: FinancesAcademy; remplissage?: RemplissageAcademy; statut?: number } = {}) {
  const appels: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      appels.push(url);
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (statut !== 200 && url.includes("/my/academy/reporting/")) return ok({ error: { code: statut === 403 ? "insufficient_scope" : "oops" } }, statut);
      if (url.includes("/my/academy/reporting/finances")) return ok({ academy_finances: finances });
      if (url.includes("/my/academy/reporting/occupancy")) return ok({ academy_remplissage: remplissage });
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

describe("euros", () => {
  it("écrit les montants comme la v1", () => {
    expect(euros(123_456)).toBe("1 234,56 €");
    expect(euros(0)).toBe("0,00 €");
    expect(euros(-4_000)).toBe("\u221240,00 €");
    expect(euros(100_000_005)).toBe("1 000 000,05 €");
  });
  it("écrit les taux avec l'espace fine insécable", () => {
    expect(taux(0.456)).toBe("46\u202f%");
  });
});

describe("Academy, Reporting › Finances", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("pas de fil d'Ariane, les onglets avec Reporting et Finances courants", async () => {
    stub();
    renderPage("/academy/reporting/finances");
    await screen.findByTestId("statut");
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 1, name: "Academy" })).toBeInTheDocument();
    const sections = screen.getByRole("navigation", { name: "Sections de l'Academy" });
    expect(within(sections).getByRole("link", { name: "Reporting" })).toHaveAttribute("aria-current", "page");
    expect(within(sections).getByRole("link", { name: "Tâches" })).toHaveAttribute("href", "/academio/tasks");
    const sous = screen.getByRole("navigation", { name: "Reporting" });
    expect(within(sous).getByRole("link", { name: "Finances" })).toHaveAttribute("aria-current", "page");
    expect(within(sous).getByRole("link", { name: "Remplissage" })).toHaveAttribute("href", "/academy/reporting/occupancy");
  });

  it("encaissé, attendu, en retard ; pot commun et codes promo", async () => {
    stub();
    renderPage("/academy/reporting/finances");
    const statut = await screen.findByTestId("statut");
    expect(within(statut).getByText("Encaissé").nextSibling).toHaveTextContent("14 250,00 €");
    expect(within(statut).getByText("Attendu").nextSibling).toHaveTextContent("6 800,00 €");
    expect(within(statut).getByText("Pas encore exigible, TVA comprise.")).toBeInTheDocument();
    expect(within(statut).getByText("En retard").nextSibling).toHaveTextContent("725,00 €");
    expect(within(statut).getByText("1 personne à relancer")).toBeInTheDocument();
    expect(screen.getByTestId("pot-commun")).toHaveTextContent("Pot commun : rien de versé encore · 5 215,00 € estimés sur 1 bilan à clôturer");
    expect(screen.getByTestId("remises")).toHaveTextContent("Les codes promo ont retiré 50,00 € aux inscriptions (déjà déduits de l'attendu).");
  });

  it("le reste à encaisser mène à la session, avec la part en retard en clair", async () => {
    stub();
    renderPage("/academy/reporting/finances");
    const reste = await screen.findByTestId("reste");
    expect(within(reste).getByRole("heading", { level: 2, name: "Reste à encaisser" })).toBeInTheDocument();
    expect(reste).toHaveTextContent("21 050,00 € engagés par les inscriptions, 14 250,00 € encaissés, TVA comprise.");
    const ligne = within(reste).getByTestId("reste-ligne");
    expect(ligne).toHaveAttribute("href", "/participant_lists/3");
    expect(ligne).toHaveTextContent("dont 725,00 € en retard (1 personne)");
    expect(ligne).toHaveTextContent("6 800,00 €");
  });

  it("opens on the last complete season: what it leaves to pay a coordinator, step by step", async () => {
    stub();
    renderPage("/academy/reporting/finances");
    const block = await screen.findByTestId("coordination");
    expect(within(block).getByRole("heading", { level: 2, name: "De quoi rémunérer la coordination" })).toBeInTheDocument();
    expect(within(block).getByRole("button", { name: "2025-2026" })).toHaveAttribute("aria-pressed", "true");
    const available = within(block).getByTestId("available");
    expect(available).toHaveTextContent("5 215,00 €");
    expect(available).toHaveTextContent("soit 434,58 € par mois sur un an, hors TVA");
    expect(within(block).getByText("Recettes").nextSibling).toHaveTextContent("14 550,00 €");
    expect(within(block).getByText("Dépenses des activités").nextSibling).toHaveTextContent("\u22124 120,00 €");
    expect(within(block).getByText("Pot commun et partages").nextSibling).toHaveTextContent("\u22125 215,00 €");
    expect(within(block).queryByTestId("upcoming")).toBeNull();
    // The money that has not moved stays out of the list.
    const [course, ...others] = screen.getAllByTestId("par-activite");
    expect(others).toHaveLength(0);
    expect(within(course!).getByRole("link", { name: "Concevoir sa forêt comestible" })).toHaveAttribute("href", "/participant_lists/3");
    expect(within(course!).getByText("Recettes").nextSibling).toHaveTextContent("14 550,00 €");
    expect(within(course!).getByText("Disponible").nextSibling).toHaveTextContent("5 215,00 €");
    expect(screen.getAllByTestId("par-type")[1]).toHaveTextContent("Sans type");
  });

  it("a season under way: upcoming activities are named, never counted", async () => {
    stub();
    const router = renderPage("/academy/reporting/finances");
    fireEvent.click(await screen.findByRole("button", { name: "2026-2027" }));
    expect(router.state.location.search).toBe("?season=2026");
    const block = screen.getByTestId("coordination");
    expect(within(block).getByTestId("available")).toHaveTextContent("Disponible à ce jour0,00 €");
    expect(block).not.toHaveTextContent("par mois");
    expect(within(block).getByTestId("upcoming")).toHaveTextContent("1 activité en cours ou à venir n'est pas comptée : 6 000,00 € de recettes et 0,00 € de dépenses à ce jour.");
    expect(screen.getByTestId("par-activite")).toHaveTextContent("Focus · pas encore comptée");
    expect(screen.queryByTestId("par-type")).toBeNull();
  });

  it("rien n'a circulé : l'état vide et son lien vers l'Administratif, sans tableaux de zéros", async () => {
    stub({ finances: VIDE });
    renderPage("/academy/reporting/finances");
    const vide = await screen.findByTestId("vide");
    expect(within(vide).getByRole("link", { name: "Rattacher une dépense dans Administratif" })).toHaveAttribute("href", "/administratio/expenses");
    expect(screen.queryByTestId("coordination")).toBeNull();
    expect(screen.queryByTestId("par-activite")).toBeNull();
    expect(screen.queryByTestId("reste")).toBeNull();
    expect(screen.queryByTestId("pot-commun")).toBeNull();
    expect(screen.getByText("Rien en retard.")).toBeInTheDocument();
  });

  it("sans la lentille : ni requête ni chiffres, l'accès réservé", async () => {
    const appels = stub({ grants: [] });
    renderPage("/academy/reporting/finances");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(appels.some((u) => u.includes("/my/academy/reporting"))).toBe(false);
  });

  it("un 403 du serveur dit l'accès réservé", async () => {
    stub({ statut: 403 });
    renderPage("/academy/reporting/finances");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
  });

  it("une erreur se réessaie, et le focus revient au titre", async () => {
    stub({ statut: 500 });
    renderPage("/academy/reporting/finances");
    const reessayer = await screen.findByRole("button", { name: "Réessayer" }, { timeout: 5000 });
    stub();
    fireEvent.click(reessayer);
    await screen.findByTestId("statut");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1, name: "Academy" })));
  });

  it("/academy/reporting mène aux Finances", async () => {
    stub();
    const router = renderPage("/academy/reporting");
    await screen.findByTestId("statut");
    expect(router.state.location.pathname).toBe("/academy/reporting/finances");
  });
});

describe("Academy, Reporting › Remplissage", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les totaux du hub et le sous-onglet courant", async () => {
    stub();
    renderPage("/academy/reporting/occupancy");
    const totaux = await screen.findByTestId("totaux");
    expect(within(totaux).getByText("Activités actives").nextSibling).toHaveTextContent("3");
    expect(within(totaux).getByText("Total inscrits").nextSibling).toHaveTextContent("16");
    expect(within(totaux).getByText("Remplissage moyen").nextSibling).toHaveTextContent("53 %");
    expect(within(totaux).getByText("Présence moyenne").nextSibling).toHaveTextContent("75 %");
    const sous = screen.getByRole("navigation", { name: "Reporting" });
    expect(within(sous).getByRole("link", { name: "Remplissage" })).toHaveAttribute("aria-current", "page");
    expect(within(sous).getByRole("link", { name: "Finances" })).toHaveAttribute("href", "/academy/reporting/finances");
  });

  it("par type puis par date : inscrits / places, attente d'acompte en clair, annulée barrée", async () => {
    stub();
    renderPage("/academy/reporting/occupancy");
    const groupes = await screen.findAllByTestId("groupe");
    expect(groupes.map((g) => within(g).getByRole("heading", { level: 2 }).textContent)).toEqual(["Taille2 activités", "Sans type1 activité"]);
    expect(within(groupes[0]!).getByTestId("groupe-inscrits")).toHaveTextContent("16 / sur 26");
    const [douce, ete] = within(groupes[0]!).getAllByTestId("ligne");
    expect(within(douce!).getByRole("link", { name: "Taille douce" })).toHaveAttribute("href", "/participant_lists/5");
    expect(within(douce!).getByText("Dates").nextSibling).toHaveTextContent("9 – 10 jan. 2027");
    expect(within(douce!).getByText("Lieu").nextSibling).toHaveTextContent("Les 4 Sources");
    expect(within(douce!).getByText("Inscrits").nextSibling).toHaveTextContent("14 / sur 16+2 en attente d'acompte");
    expect(within(douce!).getByText("Remplissage").nextSibling).toHaveTextContent("88 %");
    expect(within(douce!).getByText("Séances").nextSibling).toHaveTextContent("2");
    expect(within(douce!).getByText("Présence").nextSibling).toHaveTextContent("75 %");
    expect(ete).toHaveAttribute("data-annulee", "true");
    expect(within(ete!).getByText("Annulée")).toBeInTheDocument();
    expect(within(ete!).getByText("Dates").nextSibling).toHaveTextContent("Pas de date");
    expect(within(ete!).getByText("Présence").nextSibling).toHaveTextContent("non calculable");
    expect(within(ete!).getByText("Lieu").nextSibling).toHaveTextContent("En visio");
    expect(document.body.textContent).not.toContain("visio.exemple.org");
    const libre = within(groupes[1]!).getByTestId("ligne");
    expect(within(libre).getByText("Inscrits").nextSibling).toHaveTextContent(/^0$/);
    expect(within(libre).getByText("Remplissage").nextSibling).toHaveTextContent("non calculable");
  });

  it("le lien vers Finances reste dans la v2", async () => {
    stub();
    const router = renderPage("/academy/reporting/occupancy");
    const lien = await screen.findByRole("link", { name: "L'argent attendu et encaissé est dans Finances." });
    expect(lien).toHaveAttribute("href", "/academy/reporting/finances");
    fireEvent.click(lien);
    await screen.findByTestId("statut");
    expect(router.state.location.pathname).toBe("/academy/reporting/finances");
  });

  it("aucune activité : l'état vide", async () => {
    stub({ remplissage: { ...REMPLISSAGE, totaux: { activites: 0, inscrits: 0, remplissage: null, presence: null }, groupes: [] } });
    renderPage("/academy/reporting/occupancy");
    expect(await screen.findByTestId("vide")).toHaveTextContent("Rien à agréger pour l'instant");
    expect(screen.queryByTestId("totaux")).toBeNull();
  });
});
