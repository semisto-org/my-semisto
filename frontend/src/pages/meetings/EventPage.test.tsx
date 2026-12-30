import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MeetingPage } from "../../api/meetings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const EVENT: MeetingPage = {
  id: 40,
  title: "Chantier participatif",
  url_v1: "/schedule_entries/40",
  project: { id: 11, name: "Chantiers", url: "/app/projects/11" },
  when_label: "samedi 12 décembre 2026, 9 h 00 à 16 h 00",
  location: "Le verger",
  training_location: null,
  video_url: null,
  meeting_link_offer: null,
  meet_presence: false,
  notes_html: "<div>Prévoir des bottes.</div>",
  cancelled: null,
  meeting_mode: false,
  can_organize: false,
  can_write: true,
  owner_options: [],
  people: [],
  status: null,
  type: null,
  previous: null,
  next: null,
  organizers: [],
  participants: [],
  attendees: [],
  agenda: [],
  meeting_notes: [],
  actions: [],
  my_note: null,
  task_targets: null,
  minutes: null,
  minutes_gestures: null,
  creator: "Léa Martin", created_at: null, recurrence_label: null, ended_times: null, type_links: [], last_time: null, transcript: null,
  comments: [], can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
  subscription: { sentence: "Personne ne sera prévenu quand quelqu'un commentera.", subscribers: [], subscribed: false, can_subscribe: false, candidates: [] },
  event: {
    ics_url: "/schedule_entries/40/ical",
    google_sync: { state: "synced", label: "Dans Google Agenda", url: "https://calendar.exemple.org/e/1" },
    page: null,
    can_create_page: true,
    registrations: { form: true, open: true, status_label: "Inscriptions ouvertes", count: 3, url: "/app/events/40/registrations?hub=1" },
    logistics: null,
    can_cancel: false,
    can_reinstate: false,
    can_resync_google: false,
  },
};

type Call = { url: string; method: string; body?: string };

// `apres` : la fiche relue après une écriture réussie.
function stub(meeting: MeetingPage, writings: Record<string, unknown> = {}, after?: MeetingPage) {
  const calls: Call[] = [];
  let read = meeting;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: typeof init?.body === "string" ? init.body : undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const path = url.replace(/^\/api\/v1/, "");
      if (method !== "GET") {
        if (!(path in writings)) return ok({ error: { code: "not_found" } }, 404);
        const body = writings[path];
        if (body && typeof body === "object" && "error" in body) return ok(body, 502);
        if (after) read = after;
        return ok(body, 201);
      }
      if (path === "/my/meetings/40") return ok({ meeting: read });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { calls };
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

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("La fiche d'un événement (v2)", () => {
  it("lien direct #comment-<id> (LienV2) : défilement et focus sur le commentaire du fil", async () => {
    const scrolled = vi.fn();
    Element.prototype.scrollIntoView = scrolled;
    const comment = (id: number, author: string) => ({
      id, body_html: "<div>Bravo</div>", boosts: [], can_boost: false, can_edit: false, can_trash: false, bookmarked: false, notified: [],
      author, created_at: "2026-12-01T10:00:00Z", created_label: "1 déc.", voice_note: false,
    });
    stub({ ...EVENT, comments: [comment(501, "Julie Exemple"), comment(502, "Léa Martin")] });
    renderPage("/events/40#comment-502");
    await waitFor(() => expect(document.activeElement?.id).toBe("comment-502"));
    expect(scrolled).toHaveBeenCalledTimes(1);
  });

  it("se lit comme un événement : fil d'Ariane, date, Google Agenda, inscriptions, sans .ics", async () => {
    stub(EVENT);
    renderPage("/events/40");
    expect(await screen.findByRole("heading", { level: 1, name: "Chantier participatif" })).toBeInTheDocument();
    const ariane = screen.getByRole("navigation", { name: /fil d'ariane/i });
    expect(ariane).toHaveTextContent("Agenda");
    expect(ariane).not.toHaveTextContent("Types de réunions");
    expect(screen.getByTestId("meeting-header-facts")).toHaveTextContent("samedi 12 décembre 2026");
    expect(screen.getByTestId("meeting-facts")).not.toHaveTextContent("Projet");
    expect(screen.queryByRole("link", { name: "Chantiers" })).toBeNull();
    expect(screen.queryByTestId("event-ics")).toBeNull();
    expect(screen.queryByRole("link", { name: /Ajouter à mon agenda/ })).toBeNull();
    expect(screen.getByTestId("meeting-facts")).toHaveTextContent("Google Agenda");
    expect(screen.getByTestId("event-google-sync")).toHaveTextContent("Dans Google Agenda");
    expect(screen.getByTestId("event-registrations")).toHaveTextContent("Inscriptions ouvertes · 3 inscriptions");
    expect(screen.getByRole("link", { name: "Voir les inscriptions" })).toHaveAttribute("href", "/events/40/registrations?hub=1");
    expect(screen.queryByTestId("meeting-v1")).toBeNull();
    expect(screen.queryByRole("list", { name: "Gestes sur l'événement" })).toBeNull();
    expect(screen.queryByTestId("event-logistics")).toBeNull();
  });

  it("inscriptions publiques activées mais fermées : le bandeau reste, avec Voir les inscriptions", async () => {
    stub({
      ...EVENT,
      event: {
        ...EVENT.event,
        registrations: {
          form: true,
          open: false,
          status_label: "Événement passé : inscriptions fermées",
          count: 2,
          url: "/app/events/40/registrations?hub=1",
        },
      },
    });
    renderPage("/events/40");
    expect(await screen.findByTestId("event-registrations")).toHaveTextContent("Événement passé : inscriptions fermées · 2 inscriptions");
    expect(screen.getByRole("link", { name: "Voir les inscriptions" })).toHaveAttribute("href", "/events/40/registrations?hub=1");
    expect(screen.queryByRole("button", { name: "Ouvrir les inscriptions publiques" })).toBeNull();
  });

  it("inscriptions publiques désactivées : ni bandeau ni Voir les inscriptions", async () => {
    stub({
      ...EVENT,
      event: { ...EVENT.event, registrations: { form: false, can_open: false } },
    });
    renderPage("/events/40");
    expect(await screen.findByRole("heading", { level: 1, name: "Chantier participatif" })).toBeInTheDocument();
    expect(screen.queryByTestId("event-registrations")).toBeNull();
    expect(screen.queryByRole("link", { name: "Voir les inscriptions" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Ouvrir les inscriptions publiques" })).toBeNull();
  });

  it("heures pointées : les rattachées et les présumées restent séparées, Modifier seulement sur les siennes", async () => {
    const row = (id: number, user_id: number, who: string, extra: object = {}) => ({
      id, user_id, who, date_label: "12 déc. 2026", worked_on: "2026-12-12", on_event_day: true, note: null, hours: 2, hours_label: "2 h",
      nature: "billable" as const, nature_label: "facturable", kilometers: 0, kilometers_label: null, mine: false, ...extra,
    });
    stub({
      ...EVENT,
      timesheets: {
        section: true, linked_in_participants: false, count: 2, hours_label: "3,5 h", total_label: "2 lignes · 3,5 h",
        linked: [row(1, 1, "Léa Martin", { mine: true, note: "Chantier" }), row(2, 2, "Sam Exemple", { hours_label: "1,5 h", nature_label: "bénévole", kilometers_label: "12 km" })],
        presumed: [row(3, 2, "Sam Exemple", { hours_label: "8 h", note: "Ailleurs", mine: false })],
        presumed_hint: "1 ligne présumée : même projet, même jour, rattachée à aucun événement. Une présomption, pas un lien.",
        delete_hint: "Supprimer cet événement ne supprime aucune heure.",
        people: [],
      },
    });
    renderPage("/events/40");
    const section = await screen.findByTestId("event-timesheets-section");
    expect(section).toHaveTextContent("2 lignes · 3,5 h");
    const rows = within(screen.getByTestId("event-timesheets-linked")).getAllByTestId("event-timesheet-row");
    expect(rows).toHaveLength(2);
    expect(rows[0]).toHaveTextContent("Léa Martin");
    expect(rows[1]).toHaveTextContent("12 km");
    expect(within(section).getAllByTestId("event-timesheet-edit")).toHaveLength(1);
    expect(within(rows[0]!).getByRole("link", { name: /Modifier/ })).toHaveAttribute("href", "/timesheets/1/edit?return_to=40");
    const presumed = screen.getByTestId("event-timesheets-presumed");
    expect(presumed).toHaveTextContent("Une présomption, pas un lien");
    expect(within(presumed).getAllByTestId("event-timesheet-presumed-row")).toHaveLength(1);
    expect(screen.getByTestId("event-timesheets-delete-hint")).toHaveTextContent("ne supprime aucune heure");
  });

  it("heures pointées : un événement passé sans ligne le dit, et un événement à venir n'affiche rien", async () => {
    const empty = { section: true, linked_in_participants: false, count: 0, hours_label: "0 h", total_label: null, linked: [], presumed: [], presumed_hint: null, delete_hint: "x", people: [] };
    stub({ ...EVENT, timesheets: empty });
    renderPage("/events/40");
    expect(await screen.findByTestId("event-timesheets-empty")).toHaveTextContent("Aucune ligne d'heures n'est rattachée");
    cleanup();
    stub({ ...EVENT, timesheets: null });
    renderPage("/events/40");
    await screen.findByRole("heading", { level: 1, name: "Chantier participatif" });
    expect(screen.queryByTestId("event-timesheets-section")).toBeNull();
  });

  it("heures pointées : réunion terminée, les heures vivent sur la ligne de chacun", async () => {
    stub({
      ...EVENT,
      meeting_mode: true,
      status: "ended",
      timesheets: {
        section: false, linked_in_participants: true, linked: [], presumed: [], count: 1, hours_label: "2 h", total_label: "1 ligne · 2 h",
        presumed_hint: null, delete_hint: "x",
        people: [
          { user_id: 1, name: "Léa Martin", invited: true, organizer: true, attended: true, timesheets: [{ id: 5, user_id: 1, who: "Léa Martin", date_label: "12 déc. 2026", worked_on: "2026-12-12", on_event_day: true, note: null, hours: 2, hours_label: "2 h", nature: "volunteer", nature_label: "bénévole", kilometers: 0, kilometers_label: null, mine: true }] },
          { user_id: 2, name: "Sam Exemple", invited: false, organizer: false, attended: false, timesheets: [] },
        ],
      },
    });
    renderPage("/events/40");
    const block = await screen.findByTestId("meeting-participants-hours");
    const people = within(block).getAllByTestId("meeting-participant");
    expect(people[0]).toHaveTextContent("2 h");
    expect(people[0]).toHaveTextContent("bénévole");
    expect(people[0]).not.toHaveTextContent("12 déc. 2026");
    expect(within(people[0]!).getByRole("link", { name: "Modifier ces heures (2 h, bénévole)" })).toHaveAttribute("href", "/timesheets/5/edit?return_to=40");
    expect(people[1]).toHaveTextContent("Aussi là");
    expect(within(people[1]!).getByTestId("meeting-participant-no-hours")).toHaveTextContent("Pas d'heures pointées");
    expect(screen.queryByTestId("event-timesheets-section")).toBeNull();
  });

  it("heures pointées : réunion terminée, le total n'est pas répété au-dessus des seules présumées", async () => {
    const row = { id: 9, user_id: 2, who: "Sam Exemple", date_label: "13 déc. 2026", worked_on: "2026-12-13", on_event_day: false, note: "Ailleurs", hours: 8, hours_label: "8 h", nature: "billable" as const, nature_label: "facturable", kilometers: 0, kilometers_label: null, mine: false };
    stub({
      ...EVENT,
      meeting_mode: true,
      status: "ended",
      timesheets: {
        section: true, linked_in_participants: true, linked: [], presumed: [row], count: 1, hours_label: "2 h", total_label: "1 ligne · 2 h",
        presumed_hint: "1 ligne présumée", delete_hint: "x",
        people: [{ user_id: 1, name: "Léa Martin", invited: true, organizer: true, attended: true, timesheets: [] }],
      },
    });
    renderPage("/events/40");
    const section = await screen.findByTestId("event-timesheets-section");
    expect(section).not.toHaveTextContent("1 ligne · 2 h");
    expect(within(section).getAllByTestId("event-timesheet-presumed-row")).toHaveLength(1);
    expect(screen.getByTestId("meeting-organizer-badge")).toHaveTextContent("Organisateur");
  });

  it("heures pointées : réunion terminée sans aucune ligne, chaque invité dit « Pas d'heures pointées »", async () => {
    stub({
      ...EVENT,
      meeting_mode: true,
      status: "ended",
      timesheets: {
        section: false, linked_in_participants: true, linked: [], presumed: [], count: 0, hours_label: "0 h", total_label: null,
        presumed_hint: null, delete_hint: "x",
        people: [
          { user_id: 1, name: "Léa Martin", invited: true, organizer: true, attended: false, timesheets: [] },
          { user_id: 2, name: "Sam Exemple", invited: true, organizer: false, attended: false, timesheets: [] },
        ],
      },
    });
    renderPage("/events/40");
    const people = within(await screen.findByTestId("meeting-participants-hours")).getAllByTestId("meeting-participant");
    expect(people).toHaveLength(2);
    people.forEach((g) => expect(within(g).getByTestId("meeting-participant-no-hours")).toHaveTextContent("Pas d'heures pointées"));
    expect(screen.queryByTestId("event-timesheets-section")).toBeNull();
  });

  it("créer la page de l'événement ouvre son éditeur", async () => {
    const { calls } = stub(
      { ...EVENT, starts_at: "2026-10-15T09:00:00+02:00" },
      { "/recordings/40/page": { recording: { id: 77 } } },
    );
    const router = renderPage("/events/40");
    fireEvent.click(await screen.findByRole("button", { name: "Créer la page de l'événement" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects/11/documents/document/77/edit"));
    expect(calls.some((c) => c.method === "POST" && c.url === "/api/v1/recordings/40/page")).toBe(true);
  });

  it("Créer la page disparaît dès le 1er novembre 2026", async () => {
    stub({ ...EVENT, starts_at: "2026-11-01T09:00:00+01:00" });
    renderPage("/events/40");
    expect(await screen.findByRole("heading", { level: 1, name: "Chantier participatif" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Créer la page de l'événement" })).toBeNull();
    expect(screen.queryByTestId("event-page-create")).toBeNull();
  });

  it("une page existante s'ouvre ; ouvrir les inscriptions mène au pointage", async () => {
    const { calls } = stub(
      {
        ...EVENT,
        starts_at: "2026-10-15T09:00:00+02:00",
        event: { ...EVENT.event, page: { id: 77, title: "Programme du chantier", url: "/app/projects/11/documents/document/77", excerpt: "Accueil à 9 h, outils fournis." }, can_create_page: false, registrations: { form: false, can_open: true } },
      },
      { "/my/events/40/registration_form": { notice: "ok" } },
    );
    const router = renderPage("/events/40");
    expect(await screen.findByRole("link", { name: "Programme du chantier" })).toHaveAttribute("href", "/projects/11/documents/document/77");
    expect(screen.getByTestId("meeting-facts")).toHaveTextContent("Page");
    expect(screen.getByTestId("event-page")).toHaveTextContent("Programme du chantier");
    expect(screen.getByTestId("event-page-excerpt")).toHaveTextContent("Accueil à 9 h, outils fournis.");
    fireEvent.click(screen.getByRole("button", { name: "Ouvrir les inscriptions publiques" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/events/40/registrations"));
    expect(calls.some((c) => c.method === "POST" && c.url === "/api/v1/my/events/40/registration_form")).toBe(true);
  });

  it("le fait Page reste pour un événement avant le 1er novembre 2026", async () => {
    stub({
      ...EVENT,
      starts_at: "2026-10-31T23:30:00+01:00",
      event: {
        ...EVENT.event,
        page: { id: 77, title: "Compte-rendu : Atelier d'octobre", url: "/app/projects/11/documents/document/77", excerpt: null },
        can_create_page: false,
        registrations: null,
      },
    });
    renderPage("/events/40");
    expect(await screen.findByTestId("meeting-facts")).toHaveTextContent("Page");
    expect(screen.getByRole("link", { name: "Compte-rendu : Atelier d'octobre" })).toBeInTheDocument();
  });

  it("le fait Page disparaît dès le 1er novembre 2026", async () => {
    stub({
      ...EVENT,
      starts_at: "2026-11-01T00:00:00+01:00",
      event: {
        ...EVENT.event,
        page: { id: 77, title: "Compte-rendu : Atelier de novembre", url: "/app/projects/11/documents/document/77", excerpt: null },
        can_create_page: false,
        registrations: null,
      },
    });
    renderPage("/events/40");
    expect(await screen.findByTestId("meeting-facts")).toBeInTheDocument();
    expect(screen.getByTestId("meeting-facts")).not.toHaveTextContent("Page");
    expect(screen.queryByRole("link", { name: "Compte-rendu : Atelier de novembre" })).toBeNull();
    expect(screen.queryByTestId("event-page")).toBeNull();
  });

  it("un lecteur du projet : ni inscriptions, ni création de page, ni .ics", async () => {
    stub({ ...EVENT, can_write: false, event: { ...EVENT.event, can_create_page: false, registrations: null, google_sync: null } });
    renderPage("/events/40");
    expect(await screen.findByRole("heading", { level: 1, name: "Chantier participatif" })).toBeInTheDocument();
    expect(screen.queryByTestId("event-ics")).toBeNull();
    expect(screen.queryByTestId("event-registrations")).toBeNull();
    expect(screen.queryByRole("button", { name: "Ouvrir les inscriptions publiques" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Créer la page de l'événement" })).toBeNull();
    expect(screen.queryByTestId("event-google-sync")).toBeNull();
  });

  it("une activité Academy montre sa logistique sous les détails", async () => {
    stub({
      ...EVENT,
      event: {
        ...EVENT.event,
        logistics: { meeting_point: "Parking du verger", accommodation_html: "<div>Gîte sur place</div>", meals_html: null, packing_list: ["Bottes", "Gants"], facilitators: ["Paul Exemple"] },
      },
    });
    renderPage("/events/40");
    const block = await screen.findByTestId("event-logistics");
    expect(screen.getByRole("heading", { level: 2, name: "Logistique" })).toBeInTheDocument();
    expect(block).toHaveTextContent("Point de rendez-vousParking du verger");
    expect(block).toHaveTextContent("HébergementGîte sur place");
    expect(block).not.toHaveTextContent("Repas");
    expect(block).toHaveTextContent("À emporterBottesGants");
    expect(block).toHaveTextContent("AnimateursPaul Exemple");
  });

  it("annuler l'événement depuis ··· : un motif facultatif, puis Organisation reprend le focus", async () => {
    const cancelled = { ...EVENT, cancelled: { reason: "Météo", by: "Léa Martin" }, event: { ...EVENT.event, can_cancel: false, can_reinstate: true } };
    const { calls } = stub({ ...EVENT, event: { ...EVENT.event, can_cancel: true } }, { "/recordings/40/cancel": { recording: { id: 40 } } }, cancelled);
    renderPage("/events/40");
    fireEvent.click(await screen.findByRole("button", { name: "Organisation et rangement" }));
    fireEvent.click(await screen.findByRole("menuitem", { name: "Annuler l'événement…" }));
    const reason = screen.getByRole("textbox", { name: "Motif (facultatif)" });
    await waitFor(() => expect(reason).toHaveFocus());
    expect(reason).toHaveAttribute("maxLength", "200");
    fireEvent.change(reason, { target: { value: "Météo" } });
    fireEvent.click(screen.getByRole("button", { name: "Oui, annuler l'événement" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Organisation et rangement" })).toHaveFocus());
    const call = calls.find((c) => c.method === "POST" && c.url === "/api/v1/recordings/40/cancel");
    expect(JSON.parse(call?.body ?? "{}")).toEqual({ reason: "Météo" });
    expect(screen.getByTestId("meeting-cancelled")).toHaveTextContent("Cet événement est annulé.");
    await waitFor(() => expect(screen.getByTestId("meeting-announce")).toHaveTextContent("L'événement est annulé."));
  });

  it("« Non, le garder » referme sans rien envoyer et rend le focus à Organisation", async () => {
    const { calls } = stub({ ...EVENT, event: { ...EVENT.event, can_cancel: true } });
    renderPage("/events/40");
    const org = await screen.findByRole("button", { name: "Organisation et rangement" });
    fireEvent.click(org);
    fireEvent.click(await screen.findByRole("menuitem", { name: "Annuler l'événement…" }));
    fireEvent.click(screen.getByRole("button", { name: "Non, le garder" }));
    await waitFor(() => expect(org).toHaveFocus());
    expect(screen.queryByTestId("event-cancel-form")).toBeNull();
    expect(calls.some((c) => c.method !== "GET" && c.url.includes("/cancel"))).toBe(false);
  });

  it("rétablir un événement annulé se confirme depuis ···", async () => {
    const cancelled = { ...EVENT, cancelled: { reason: null, by: "Léa Martin" }, event: { ...EVENT.event, can_reinstate: true } };
    const { calls } = stub(cancelled, { "/recordings/40/cancel": { recording: { id: 40 } } }, { ...EVENT, event: { ...EVENT.event, can_cancel: true } });
    renderPage("/events/40");
    fireEvent.click(await screen.findByRole("button", { name: "Organisation et rangement" }));
    fireEvent.click(await screen.findByRole("menuitem", { name: "Rétablir l'événement" }));
    const group = screen.getByRole("group", { name: "Rétablir cet événement ? Les rappels repartiront." });
    fireEvent.click(within(group).getByRole("button", { name: "Rétablir l'événement" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Organisation et rangement" })).toHaveFocus());
    expect(calls.some((c) => c.method === "DELETE" && c.url === "/api/v1/recordings/40/cancel")).toBe(true);
  });

  it("une synchro Google en échec : l'aide, puis « Renvoyer vers Google Agenda »", async () => {
    const { calls } = stub(
      { ...EVENT, event: { ...EVENT.event, google_sync: { state: "failed", label: "La synchronisation Google a échoué", url: null }, can_resync_google: true } },
      { "/recordings/40/google_sync": { recording: { id: 40 } } },
    );
    renderPage("/events/40");
    expect(await screen.findByTestId("event-google-sync")).toHaveTextContent("Renvoyer vers Google Agenda");
    fireEvent.click(screen.getByRole("button", { name: "Organisation et rangement" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Renvoyer vers Google Agenda" }));
    await waitFor(() => expect(screen.getByTestId("meeting-announce")).toHaveTextContent("L'événement a été renvoyé vers Google Agenda."));
    expect(calls.some((c) => c.method === "POST" && c.url === "/api/v1/recordings/40/google_sync")).toBe(true);
  });

  it("un échec de Google se dit en clair", async () => {
    stub({ ...EVENT, event: { ...EVENT.event, can_resync_google: true } }, { "/recordings/40/google_sync": { error: { code: "google_calendar_error" } } });
    renderPage("/events/40");
    fireEvent.click(await screen.findByRole("button", { name: "Organisation et rangement" }));
    fireEvent.click(await screen.findByRole("menuitem", { name: "Renvoyer vers Google Agenda" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Google Agenda n'a pas répondu. Réessaie dans un instant.");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("un événement inconnu le dit comme un événement", async () => {
    stub(EVENT);
    renderPage("/events/41");
    expect(await screen.findByText("Cet événement est introuvable")).toBeInTheDocument();
    expect(screen.getByText(/n'y as pas accès/)).toBeInTheDocument();
  });
});
