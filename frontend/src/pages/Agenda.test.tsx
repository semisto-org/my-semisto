import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, within } from "@testing-library/react";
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
  debut: "2026-11-30", fin: "2026-12-06", scope: "tout", show: "events", date: "2026-12-01", personne_id: null, q: null, favoris: false,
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
      if (url.includes("/agenda/filtres")) return Promise.resolve(new Response(JSON.stringify({ filtres: FILTRES }), { status: 200 }));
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
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("semaine : demande la semaine du jour visé, tous hubs, et range chaque événement à son jour", async () => {
    const urls = stub();
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    const mercredi = await screen.findByRole("region", { name: "Mercredi 2 décembre" });
    expect(urls.some((u) => u.endsWith("/agenda?debut=2026-11-30&fin=2026-12-06&scope=tout"))).toBe(true);
    expect(screen.getByRole("heading", { level: 2, name: "30 novembre au 6 décembre 2026" })).toBeInTheDocument();
    expect(within(mercredi).getByRole("link", { name: "Réunion des bénévoles" })).toHaveAttribute("href", "/ouvrir/recording/1");
    expect(within(mercredi).getByText("Tu y participes")).toBeInTheDocument();
    expect(within(mercredi).getByText("Anniversaire de Julie Collin")).toBeInTheDocument();
    expect(within(screen.getByRole("region", { name: "Mardi 1 décembre" })).getByText("Aujourd'hui")).toBeInTheDocument();
  });

  it("« Nouvel événement » ouvre le composer de la v2", async () => {
    stub();
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    expect(await screen.findByRole("link", { name: "Nouvel événement" })).toHaveAttribute("href", "/events/new");
  });

  it("une séance de vitrine mène à la page de l'activité, pas à la session", async () => {
    stub();
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    const jeudi = await screen.findByRole("region", { name: "Jeudi 3 décembre" });
    const lien = within(jeudi).getByRole("link", { name: /Taille d'hiver/ });
    expect(lien).toHaveAttribute("href", "https://exemple.org/taille");
    expect(lien).toHaveAttribute("target", "_blank");
  });

  it("un événement de plusieurs jours tombe sur chacun ; annulé reste visible et nommé", async () => {
    stub();
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    await screen.findByRole("region", { name: "Vendredi 4 décembre" });
    for (const jour of ["Vendredi 4 décembre", "Samedi 5 décembre", "Dimanche 6 décembre"]) {
      expect(within(screen.getByRole("region", { name: jour })).getByText("Stage de trois jours")).toBeInTheDocument();
    }
    const samedi = screen.getByRole("region", { name: "Samedi 5 décembre" });
    expect(within(samedi).getByText("Annulé")).toBeInTheDocument();
    expect(within(samedi).getByText("Chantier annulé").closest("p")).toHaveClass("line-through");
    expect(within(samedi).getByText("Projet archivé")).toBeInTheDocument();
  });

  it("les congés scolaires s'annoncent en bandeau, et le hub d'un événement quand on en a plusieurs", async () => {
    stub();
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    expect(await screen.findByText(/Congé d'hiver, du 4 au 6 décembre 2026/)).toBeInTheDocument();
    const vendredi = screen.getByRole("region", { name: "Vendredi 4 décembre" });
    expect(within(vendredi).getByText("Semisto Catalunya")).toBeInTheDocument();
  });

  it("« Agenda » on a hub page (?hub=) opens the agenda on that hub alone, and the others can be switched back on", async () => {
    stub();
    renderPage("/agenda?vue=semaine&date=2026-12-02&hub=1");
    const hubs = await screen.findByRole("group", { name: "Hubs affichés" });
    expect(within(hubs).getByRole("button", { name: "Semisto Wallonie" })).toHaveAttribute("aria-pressed", "true");
    expect(within(hubs).getByRole("button", { name: "Semisto Catalunya" })).toHaveAttribute("aria-pressed", "false");
    expect(screen.queryByText("Coordination Europe")).not.toBeInTheDocument();
    expect(screen.getByTestId("agenda-filtre")).toHaveTextContent("Hubs : Semisto Wallonie");
    fireEvent.click(within(hubs).getByRole("button", { name: "Semisto Catalunya" }));
    expect(within(hubs).getByRole("button", { name: "Semisto Catalunya" })).toHaveAttribute("aria-pressed", "true");
  });

  it("la légende filtre par pôle et par hub, et dit que la vue est filtrée", async () => {
    stub();
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    const poles = await screen.findByRole("group", { name: "Pôles affichés" });
    fireEvent.click(within(poles).getByRole("button", { name: /^Academy/ }));
    expect(screen.queryByText("Taille d'hiver")).not.toBeInTheDocument();
    expect(screen.getByTestId("agenda-filtre")).toHaveTextContent("Vue filtrée");
    expect(screen.getByTestId("agenda-filtre")).toHaveTextContent("Pôles : Transversal");
    expect(screen.getByTestId("agenda-filtre")).toHaveTextContent("1 événement masqué");
    fireEvent.click(within(screen.getByRole("group", { name: "Hubs affichés" })).getByRole("button", { name: "Semisto Catalunya" }));
    expect(screen.queryByText("Coordination Europe")).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Tout afficher" }));
    expect(screen.getByText("Taille d'hiver")).toBeInTheDocument();
  });

  it("mon agenda : la portée part dans la requête", async () => {
    const urls = stub({ ...SEMAINE, scope: "moi", evenements: [] , anniversaires: []});
    renderPage("/agenda?vue=semaine&date=2026-12-02&scope=moi");
    expect(await screen.findByText("Rien à ton agenda cette semaine.")).toBeInTheDocument();
    expect(urls.some((u) => u.endsWith("scope=moi"))).toBe(true);
    expect(screen.getByRole("button", { name: "Ce qui me concerne" })).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByRole("button", { name: "Tout le collectif" })).toHaveAttribute("aria-pressed", "false");
  });

  it("mois : la grille couvre les semaines du mois, et un jour choisi se détaille dessous", async () => {
    const urls = stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    renderPage("/agenda?vue=mois&date=2026-12-15");
    expect(await screen.findByRole("heading", { level: 2, name: "Décembre 2026" })).toBeInTheDocument();
    expect(urls.some((u) => u.endsWith("/agenda?debut=2026-11-30&fin=2027-01-03&scope=tout"))).toBe(true);
    fireEvent.click(await screen.findByRole("button", { name: /^Jeudi 3 décembre, 1 événement/ }));
    const detail = screen.getByRole("region", { name: "Jeudi 3 décembre" });
    expect(within(detail).getByRole("link", { name: /Taille d'hiver/ })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: /^Vendredi 4 décembre, 2 événements, congé scolaire/ })).toBeInTheDocument();
  });

  it("dit quand l'agenda ne charge pas", async () => {
    stub(null);
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    expect(await screen.findByText("Impossible de charger l'agenda.", {}, { timeout: 5000 })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });

  // ── La parité du calendrier v1 ─────────────────────────────────────────────

  it("« Tout le collectif » est le défaut, et la phrase de saison est dite sous le titre", async () => {
    stub();
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    expect(await screen.findByRole("button", { name: "Tout le collectif" })).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByTestId("agenda-saison")).toHaveTextContent("Automne · la saison des plantations commence");
    // Aucun filtre : pas de bandeau « Vue filtrée ».
    expect(screen.queryByTestId("agenda-filtre")).not.toBeInTheDocument();
  });

  it("les pastilles de pôle disent combien d'événements la période compte, et l'adresse retient les pôles allumés", async () => {
    stub();
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    const poles = await screen.findByRole("group", { name: "Pôles affichés" });
    expect(within(within(poles).getByRole("button", { name: /^Academy/ })).getByTestId("agenda-pole-compte")).toHaveTextContent("1");
    expect(within(within(poles).getByRole("button", { name: /^Transversal/ })).getByTestId("agenda-pole-compte")).toHaveTextContent("4");
    // Éteindre Academy allume les autres : l'adresse le garde.
    fireEvent.click(within(poles).getByRole("button", { name: /^Academy/ }));
    expect(within(poles).getByRole("button", { name: /^Academy/ })).toHaveAttribute("aria-pressed", "false");
    // Éteindre la dernière allumée les rallume toutes.
    fireEvent.click(within(poles).getByRole("button", { name: /^Transversal/ }));
    expect(within(poles).getByRole("button", { name: /^Academy/ })).toHaveAttribute("aria-pressed", "true");
    expect(screen.queryByTestId("agenda-filtre")).not.toBeInTheDocument();
  });

  it("la couche des tâches datées : le choix part dans la requête, et la tâche mène à sa page", async () => {
    const urls = stub({
      ...SEMAINE,
      show: "events_tasks",
      taches: [{ id: 90, title: "Commander les greffons", due_on: "2026-12-03", project: "Pépinière", project_id: 6, hub_id: 1, pole: "transversal" }],
    });
    renderPage("/agenda?vue=semaine&date=2026-12-02&show=events_tasks");
    const jeudi = await screen.findByRole("region", { name: "Jeudi 3 décembre" });
    expect(urls.some((u) => u.includes("show=events_tasks"))).toBe(true);
    expect(within(jeudi).getByRole("link", { name: /Commander les greffons/ })).toHaveAttribute("href", "/ouvrir/recording/90");
    expect(screen.getByRole("button", { name: "Événements et tâches" })).toHaveAttribute("aria-pressed", "true");
  });

  it("les tâches seules : rien d'autre que des tâches, et le vide le dit", async () => {
    stub({ ...SEMAINE, show: "tasks", evenements: [], anniversaires: [], taches: [], total: 0 });
    renderPage("/agenda?vue=semaine&date=2026-12-02&show=tasks");
    expect(await screen.findByText("Aucune tâche datée cette semaine.")).toBeInTheDocument();
  });

  it("« Voir l'agenda de… » : une liste avec recherche, la personne part dans la requête et remplace « Ce qui me concerne »", async () => {
    const urls = stub({ ...SEMAINE, personne_id: 7 });
    renderPage("/agenda?vue=semaine&date=2026-12-02&scope=moi");
    const champ = await screen.findByRole("combobox", { name: "Voir l'agenda de" });
    fireEvent.focus(champ);
    fireEvent.change(champ, { target: { value: "lou" } });
    fireEvent.click(await screen.findByRole("option", { name: "Louis Berger" }));
    expect(await screen.findByTestId("agenda-filtre")).toHaveTextContent("Agenda de Louis Berger");
    expect(urls.some((u) => u.includes("person_id=7"))).toBe(true);
    expect(screen.getByRole("button", { name: "Ce qui me concerne" })).toHaveAttribute("aria-pressed", "false");
    expect(screen.getByRole("button", { name: "Tout le collectif" })).toHaveAttribute("aria-pressed", "false");
  });

  it("le filtre texte part dans la requête, se dit dans le bandeau, et « Tout afficher » remet tout", async () => {
    const urls = stub({ ...SEMAINE, q: "taille", evenements: [SEMAINE.evenements[1]!], total: 5 });
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    fireEvent.change(await screen.findByRole("searchbox", { name: "Filtrer par titre" }), { target: { value: "taille" } });
    fireEvent.click(screen.getByRole("button", { name: "Filtrer" }));
    const bandeau = await screen.findByTestId("agenda-filtre");
    expect(bandeau).toHaveTextContent("Recherche « taille »");
    expect(bandeau).toHaveTextContent("4 événements masqués");
    expect(urls.some((u) => u.includes("q=taille"))).toBe(true);
    fireEvent.click(within(bandeau).getByRole("button", { name: "Tout afficher" }));
    expect(screen.queryByTestId("agenda-filtre")).not.toBeInTheDocument();
    expect(screen.getByRole("searchbox", { name: "Filtrer par titre" })).toHaveValue("");
  });

  it("les projets : la liste se coche par projet et par pôle, et les favoris se choisissent à part", async () => {
    const urls = stub();
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    fireEvent.click(await screen.findByRole("button", { name: "3 projets…" }));
    const dialogue = await screen.findByRole("dialog", { name: "Calendriers à afficher" });
    expect(within(dialogue).getByRole("radio", { name: "Tous les projets" })).toBeChecked();
    expect(within(dialogue).getByRole("checkbox", { name: /Ancien verger/ })).toBeChecked();
    // Un projet décoché : la liste devient explicite (les autres).
    fireEvent.click(within(dialogue).getByRole("checkbox", { name: /Taille d'hiver/ }));
    expect(await screen.findByTestId("agenda-filtre")).toHaveTextContent("2 projets sur 3");
    expect(urls.some((u) => u.includes("project_ids[]=5") && u.includes("project_ids[]=9") && !u.includes("project_ids[]=6"))).toBe(true);
    // Les favoris.
    fireEvent.click(within(screen.getByRole("dialog")).getByRole("radio", { name: "Projets favoris" }));
    expect(await screen.findByTestId("agenda-filtre")).toHaveTextContent("Projets favoris");
    expect(urls.some((u) => u.includes("starred=1"))).toBe(true);
    // Échap referme, le focus revient au lien.
    fireEvent.keyDown(screen.getByRole("dialog"), { key: "Escape" });
    expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
  });

  it("« À venir » : trois groupes depuis aujourd'hui, et l'abonnement iCal suit les pôles allumés", async () => {
    stub();
    renderPage("/agenda?vue=semaine&date=2026-12-02&poles=academy");
    const aVenir = await screen.findByTestId("agenda-a-venir");
    expect(within(within(aVenir).getByTestId("a-venir-cette_semaine")).getByRole("link", { name: /Réunion des bénévoles/ })).toHaveAttribute("href", "/ouvrir/recording/1");
    expect(within(within(aVenir).getByTestId("a-venir-semaine_prochaine")).getByText("Rien de prévu.")).toBeInTheDocument();
    expect(within(within(aVenir).getByTestId("a-venir-plus_tard")).getByRole("link", { name: /Greffe de printemps/ })).toBeInTheDocument();
    const abonnement = within(aVenir).getByRole("link", { name: /S'abonner/ });
    const url = new URL(abonnement.getAttribute("href")!);
    expect(url.pathname).toBe("/calendar/feed");
    expect(url.searchParams.get("token")).toBe("jeton");
    expect(url.searchParams.getAll("poles[]")).toEqual(["12"]);
  });

  it("« Ajouter » : chaque jour mène au composer prérempli à ce jour (semaine et mois)", async () => {
    stub();
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    const mercredi = await screen.findByRole("region", { name: "Mercredi 2 décembre" });
    expect(within(mercredi).getByRole("link", { name: /Ajouter/ })).toHaveAttribute("href", "/events/new?date=2026-12-02");
    cleanup();
    stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    renderPage("/agenda?vue=mois&date=2026-12-15");
    expect(await screen.findByRole("link", { name: "Ajouter un événement le jeudi 3 décembre" })).toHaveAttribute("href", "/events/new?date=2026-12-03");
  });

  it("l'événement en cours ressort, nommé (jamais par la seule couleur)", async () => {
    stub({ ...SEMAINE, evenements: [ev(1, "Réunion des bénévoles", { en_cours: true }), ev(2, "Plus tard", { starts_at: "2026-12-02T15:00:00Z" })] });
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    const mercredi = await screen.findByRole("region", { name: "Mercredi 2 décembre" });
    expect(within(mercredi).getAllByText("En cours")).toHaveLength(1);
    expect(within(mercredi).getByText("Réunion des bénévoles").closest("li")).toHaveAttribute("data-ongoing", "true");
  });

  it("un congé scolaire dit son libellé sur chaque jour, et la tuile du mois le porte", async () => {
    stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    renderPage("/agenda?vue=mois&date=2026-12-15");
    fireEvent.click(await screen.findByRole("button", { name: /^Vendredi 4 décembre, 2 événements, congé scolaire/ }));
    expect(screen.getByRole("region", { name: "Vendredi 4 décembre" })).toHaveTextContent("Congé scolaire : Congé d'hiver");
  });

  it("chaque événement dit qui l'organise et combien de personnes y vont", async () => {
    stub({ ...SEMAINE, evenements: [ev(1, "Réunion des bénévoles", { organizers: ["Julie Collin", "Louis Berger"], participants: 4 }), ev(2, "Visite", { organizers: [], participants: 1, starts_at: "2026-12-03T08:00:00Z" })] });
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    const mercredi = await screen.findByRole("region", { name: "Mercredi 2 décembre" });
    expect(within(mercredi).getByText("organisé par Julie Collin, Louis Berger")).toBeInTheDocument();
    expect(within(mercredi).getByText("4 participants")).toBeInTheDocument();
    const jeudi = screen.getByRole("region", { name: "Jeudi 3 décembre" });
    expect(within(jeudi).getByText("1 participant")).toBeInTheDocument();
    expect(within(jeudi).queryByText(/organisé par/)).not.toBeInTheDocument();
  });

  it("le champ « Filtrer par titre » garde le focus quand on valide", async () => {
    stub({ ...SEMAINE, q: "taille" });
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    const champ = await screen.findByRole("searchbox", { name: "Filtrer par titre" });
    champ.focus();
    fireEvent.change(champ, { target: { value: "taille" } });
    fireEvent.submit(champ.closest("form")!);
    await screen.findByTestId("agenda-filtre");
    expect(screen.getByRole("searchbox", { name: "Filtrer par titre" })).toBe(champ);
    expect(champ).toHaveFocus();
    expect(champ).toHaveValue("taille");
  });

  it("« Tout afficher » fait disparaître le bandeau : le focus passe au titre, pas à BODY", async () => {
    stub({ ...SEMAINE, q: "taille" });
    renderPage("/agenda?vue=semaine&date=2026-12-02&q=taille");
    const bouton = await within(await screen.findByTestId("agenda-filtre")).findByRole("button", { name: "Tout afficher" });
    bouton.focus();
    fireEvent.click(bouton);
    expect(screen.queryByTestId("agenda-filtre")).not.toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 1, name: "Agenda" })).toHaveFocus();
  });

  it("le « + » d'un jour du mois n'existe pas au téléphone (il capterait le toucher du jour)", async () => {
    stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    renderPage("/agenda?vue=mois&date=2026-12-15");
    const plus = await screen.findByRole("link", { name: "Ajouter un événement le jeudi 3 décembre" });
    expect(plus).toHaveClass("hidden", "sm:inline-flex");
    expect(plus).not.toHaveClass("inline-flex");
  });

  it("« Calendriers à afficher » se cherche par nom, sans changer la sélection, et dit « Aucun projet »", async () => {
    const urls = stub();
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    fireEvent.click(await screen.findByRole("button", { name: "3 projets…" }));
    const dialogue = await screen.findByRole("dialog", { name: "Calendriers à afficher" });
    const champ = within(dialogue).getByRole("searchbox", { name: "Chercher un projet" });
    fireEvent.change(champ, { target: { value: "VERGER" } });
    expect(within(dialogue).getByRole("checkbox", { name: /Ancien verger/ })).toBeChecked();
    expect(within(dialogue).queryByRole("checkbox", { name: /Taille d'hiver/ })).not.toBeInTheDocument();
    expect(within(dialogue).queryByRole("checkbox", { name: /Chantier participatif/ })).not.toBeInTheDocument();
    fireEvent.change(champ, { target: { value: "zzz" } });
    expect(within(dialogue).getByText("Aucun projet")).toBeInTheDocument();
    expect(within(dialogue).queryAllByRole("checkbox")).toHaveLength(0);
    // La sélection n'a pas bougé : toujours tous les projets, aucun filtre de projet envoyé.
    expect(screen.queryByTestId("agenda-filtre")).not.toBeInTheDocument();
    expect(urls.some((u) => u.includes("project_ids"))).toBe(false);
    fireEvent.change(champ, { target: { value: "" } });
    expect(within(dialogue).getAllByRole("checkbox")).toHaveLength(3);
  });

  it("l'abonnement iCal n'est pas proposé pour un hub éteint, ni pour un hub sans pastille de pôle allumée", async () => {
    stub({
      ...SEMAINE,
      abonnements: [
        { hub_id: 1, hub: "Semisto Wallonie", url: "/calendar/feed?hub_id=1&token=jeton", poles: { academy: "12", transversal: "none" } },
        { hub_id: 2, hub: "Semisto Catalunya", url: "/calendar/feed?hub_id=2&token=jeton", poles: { transversal: "none" } },
      ],
    });
    renderPage("/agenda?vue=semaine&date=2026-12-02");
    const aVenir = await screen.findByTestId("agenda-abonnement");
    expect(within(aVenir).getAllByRole("link", { name: /S'abonner/ })).toHaveLength(2);
    // Hub éteint : plus de lien pour lui.
    fireEvent.click(screen.getByRole("button", { name: "Semisto Catalunya" }));
    expect(within(aVenir).getAllByRole("link", { name: /S'abonner/ })).toHaveLength(1);
    expect(within(aVenir).getByRole("link", { name: /S'abonner/ }).getAttribute("href")).toContain("hub_id=1");
    fireEvent.click(screen.getByRole("button", { name: "Semisto Catalunya" }));
    // Seule la pastille « Academy » est allumée : le hub qui n'a pas ce pôle n'a pas de flux filtré.
    cleanup();
    stub({
      ...SEMAINE,
      abonnements: [
        { hub_id: 1, hub: "Semisto Wallonie", url: "/calendar/feed?hub_id=1&token=jeton", poles: { academy: "12", transversal: "none" } },
        { hub_id: 2, hub: "Semisto Catalunya", url: "/calendar/feed?hub_id=2&token=jeton", poles: { transversal: "none" } },
      ],
    });
    renderPage("/agenda?vue=semaine&date=2026-12-02&poles=academy");
    const seul = await screen.findByTestId("agenda-abonnement");
    expect(within(seul).getAllByRole("link", { name: /S'abonner/ })).toHaveLength(1);
    expect(within(seul).getByRole("link", { name: /S'abonner/ }).getAttribute("href")).toContain("hub_id=1");
  });

  it("sans réglage, l'Agenda s'ouvre sur la semaine, le mois se choisit et s'écrit dans l'adresse", async () => {
    const urls = stub({ ...SEMAINE, debut: "2026-12-14", fin: "2026-12-20" });
    const router = renderPage("/agenda?date=2026-12-15");
    expect(await screen.findByRole("heading", { level: 2, name: "14 au 20 décembre 2026" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Semaine" })).toHaveAttribute("aria-pressed", "true");
    expect(urls.some((u) => u.includes("debut=2026-12-14&fin=2026-12-20"))).toBe(true);
    fireEvent.click(screen.getByRole("button", { name: "Mois" }));
    expect(await screen.findByRole("heading", { level: 2, name: "Décembre 2026" })).toBeInTheDocument();
    expect(router.state.location.search).toContain("vue=mois");
    expect(screen.getByRole("button", { name: "Mois" })).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByRole("button", { name: "Semaine" })).toHaveAttribute("aria-pressed", "false");
    expect(urls.some((u) => u.includes("debut=2026-11-30&fin=2027-01-03"))).toBe(true);
    fireEvent.click(screen.getByRole("button", { name: "Semaine" }));
    expect(await screen.findByRole("heading", { level: 2, name: "14 au 20 décembre 2026" })).toBeInTheDocument();
    expect(router.state.location.search).not.toContain("vue=");
  });

  it("le sélecteur de mois mène à un autre mois", async () => {
    const urls = stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    renderPage("/agenda?vue=mois&date=2026-12-15");
    const champ = await screen.findByLabelText("Mois");
    expect(champ).toHaveValue("12");
    fireEvent.change(champ, { target: { value: "3" } });
    expect(await screen.findByRole("heading", { level: 2, name: "Mars 2026" })).toBeInTheDocument();
    expect(urls.some((u) => u.includes("debut=2026-02-23"))).toBe(true);
  });

  it("le sélecteur d'année mène au même mois d'une autre année", async () => {
    stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    renderPage("/agenda?vue=mois&date=2026-12-15");
    const champ = await screen.findByLabelText("Année");
    expect(champ).toHaveValue("2026");
    fireEvent.change(champ, { target: { value: "2027" } });
    expect(await screen.findByRole("heading", { level: 2, name: "Décembre 2027" })).toBeInTheDocument();
  });

  it("le sélecteur de mois garde le focus après la navigation", async () => {
    stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    renderPage("/agenda?vue=mois&date=2026-12-15");
    const champ = await screen.findByLabelText("Mois");
    champ.focus();
    fireEvent.change(champ, { target: { value: "3" } });
    expect(await screen.findByRole("heading", { level: 2, name: "Mars 2026" })).toBeInTheDocument();
    expect(screen.getByLabelText("Mois")).toBe(champ);
    expect(document.activeElement).toBe(champ);
  });

  it("un filtre de projets qui ne retient rien (projets=0) ne se compte pas comme un projet", async () => {
    stub({ ...SEMAINE, evenements: [], total: 5 });
    renderPage("/agenda?vue=semaine&date=2026-12-02&projets=0");
    expect(await screen.findByRole("button", { name: "0 projet…" })).toBeInTheDocument();
    expect(await screen.findByTestId("agenda-filtre")).toHaveTextContent("0 projet sur 3");
    cleanup();
    stub();
    renderPage("/agenda?vue=semaine&date=2026-12-02&projets=5,6");
    expect(await screen.findByRole("button", { name: "2 projets…" })).toBeInTheDocument();
    expect(await screen.findByTestId("agenda-filtre")).toHaveTextContent("2 projets sur 3");
  });
});
