import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MeetingPage } from "../../api/meetings";
import { repondreSommaireVide } from "../../test/sommaireVide";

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
  project: { id: 11, name: "Chantiers", url: "/app/projets/11" },
  when_label: "Samedi 12 décembre 2026, 9 h 00 à 16 h 00",
  location: "Le verger",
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
  creator: "Léa Martin", recurrence_label: null, ended_times: null, type_links: [], last_time: null, transcript: null,
  comments: [], comments_closed: false, can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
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

type Appel = { url: string; method: string; body?: string };

// `apres` : la fiche relue après une écriture réussie.
function stub(meeting: MeetingPage, ecritures: Record<string, unknown> = {}, apres?: MeetingPage) {
  const calls: Appel[] = [];
  let lue = meeting;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: typeof init?.body === "string" ? init.body : undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const chemin = url.replace(/^\/api\/v1/, "");
      if (method !== "GET") {
        if (!(chemin in ecritures)) return ok({ error: { code: "not_found" } }, 404);
        const corps = ecritures[chemin];
        if (corps && typeof corps === "object" && "error" in corps) return ok(corps, 502);
        if (apres) lue = apres;
        return ok(corps, 201);
      }
      if (chemin === "/my/meetings/40") return ok({ meeting: lue });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { calls };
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

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("La fiche d'un événement (v2)", () => {
  it("se lit comme un événement : fil d'Ariane, .ics, Google Agenda, inscriptions", async () => {
    stub(EVENT);
    renderPage("/events/40");
    expect(await screen.findByRole("heading", { level: 1, name: "Chantier participatif" })).toBeInTheDocument();
    const ariane = screen.getByRole("navigation", { name: /fil d'ariane/i });
    expect(ariane).toHaveTextContent("Agenda");
    expect(ariane).not.toHaveTextContent("Réunions");
    expect(screen.getByRole("link", { name: "Ajouter à mon agenda (.ics)" })).toHaveAttribute("href", "/schedule_entries/40/ical");
    expect(screen.getByTestId("event-google-sync")).toHaveTextContent("Google Agenda : Dans Google Agenda");
    expect(screen.getByTestId("event-registrations")).toHaveTextContent("Inscriptions ouvertes · 3 inscriptions");
    expect(screen.getByRole("link", { name: "Voir les inscriptions" })).toHaveAttribute("href", "/events/40/registrations?hub=1");
    expect(screen.getByTestId("meeting-v1")).toHaveTextContent("Pour déplacer, copier ou archiver l'événement, pointer des heures ou passer en mode réunion");
    expect(screen.queryByRole("list", { name: "Gestes sur l'événement" })).toBeNull();
    expect(screen.queryByTestId("event-logistics")).toBeNull();
  });

  it("créer la page de l'événement ouvre son éditeur", async () => {
    const { calls } = stub(EVENT, { "/recordings/40/page": { recording: { id: 77 } } });
    const router = renderPage("/events/40");
    fireEvent.click(await screen.findByRole("button", { name: "Créer la page de l'événement" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/11/documents/document/77/modifier"));
    expect(calls.some((c) => c.method === "POST" && c.url === "/api/v1/recordings/40/page")).toBe(true);
  });

  it("une page existante s'ouvre ; ouvrir les inscriptions mène au pointage", async () => {
    const { calls } = stub(
      { ...EVENT, event: { ...EVENT.event, page: { id: 77, title: "Programme du chantier", url: "/app/projets/11/documents/document/77", excerpt: "Accueil à 9 h, outils fournis." }, can_create_page: false, registrations: { form: false, can_open: true } } },
      { "/my/events/40/registration_form": { notice: "ok" } },
    );
    const router = renderPage("/events/40");
    expect(await screen.findByRole("link", { name: "Programme du chantier" })).toHaveAttribute("href", "/projets/11/documents/document/77");
    expect(screen.getByTestId("event-page")).toHaveTextContent("Page de l'événement : Programme du chantier");
    expect(screen.getByTestId("event-page-excerpt")).toHaveTextContent("Accueil à 9 h, outils fournis.");
    fireEvent.click(screen.getByRole("button", { name: "Ouvrir les inscriptions publiques" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/events/40/registrations"));
    expect(calls.some((c) => c.method === "POST" && c.url === "/api/v1/my/events/40/registration_form")).toBe(true);
  });

  it("un lecteur du projet : ni inscriptions, ni création de page", async () => {
    stub({ ...EVENT, can_write: false, event: { ...EVENT.event, can_create_page: false, registrations: null, google_sync: null } });
    renderPage("/events/40");
    expect(await screen.findByRole("link", { name: "Ajouter à mon agenda (.ics)" })).toBeInTheDocument();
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
    const bloc = await screen.findByTestId("event-logistics");
    expect(screen.getByRole("heading", { level: 2, name: "Logistique" })).toBeInTheDocument();
    expect(bloc).toHaveTextContent("Point de rendez-vousParking du verger");
    expect(bloc).toHaveTextContent("HébergementGîte sur place");
    expect(bloc).not.toHaveTextContent("Repas");
    expect(bloc).toHaveTextContent("À emporterBottesGants");
    expect(bloc).toHaveTextContent("AnimateursPaul Exemple");
  });

  it("annuler l'événement : un motif facultatif, puis Rétablir prend le focus", async () => {
    const annule = { ...EVENT, cancelled: { reason: "Météo", by: "Léa Martin" }, event: { ...EVENT.event, can_cancel: false, can_reinstate: true } };
    const { calls } = stub({ ...EVENT, event: { ...EVENT.event, can_cancel: true } }, { "/recordings/40/cancel": { recording: { id: 40 } } }, annule);
    renderPage("/events/40");
    fireEvent.click(await screen.findByRole("button", { name: "Annuler l'événement…" }));
    const motif = screen.getByRole("textbox", { name: "Motif (facultatif)" });
    await waitFor(() => expect(motif).toHaveFocus());
    expect(motif).toHaveAttribute("maxLength", "200");
    fireEvent.change(motif, { target: { value: "Météo" } });
    fireEvent.click(screen.getByRole("button", { name: "Oui, annuler l'événement" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Rétablir l'événement" })).toHaveFocus());
    const appel = calls.find((c) => c.method === "POST" && c.url === "/api/v1/recordings/40/cancel");
    expect(JSON.parse(appel?.body ?? "{}")).toEqual({ reason: "Météo" });
    expect(screen.getByTestId("meeting-cancelled")).toHaveTextContent("Cet événement est annulé.");
    await waitFor(() => expect(screen.getByTestId("meeting-announce")).toHaveTextContent("L'événement est annulé."));
  });

  it("« Non, le garder » referme sans rien envoyer et rend le focus", async () => {
    const { calls } = stub({ ...EVENT, event: { ...EVENT.event, can_cancel: true } });
    renderPage("/events/40");
    const ouvrir = await screen.findByRole("button", { name: "Annuler l'événement…" });
    fireEvent.click(ouvrir);
    fireEvent.click(screen.getByRole("button", { name: "Non, le garder" }));
    await waitFor(() => expect(ouvrir).toHaveFocus());
    expect(screen.queryByTestId("event-cancel-form")).toBeNull();
    expect(calls.some((c) => c.method !== "GET" && c.url.includes("/cancel"))).toBe(false);
  });

  it("rétablir un événement annulé se confirme", async () => {
    const annule = { ...EVENT, cancelled: { reason: null, by: "Léa Martin" }, event: { ...EVENT.event, can_reinstate: true } };
    const { calls } = stub(annule, { "/recordings/40/cancel": { recording: { id: 40 } } }, { ...EVENT, event: { ...EVENT.event, can_cancel: true } });
    renderPage("/events/40");
    fireEvent.click(await screen.findByRole("button", { name: "Rétablir l'événement" }));
    const groupe = screen.getByRole("group", { name: "Rétablir cet événement ? Les rappels repartiront." });
    fireEvent.click(within(groupe).getByRole("button", { name: "Rétablir l'événement" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Annuler l'événement…" })).toHaveFocus());
    expect(calls.some((c) => c.method === "DELETE" && c.url === "/api/v1/recordings/40/cancel")).toBe(true);
  });

  it("une synchro Google en échec : l'aide, puis « Renvoyer vers Google Agenda »", async () => {
    const { calls } = stub(
      { ...EVENT, event: { ...EVENT.event, google_sync: { state: "failed", label: "La synchronisation Google a échoué", url: null }, can_resync_google: true } },
      { "/recordings/40/google_sync": { recording: { id: 40 } } },
    );
    renderPage("/events/40");
    expect(await screen.findByTestId("event-google-sync")).toHaveTextContent("Utilise « Renvoyer vers Google Agenda » pour réessayer.");
    fireEvent.click(screen.getByRole("button", { name: "Renvoyer vers Google Agenda" }));
    await waitFor(() => expect(screen.getByTestId("meeting-announce")).toHaveTextContent("L'événement a été renvoyé vers Google Agenda."));
    expect(calls.some((c) => c.method === "POST" && c.url === "/api/v1/recordings/40/google_sync")).toBe(true);
  });

  it("un échec de Google se dit en clair", async () => {
    stub({ ...EVENT, event: { ...EVENT.event, can_resync_google: true } }, { "/recordings/40/google_sync": { error: { code: "google_calendar_error" } } });
    renderPage("/events/40");
    fireEvent.click(await screen.findByRole("button", { name: "Renvoyer vers Google Agenda" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Google Agenda n'a pas répondu. Réessaie dans un instant.");
    await waitFor(() => expect(alerte).toHaveFocus());
  });

  it("un événement inconnu le dit comme un événement", async () => {
    stub(EVENT);
    renderPage("/events/41");
    expect(await screen.findByText("Cet événement est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });
});
