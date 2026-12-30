import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Agenda, Evenement } from "../../api/agenda";

// The week view of /agenda as an hourly grid (#381), from md up. On a phone (no match), the list by day stays:
// Agenda.test.tsx covers it.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

// Times in UTC: Brussels is UTC+1 in December (09:00Z is 10:00 there).
const ev = (id: number, title: string, extra: Partial<Evenement> = {}): Evenement => ({
  id, title, starts_at: "2026-12-02T09:00:00Z", ends_at: "2026-12-02T11:00:00Z", all_day: false, location: "Les 4 Sources",
  cancelled: false, project: "Chantier participatif", project_id: 5, archived: false, hub_id: 1, pole: "transversal",
  organizers: ["Julie Collin"], participants: 4, people_count: 5, mine: false, organizes: false, openable: true, website_url: null, en_cours: false, ...extra,
});

const SEMAINE: Agenda = {
  debut: "2026-11-30", fin: "2026-12-06", scope: "tout", show: "events", date: "2026-12-01", personne_id: null, q: null, favoris: false,
  hubs: [{ id: 1, name: "Semisto Wallonie" }],
  poles: [
    { key: "academy", label: "Academy", color: "#b01a19" },
    { key: "transversal", label: "Transversal", color: "#5b5781" },
  ],
  evenements: [
    ev(1, "Réunion des bénévoles", { mine: true, organizers: ["Julie Collin", "Louis Berger", "Nina Petit", "Paul Renard"], participants: 6, people_count: 8 }),
    ev(2, "Taille d'hiver", { pole: "academy", organizers: ["Sarah Lambert", "Tom Exemple"], participants: 5, people_count: 7, archived: true, starts_at: "2026-12-02T10:00:00Z", ends_at: "2026-12-02T12:00:00Z" }),
    ev(3, "Café matinal", { starts_at: "2026-12-03T05:30:00Z", ends_at: "2026-12-03T06:15:00Z", location: "https://meet.exemple.org/abc" }),
    ev(4, "Stage de trois jours", { all_day: true, starts_at: "2026-12-04T00:00:00Z", ends_at: "2026-12-06T00:00:00Z" }),
    ev(5, "Chantier annulé", { cancelled: true, starts_at: "2026-12-05T08:00:00Z", ends_at: "2026-12-05T09:00:00Z" }),
    ev(6, "Atelier en cours", { en_cours: true, starts_at: "2026-12-01T13:00:00Z", ends_at: "2026-12-01T15:00:00Z" }),
  ],
  taches: [],
  conges: [{ hub_id: 1, du: "2026-12-04", au: "2026-12-06", label: "Congé de Saint-Nicolas" }],
  anniversaires: [],
  total: 6,
  a_venir: { cette_semaine: [], semaine_prochaine: [], plus_tard: [] },
  abonnements: [],
};

function stub(agenda: Agenda = SEMAINE) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      if (url.includes("/my/events/new"))
        return Promise.resolve(
          new Response(
            JSON.stringify({
              composer: {
                hub: { id: 1, name: "Semisto Wallonie" },
                hubs: [{ id: 1, name: "Semisto Wallonie" }],
                no_project: false,
                targets: [{ value: "hub", label: "Agenda du hub" }],
                target: "hub",
                starts: { date: "2026-12-02", time: "09:00" },
                ends: { date: "2026-12-02", time: "10:00" },
                people: [],
                recurrences: [{ value: "none", label: "Ne pas répéter" }],
                facilitators: [],
                meeting_types: [],
                meeting_types_admin: false,
              },
            }),
            { status: 200 },
          ),
        );
      if (url.includes("/agenda/filters")) return Promise.resolve(new Response(JSON.stringify({ filtres: { personnes: [], projets: [] } }), { status: 200 }));
      return Promise.resolve(new Response(JSON.stringify({ agenda }), { status: 200 }));
    }),
  );
}

function ecranLarge(large: boolean) {
  vi.stubGlobal("matchMedia", (query: string) => ({ matches: large && query.includes("min-width"), media: query, addEventListener: () => {}, removeEventListener: () => {} }));
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

const bloc = (nom: RegExp) => screen.getByRole("link", { name: nom }).closest("li") as HTMLElement;

describe("Agenda, vue Semaine en grille horaire", () => {
  beforeEach(() => ecranLarge(true));
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("sept colonnes, une ligne par heure de 8 h à 19 h élargie pour ne rien couper, chaque événement à son heure et à sa durée", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02");
    const grille = await screen.findByRole("region", { name: "Semaine du 30 novembre au 6 décembre 2026" });
    for (const jour of ["lundi 30 novembre", "mercredi 2 décembre", "dimanche 6 décembre"]) expect(within(grille).getByRole("list", { name: jour })).toBeInTheDocument();
    // The 6:30 coffee widens the range down to 6 h: the first hour line says 6h.
    expect(within(grille).getByText("6h")).toBeInTheDocument();
    expect(within(grille).getByText("18h")).toBeInTheDocument();
    // 10:00 to 12:00 in Brussels: 4 hours below 6 h, two hours tall (3 rem an hour).
    const reunion = bloc(/^Réunion des bénévoles, mercredi 2 décembre, 10:00 à 12:00/);
    expect(reunion.style.top).toBe("12rem");
    expect(reunion.style.height).toBe("6rem");
    expect(within(grille).queryByRole("list", { name: "mercredi 2 décembre" })).toContainElement(reunion);
  });

  it("deux événements simultanés se partagent la largeur sans se recouvrir", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02");
    await screen.findByRole("region", { name: /^Semaine du/ });
    const a = bloc(/^Réunion des bénévoles/);
    const b = bloc(/^Taille d'hiver/);
    expect([a.style.left, a.style.width]).toEqual(["0%", "50%"]);
    expect([b.style.left, b.style.width]).toEqual(["50%", "50%"]);
  });

  it("un événement haut montre titre, heure, lieu et trois visages puis « +N » ; un court au moins titre et heure", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02");
    await screen.findByRole("region", { name: /^Semaine du/ });
    const reunion = screen.getByRole("link", { name: /^Réunion des bénévoles/ });
    expect(reunion).toHaveTextContent("Réunion des bénévoles");
    expect(reunion).toHaveTextContent("10:00 à 12:00 · Les 4 Sources");
    expect(reunion).toHaveClass("agenda-evenement", "rounded-md");
    expect(reunion.getAttribute("style")).toContain("var(--color-pole-asso-teinte)");
    expect(reunion.getAttribute("style")).toContain("var(--color-pole-asso-fort)");
    expect(within(reunion).getByText("+5")).toBeInTheDocument();
    expect(within(reunion).getByText("JC")).toBeInTheDocument();
    const cafe = screen.getByRole("link", { name: /^Café matinal, jeudi 3 décembre, 06:30 à 07:15, visio/ });
    expect(cafe).toHaveTextContent("Café matinal");
    expect(cafe).toHaveTextContent("06:30");
    expect(within(cafe).queryByText("JC")).toBeNull();
  });

  it("« +N » compte les personnes distinctes (2 organisateurs, 5 participants dont aucun n'organise : +5) ; le nom dit qui organise, combien viennent, et l'archivé", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02");
    const taille = await screen.findByRole("link", { name: /^Taille d'hiver/ });
    expect(within(taille).getByText("SL")).toBeInTheDocument();
    expect(within(taille).getByText("+5")).toBeInTheDocument();
    expect(taille).toHaveAccessibleName(expect.stringContaining("projet archivé, organisé par Sarah Lambert, Tom Exemple, 5 participants"));
    expect(taille).toHaveTextContent("Projet archivé");
    expect(taille).toHaveAttribute("data-archived", "true");
  });

  it("sans organisateur, la vignette montre quand même les visages de qui vient (people)", async () => {
    const taille = SEMAINE.evenements.find((e) => e.id === 2)!;
    stub({ ...SEMAINE, evenements: [...SEMAINE.evenements.filter((e) => e.id !== 2), { ...taille, organizers: [], participants: 2, people_count: 2, people: ["Anne Dupont", "Marc Léger"] }] });
    renderPage("/agenda?view=semaine&date=2026-12-02");
    const bloc = await screen.findByRole("link", { name: /^Taille d'hiver/ });
    expect(within(bloc).getByText("AD")).toBeInTheDocument();
    expect(within(bloc).getByText("ML")).toBeInTheDocument();
    expect(within(bloc).queryByText(/^\+/)).toBeNull();
  });

  it("la rangée de tête se parcourt au clavier dans l'ordre des colonnes", async () => {
    stub({ ...SEMAINE, evenements: [...SEMAINE.evenements, ev(7, "Séminaire du lundi", { all_day: true, starts_at: "2026-11-30T00:00:00Z", ends_at: "2026-11-30T00:00:00Z" })] });
    renderPage("/agenda?view=semaine&date=2026-12-02");
    const enTete = await screen.findByRole("list", { name: "Journées, congés et tâches" });
    const colonnes = within(enTete).getAllByRole("listitem").map((li) => parseInt(li.style.gridColumn, 10));
    expect(colonnes).toEqual([...colonnes].sort((a, b) => a - b));
    expect(within(enTete).getAllByRole("link")[0]).toHaveAccessibleName(expect.stringMatching(/^Séminaire du lundi/));
  });

  it("une semaine vide le dit, aussi en grille, y compris en « Tâches »", async () => {
    stub({ ...SEMAINE, evenements: [], conges: [], show: "tasks" });
    renderPage("/agenda?view=semaine&date=2026-12-02");
    const grille = await screen.findByRole("region", { name: /^Semaine du/ });
    expect(within(grille).getByText("Aucune tâche datée cette semaine.")).toBeInTheDocument();
  });

  it("journée entière et congé scolaire en tête des jours concernés ; annulé reste visible et nommé ; l'événement en cours est cerclé", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02");
    const enTete = await screen.findByRole("list", { name: "Journées, congés et tâches" });
    const conge = within(enTete).getByTestId("grille-conge");
    expect(conge).toHaveTextContent("Congé de Saint-Nicolas");
    // Friday 4 to Sunday 6: columns 6 to 8 of the grid (the first is the hours).
    expect((conge.closest("li") as HTMLElement).style.gridColumn).toBe("6 / 9");
    const stage = within(enTete).getByRole("link", { name: /^Stage de trois jours, vendredi 4 décembre, journée/ });
    expect(stage).toHaveTextContent(/^Stage de trois jours$/);
    expect(within(stage).queryByText("journée")).not.toBeInTheDocument();
    expect(stage).toHaveClass("agenda-evenement", "rounded-md");
    expect(stage.getAttribute("style")).toContain("var(--color-pole-asso-teinte)");
    expect(stage.getAttribute("style")).toContain("var(--color-pole-asso-fort)");
    expect((stage.closest("li") as HTMLElement).style.gridColumn).toBe("6 / 9");
    const annule = screen.getByRole("link", { name: /^Annulé : Chantier annulé/ });
    expect(annule).toHaveAttribute("data-cancelled", "true");
    const enCours = screen.getByRole("link", { name: /^Atelier en cours, .*en cours/ });
    expect(enCours).toHaveAttribute("data-ongoing", "true");
    expect(within(enCours).getByTestId("agenda-en-cours")).toBeInTheDocument();
  });

  it("une réunion démarrée, même en journée entière, porte le cercle vert sans l'anneau", async () => {
    stub({
      ...SEMAINE,
      evenements: [
        ...SEMAINE.evenements,
        ev(8, "Test", { all_day: true, en_cours: false, reunion_en_cours: true, starts_at: "2026-12-04T00:00:00Z", ends_at: "2026-12-06T00:00:00Z" }),
      ],
    });
    renderPage("/agenda?view=semaine&date=2026-12-02");
    const lien = await screen.findByRole("link", { name: /^Test, vendredi 4 décembre, journée, .*réunion en cours/ });
    expect(lien).not.toHaveAttribute("data-ongoing");
    expect(lien).toHaveAttribute("data-reunion-en-cours", "true");
    expect(within(lien).getByTestId("agenda-en-cours")).toHaveClass("agenda-en-cours-point");
  });

  it("un pôle demandé dans l'adresse masque les autres, et l'événement restant prend toute la colonne", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02&poles=transversal");
    await screen.findByRole("link", { name: /^Réunion des bénévoles/ });
    expect(screen.queryByRole("link", { name: /^Taille d'hiver/ })).toBeNull();
    expect(bloc(/^Réunion des bénévoles/).style.width).toBe("100%");
  });

  it("chaque événement mène à sa page, chaque jour au composer prérempli", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02");
    expect(await screen.findByRole("link", { name: /^Réunion des bénévoles/ })).toHaveAttribute("href", "/open/recording/1");
    fireEvent.click(screen.getByRole("button", { name: "Ajouter un événement le mercredi 2 décembre" }));
    expect(await screen.findByTestId("panneau-nouvel-evenement")).toBeInTheDocument();
  });

  it("au téléphone, la semaine reste une liste par jour", async () => {
    ecranLarge(false);
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02");
    expect(await screen.findByRole("region", { name: "mercredi 2 décembre" })).toBeInTheDocument();
    expect(screen.queryByTestId("agenda-grille-semaine")).toBeNull();
  });
});
