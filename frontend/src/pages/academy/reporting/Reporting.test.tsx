import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { FinancesAcademy, AcademyFill } from "../../../api/academyReporting";
import { answerEmptyTableOfContents } from "../../../test/emptyTableOfContents";
import { euros, rate } from "./Shared";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const tab = (key: string, label: string, url: string) => ({ cle: key, libelle: label, url });
const TABS = [
  tab("activities", "Activités", "/app/academy"),
  tab("tasks", "Tâches", "/academio/tasks"),
  tab("reporting", "Reporting", "/app/academy/reporting/finances"),
];
const UNDER = [tab("finances", "Finances", "/app/academy/reporting/finances"), tab("filling", "Remplissage", "/app/academy/reporting/occupancy")];

const NOTHING = { activities: 0, revenue_cents: 0, expenses_cents: 0, shared_cents: 0, available_cents: 0 };
const LONG_COURSE = { activities: 1, revenue_cents: 1_455_000, expenses_cents: 412_000, shared_cents: 521_500, available_cents: 521_500 };

const FINANCES: FinancesAcademy = {
  onglets: TABS,
  sous_onglets: UNDER,
  statut: { collected_cents: 1_425_000, expected_cents: 680_000, overdue_cents: 72_500, overdue_people: 1 },
  totaux: {
    revenues_cents: 1_455_000, registrations_cents: 1_425_000, expenses_cents: 412_000, balance_cents: 1_043_000,
    expected_cents: 2_105_000, discounts_cents: 5_000, remainder_to_collect_cents: 680_000,
  },
  shared_pot: { paid_cents: 0, closed_balances: 0, estime_cents: 521_500, open_balances: 1 },
  remainder_to_collect: [
    { id: 10, nom: "Concevoir sa forêt comestible", url: "/participant_lists/3", expected_cents: 2_105_000, collected_cents: 1_425_000, remainder_cents: 680_000, overdue_cents: 72_500, overdue_people: 1 },
  ],
  money_moved: true,
  vide: false,
  by_type: [
    { type: { id: 1, nom: "Formation longue", couleur: "#EF4444" }, activites: 1, revenues_cents: 1_455_000, expenses_cents: 412_000, balance_cents: 1_043_000 },
    { type: null, activites: 1, revenues_cents: 0, expenses_cents: 0, balance_cents: 0 },
  ],
  by_activity: [
    {
      id: 10, nom: "Concevoir sa forêt comestible", url: "/participant_lists/3", type: "Formation longue",
      registrations_cents: 1_425_000, pending_cents: 65_300, other_revenues_cents: 30_000, expenses_cents: 412_000, balance_cents: 1_043_000,
      shared_pot: { cents: 521_500, cloture: false },
      season: 2025, finished: true, shared_cents: 521_500, available_cents: 521_500,
    },
    {
      id: 11, nom: "Visite d'Erpent", url: "/projects/11", type: null,
      registrations_cents: 0, pending_cents: 0, other_revenues_cents: 0, expenses_cents: 0, balance_cents: 0, shared_pot: null,
      season: 2025, finished: true, shared_cents: 0, available_cents: 0,
    },
    {
      id: 12, nom: "Focus mars", url: "/app/academy/sessions/12", type: "Focus",
      registrations_cents: 600_000, pending_cents: 0, other_revenues_cents: 0, expenses_cents: 0, balance_cents: 600_000, shared_pot: { cents: 300_000, cloture: false },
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

const EMPTY: FinancesAcademy = {
  ...FINANCES,
  statut: { collected_cents: 0, expected_cents: 0, overdue_cents: 0, overdue_people: 0 },
  totaux: { revenues_cents: 0, registrations_cents: 0, expenses_cents: 0, balance_cents: 0, expected_cents: 0, discounts_cents: 0, remainder_to_collect_cents: 0 },
  shared_pot: { paid_cents: 0, closed_balances: 0, estime_cents: 0, open_balances: 0 },
  remainder_to_collect: [],
  money_moved: false,
  vide: true,
  by_type: [],
  by_activity: [],
  seasons: [],
};

const FILL: AcademyFill = {
  onglets: TABS,
  sous_onglets: UNDER,
  totaux: { activites: 3, inscrits: 16, remplissage: 16 / 30, presence: 0.75 },
  groupes: [
    {
      type: { id: 1, nom: "Taille", couleur: "#EF4444" }, activites: 2, inscrits: 16, places: 26, remplissage: 16 / 26,
      lignes: [
        {
          id: 20, nom: "Taille douce", url: "/participant_lists/5", du: "2027-01-09", au: "2027-01-10", dates: "9 – 10 jan. 2027",
          lieu: "Les 4 Sources", annulee: false, inscrits: 14, awaiting_deposit: 2, places: 16, remplissage: 14 / 16, class_sessions: 2, presence: 0.75,
        },
        {
          id: 21, nom: "Taille d'été", url: "/participant_lists/6", du: null, au: null, dates: null,
          lieu: "https://visio.exemple.org/salle", annulee: true, inscrits: 2, awaiting_deposit: 0, places: 10, remplissage: 0.2, class_sessions: 0, presence: null,
        },
      ],
    },
    {
      type: null, activites: 1, inscrits: 0, places: 0, remplissage: null,
      lignes: [
        {
          id: 22, nom: "Atelier libre", url: "/projects/22", du: null, au: null, dates: null,
          lieu: null, annulee: false, inscrits: 0, awaiting_deposit: 0, places: 0, remplissage: null, class_sessions: 0, presence: null,
        },
      ],
    },
  ],
  liens: { finances: "/app/academy/reporting/finances" },
};

function stub({ grants = ["academio"], finances = FINANCES, remplissage: fill = FILL, statut: status = 200 }: { grants?: string[]; finances?: FinancesAcademy; remplissage?: AcademyFill; statut?: number } = {}) {
  const calls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      calls.push(url);
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (status !== 200 && url.includes("/my/academy/reporting/")) return ok({ error: { code: status === 403 ? "insufficient_scope" : "oops" } }, status);
      if (url.includes("/my/academy/reporting/finances")) return ok({ academy_finances: finances });
      if (url.includes("/my/academy/reporting/occupancy")) return ok({ academy_remplissage: fill });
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

describe("euros", () => {
  it("écrit les montants comme la v1", () => {
    expect(euros(123_456)).toBe("1 234,56 €");
    expect(euros(0)).toBe("0,00 €");
    expect(euros(-4_000)).toBe("\u221240,00 €");
    expect(euros(100_000_005)).toBe("1 000 000,05 €");
  });
  it("écrit les taux avec l'espace fine insécable", () => {
    expect(rate(0.456)).toBe("46\u202f%");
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
    const under = screen.getByRole("navigation", { name: "Reporting" });
    expect(within(under).getByRole("link", { name: "Finances" })).toHaveAttribute("aria-current", "page");
    expect(within(under).getByRole("link", { name: "Remplissage" })).toHaveAttribute("href", "/academy/reporting/occupancy");
  });

  it("encaissé, attendu, en retard ; pot commun et codes promo", async () => {
    stub();
    renderPage("/academy/reporting/finances");
    const status = await screen.findByTestId("statut");
    expect(within(status).getByText("Encaissé").nextSibling).toHaveTextContent("14 250,00 €");
    expect(within(status).getByText("Attendu").nextSibling).toHaveTextContent("6 800,00 €");
    expect(within(status).getByText("Pas encore exigible, TVA comprise.")).toBeInTheDocument();
    expect(within(status).getByText("En retard").nextSibling).toHaveTextContent("725,00 €");
    expect(within(status).getByText("1 personne à relancer")).toBeInTheDocument();
    expect(screen.getByTestId("pot-commun")).toHaveTextContent("Pot commun : rien de versé encore · 5 215,00 € estimés sur 1 bilan à clôturer");
    expect(screen.getByTestId("remises")).toHaveTextContent("Les codes promo ont retiré 50,00 € aux inscriptions (déjà déduits de l'attendu).");
  });

  it("le reste à encaisser mène à la session, avec la part en retard en clair", async () => {
    stub();
    renderPage("/academy/reporting/finances");
    const remainder = await screen.findByTestId("reste");
    expect(within(remainder).getByRole("heading", { level: 2, name: "Reste à encaisser" })).toBeInTheDocument();
    expect(remainder).toHaveTextContent("21 050,00 € engagés par les inscriptions, 14 250,00 € encaissés, TVA comprise.");
    const row = within(remainder).getByTestId("reste-ligne");
    expect(row).toHaveAttribute("href", "/participant_lists/3");
    expect(row).toHaveTextContent("dont 725,00 € en retard (1 personne)");
    expect(row).toHaveTextContent("6 800,00 €");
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
    stub({ finances: EMPTY });
    renderPage("/academy/reporting/finances");
    const empty = await screen.findByTestId("vide");
    expect(within(empty).getByRole("link", { name: "Rattacher une dépense dans Administratif" })).toHaveAttribute("href", "/administratio/expenses");
    expect(screen.queryByTestId("coordination")).toBeNull();
    expect(screen.queryByTestId("par-activite")).toBeNull();
    expect(screen.queryByTestId("reste")).toBeNull();
    expect(screen.queryByTestId("pot-commun")).toBeNull();
    expect(screen.getByText("Rien en retard.")).toBeInTheDocument();
  });

  it("sans la lentille : ni requête ni chiffres, l'accès réservé", async () => {
    const calls = stub({ grants: [] });
    renderPage("/academy/reporting/finances");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(calls.some((u) => u.includes("/my/academy/reporting"))).toBe(false);
  });

  it("un 403 du serveur dit l'accès réservé", async () => {
    stub({ statut: 403 });
    renderPage("/academy/reporting/finances");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
  });

  it("une erreur se réessaie, et le focus revient au titre", async () => {
    stub({ statut: 500 });
    renderPage("/academy/reporting/finances");
    const retry = await screen.findByRole("button", { name: "Réessayer" }, { timeout: 5000 });
    stub();
    fireEvent.click(retry);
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
    const totals = await screen.findByTestId("totaux");
    expect(within(totals).getByText("Activités actives").nextSibling).toHaveTextContent("3");
    expect(within(totals).getByText("Total inscrits").nextSibling).toHaveTextContent("16");
    expect(within(totals).getByText("Remplissage moyen").nextSibling).toHaveTextContent("53 %");
    expect(within(totals).getByText("Présence moyenne").nextSibling).toHaveTextContent("75 %");
    const under = screen.getByRole("navigation", { name: "Reporting" });
    expect(within(under).getByRole("link", { name: "Remplissage" })).toHaveAttribute("aria-current", "page");
    expect(within(under).getByRole("link", { name: "Finances" })).toHaveAttribute("href", "/academy/reporting/finances");
  });

  it("par type puis par date : inscrits / places, attente d'acompte en clair, annulée barrée", async () => {
    stub();
    renderPage("/academy/reporting/occupancy");
    const groups = await screen.findAllByTestId("groupe");
    expect(groups.map((g) => within(g).getByRole("heading", { level: 2 }).textContent)).toEqual(["Taille2 activités", "Sans type1 activité"]);
    expect(within(groups[0]!).getByTestId("groupe-inscrits")).toHaveTextContent("16 / sur 26");
    const [soft, summer] = within(groups[0]!).getAllByTestId("ligne");
    expect(within(soft!).getByRole("link", { name: "Taille douce" })).toHaveAttribute("href", "/participant_lists/5");
    expect(within(soft!).getByText("Dates").nextSibling).toHaveTextContent("9 – 10 jan. 2027");
    expect(within(soft!).getByText("Lieu").nextSibling).toHaveTextContent("Les 4 Sources");
    expect(within(soft!).getByText("Inscrits").nextSibling).toHaveTextContent("14 / sur 16+2 en attente d'acompte");
    expect(within(soft!).getByText("Remplissage").nextSibling).toHaveTextContent("88 %");
    expect(within(soft!).getByText("Séances").nextSibling).toHaveTextContent("2");
    expect(within(soft!).getByText("Présence").nextSibling).toHaveTextContent("75 %");
    expect(summer).toHaveAttribute("data-cancelled-item", "true");
    expect(within(summer!).getByText("Annulée")).toBeInTheDocument();
    expect(within(summer!).getByText("Dates").nextSibling).toHaveTextContent("Pas de date");
    expect(within(summer!).getByText("Présence").nextSibling).toHaveTextContent("non calculable");
    expect(within(summer!).getByText("Lieu").nextSibling).toHaveTextContent("En visio");
    expect(document.body.textContent).not.toContain("visio.exemple.org");
    const free = within(groups[1]!).getByTestId("ligne");
    expect(within(free).getByText("Inscrits").nextSibling).toHaveTextContent(/^0$/);
    expect(within(free).getByText("Remplissage").nextSibling).toHaveTextContent("non calculable");
  });

  it("le lien vers Finances reste dans la v2", async () => {
    stub();
    const router = renderPage("/academy/reporting/occupancy");
    const link = await screen.findByRole("link", { name: "L'argent attendu et encaissé est dans Finances." });
    expect(link).toHaveAttribute("href", "/academy/reporting/finances");
    fireEvent.click(link);
    await screen.findByTestId("statut");
    expect(router.state.location.pathname).toBe("/academy/reporting/finances");
  });

  it("aucune activité : l'état vide", async () => {
    stub({ remplissage: { ...FILL, totaux: { activites: 0, inscrits: 0, remplissage: null, presence: null }, groupes: [] } });
    renderPage("/academy/reporting/occupancy");
    expect(await screen.findByTestId("vide")).toHaveTextContent("Rien à agréger pour l'instant");
    expect(screen.queryByTestId("totaux")).toBeNull();
  });
});
