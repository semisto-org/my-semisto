import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Agenda, Evenement, FiltresChoix } from "../api/agenda";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const ev = (id: number, title: string, extra: Partial<Evenement> = {}): Evenement => ({
  id, title, starts_at: "2026-12-02T09:00:00Z", ends_at: "2026-12-02T11:00:00Z", all_day: false, location: "Les 4 Sources",
  cancelled: false, project: "Chantier participatif", project_id: 5, archived: false, hub_id: 1, pole: "transversal",
  organizers: ["Julie Collin"], participants: 4, people_count: 5, mine: false, organizes: false, openable: true, website_url: null, en_cours: false, ...extra,
});

const SEMAINE: Agenda = {
  debut: "2026-11-30", fin: "2026-12-06", scope: "tout", show: "events_tasks", date: "2026-12-01", personne_id: null, q: null, favoris: false,
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  poles: [
    { key: "academy", label: "Academy", color: "#b01a19" },
    { key: "transversal", label: "Transversal", color: "#5b5781" },
  ],
  evenements: [
    ev(1, "Réunion des bénévoles", { mine: true }),
    ev(2, "Taille d'hiver", { pole: "academy", openable: false, website_url: "https://exemple.org/taille", starts_at: "2026-12-03T08:00:00Z", ends_at: "2026-12-03T16:00:00Z" }),
    ev(3, "Coordination Europe", { hub_id: 2, starts_at: "2026-12-04T15:00:00Z", ends_at: null, location: null }),
    ev(4, "Chantier annulé", { cancelled: true, archived: true, starts_at: "2026-12-05T08:00:00Z" }),
    ev(5, "Stage de trois jours", { all_day: true, starts_at: "2026-12-04T00:00:00Z", ends_at: "2026-12-06T00:00:00Z" }),
  ],
  taches: [],
  conges: [{ hub_id: 1, du: "2026-12-04", au: "2026-12-06", label: "Congé d'hiver" }],
  anniversaires: [{ date: "2026-12-02", name: "Julie Collin" }],
  total: 5,
  a_venir: {
    cette_semaine: [{ ...ev(1, "Réunion des bénévoles", { mine: true }), jour: "2026-12-02" }],
    semaine_prochaine: [],
    plus_tard: [{ ...ev(9, "Greffe de printemps", { starts_at: "2027-01-20T09:00:00Z" }), jour: "2027-01-20" }],
  },
  abonnements: [
    { hub_id: 1, hub: "Semisto Wallonie", url: "/calendar/feed?hub_id=1&scope=everyone&show=events&token=jeton", poles: { academy: "12", transversal: "none" } },
  ],
};

const FILTRES: FiltresChoix = {
  personnes: [
    { id: 7, name: "Louis Berger" },
    { id: 8, name: "Léa Martin" },
  ],
  projets: [
    { id: 5, name: "Chantier participatif", hub_id: 1, pole: "transversal", archived: false, favori: true },
    { id: 6, name: "Taille d'hiver", hub_id: 1, pole: "academy", archived: false, favori: false },
    { id: 9, name: "Ancien verger", hub_id: 1, pole: "transversal", archived: true, favori: false },
  ],
};

function stub(agenda: Agenda | null = SEMAINE) {
  const urls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      urls.push(url);
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      if (url.includes("/agenda/filters")) return Promise.resolve(new Response(JSON.stringify({ filtres: FILTRES }), { status: 200 }));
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
      if (!agenda) return Promise.resolve(new Response("{}", { status: 500 }));
      return Promise.resolve(new Response(JSON.stringify({ agenda }), { status: 200 }));
    }),
  );
  return urls;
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

describe("Agenda", () => {
  it("shows the invitations accepted by email among the events, and opens their email", async () => {
    const accepted = { id: 5, title: "Visite de la cour", starts_at: "2026-12-02T13:00:00Z", ends_at: "2026-12-02T14:00:00Z", all_day: false, location: null, video_url: null, organizer: "Hélène Marchal", tentative: false, hub_id: 1, mailbox: "Wallonie", personal: false, url: "/app/mail/conversations/10" };
    stub({ ...SEMAINE, invitations: [accepted], invitations_a_venir: { cette_semaine: [{ ...accepted, jour: "2026-12-02" }], semaine_prochaine: [], plus_tard: [{ ...accepted, tentative: true, starts_at: "2027-01-14T13:00:00Z", ends_at: "2027-01-14T14:00:00Z", jour: "2027-01-14" }] } });
    renderPage("/agenda?date=2026-12-01");
    const links = await screen.findAllByRole("link", { name: /Visite de la cour/ });
    expect(links.length).toBeGreaterThan(1);
    links.forEach((l) => expect(l).toHaveAttribute("href", expect.stringMatching(/\/mail\/conversations\/10$/)));
    expect(screen.getAllByText("Invitation, boîte Wallonie").length).toBeGreaterThan(0);
    expect(screen.getByText("Visite de la cour (peut-être)")).toBeInTheDocument();
  });

  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("semaine : demande la semaine du jour visé, tous hubs, et range chaque événement à son jour", async () => {
    const urls = stub();
    renderPage("/agenda?view=semaine&date=2026-12-02");
    const mercredi = await screen.findByRole("region", { name: "mercredi 2 décembre" });
    expect(urls.some((u) => u.endsWith("/agenda?start=2026-11-30&end=2026-12-06&scope=tout"))).toBe(true);
    expect(screen.getByRole("heading", { level: 1, name: "30 novembre au 6 décembre 2026" })).toBeInTheDocument();
    expect(within(mercredi).getByRole("link", { name: "Réunion des bénévoles" })).toHaveAttribute("href", "/open/recording/1");
    expect(within(mercredi).getByText("Tu y participes")).toBeInTheDocument();
    expect(within(mercredi).getByText("Anniversaire de Julie Collin")).toBeInTheDocument();
    expect(within(screen.getByRole("region", { name: "mardi 1 décembre" })).getByText("Aujourd'hui")).toBeInTheDocument();
  });

  it("« Nouvel événement » ouvre le composer dans un panneau", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02");
    fireEvent.click(await screen.findByRole("button", { name: "Nouvel événement" }));
    expect(await screen.findByTestId("panneau-nouvel-evenement")).toBeInTheDocument();
    expect(await screen.findByLabelText("Titre")).toBeInTheDocument();
  });

  it("une séance de vitrine mène à la page de l'activité, pas à la session", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02");
    const jeudi = await screen.findByRole("region", { name: "jeudi 3 décembre" });
    const lien = within(jeudi).getByRole("link", { name: /Taille d'hiver/ });
    expect(lien).toHaveAttribute("href", "https://exemple.org/taille");
    expect(lien).toHaveAttribute("target", "_blank");
  });

  it("un événement de plusieurs jours tombe sur chacun ; annulé reste visible et nommé", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02");
    await screen.findByRole("region", { name: "vendredi 4 décembre" });
    for (const jour of ["vendredi 4 décembre", "samedi 5 décembre", "dimanche 6 décembre"]) {
      expect(within(screen.getByRole("region", { name: jour })).getByText("Stage de trois jours")).toBeInTheDocument();
    }
    const samedi = screen.getByRole("region", { name: "samedi 5 décembre" });
    expect(within(samedi).getByText("Annulé")).toBeInTheDocument();
    expect(within(samedi).getByText("Chantier annulé").closest("p")).toHaveClass("line-through");
    expect(within(samedi).getByText("Projet archivé")).toBeInTheDocument();
  });

  it("les congés scolaires restent sur les jours du calendrier (plus de bandeau lavande), et le hub d'un événement quand on en a plusieurs", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02");
    expect(screen.queryByText(/Congé d'hiver, du 4 au 6 décembre 2026/)).not.toBeInTheDocument();
    const vendredi = await screen.findByRole("region", { name: "vendredi 4 décembre" });
    expect(vendredi).toHaveTextContent("Congé scolaire : Congé d'hiver");
    expect(within(vendredi).getByText("Semisto Catalunya")).toBeInTheDocument();
  });

  it("« Agenda » on a hub page (?hub=) opens the agenda on that hub alone", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02&hub=1");
    expect(await screen.findByTestId("agenda-filtre")).toHaveTextContent("Hubs : Semisto Wallonie");
    expect(screen.queryByText("Coordination Europe")).not.toBeInTheDocument();
    expect(screen.queryByRole("group", { name: "Filtres de l'agenda" })).not.toBeInTheDocument();
  });

  it("mon agenda : la portée part dans la requête", async () => {
    const urls = stub({ ...SEMAINE, scope: "moi", evenements: [] , anniversaires: []});
    renderPage("/agenda?view=semaine&date=2026-12-02&scope=moi");
    expect(await screen.findByText("Rien à ton agenda cette semaine.")).toBeInTheDocument();
    expect(urls.some((u) => u.endsWith("scope=moi"))).toBe(true);
    expect(screen.queryByRole("button", { name: "Ce qui me concerne" })).not.toBeInTheDocument();
  });

  it("mois : la grille couvre les semaines du mois, et un jour choisi se détaille dessous", async () => {
    const urls = stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    renderPage("/agenda?view=mois&date=2026-12-15");
    expect(await screen.findByRole("heading", { level: 1, name: "Décembre 2026" })).toBeInTheDocument();
    expect(urls.some((u) => u.endsWith("/agenda?start=2026-11-30&end=2027-01-03&scope=tout"))).toBe(true);
    fireEvent.click(await screen.findByRole("button", { name: /^jeudi 3 décembre, 1 événement/ }));
    const detail = screen.getByRole("region", { name: "jeudi 3 décembre" });
    expect(within(detail).getByRole("link", { name: /Taille d'hiver/ })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: /^vendredi 4 décembre, 2 événements, congé scolaire/ })).toBeInTheDocument();
  });

  it("mois : les flèches nomment le mois voisin (année quand elle change) et « Ce mois-ci » ramène au mois courant", async () => {
    stub(SEMAINE);
    const router = renderPage("/agenda?view=mois&date=2030-12-15");
    expect(await screen.findByRole("button", { name: "Mois précédent, novembre 2030" })).toHaveTextContent("Novembre");
    const suivant = screen.getByRole("button", { name: "Mois suivant, janvier 2031" });
    expect(suivant).toHaveTextContent("Janvier 2031");
    expect(screen.queryByRole("button", { name: "Aujourd'hui" })).not.toBeInTheDocument();
    fireEvent.click(suivant);
    expect(router.state.location.search).toContain("date=2031-01-01");
    fireEvent.click(screen.getByRole("button", { name: "Ce mois-ci" }));
    expect(router.state.location.search).not.toContain("date=");
  });

  it("dit quand l'agenda ne charge pas", async () => {
    stub(null);
    renderPage("/agenda?view=semaine&date=2026-12-02");
    expect(await screen.findByText("Impossible de charger l'agenda.", {}, { timeout: 5000 })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });

  // ── La parité du calendrier v1 ─────────────────────────────────────────────

  it("sans filtre dans l'adresse, pas de bandeau ni de barre de filtres", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02");
    await screen.findByRole("heading", { level: 1 });
    expect(screen.queryByTestId("agenda-saison")).not.toBeInTheDocument();
    expect(screen.queryByTestId("agenda-filtre")).not.toBeInTheDocument();
    expect(screen.queryByRole("group", { name: "Filtres de l'agenda" })).not.toBeInTheDocument();
  });

  it("sans show dans l'adresse, la bascule ouvre sur « Événements et tâches »", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02");
    expect(await screen.findByRole("button", { name: "Événements et tâches" })).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByRole("button", { name: "Événements" })).toHaveAttribute("aria-pressed", "false");
    expect(screen.getByRole("button", { name: "Tâches" })).toHaveAttribute("aria-pressed", "false");
  });

  it("la couche des tâches datées : le choix part dans la requête, et la tâche mène à sa page", async () => {
    const urls = stub({
      ...SEMAINE,
      taches: [{ id: 90, title: "Commander les greffons", due_on: "2026-12-03", project: "Pépinière", project_id: 6, hub_id: 1, pole: "transversal" }],
    });
    renderPage("/agenda?view=semaine&date=2026-12-02&show=events_tasks");
    const jeudi = await screen.findByRole("region", { name: "jeudi 3 décembre" });
    expect(urls.some((u) => u.includes("show=events_tasks"))).toBe(true);
    expect(within(jeudi).getByRole("link", { name: /Commander les greffons/ })).toHaveAttribute("href", "/open/recording/90");
    expect(screen.getByRole("button", { name: "Événements et tâches" })).toHaveAttribute("aria-pressed", "true");
  });

  it("un clic sur la bascule écrit show dans l'adresse", async () => {
    stub();
    const router = renderPage("/agenda?view=semaine&date=2026-12-02");
    await screen.findByRole("button", { name: "Événements et tâches" });
    fireEvent.click(screen.getByRole("button", { name: "Événements" }));
    await waitFor(() => expect(router.state.location.search).toContain("show=events"));
    fireEvent.click(screen.getByRole("button", { name: "Événements et tâches" }));
    await waitFor(() => expect(router.state.location.search).toContain("show=events_tasks"));
  });

  it("les tâches seules : rien d'autre que des tâches, et le vide le dit", async () => {
    stub({ ...SEMAINE, show: "tasks", evenements: [], anniversaires: [], taches: [], total: 0 });
    renderPage("/agenda?view=semaine&date=2026-12-02&show=tasks");
    expect(await screen.findByText("Aucune tâche datée cette semaine.")).toBeInTheDocument();
  });

  it("« À venir » : trois groupes depuis aujourd'hui, et l'abonnement iCal suit les pôles allumés", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02&poles=academy");
    const aVenir = await screen.findByTestId("agenda-a-venir");
    expect(within(within(aVenir).getByTestId("a-venir-cette_semaine")).getByRole("link", { name: /Réunion des bénévoles/ })).toHaveAttribute("href", "/open/recording/1");
    expect(within(within(aVenir).getByTestId("a-venir-semaine_prochaine")).getByText("Rien de prévu.")).toBeInTheDocument();
    expect(within(within(aVenir).getByTestId("a-venir-plus_tard")).getByRole("link", { name: /Greffe de printemps/ })).toBeInTheDocument();
    const abonnement = within(aVenir).getByRole("link", { name: /S'abonner/ });
    const url = new URL(abonnement.getAttribute("href")!);
    expect(url.pathname).toBe("/calendar/feed");
    expect(url.searchParams.get("token")).toBe("jeton");
    expect(url.searchParams.getAll("poles[]")).toEqual(["12"]);
  });

  it("« Ajouter » : chaque jour ouvre le composer prérempli à ce jour (semaine et mois)", async () => {
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02");
    const mercredi = await screen.findByRole("region", { name: "mercredi 2 décembre" });
    fireEvent.click(within(mercredi).getByRole("button", { name: /Ajouter/ }));
    expect(await screen.findByTestId("panneau-nouvel-evenement")).toBeInTheDocument();
    cleanup();
    stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    renderPage("/agenda?view=mois&date=2026-12-15");
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter un événement le jeudi 3 décembre" }));
    expect(await screen.findByTestId("panneau-nouvel-evenement")).toBeInTheDocument();
  });

  it("l'événement en cours ressort, nommé (jamais par la seule couleur)", async () => {
    stub({ ...SEMAINE, evenements: [ev(1, "Réunion des bénévoles", { en_cours: true }), ev(2, "Plus tard", { starts_at: "2026-12-02T15:00:00Z" })] });
    renderPage("/agenda?view=semaine&date=2026-12-02");
    const mercredi = await screen.findByRole("region", { name: "mercredi 2 décembre" });
    expect(within(mercredi).getAllByText("En cours")).toHaveLength(1);
    expect(within(mercredi).getByText("Réunion des bénévoles").closest("li")).toHaveAttribute("data-ongoing", "true");
  });

  it("un congé scolaire dit son libellé sur chaque jour, et la tuile du mois le porte", async () => {
    stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    renderPage("/agenda?view=mois&date=2026-12-15");
    fireEvent.click(await screen.findByRole("button", { name: /^vendredi 4 décembre, 2 événements, congé scolaire/ }));
    expect(screen.getByRole("region", { name: "vendredi 4 décembre" })).toHaveTextContent("Congé scolaire : Congé d'hiver");
  });

  it("chaque événement dit qui l'organise et combien de personnes y vont", async () => {
    stub({ ...SEMAINE, evenements: [ev(1, "Réunion des bénévoles", { organizers: ["Julie Collin", "Louis Berger"], participants: 4 }), ev(2, "Visite", { organizers: [], participants: 1, starts_at: "2026-12-03T08:00:00Z" })] });
    renderPage("/agenda?view=semaine&date=2026-12-02");
    const mercredi = await screen.findByRole("region", { name: "mercredi 2 décembre" });
    expect(within(mercredi).getByText("organisé par Julie Collin, Louis Berger")).toBeInTheDocument();
    expect(within(mercredi).getByText("4 participants")).toBeInTheDocument();
    const jeudi = screen.getByRole("region", { name: "jeudi 3 décembre" });
    expect(within(jeudi).getByText("1 participant")).toBeInTheDocument();
    expect(within(jeudi).queryByText(/organisé par/)).not.toBeInTheDocument();
  });

  it("« Tout afficher » fait disparaître le bandeau : le focus passe au titre, pas à BODY", async () => {
    stub({ ...SEMAINE, q: "taille" });
    renderPage("/agenda?view=semaine&date=2026-12-02&q=taille");
    const bouton = await within(await screen.findByTestId("agenda-filtre")).findByRole("button", { name: "Tout afficher" });
    bouton.focus();
    fireEvent.click(bouton);
    expect(screen.queryByTestId("agenda-filtre")).not.toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 1, name: "30 novembre au 6 décembre 2026" })).toHaveFocus();
  });

  it("le « + » d'un jour du mois n'existe pas au téléphone (il capterait le toucher du jour)", async () => {
    stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    renderPage("/agenda?view=mois&date=2026-12-15");
    const plus = await screen.findByRole("button", { name: "Ajouter un événement le jeudi 3 décembre" });
    expect(plus).toHaveClass("hidden", "sm:inline-flex");
    expect(plus).not.toHaveClass("inline-flex");
  });

  it("l'abonnement iCal suit les pôles demandés dans l'adresse", async () => {
    stub({
      ...SEMAINE,
      abonnements: [
        { hub_id: 1, hub: "Semisto Wallonie", url: "/calendar/feed?hub_id=1&token=jeton", poles: { academy: "12", transversal: "none" } },
        { hub_id: 2, hub: "Semisto Catalunya", url: "/calendar/feed?hub_id=2&token=jeton", poles: { transversal: "none" } },
      ],
    });
    renderPage("/agenda?view=semaine&date=2026-12-02");
    const aVenir = await screen.findByTestId("agenda-abonnement");
    expect(within(aVenir).getAllByRole("link", { name: /S'abonner/ })).toHaveLength(2);
    // Un pôle demandé par l'adresse : le hub qui n'a pas ce pôle n'a pas de flux filtré.
    cleanup();
    stub({
      ...SEMAINE,
      abonnements: [
        { hub_id: 1, hub: "Semisto Wallonie", url: "/calendar/feed?hub_id=1&token=jeton", poles: { academy: "12", transversal: "none" } },
        { hub_id: 2, hub: "Semisto Catalunya", url: "/calendar/feed?hub_id=2&token=jeton", poles: { transversal: "none" } },
      ],
    });
    renderPage("/agenda?view=semaine&date=2026-12-02&poles=academy");
    const seul = await screen.findByTestId("agenda-abonnement");
    expect(within(seul).getAllByRole("link", { name: /S'abonner/ })).toHaveLength(1);
    expect(within(seul).getByRole("link", { name: /S'abonner/ }).getAttribute("href")).toContain("hub_id=1");
  });

  it("sans réglage, l'Agenda s'ouvre sur la semaine, le mois se choisit et s'écrit dans l'adresse", async () => {
    const urls = stub({ ...SEMAINE, debut: "2026-12-14", fin: "2026-12-20" });
    const router = renderPage("/agenda?date=2026-12-15");
    expect(await screen.findByRole("heading", { level: 1, name: "14 au 20 décembre 2026" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Semaine" })).toHaveAttribute("aria-pressed", "true");
    expect(urls.some((u) => u.includes("start=2026-12-14&end=2026-12-20"))).toBe(true);
    fireEvent.click(screen.getByRole("button", { name: "Mois" }));
    expect(await screen.findByRole("heading", { level: 1, name: "Décembre 2026" })).toBeInTheDocument();
    expect(router.state.location.search).toContain("view=mois");
    expect(screen.getByRole("button", { name: "Mois" })).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByRole("button", { name: "Semaine" })).toHaveAttribute("aria-pressed", "false");
    expect(urls.some((u) => u.includes("start=2026-11-30&end=2027-01-03"))).toBe(true);
    fireEvent.click(screen.getByRole("button", { name: "Semaine" }));
    expect(await screen.findByRole("heading", { level: 1, name: "14 au 20 décembre 2026" })).toBeInTheDocument();
    expect(router.state.location.search).not.toContain("view=");
  });

  it("le sélecteur de mois mène à un autre mois", async () => {
    const urls = stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    renderPage("/agenda?view=mois&date=2026-12-15");
    const champ = await screen.findByLabelText("Mois");
    expect(champ).toHaveValue("12");
    fireEvent.change(champ, { target: { value: "3" } });
    expect(await screen.findByRole("heading", { level: 1, name: "Mars 2026" })).toBeInTheDocument();
    expect(urls.some((u) => u.includes("start=2026-02-23"))).toBe(true);
  });

  it("le sélecteur d'année mène au même mois d'une autre année", async () => {
    stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    renderPage("/agenda?view=mois&date=2026-12-15");
    const champ = await screen.findByLabelText("Année");
    expect(champ).toHaveValue("2026");
    fireEvent.change(champ, { target: { value: "2027" } });
    expect(await screen.findByRole("heading", { level: 1, name: "Décembre 2027" })).toBeInTheDocument();
  });

  it("le sélecteur de mois garde le focus après la navigation", async () => {
    stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    renderPage("/agenda?view=mois&date=2026-12-15");
    const champ = await screen.findByLabelText("Mois");
    champ.focus();
    fireEvent.change(champ, { target: { value: "3" } });
    expect(await screen.findByRole("heading", { level: 1, name: "Mars 2026" })).toBeInTheDocument();
    expect(screen.getByLabelText("Mois")).toBe(champ);
    expect(document.activeElement).toBe(champ);
  });

  it("mois : le titre d'un événement s'écrit en entier, sans troncature", async () => {
    const titre = "Inauguration plantation projet Domaine ULB";
    stub({
      ...SEMAINE,
      debut: "2026-11-30",
      fin: "2027-01-03",
      evenements: [ev(8, titre, { starts_at: "2026-12-07T11:00:00Z", ends_at: "2026-12-07T13:00:00Z" })],
      total: 1,
      a_venir: { cette_semaine: [], semaine_prochaine: [], plus_tard: [] },
    });
    renderPage("/agenda?view=mois&date=2026-12-15");
    const grille = await screen.findByTestId("agenda-grille");
    const lien = within(grille).getByRole("link", { name: new RegExp(titre) });
    const ecrit = within(lien).getByText(titre);
    expect(ecrit).toHaveTextContent(titre);
    expect(ecrit.className).not.toMatch(/truncate|line-clamp|whitespace-nowrap|text-ellipsis/);
    expect(ecrit.className).toContain("[overflow-wrap:anywhere]");
    // The hour stays on its own line, apart from the title.
    expect(within(lien).getByText("12:00")).toBeInTheDocument();
  });

  it("mois : un clic sur l'événement ouvre le panneau, sans quitter l'agenda", async () => {
    stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    const router = renderPage("/agenda?view=mois&date=2026-12-15");
    const grille = await screen.findByTestId("agenda-grille");
    fireEvent.click(within(grille).getByRole("link", { name: /Réunion des bénévoles/ }));
    expect(await screen.findByRole("dialog", { name: "Réunion des bénévoles" })).toBeInTheDocument();
    expect(router.state.location.pathname).toBe("/agenda");
    expect(router.state.location.search).toContain("view=mois");
    // The day cell still selects the day.
    fireEvent.click(within(grille).getByRole("button", { name: /^jeudi 3 décembre, 1 événement/ }));
    expect(screen.getByRole("region", { name: "jeudi 3 décembre" })).toBeInTheDocument();
  });

  it("année : douze mois, l'année entière en une requête, les séances d'un même événement sur une ligne", async () => {
    const seance = (id: number, jour: string) => ev(id, "Formation pro", { project_id: 8, pole: "academy", starts_at: `${jour}T08:00:00Z`, ends_at: `${jour}T16:00:00Z` });
    const ANNEE: Agenda = {
      ...SEMAINE,
      debut: "2027-01-01",
      fin: "2027-12-31",
      show: "events",
      annee: true,
      evenements: [
        ev(20, "Semisto Day", { starts_at: "2027-03-15T08:30:00Z", ends_at: "2027-03-15T15:30:00Z" }),
        seance(21, "2027-02-13"),
        seance(22, "2027-03-13"),
        seance(23, "2027-03-20"),
        ev(24, "Festival des jardins-forêts", { all_day: true, starts_at: "2027-09-11T00:00:00Z", ends_at: "2027-09-19T00:00:00Z" }),
        ev(25, "Fin d'année", { all_day: true, starts_at: "2027-12-30T00:00:00Z", ends_at: "2028-01-02T00:00:00Z" }),
      ],
      conges: [{ hub_id: 1, du: "2027-02-15", au: "2027-02-26", label: "Congé de détente" }],
    };
    const urls = stub(ANNEE);
    const router = renderPage("/agenda?view=annee&date=2027-06-01");
    const grille = await screen.findByTestId("agenda-annee");
    await waitFor(() => expect(grille).toHaveAttribute("aria-busy", "false"));
    expect(screen.getByRole("heading", { level: 1, name: "2027" })).toBeInTheDocument();
    expect(urls.some((u) => u.endsWith("/agenda?start=2027-01-01&end=2027-12-31&scope=tout&period=annee"))).toBe(true);
    expect(within(grille).getAllByRole("region")).toHaveLength(12);
    const mars = within(grille).getByRole("region", { name: "Mars 2027" });
    expect(within(mars).getAllByRole("link", { name: "Formation pro" })).toHaveLength(1);
    expect(within(mars).getByText("13, 20")).toBeInTheDocument();
    expect(within(within(grille).getByRole("region", { name: "Février 2027" })).getByText("15 au 26").parentElement).toHaveTextContent("Congé de détente · 15 au 26");
    expect(within(within(grille).getByRole("region", { name: "Septembre 2027" })).getByText("11 au 19")).toBeInTheDocument();
    expect(within(within(grille).getByRole("region", { name: "Décembre 2027" })).getByText("30 déc. au 2 janv.")).toBeInTheDocument();
    expect(within(within(grille).getByRole("region", { name: "Avril 2027" })).getByText("Rien de prévu.")).toBeInTheDocument();
    // The year view has no « Afficher » switch: it reads events only.
    expect(screen.queryByRole("button", { name: "Événements et tâches" })).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Année suivante, 2028" })).toHaveTextContent("2028");
    fireEvent.click(within(mars).getByRole("button", { name: /^Mars/ }));
    expect(router.state.location.search).toContain("view=mois");
    expect(router.state.location.search).toContain("date=2027-03-01");
    expect(screen.getByRole("heading", { level: 1 })).toHaveFocus();
  });

  it.each([
    ["avant la première séance", "2027-03-01", 31],
    ["entre deux séances", "2027-03-15", 32],
    ["le jour d'une séance", "2027-03-20", 32],
    ["une fois toutes passées", "2027-04-01", 31],
  ])("année : une ligne à plusieurs dates ouvre la prochaine séance, %s", async (_cas, date, id) => {
    const seance = (n: number, jour: string) => ev(n, "Formation pro", { project_id: 8, starts_at: `${jour}T08:00:00Z`, ends_at: `${jour}T16:00:00Z` });
    stub({ ...SEMAINE, date, debut: "2027-01-01", fin: "2027-12-31", show: "events", annee: true, evenements: [seance(31, "2027-03-13"), seance(32, "2027-03-20"), seance(33, "2027-03-27")], conges: [] });
    renderPage("/agenda?view=annee&date=2027-01-01");
    const mars = await screen.findByRole("region", { name: "Mars 2027" });
    expect(await within(mars).findByRole("link", { name: "Formation pro" })).toHaveAttribute("href", `/open/recording/${id}`);
    expect(within(mars).getByText("13, 20, 27")).toBeInTheDocument();
  });

  it.each([
    ["l'année en cours s'ouvre sur le mois actuel", "2027-10-05", 900, ["Octobre 2027"]],
    ["un mois actuel déjà en haut de l'écran ne fait rien défiler", "2027-01-05", 200, []],
    ["une autre année s'ouvre en haut", "2026-12-21", 900, []],
  ])("année : %s", async (_cas, date, top, attendu) => {
    const vus: (string | null)[] = [];
    const proto = window.HTMLElement.prototype;
    const avant = proto.scrollIntoView;
    proto.scrollIntoView = function (this: HTMLElement) {
      vus.push(this.getAttribute("aria-label"));
      // Focusing the title afterwards would scroll the page back to the top.
      expect(screen.getByRole("heading", { level: 1 })).toHaveFocus();
    };
    const cadre = vi.spyOn(proto, "getBoundingClientRect").mockReturnValue({ top } as DOMRect);
    try {
      stub({ ...SEMAINE, date, debut: "2027-01-01", fin: "2027-12-31", show: "events", annee: true, evenements: [], conges: [] });
      renderPage("/agenda?view=annee&date=2027-01-01");
      await waitFor(() => expect(screen.getByTestId("agenda-annee")).toHaveAttribute("aria-busy", "false"));
      expect(vus).toEqual(attendu);
      // The focus follows the scroll, for Tab to go on from the current month.
      const titre = attendu.length > 0 ? within(screen.getByRole("region", { name: attendu[0] })).getByRole("heading", { level: 2 }) : screen.getByRole("heading", { level: 1 });
      expect(titre).toHaveFocus();
    } finally {
      cadre.mockRestore();
      proto.scrollIntoView = avant;
    }
  });

  it("année : les flèches gardent la page et le focus en place, « Cette année » mène au mois actuel", async () => {
    vi.useFakeTimers({ toFake: ["Date"], now: new Date("2027-10-05T10:00:00Z") });
    const vus: (string | null)[] = [];
    const proto = window.HTMLElement.prototype;
    const avant = proto.scrollIntoView;
    proto.scrollIntoView = function (this: HTMLElement) {
      vus.push(this.getAttribute("aria-label"));
    };
    const cadre = vi.spyOn(proto, "getBoundingClientRect").mockReturnValue({ top: 900 } as DOMRect);
    try {
      stub();
      vi.stubGlobal("fetch", (url: string) => {
        const an = /start=(\d{4})-01-01/.exec(url)?.[1] ?? "2027";
        const agenda = { ...SEMAINE, date: "2027-10-05", debut: `${an}-01-01`, fin: `${an}-12-31`, show: "events", annee: true, evenements: [], conges: [] };
        return Promise.resolve(new Response(JSON.stringify({ agenda }), { status: 200 }));
      });
      const pret = (an: string) => waitFor(() => expect(within(screen.getByTestId("agenda-annee")).getByRole("region", { name: `Mai ${an}` })).toHaveTextContent("Rien de prévu."));
      renderPage("/agenda?view=annee&date=2028-01-01");
      await screen.findByTestId("agenda-annee");
      await pret("2028");
      const reculer = screen.getByRole("button", { name: "Année précédente, 2027" });
      reculer.focus();
      fireEvent.click(reculer);
      await pret("2027");
      expect(vus).toEqual([]);
      expect(screen.getByRole("button", { name: "Année précédente, 2026" })).toHaveFocus();
      fireEvent.click(screen.getByRole("button", { name: "Année précédente, 2026" }));
      await pret("2026");
      fireEvent.click(screen.getByRole("button", { name: "Cette année" }));
      await pret("2027");
      expect(vus).toEqual(["Octobre 2027"]);
      expect(within(screen.getByRole("region", { name: "Octobre 2027" })).getByRole("heading", { level: 2 })).toHaveFocus();
    } finally {
      cadre.mockRestore();
      proto.scrollIntoView = avant;
      vi.useRealTimers();
    }
  });

  it("année : un mois chargé liste tous ses événements", async () => {
    const beaucoup = Array.from({ length: 13 }, (_, i) => ev(100 + i, `Chantier ${i + 1}`, { project_id: 100 + i, starts_at: `2027-05-${String(i + 2).padStart(2, "0")}T08:00:00Z`, ends_at: null }));
    stub({ ...SEMAINE, debut: "2027-01-01", fin: "2027-12-31", show: "events", annee: true, evenements: beaucoup, conges: [] });
    renderPage("/agenda?view=annee&date=2027-01-01");
    const mai = await screen.findByRole("region", { name: "Mai 2027" });
    await waitFor(() => expect(within(mai).getAllByRole("link")).toHaveLength(13));
  });

  it("année : deux événements de même titre mais de pôles différents gardent chacun leur ligne", async () => {
    const reunion = (id: number, pole: string, jour: string) => ev(id, "Réunion d'équipe", { project_id: 8, pole, starts_at: `${jour}T08:00:00Z`, ends_at: null });
    stub({ ...SEMAINE, debut: "2027-01-01", fin: "2027-12-31", show: "events", annee: true, evenements: [reunion(51, "academy", "2027-03-02"), reunion(52, "design_lab", "2027-03-09")], conges: [] });
    renderPage("/agenda?view=annee&date=2027-01-01");
    expect(await screen.findAllByRole("link", { name: "Réunion d'équipe" })).toHaveLength(2);
  });

  it("année : un événement à cheval n'est listé qu'une fois, au mois où il commence (en janvier s'il vient de l'an passé)", async () => {
    const long = (id: number, titre: string, du: string, au: string) => ev(id, titre, { all_day: true, starts_at: `${du}T00:00:00Z`, ends_at: `${au}T00:00:00Z` });
    const evenements = [long(41, "Retraite", "2026-12-30", "2027-01-02"), long(42, "Résidence", "2027-02-27", "2027-03-03")];
    stub({ ...SEMAINE, debut: "2027-01-01", fin: "2027-12-31", show: "events", annee: true, evenements, conges: [] });
    renderPage("/agenda?view=annee&date=2027-01-01");
    const residence = await screen.findAllByRole("link", { name: "Résidence" });
    expect(residence).toHaveLength(1);
    expect(screen.getByRole("region", { name: "Février 2027" })).toContainElement(residence[0]!);
    expect(within(screen.getByRole("region", { name: "Janvier 2027" })).getByRole("link", { name: "Retraite" })).toBeInTheDocument();
  });

  it("année : pendant qu'une autre année charge, aucun mois ne dit « Rien de prévu » ; un échec se dit et se relance", async () => {
    const ANNEE: Agenda = { ...SEMAINE, debut: "2027-01-01", fin: "2027-12-31", show: "events", annee: true, evenements: [], conges: [] };
    stub(ANNEE);
    const servir = globalThis.fetch;
    let repondre: (r: Response) => void = () => {};
    vi.stubGlobal("fetch", (url: string, o?: RequestInit) => {
      if (url.includes("start=2028")) return new Promise<Response>((ok) => (repondre = ok));
      if (url.includes("start=2029")) return Promise.resolve(new Response("{}", { status: 422 }));
      return servir(url, o);
    });
    renderPage("/agenda?view=annee&date=2027-01-01");
    const grille = await screen.findByTestId("agenda-annee");
    await waitFor(() => expect(within(grille).getAllByText("Rien de prévu.")).toHaveLength(12));
    fireEvent.click(screen.getByRole("button", { name: "Année suivante, 2028" }));
    expect(await screen.findByRole("heading", { level: 1, name: "2028" })).toBeInTheDocument();
    expect(within(screen.getByTestId("agenda-annee")).queryByText("Rien de prévu.")).not.toBeInTheDocument();
    repondre(new Response(JSON.stringify({ agenda: { ...ANNEE, debut: "2028-01-01", fin: "2028-12-31" } }), { status: 200 }));
    await waitFor(() => expect(within(screen.getByTestId("agenda-annee")).getAllByText("Rien de prévu.")).toHaveLength(12));
    fireEvent.click(screen.getByRole("button", { name: "Année suivante, 2029" }));
    expect(await screen.findByText("Impossible de charger l'agenda.", {}, { timeout: 5000 })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });

  it("un filtre de projets arrivé par l'adresse se dit dans le bandeau, et projets=0 ne compte pas", async () => {
    stub({ ...SEMAINE, evenements: [], total: 5 });
    renderPage("/agenda?view=semaine&date=2026-12-02&projects=0");
    expect(screen.queryByRole("button", { name: /projects…/ })).not.toBeInTheDocument();
    await waitFor(() => expect(screen.getByTestId("agenda-filtre")).toHaveTextContent("0 projet sur 3"));
    cleanup();
    stub();
    renderPage("/agenda?view=semaine&date=2026-12-02&projects=5,6");
    expect(screen.queryByRole("button", { name: /projects…/ })).not.toBeInTheDocument();
    await waitFor(() => expect(screen.getByTestId("agenda-filtre")).toHaveTextContent("2 projets sur 3"));
  });
});
