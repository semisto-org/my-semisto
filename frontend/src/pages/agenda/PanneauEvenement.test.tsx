import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { Agenda, Evenement } from "../../api/agenda";
import type { MeetingPage } from "../../api/meetings";
import { makeQueryClient, routes } from "../../app/App";

// #381 : un clic ou Entrée sur un événement ouvre le panneau latéral sans quitter la semaine. Le panneau lit la
// page de l'événement dans le hub de l'événement, et n'en montre jamais plus qu'elle.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 2, name: "Semisto Bruxelles", role: "member", default: false }],
    grants: [],
  },
};

const ev = (id: number, title: string, extra: Partial<Evenement> = {}): Evenement => ({
  id, title, starts_at: "2026-12-02T09:00:00Z", ends_at: "2026-12-02T11:00:00Z", all_day: false, location: "Les 4 Sources",
  cancelled: false, project: "Chantier participatif", project_id: 5, archived: false, hub_id: 1, pole: "transversal",
  organizers: ["Julie Collin"], participants: 2, people_count: 2, mine: false, organizes: false, openable: true, website_url: null, en_cours: false, ...extra,
});

const AGENDA: Agenda = {
  debut: "2026-11-30", fin: "2026-12-06", scope: "tout", show: "events", date: "2026-12-02", personne_id: null, q: null, favoris: false,
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Bruxelles" }],
  poles: [{ key: "transversal", label: "Transversal", color: "#5b5781" }, { key: "academy", label: "Academy", color: "#b01a19" }],
  evenements: [
    ev(1, "Réunion des bénévoles"),
    ev(2, "Coordination Europe", { hub_id: 2, starts_at: "2026-12-03T09:00:00Z", ends_at: "2026-12-03T10:00:00Z" }),
    ev(3, "Taille d'hiver", { pole: "academy", openable: false, website_url: "https://www.exemple.org/taille", starts_at: "2026-12-04T09:00:00Z", ends_at: "2026-12-04T11:00:00Z" }),
  ],
  taches: [], conges: [], anniversaires: [], total: 3,
  a_venir: { cette_semaine: [], semaine_prochaine: [], plus_tard: [] },
  abonnements: [],
};

const page = (id: number, extra: Partial<MeetingPage> = {}) =>
  ({
    id, title: id === 1 ? "Réunion des bénévoles" : "Coordination Europe", url_v1: `/schedule_entries/${id}`,
    project: { id: 5, name: "Chantier participatif", url: "/app/projects/5" },
    when_label: "mercredi 2 décembre 2026, 10 h 00 à 12 h 00", location: "Les 4 Sources", video_url: null,
    notes_html: "<div>Apporter des gants.</div>", cancelled: null, can_write: true, can_organize: true,
    organizers: ["Julie Collin"], participants: ["Julie Collin", "Louis Berger"], attendees: [],
    event: { ics_url: `/schedule_entries/${id}/ical`, google_sync: null, page: null, can_create_page: false, registrations: null, logistics: null, can_cancel: false, can_reinstate: false, can_resync_google: false, can_delete: true, in_series: false },
    ...extra,
  }) as MeetingPage;

let appels: { url: string; method: string; hub: string | null }[] = [];
function stub(pages: Record<number, MeetingPage | number> = { 1: page(1), 2: page(2) }, suppression = 204, agenda: Agenda = AGENDA) {
  appels = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = new Headers(init.headers);
      appels.push({ url, method: init.method ?? "GET", hub: headers.get("X-Hub-Id") });
      const ok = (corps: unknown, status = 200) => Promise.resolve(new Response(status === 204 ? null : JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.includes("/agenda/filters")) return ok({ filtres: { personnes: [], projets: [] } });
      if (url.includes("/agenda")) return ok({ agenda });
      const m = url.match(/\/my\/meetings\/(\d+)$/);
      if (m) {
        const p = pages[Number(m[1])];
        return typeof p === "number" ? ok({ error: { code: "not_found" } }, p) : ok({ meeting: p });
      }
      if (/\/recordings\/\d+\/schedule_entry/.test(url) && init.method === "DELETE") return ok(suppression === 204 ? null : { error: { code: "refused" } }, suppression);
      return ok({}, 404);
    }),
  );
}

function renderPage(entree = "/agenda?view=semaine&date=2026-12-02") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

// « ··· » à gauche de « Fermer » : Modifier et Supprimer.
async function ouvrirMenu(panneau: HTMLElement) {
  fireEvent.click(await within(panneau).findByRole("button", { name: "Autres actions" }));
  return screen.getByRole("menu", { name: "Autres actions" });
}

describe("Agenda, panneau d'un événement", () => {
  beforeEach(() => {
    vi.stubGlobal("matchMedia", (q: string) => ({ matches: q.includes("min-width"), media: q, addEventListener: () => {}, removeEventListener: () => {} }));
  });
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("un clic ouvre le panneau sans quitter l'agenda : titre, quand, lieu, participants, notes, actions", async () => {
    stub();
    const router = renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog", { name: "Réunion des bénévoles" });
    expect(router.state.location.pathname).toBe("/agenda");
    // Les heures comme la grille (« 10:00 »), pas comme la page (« 10 h 00 »).
    expect(within(panneau).getByText("mercredi 2 décembre")).toBeInTheDocument();
    expect(within(panneau).getByText("10:00 à 12:00")).toBeInTheDocument();
    expect(await within(panneau).findByText("Les 4 Sources")).toBeInTheDocument();
    // Le projet reste dans la charge API ; le tiroir ne l'affiche plus (comme l'entête Meeting).
    expect(within(panneau).queryByText("Chantier participatif")).toBeNull();
    expect(within(panneau).queryByText("Projet")).toBeNull();
    expect(within(panneau).getByText("2 participants")).toBeInTheDocument();
    expect(within(panneau).getByRole("list", { name: "Julie Collin, Louis Berger" })).toBeInTheDocument();
    expect(within(panneau).getByText("Apporter des gants.")).toBeInTheDocument();
    expect(within(panneau).queryByTestId("panneau-en-cours")).toBeNull();
    // Hors mode réunion : pas d'ordre du jour dans le tiroir. Pas de .ics non plus.
    expect(within(panneau).queryByTestId("panneau-ordre-du-jour")).toBeNull();
    expect(within(panneau).queryByTestId("panneau-ics")).toBeNull();
    expect(within(panneau).queryByRole("link", { name: /Ajouter à mon agenda/ })).toBeNull();
    // Pas de durée totale : les heures la disent.
    expect(within(panneau).queryByText(/· 2 h/)).toBeNull();
    // Le pied ne porte que « Voir le détail », toute la largeur ; Modifier et Supprimer sont dans « ··· ».
    const pied = within(panneau).getByTestId("panneau-pied");
    expect(within(pied).getAllByRole("link").map((a) => a.textContent)).toEqual(["Voir le détail"]);
    expect(within(pied).queryByRole("button")).toBeNull();
    expect(within(pied).getByRole("link", { name: "Voir le détail" })).toHaveAttribute("href", "/events/1");
    expect(within(pied).getByRole("link", { name: "Voir le détail" }).className).toContain("w-full");
    const menu = await ouvrirMenu(panneau);
    expect(within(menu).getAllByRole("menuitem").map((a) => a.textContent)).toEqual(["Modifier", "Supprimer…"]);
    expect(within(menu).getByRole("menuitem", { name: "Modifier" })).toHaveAttribute("href", "/events/1/edit");
    fireEvent.keyDown(menu, { key: "Escape" });
    expect(screen.queryByRole("menu")).toBeNull();
    expect(screen.getByRole("dialog", { name: "Réunion des bénévoles" })).toBeInTheDocument();
    fireEvent.click(within(pied).getByRole("link", { name: "Voir le détail" }));
    expect(router.state.location.pathname).toBe("/events/1");
  });

  it("une réunion en cours : le tiroir le dit avec le point vert", async () => {
    const agenda = {
      ...AGENDA,
      evenements: [ev(1, "Réunion des bénévoles", { en_cours: true }), ...AGENDA.evenements.slice(1)],
    };
    stub({ 1: page(1, { meeting_mode: true, status: "running", started_at: "2026-12-02T09:00:00Z" }), 2: page(2) }, 204, agenda);
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog", { name: /Réunion des bénévoles/ });
    const badge = within(panneau).getByTestId("panneau-en-cours");
    expect(badge).toHaveTextContent("En cours");
    expect(badge.querySelector(".agenda-en-cours-point")).toBeTruthy();
  });

  it("une réunion : l'ordre du jour apparaît dans le tiroir (points et pause)", async () => {
    stub({
      1: page(1, {
        meeting_mode: true,
        agenda: [
          { id: 10, kind: "point", title: "Budget 2027", duration_minutes: 20, owner: "Julie Collin", owner_id: 2, state: "covered", description_html: null, note_html: null },
          { id: 11, kind: "pause", title: "Pause", duration_minutes: 10, owner: null, owner_id: null, state: "pause", description_html: null, note_html: null },
          { id: 12, kind: "point", title: "Prochain chantier", duration_minutes: 15, owner: null, owner_id: null, state: "pending", description_html: null, note_html: null },
        ],
      }),
      2: page(2),
    });
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog", { name: "Réunion des bénévoles" });
    const ordre = await within(panneau).findByTestId("panneau-ordre-du-jour");
    expect(within(ordre).getByRole("heading", { name: "Ordre du jour" })).toBeInTheDocument();
    const liste = within(ordre).getByTestId("panneau-ordre-du-jour-liste");
    expect(within(liste).getAllByTestId("panneau-ordre-point").map((li) => li.textContent)).toEqual(["1Budget 202720 min", "2Prochain chantier15 min"]);
    expect(within(liste).getByTestId("panneau-ordre-pause")).toHaveTextContent("Pause10 min");
    expect(within(ordre).getByTestId("panneau-ordre-total")).toHaveTextContent("2 points · 45 min");
    // Les gestes de « ··· » restent intacts.
    const menu = await ouvrirMenu(panneau);
    expect(within(menu).getByRole("menuitem", { name: "Supprimer…" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Modifier" })).toBeInTheDocument();
  });

  it("une réunion passée avec compte rendu : son résumé, au-dessus de l'ordre du jour", async () => {
    stub({
      1: page(1, {
        meeting_mode: true,
        agenda: [{ id: 10, kind: "point", title: "Budget 2027", duration_minutes: 20, owner: null, owner_id: null, state: "covered", description_html: null, note_html: null }],
        recap_summary: { text: "On a voté le budget.\n\nLe chantier est fixé.", paragraphs: ["On a voté le budget.", "Le chantier est fixé."], by_hand: false, edited_by: null, written_at: null },
      }),
      2: page(2),
    });
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog", { name: "Réunion des bénévoles" });
    const resume = await within(panneau).findByTestId("panneau-resume");
    expect(within(resume).getByRole("heading", { name: "Résumé du compte rendu" })).toBeInTheDocument();
    expect(within(resume).getByText("Le chantier est fixé.")).toBeInTheDocument();
    const ordre = within(panneau).getByTestId("panneau-ordre-du-jour");
    expect(resume.compareDocumentPosition(ordre) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it("une réunion sans points : état vide discret ; un événement hors réunion : pas de bloc", async () => {
    stub({
      1: page(1, { meeting_mode: true, agenda: [] }),
      2: page(2, { meeting_mode: false, agenda: [{ id: 99, kind: "point", title: "Ne doit pas apparaître", duration_minutes: 5, owner: null, owner_id: null, state: "pending", description_html: null, note_html: null }] }),
    });
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    let panneau = await screen.findByRole("dialog", { name: "Réunion des bénévoles" });
    const ordre = await within(panneau).findByTestId("panneau-ordre-du-jour");
    expect(within(ordre).getByText("Pas encore d'ordre du jour.")).toBeInTheDocument();
    expect(within(ordre).queryByTestId("panneau-ordre-du-jour-liste")).toBeNull();
    fireEvent.click(within(panneau).getByTestId("panneau-fermer"));

    fireEvent.click(await screen.findByRole("link", { name: /^Coordination Europe/ }));
    panneau = await screen.findByRole("dialog", { name: "Coordination Europe" });
    await within(panneau).findByText("Les 4 Sources");
    expect(within(panneau).queryByText("Chantier participatif")).toBeNull();
    expect(within(panneau).queryByTestId("panneau-ordre-du-jour")).toBeNull();
    expect(within(panneau).queryByText("Ne doit pas apparaître")).toBeNull();
  });

  it("avec un lieu de formation géolocalisé : son nom, son adresse, la carte et le lien vers la carte complète", async () => {
    const lieu = { name: "Verger des Tilleuls", address: "Rue du Verger 12, 5000 Namur", latitude: 50.4669, longitude: 4.8675 };
    // Le lieu saisi diffère du lieu de formation : les deux restent écrits, la carte montre le lieu de formation.
    stub({ 1: page(1, { location: "Salle polyvalente", training_location: lieu }), 2: page(2) });
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog", { name: "Réunion des bénévoles" });
    const carte = await within(panneau).findByRole("region", { name: "Lieu de formation" });
    expect(within(carte).getByText("Verger des Tilleuls")).toBeInTheDocument();
    expect(within(carte).getByText("Rue du Verger 12, 5000 Namur")).toBeInTheDocument();
    expect(within(carte).getByRole("group", { name: "Carte : Verger des Tilleuls" })).toBeInTheDocument();
    const itineraire = within(carte).getByRole("link", { name: "Itinéraire vers Verger des Tilleuls sur Google Maps (nouvel onglet)" });
    expect(itineraire).toHaveAttribute("href", "https://www.google.com/maps/dir/?api=1&destination=50.466900,4.867500");
    expect(itineraire).toHaveAttribute("target", "_blank");
    expect(itineraire).toHaveAttribute("rel", "noreferrer noopener");
    expect(within(panneau).getByText("Salle polyvalente")).toBeInTheDocument();
    // Un seul itinéraire : celui des coordonnées.
    expect(within(panneau).queryByTestId("panneau-itineraire")).toBeNull();
  });

  it("la carte Leaflet se monte dans le panneau, sans préfixe d'attribution, et disparaît à la fermeture", async () => {
    stub({ 1: page(1, { training_location: { name: "Verger des Tilleuls", address: null, latitude: 50.4669, longitude: 4.8675 } }), 2: page(2) });
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog", { name: "Réunion des bénévoles" });
    const toile = await within(panneau).findByTestId("panneau-carte-toile");
    await waitFor(() => expect(toile).toHaveClass("leaflet-container"));
    expect(toile.querySelectorAll(".leaflet-control-zoom a")).toHaveLength(2);
    const osm = toile.querySelector<HTMLAnchorElement>(".leaflet-control-attribution a");
    expect(osm).toHaveAttribute("target", "_blank");
    expect(osm).toHaveAttribute("rel", "noreferrer noopener");
    expect(toile.querySelector(".leaflet-control-attribution")?.textContent).toBe("© OpenStreetMap");
    fireEvent.click(within(panneau).getByTestId("panneau-fermer"));
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    expect(document.querySelector(".leaflet-container")).toBeNull();
  });

  it("sans lieu de formation géolocalisé : pas de carte, le lieu reste du texte ; sans adresse, pas de ligne vide", async () => {
    stub({ 1: page(1, { training_location: null }), 2: page(2, { training_location: { name: "Mas des Oliviers", address: null, latitude: 41.4, longitude: 2.17 } }) });
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    let panneau = await screen.findByRole("dialog", { name: "Réunion des bénévoles" });
    await within(panneau).findByText("Apporter des gants.");
    expect(within(panneau).getByText("Les 4 Sources")).toBeInTheDocument();
    expect(within(panneau).queryByTestId("panneau-carte")).toBeNull();
    // Sans carte, l'itinéraire part du lieu saisi en texte.
    expect(within(panneau).getByRole("link", { name: "Itinéraire vers Les 4 Sources sur Google Maps (nouvel onglet)" })).toHaveAttribute(
      "href",
      "https://www.google.com/maps/dir/?api=1&destination=Les%204%20Sources",
    );
    fireEvent.click(within(panneau).getByTestId("panneau-fermer"));
    fireEvent.click(await screen.findByRole("link", { name: /^Coordination Europe/ }));
    panneau = await screen.findByRole("dialog", { name: "Coordination Europe" });
    expect(await within(panneau).findByTestId("panneau-carte-nom")).toHaveTextContent("Mas des Oliviers");
    expect(within(panneau).queryByTestId("panneau-carte-adresse")).toBeNull();
  });

  it("la page est lue dans le hub de l'événement ; ailleurs que le hub courant, pas de « Modifier »", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Coordination Europe/ }));
    const panneau = await screen.findByRole("dialog", { name: "Coordination Europe" });
    await within(panneau).findByText("Les 4 Sources");
    expect(within(panneau).queryByText("Chantier participatif")).toBeNull();
    expect(appels.find((a) => a.url.endsWith("/my/meetings/2"))?.hub).toBe("2");
    expect(within(panneau).queryByRole("link", { name: "Modifier" })).toBeNull();
    const menu = await ouvrirMenu(panneau);
    expect(within(menu).queryByRole("menuitem", { name: "Modifier" })).toBeNull();
    expect(within(panneau).queryByTestId("panneau-ics")).toBeNull();
    // Another hub: the door sets the session hub, then the event page.
    expect(within(panneau).getByRole("link", { name: "Voir le détail" })).toHaveAttribute("href", "/open/recording/2");
  });

  it("sans droit d'écrire ni de supprimer, ni « Modifier » ni « Supprimer » ; sans ligne, pas de liste vide", async () => {
    stub({ 1: page(1, { can_write: false, project: null, location: null, organizers: [], participants: [], event: { ...page(1).event, can_delete: false } }) });
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog");
    await within(panneau).findByText("Apporter des gants.");
    expect(within(panneau).queryByRole("link", { name: "Modifier" })).toBeNull();
    expect(within(panneau).queryByRole("button", { name: /Supprimer/ })).toBeNull();
    // Rien à y mettre : pas de « ··· ».
    expect(within(panneau).queryByRole("button", { name: "Autres actions" })).toBeNull();
    expect(panneau.querySelector("dl")).toBeNull();
  });

  it("« Supprimer » ouvre une modale ; « Supprimer » y supprime et referme le panneau", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog");
    fireEvent.click(within(await ouvrirMenu(panneau)).getByRole("menuitem", { name: "Supprimer…" }));
    const modale = screen.getByRole("alertdialog", { name: "Supprimer cet événement ?" });
    expect(document.activeElement).toBe(within(modale).getByRole("button", { name: "Annuler" }));
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);
    fireEvent.click(within(modale).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    const del = appels.find((a) => a.method === "DELETE");
    expect(del?.url).toContain("/recordings/1/schedule_entry?recurring_scope=this");
    expect(del?.hub).toBe("1");
  });

  it("Échap dans la modale ferme la modale seulement, et le focus revient à « ··· » ; « Annuler » aussi", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog");
    const supprimer = await within(panneau).findByRole("button", { name: "Autres actions" });
    fireEvent.click(within(await ouvrirMenu(panneau)).getByRole("menuitem", { name: "Supprimer…" }));
    fireEvent.keyDown(screen.getByRole("alertdialog"), { key: "Escape" });
    expect(screen.queryByRole("alertdialog")).toBeNull();
    expect(screen.getByRole("dialog", { name: "Réunion des bénévoles" })).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toBe(supprimer));
    fireEvent.click(within(await ouvrirMenu(panneau)).getByRole("menuitem", { name: "Supprimer…" }));
    fireEvent.click(within(screen.getByRole("alertdialog")).getByRole("button", { name: "Annuler" }));
    expect(screen.queryByRole("alertdialog")).toBeNull();
    await waitFor(() => expect(document.activeElement).toBe(supprimer));
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);
  });

  it("une suppression refusée le dit, garde le panneau et rend le focus à « ··· »", async () => {
    stub(undefined, 422);
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog");
    const supprimer = await within(panneau).findByRole("button", { name: "Autres actions" });
    fireEvent.click(within(await ouvrirMenu(panneau)).getByRole("menuitem", { name: "Supprimer…" }));
    fireEvent.click(within(screen.getByRole("alertdialog")).getByRole("button", { name: "Supprimer" }));
    expect(await within(panneau).findByRole("alert")).toHaveTextContent("Rien n'a été supprimé.");
    expect(screen.queryByRole("alertdialog")).toBeNull();
    await waitFor(() => expect(document.activeElement).toBe(supprimer));
  });

  it("une série : la portée se choisit dans la modale", async () => {
    stub({ 1: page(1, { event: { ...page(1).event, in_series: true } }) });
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog");
    fireEvent.click(within(await ouvrirMenu(panneau)).getByRole("menuitem", { name: "Supprimer…" }));
    const modale = screen.getByRole("alertdialog", { name: "Supprimer quoi ?" });
    expect(within(modale).getAllByRole("radio").map((r) => r.closest("label")?.textContent)).toEqual(["Cet événement", "Celui-ci et les suivants", "Toute la série"]);
    expect(within(modale).getByRole("radio", { name: "Cet événement" })).toBeChecked();
    fireEvent.click(within(modale).getByRole("radio", { name: "Celui-ci et les suivants" }));
    fireEvent.click(within(modale).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(appels.find((a) => a.method === "DELETE")?.url).toContain("recurring_scope=following"));
  });

  it("« Fermer » referme le panneau ; une page refusée le dit et garde « Voir le détail »", async () => {
    stub({ 1: 404 });
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog");
    expect(await within(panneau).findByRole("alert")).toHaveTextContent("ne s'ouvre pas ici");
    expect(within(panneau).getByRole("link", { name: "Voir le détail" })).toHaveAttribute("href", "/events/1");
    fireEvent.click(within(panneau).getByRole("button", { name: "Fermer" }));
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("un clic modifié (nouvel onglet) garde le lien ; une séance vitrine garde sa page publique", async () => {
    stub();
    renderPage();
    const lien = await screen.findByRole("link", { name: /^Réunion des bénévoles/ });
    fireEvent.click(lien, { metaKey: true });
    expect(screen.queryByRole("dialog")).toBeNull();
    const vitrine = screen.getByRole("link", { name: /^Taille d'hiver/ });
    expect(vitrine).toHaveAttribute("target", "_blank");
    fireEvent.click(vitrine);
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("après un clic souris (le lien n'a pas reçu le focus), Échap rend le focus à l'événement", async () => {
    stub();
    renderPage();
    const lien = await screen.findByRole("link", { name: /^Réunion des bénévoles/ });
    // Safari et Firefox sur macOS ne focalisent pas un lien cliqué : le focus est ailleurs.
    expect(document.activeElement).not.toBe(lien);
    fireEvent.click(lien);
    const panneau = await screen.findByRole("dialog");
    fireEvent.keyDown(panneau, { key: "Escape" });
    expect(screen.queryByRole("dialog")).toBeNull();
    await waitFor(() => expect(document.activeElement).toBe(lien));
  });

  it("au téléphone, la liste ouvre le même panneau (plein écran)", async () => {
    vi.stubGlobal("matchMedia", (q: string) => ({ matches: false, media: q, addEventListener: () => {}, removeEventListener: () => {} }));
    stub();
    renderPage();
    const mercredi = await screen.findByRole("region", { name: "mercredi 2 décembre" });
    fireEvent.click(within(mercredi).getByRole("link", { name: /Réunion des bénévoles/ }));
    expect(await screen.findByRole("dialog", { name: "Réunion des bénévoles" })).toBeInTheDocument();
  });

  it("la vue Mois ouvre le même panneau", async () => {
    stub();
    const router = renderPage("/agenda?view=mois&date=2026-12-02");
    const grille = await screen.findByTestId("agenda-grille");
    fireEvent.click(within(grille).getByRole("link", { name: /Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog", { name: "Réunion des bénévoles" });
    expect(router.state.location.pathname).toBe("/agenda");
    expect(router.state.location.search).toContain("view=mois");
    await within(panneau).findByText("Les 4 Sources");
    expect(within(panneau).queryByText("Chantier participatif")).toBeNull();
    const detail = within(panneau).getByRole("link", { name: "Voir le détail" });
    expect(detail).toHaveAttribute("href", "/events/1");
    fireEvent.click(detail);
    expect(router.state.location.pathname).toBe("/events/1");
  });
});
