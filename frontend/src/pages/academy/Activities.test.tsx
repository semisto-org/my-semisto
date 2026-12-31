import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { AcademyHome } from "../../api/academy";
import { shortRange } from "../../lib/dates";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const tab = (key: string, label: string, url: string) => ({ key: key, label: label, url });

const HOME: AcademyHome = {
  tabs: [
    tab("activities", "Activités", "/app/academy"),
    tab("tasks", "Tâches", "/academio/tasks"),
    tab("contacts", "Annuaire", "/academio/participants"),
    tab("ideas", "Idées", "/academio/ideas"),
    tab("reporting", "Reporting", "/academio/finances"),
    tab("documents", "Documents", "/academio/documents"),
    tab("settings", "Réglages", "/app/academy/settings/promo-codes"),
  ],
  subtabs: [tab("activities", "Prochainement", "/app/academy"), tab("types", "Types d'activité", "/academio/types"), tab("experience", "Experience", "/academio/experience")],
  actions: { add_activity: "/app/academy/sessions/new", add_type: "/app/academy/types/new" },
  upcoming: [
    {
      id: 10, name: "Taille productive des fruitiers", url: "/app/academy/sessions/3", type: { id: 1, name: "Taille" }, color: "#EF4444",
      from: "2027-01-15", until: "2027-01-16", status: "confirmed", canceled: false, location: "Les 4 Sources · Jardins d'ici", registrants: 14, capacity: 16,
      workflow: { state: "en_cours", phase: "before", phase_label: "Avant", next_one: { title: "Envoyer le programme", due_date: "2027-01-08" }, to_process: 2 },
    },
    {
      id: 11, name: "Concevoir sa forêt comestible", url: "/app/academy/sessions/4", type: null, color: "#5b5781",
      from: null, until: null, status: "planned", canceled: false, location: null, registrants: 3, capacity: null,
      workflow: { state: "a_lancer", phase: null, phase_label: null, next_one: null, to_process: 0 },
    },
  ],
  past: [
    {
      id: 9, name: "Visite de la forêt comestible d'Erpent", url: "/app/academy/sessions/2", type: null, color: "#5b5781",
      from: "2026-10-03", until: "2026-10-03", status: "done", canceled: false, location: "Erpent", registrants: 20, capacity: 20, workflow: null,
    },
  ],
  this_week: {
    total: 2,
    due_dates: [
      { id: 5, title: "Relire l'email de bienvenue", kind: "email", kind_label: "Email", due_date: "2027-01-08", overdue: true, status: "planned", status_label: null, session: "Taille productive des fruitiers", url: "/participant_lists/3/workflow" },
      { id: 6, title: "Infos pratiques", kind: "email", kind_label: "Email", due_date: "2027-01-09", overdue: false, status: "review", status_label: "À relire", session: "Taille productive des fruitiers", url: "/participant_lists/3/workflow" },
    ],
  },
  overdue_due_dates: [
    {
      id: 77, name: "Bruno EXEMPLE", session: "Focus sur mon jardin-forêt", color: "#5b5781",
      url: "/app/academy/sessions/4?collect=77",
      delay: { overdue_cents: 40000, due_dates: 1, since: "2026-12-01", days: 15, follow_ups: 2, last_follow_up: "2026-12-11", next_follow_up: "2026-12-18", reminder_off: false },
    },
  ],
  timeline: {
    start: "2027-01", finish: "2027-10-31", previous: "2026-10", following: "2027-04",
    month: ["2027-01-01", "2027-02-01", "2027-03-01", "2027-04-01", "2027-05-01", "2027-06-01", "2027-07-01", "2027-08-01", "2027-09-01", "2027-10-01"],
    phases: [],
    rows: [
      {
        name: "Taille", url: "/app/academy/types/1/sessions", color: "#EF4444",
        class_sessions: [{
          id: 70, session_id: 10, session: "Taille productive des fruitiers", type: "Taille", url: "/app/academy/sessions/3", color: "#EF4444",
          from: "2027-01-15", until: "2027-01-15", start: "2027-01-15T08:00:00Z", finish: "2027-01-15T16:00:00Z", all_day: false,
          session_from: null, session_to: null, location: "Les 4 Sources", facilitators: ["Fanny Exemple"], registrants: 14, capacity: 16,
          workflow: null, conflicts: [],
        }],
      },
    ],
    holidays: [{ from: "2027-02-15", until: "2027-02-19", label: "Carnaval" }],
  },
};

function stub({ grants = ["academio"], home = HOME, status = 200 }: { grants?: string[]; home?: AcademyHome; status?: number } = {}) {
  const calls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      calls.push(url);
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/academy/activities"))
        return status === 200 ? ok({ academy_activities: home }) : ok({ error: { code: "insufficient_scope" } }, status);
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

describe("Academy, Activités", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("pas de fil d'Ariane à la racine, les onglets de la lentille, et les gestes qui restent en v1", async () => {
    stub();
    renderPage("/academy");
    await screen.findAllByTestId("session");
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 1, name: "Academy" })).toBeInTheDocument();

    const sections = screen.getByRole("navigation", { name: "Sections de l'Academy" });
    expect(within(sections).getByRole("link", { name: "Activités" })).toHaveAttribute("aria-current", "page");
    expect(within(sections).getByRole("link", { name: "Activités" })).toHaveAttribute("href", "/academy");
    expect(within(sections).getByRole("link", { name: "Tâches" })).toHaveAttribute("href", "/academio/tasks");
    expect(within(sections).getByRole("link", { name: "Réglages" })).toHaveAttribute("href", "/academy/settings/promo-codes");
    const under = screen.getByRole("navigation", { name: "Activités" });
    expect(within(under).getAllByRole("link").map((l) => l.textContent)).toEqual(["Prochainement", "Types d'activité", "Experience"]);
    expect(within(under).getByRole("link", { name: "Types d'activité" })).toHaveAttribute("href", "/academio/types");

    expect(screen.getByRole("link", { name: "Nouvelle activité" })).toHaveAttribute("href", "/academy/sessions/new");
    // Un seul bouton de création dans l'en-tête : les types se créent depuis leur sous-onglet (audit design, lot 3).
    expect(screen.queryByRole("link", { name: "Ajouter un type d'activité" })).toBeNull();
    // Pas de texte d'intro sous le titre (v1, 2026-10-28).
    expect(screen.queryByText(/Bienvenue|Retrouve ici/)).toBeNull();
  });

  it("les sessions : à venir, avec places, lieux multiples et workflow ; les passées repliées", async () => {
    stub();
    renderPage("/academy");
    const rows = await screen.findAllByTestId("session");
    expect(rows).toHaveLength(3);
    const size = rows[0]!;
    expect(size).toHaveAttribute("href", "/academy/sessions/3");
    expect(size).toHaveTextContent(shortRange("2027-01-15", "2027-01-16")!);
    expect(size).toHaveTextContent("14 / 16");
    const venue = within(size).getByTestId("session-lieu");
    expect(within(venue).getByText("Les 4 Sources")).toBeInTheDocument();
    expect(within(venue).getByText("Jardins d'ici")).toBeInTheDocument();
    expect(venue.querySelectorAll(":scope > span")).toHaveLength(2);
    expect(size).toHaveTextContent("Avant");
    expect(size).toHaveTextContent("Envoyer le programme");
    expect(size).toHaveTextContent("2 à traiter");
    const forest = rows[1]!;
    expect(forest).toHaveTextContent("date à fixer");
    expect(forest).toHaveTextContent("Workflow à lancer");
    expect(forest).toHaveTextContent("illimité");

    const past = screen.getByTestId("sessions-passees");
    expect(past).not.toHaveAttribute("open");
    expect(within(past).getByText("Voir la session passée")).toBeInTheDocument();
    expect(within(past).getByText("Pas de workflow")).toBeInTheDocument();
  });

  it("cette semaine : l'échéance en retard mène au workflow de sa session", async () => {
    stub();
    renderPage("/academy");
    const week = await screen.findByRole("region", { name: /Cette semaine/ });
    const link = within(week).getByRole("link", { name: /Relire l'email de bienvenue/ });
    expect(link).toHaveAttribute("href", "/participant_lists/3/workflow");
    expect(link).toHaveTextContent("En retard");
    expect(link).not.toHaveTextContent("À relire");
    // Un email à relire n'est jamais « en retard » : c'est son état qui le signale, comme en v1.
    const toReread = within(week).getByRole("link", { name: /Infos pratiques/ });
    expect(toReread).toHaveTextContent("À relire");
  });

  it("échéanciers en retard : le montant, la session, les relances, et le lien vers l'inscription", async () => {
    stub();
    renderPage("/academy");
    const delays = await screen.findByRole("region", { name: /Échéanciers en retard/ });
    const link = within(delays).getByRole("link", { name: /Bruno EXEMPLE/ });
    expect(link).toHaveAttribute("href", "/academy/sessions/4?collect=77");
    expect(link).toHaveTextContent("Focus sur mon jardin-forêt");
    expect(link).toHaveTextContent("en retard depuis 15 jours");
    expect(link).toHaveTextContent("relancé·e 2 fois, dernière le 11 déc.");
    expect(link).toHaveTextContent("prochaine relance le 18 déc.");
  });

  it("la frise : la période, une ligne par type, la séance, son infobulle, les congés sans conflit", async () => {
    stub();
    renderPage("/academy");
    expect(await screen.findByRole("heading", { level: 2, name: "Janvier à octobre 2027" })).toBeInTheDocument();
    const row = screen.getByTestId("frise-ligne");
    expect(within(row).getByRole("link", { name: "Taille" })).toHaveAttribute("href", "/academy/types/1/sessions");
    const classSession = within(row).getByTestId("frise-seance");
    expect(classSession).toHaveAccessibleName(`Taille productive des fruitiers, ${shortRange("2027-01-15", "2027-01-15")}`);
    expect(classSession).not.toHaveAttribute("data-conflict");

    act(() => classSession.focus());
    const bubble = screen.getByRole("tooltip");
    expect(classSession).toHaveAttribute("aria-describedby", "frise-bulle");
    expect(bubble).toHaveTextContent("Les 4 Sources");
    expect(bubble).toHaveTextContent("Fanny Exemple");
    expect(bubble).toHaveTextContent("14 / 16");
    expect(bubble).not.toHaveTextContent("Congés scolaires");
    // Les congés scolaires restent sur la frise ; ils ne remplissent plus le bloc Conflits.
    expect(screen.queryByTestId("frise-conflits")).toBeNull();
    expect(within(screen.getByTestId("frise-conges")).getByText(/Carnaval/)).toBeInTheDocument();
    fireEvent.keyDown(document, { key: "Escape" });
    expect(screen.queryByRole("tooltip")).toBeNull();
    // Le défilement que provoque le focus (téléphone) ne ferme pas la bulle,
    // tant que la séance reste à l'écran (jsdom n'a pas de mise en page : on la pose).
    vi.spyOn(classSession, "getBoundingClientRect").mockReturnValue({ top: 100, bottom: 132, left: 40, right: 48, width: 8, height: 32, x: 40, y: 100, toJSON: () => ({}) });
    act(() => classSession.blur());
    act(() => classSession.focus());
    fireEvent.scroll(window);
    expect(screen.getByRole("tooltip")).toBeInTheDocument();
    fireEvent.keyDown(document, { key: "Escape" });
    // WCAG 1.4.13 : on passe de la séance à la bulle sans la perdre.
    fireEvent.mouseEnter(classSession);
    fireEvent.mouseLeave(classSession);
    fireEvent.mouseEnter(screen.getByRole("tooltip"));
    await act(() => new Promise((r) => setTimeout(r, 250)));
    expect(screen.getByRole("tooltip")).toBeInTheDocument();
    fireEvent.mouseLeave(screen.getByRole("tooltip"));
    await act(() => new Promise((r) => setTimeout(r, 250)));
    expect(screen.queryByRole("tooltip")).toBeNull();
  });

  it("la frise : un vrai conflit (même lieu) apparaît sous la frise", async () => {
    const home = structuredClone(HOME);
    home.timeline.rows[0]!.class_sessions[0]!.conflicts = ["Même lieu que Greffe"];
    stub({ home: home });
    renderPage("/academy");
    const classSession = await screen.findByTestId("frise-seance");
    expect(classSession).toHaveAttribute("data-conflict", "true");
    expect(classSession).toHaveAccessibleName(`Taille productive des fruitiers, ${shortRange("2027-01-15", "2027-01-15")}, en conflit`);
    expect(within(screen.getByTestId("frise-conflits")).getByText("Même lieu que Greffe")).toBeInTheDocument();
    expect(within(screen.getByTestId("frise-conges")).getByText(/Carnaval/)).toBeInTheDocument();
  });

  it("Précédent et Suivant changent la période de trois mois (?start=)", async () => {
    const calls = stub();
    const router = renderPage("/academy?start=2027-01");
    await screen.findByTestId("frise");
    expect(calls.some((u) => u.endsWith("/my/academy/activities?start=2027-01"))).toBe(true);
    expect(screen.getByRole("link", { name: /Suivant/ })).toHaveAttribute("href", "/academy?start=2027-04");
    expect(screen.getByRole("link", { name: /Précédent/ })).toHaveAttribute("href", "/academy?start=2026-10");
    await act(() => router.navigate("/academy?start=2027-04"));
    await waitFor(() => expect(calls.some((u) => u.endsWith("?start=2027-04"))).toBe(true));
  });

  it("aucune session : le dit, et propose d'en ajouter une", async () => {
    stub({ home: { ...HOME, upcoming: [], past: [], this_week: { total: 0, due_dates: [] }, timeline: { ...HOME.timeline, rows: [] } } });
    renderPage("/academy");
    expect(await screen.findByRole("heading", { name: "Aucune session pour l'instant" })).toBeInTheDocument();
    expect(screen.getByText("Aucune séance sur ces dix mois.")).toBeInTheDocument();
    expect(screen.queryByRole("region", { name: /Cette semaine/ })).toBeNull();
  });

  it("sans la lentille : ni entrée dans la barre, ni requête, l'accès est dit réservé", async () => {
    const calls = stub({ grants: [] });
    renderPage("/academy");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    for (const bar of screen.getAllByRole("navigation", { name: "Navigation principale" })) expect(within(bar).queryByRole("link", { name: "Academy" })).toBeNull();
    expect(calls.some((u) => u.includes("/my/academy"))).toBe(false);
  });

  it("avec la lentille : l'entrée Academy dans la barre", async () => {
    stub();
    renderPage("/nulle-part");
    const entries = await screen.findAllByRole("link", { name: "Academy" });
    expect(entries.length).toBe(1);
    expect(entries[0]).toHaveAttribute("href", "/academy");
    // Sur mobile, l'entrée vit dans la feuille « Plus ».
    const mobile = screen.getAllByRole("navigation", { name: "Navigation principale" })[1]!;
    fireEvent.click(within(mobile).getByRole("button", { name: "Plus" }));
    expect(within(within(mobile).getByRole("dialog")).getByRole("link", { name: "Academy" })).toHaveAttribute("href", "/academy");
  });

  it("le serveur refuse (403) : l'accès est dit réservé", async () => {
    stub({ status: 403 });
    renderPage("/academy");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
  });
});
