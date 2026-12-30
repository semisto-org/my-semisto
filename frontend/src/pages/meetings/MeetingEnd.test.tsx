import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { beforeEach, afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MeetingPage } from "../../api/meetings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { retainMeetingView } from "./view/MeetingView";

// These tests read the page's own running layout; the full-screen meeting
// view (« Vue réunion ») has its own tests in vue/.
beforeEach(() => [39, 40, 41].forEach((id) => retainMeetingView(id, false)));

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const BASE: MeetingPage = {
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


const EVENT: MeetingPage = {
  ...BASE,
  title: "Réunion d'équipe : décembre",
  meeting_mode: true,
  can_organize: true,
  status: "running",
  started_at: new Date(Date.now() - 42 * 60000).toISOString(),
  planned_minutes: 120,
  agenda: [
    { id: 1, kind: "point", title: "Budget", duration_minutes: 25, owner: null, owner_id: null, state: "current", current_since: new Date(Date.now() - 20 * 60000).toISOString(), description_html: null, note_html: null },
    { id: 2, kind: "point", title: "Verger", duration_minutes: 30, owner: null, owner_id: null, state: "pending", description_html: null, note_html: null },
  ],
  event: { ...BASE.event, registrations: null, google_sync: null, can_toggle_meeting_mode: true, meeting_data: true, can_delete: true, in_series: false },
};

const FINISHED: MeetingPage = {
  ...EVENT,
  status: "ended",
  started_at: null,
  planned_minutes: null,
  agenda: [],
  group_timesheet: {
    scope: "group",
    project_name: "Chantiers",
    tracking_enabled: true,
    can_open_settings: false,
    day_label: "samedi 12 décembre 2026",
    correction: false,
    hours: 2.5,
    note: "Réunion d'équipe : décembre",
    note_max: 140,
    people: [
      { id: 1, name: "Léa Martin", logged: false, checked: true, kilometers: 0, billable: true, beyond_package: false },
      { id: 2, name: "Tom Exemple", logged: false, checked: true, kilometers: 0, billable: true, beyond_package: false },
    ],
  },
};

describe("L'horloge de la réunion", () => {
  it("dit depuis quand on est en réunion et où en est le point courant", async () => {
    stub(EVENT);
    renderPage("/meetings/40");
    expect(await screen.findByTestId("meeting-running-since")).toHaveTextContent("En réunion depuis 42 min");
    expect(screen.getByTestId("meeting-end-primary")).toHaveAccessibleName("Terminer la réunion");
    fireEvent.click(screen.getByTestId("meeting-organisation-trigger"));
    expect(screen.queryByTestId("meeting-end")).toBeNull();
    expect(screen.queryByRole("menuitem", { name: "Terminer la réunion" })).toBeNull();
    const clock = screen.getAllByTestId("agenda-item-duration").find((el) => el.getAttribute("data-live") === "true")!;
    expect(clock).toHaveTextContent("20 min sur 25 min");
    expect(clock).toHaveAttribute("data-tone", "alerte");
  });

  it("passe au rouge une fois le temps prévu dépassé", async () => {
    const overdue = { ...EVENT, agenda: [{ ...EVENT.agenda[0]!, current_since: new Date(Date.now() - 31 * 60000).toISOString() }, EVENT.agenda[1]!] };
    stub(overdue);
    renderPage("/meetings/40");
    const pill = (await screen.findAllByTestId("agenda-item-duration")).find((el) => el.getAttribute("data-live") === "true")!;
    expect(pill).toHaveTextContent("31 min sur 25 min");
    expect(pill).toHaveAttribute("data-tone", "depassement");
    expect(pill).toHaveTextContent("temps prévu dépassé");
  });

  it("avance toute seule, à la demi-minute", async () => {
    vi.useFakeTimers({ toFake: ["setInterval", "clearInterval", "Date"] });
    try {
      stub(EVENT);
      renderPage("/meetings/40");
      await vi.waitFor(() => expect(screen.getByTestId("meeting-running-since")).toHaveTextContent("42 min"));
      await act(async () => {
        vi.advanceTimersByTime(60000);
      });
      expect(screen.getByTestId("meeting-running-since")).toHaveTextContent("En réunion depuis 43 min");
    } finally {
      vi.useRealTimers();
    }
  });
});

describe("Désactiver le mode réunion et supprimer", () => {
  it("demande confirmation quand il y a de quoi masquer, puis désactive le mode", async () => {
    const outside = { ...EVENT, status: "ended" as const, meeting_mode: false, agenda: [], started_at: null };
    const { calls } = stub({ ...EVENT, status: "ended", started_at: null, agenda: [] }, { "/recordings/40": { recording: { id: 40 } } }, outside);
    renderPage("/meetings/40");
    fireEvent.click(await screen.findByRole("button", { name: "Organisation et rangement" }));
    fireEvent.click(await screen.findByRole("menuitem", { name: "Désactiver le mode réunion" }));
    expect(calls.some((c) => c.method === "PATCH")).toBe(false);
    const confirm = screen.getByTestId("meeting-mode-confirm");
    expect(confirm).toHaveTextContent("Rien n'est supprimé");
    fireEvent.click(within(confirm).getByRole("button", { name: "Oui, désactiver le mode réunion" }));
    await waitFor(() => expect(calls.find((c) => c.method === "PATCH")?.body).toBe(JSON.stringify({ meeting_mode: false })));
    fireEvent.click(await screen.findByRole("button", { name: "Organisation et rangement" }));
    await waitFor(() => expect(screen.getByRole("menuitem", { name: "Activer le mode réunion" })).toBeInTheDocument());
    await waitFor(() => expect(screen.getByTestId("meeting-announce")).toHaveTextContent("Le mode réunion est désactivé"));
  });

  it("n'offre rien pendant la réunion ni à qui ne peut pas", async () => {
    stub({ ...EVENT, can_organize: false, can_write: false, event: { ...EVENT.event, can_toggle_meeting_mode: false, can_delete: false } });
    renderPage("/meetings/40");
    await screen.findByTestId("meeting-running-since");
    expect(screen.queryByTestId("meeting-organisation")).toBeNull();
    expect(screen.queryByTestId("meeting-end-primary")).toBeNull();
  });

  it("dit le refus du serveur et garde le focus sur le bouton", async () => {
    stub({ ...EVENT, status: "ended", started_at: null, agenda: [], event: { ...EVENT.event, meeting_data: false } }, { "/recordings/40": { error: { code: "meeting_running" } } });
    renderPage("/meetings/40");
    fireEvent.click(await screen.findByRole("button", { name: "Organisation et rangement" }));
    fireEvent.click(await screen.findByRole("menuitem", { name: "Désactiver le mode réunion" }));
    expect(await screen.findByTestId("meeting-alert")).toHaveTextContent("termine-la avant de quitter le mode réunion");
  });

  it("supprime la réunion après confirmation, puis retourne à l'agenda", async () => {
    const { calls } = stub({ ...EVENT, status: "ended", started_at: null, agenda: [] }, { "/recordings/40/schedule_entry?recurring_scope=this": {} });
    const router = renderPage("/meetings/40");
    fireEvent.click(await screen.findByRole("button", { name: "Organisation et rangement" }));
    fireEvent.click(await screen.findByRole("menuitem", { name: "Supprimer l'événement" }));
    expect(calls.some((c) => c.method === "DELETE")).toBe(false);
    const confirm = screen.getByTestId("meeting-delete-confirm");
    expect(confirm).toHaveTextContent("Supprimer cet événement ?");
    fireEvent.click(within(confirm).getByRole("button", { name: "Oui, supprimer" }));
    await waitFor(() => expect(calls.some((c) => c.method === "DELETE" && c.url.endsWith("/recordings/40/schedule_entry?recurring_scope=this"))).toBe(true));
    await waitFor(() => expect(router.state.location.pathname).toBe("/agenda"));
  });

  it("sur une série, offre les trois portées", async () => {
    const { calls } = stub({ ...EVENT, status: "ended", started_at: null, agenda: [], event: { ...EVENT.event, in_series: true } }, { "/recordings/40/schedule_entry?recurring_scope=all": {} });
    renderPage("/meetings/40");
    fireEvent.click(await screen.findByRole("button", { name: "Organisation et rangement" }));
    expect(await screen.findByRole("menuitem", { name: "Supprimer cet événement" })).toBeInTheDocument();
    expect(screen.getByRole("menuitem", { name: "Supprimer celui-ci et les suivants" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("menuitem", { name: "Supprimer toute la série" }));
    expect(screen.getByTestId("meeting-delete-confirm")).toHaveTextContent("Supprimer toute la série ?");
    fireEvent.click(within(screen.getByTestId("meeting-delete-confirm")).getByRole("button", { name: "Oui, supprimer" }));
    await waitFor(() => expect(calls.some((c) => c.method === "DELETE" && c.url.endsWith("recurring_scope=all"))).toBe(true));
  });
});

describe("Les heures du groupe", () => {
  it("pointe un lot neuf : défauts prégarnis, une durée, des kilomètres par personne", async () => {
    const { calls } = stub(FINISHED, { "/recordings/40/timesheets": { recordings: [{}, {}] } });
    renderPage("/meetings/40");
    fireEvent.click(await screen.findByRole("button", { name: "Remplir les timesheets" }));
    expect(screen.getByTestId("group-timesheets-day")).toHaveTextContent("samedi 12 décembre 2026");
    expect(screen.getByTestId("group-timesheets-hours")).toHaveValue("2,5");
    expect(screen.getByTestId("group-timesheets-note")).toHaveValue("Réunion d'équipe : décembre");
    fireEvent.change(screen.getByTestId("group-timesheets-km-2"), { target: { value: "18" } });
    fireEvent.click(screen.getByTestId("group-timesheets-volunteer-2"));
    expect(screen.queryByTestId("group-timesheets-beyond-2")).toBeNull();
    fireEvent.click(screen.getByTestId("group-timesheets-beyond-1"));
    fireEvent.click(screen.getByTestId("group-timesheets-submit"));
    await waitFor(() => expect(calls.find((c) => c.method === "POST")).toBeDefined());
    expect(JSON.parse(calls.find((c) => c.method === "POST")!.body!)).toEqual({
      hours: 2.5,
      description: "Réunion d'équipe : décembre",
      people: [
        { user_id: 1, kilometers: 0, billable: true, beyond_package: true },
        { user_id: 2, kilometers: 18, billable: false, beyond_package: false },
      ],
    });
    await waitFor(() => expect(screen.getByTestId("meeting-announce")).toHaveTextContent("2 lignes pointées."));
    expect(screen.getByTestId("group-timesheets-confirmation")).toHaveTextContent("2 lignes pointées.");
  });

  it("un participant pointe sa seule ligne, sans case à cocher", async () => {
    const SINGLE: MeetingPage = {
      ...FINISHED,
      group_timesheet: { ...FINISHED.group_timesheet!, scope: "self", people: [FINISHED.group_timesheet!.people[1]!] },
    };
    const { calls } = stub(SINGLE, { "/recordings/40/timesheets": { recordings: [{}] } });
    renderPage("/meetings/40");
    expect(await screen.findByRole("heading", { name: "Mes heures" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Pointer mes heures" }));
    expect(screen.queryByTestId("group-timesheets-check-2")).toBeNull();
    expect(screen.getByText("Durée (h)")).toBeInTheDocument();
    fireEvent.change(screen.getByTestId("group-timesheets-km-2"), { target: { value: "30" } });
    fireEvent.click(screen.getByTestId("group-timesheets-submit"));
    await waitFor(() => expect(calls.find((c) => c.method === "POST")).toBeDefined());
    expect(JSON.parse(calls.find((c) => c.method === "POST")!.body!).people).toEqual([{ user_id: 2, kilometers: 30, billable: true, beyond_package: false }]);
    await waitFor(() => expect(screen.getByTestId("meeting-announce")).toHaveTextContent("Ta ligne est pointée."));
  });

  it("pose le focus sur le formulaire d'heures à son ouverture, bouton démonté", async () => {
    stub(FINISHED, { "/recordings/40/timesheets": {} });
    renderPage("/meetings/40");
    fireEvent.click(await screen.findByRole("button", { name: "Remplir les timesheets" }));
    await waitFor(() => expect(screen.getByRole("heading", { name: "Remplir les timesheets de la réunion" })).toHaveFocus());
  });

  it("pose le focus sur la phrase quand le suivi est désactivé", async () => {
    stub({ ...FINISHED, group_timesheet: { ...FINISHED.group_timesheet!, tracking_enabled: false } });
    renderPage("/meetings/40");
    fireEvent.click(await screen.findByRole("button", { name: "Remplir les timesheets" }));
    await waitFor(() => expect(screen.getByTestId("group-timesheets-tracking-off").querySelector("p")).toHaveFocus());
  });

  it("refuse une durée vide et personne de coché, avec la phrase sous le champ", async () => {
    const { calls } = stub(FINISHED, { "/recordings/40/timesheets": {} });
    renderPage("/meetings/40");
    fireEvent.click(await screen.findByRole("button", { name: "Remplir les timesheets" }));
    fireEvent.change(screen.getByTestId("group-timesheets-hours"), { target: { value: "" } });
    fireEvent.click(screen.getByTestId("group-timesheets-submit"));
    const duration = screen.getByTestId("group-timesheets-hours");
    expect(duration).toHaveAttribute("aria-invalid", "true");
    expect(duration).toHaveFocus();
    expect(screen.getByText("Indique une durée supérieure à zéro.")).toBeInTheDocument();
    fireEvent.change(duration, { target: { value: "1" } });
    fireEvent.click(screen.getByTestId("group-timesheets-check-1"));
    fireEvent.click(screen.getByTestId("group-timesheets-check-2"));
    fireEvent.click(screen.getByTestId("group-timesheets-submit"));
    expect(screen.getByText("Coche au moins une personne.")).toBeInTheDocument();
    expect(calls.some((c) => c.method === "POST")).toBe(false);
  });

  it("corrige un lot existant par PATCH et dit ce qui a bougé", async () => {
    const corrected: MeetingPage = {
      ...FINISHED,
      group_timesheet: {
        ...FINISHED.group_timesheet!,
        correction: true,
        people: [
          { id: 1, name: "Léa Martin", logged: true, checked: true, kilometers: 12, billable: true, beyond_package: false },
          { id: 2, name: "Tom Exemple", logged: false, checked: false, kilometers: 0, billable: true, beyond_package: false },
        ],
      },
    };
    const { calls } = stub(corrected, { "/recordings/40/timesheets": { updated: 1, created: 0, trashed: 0 } });
    renderPage("/meetings/40");
    fireEvent.click(await screen.findByRole("button", { name: "Corriger les heures" }));
    expect(screen.getByTestId("group-timesheets-correction-hint")).toBeInTheDocument();
    expect(screen.getByTestId("group-timesheets-km-1")).toHaveValue("12");
    expect(screen.getByTestId("group-timesheets-already")).toHaveTextContent("déjà pointé");
    fireEvent.click(screen.getByTestId("group-timesheets-submit"));
    await waitFor(() => expect(calls.find((c) => c.method === "PATCH")).toBeDefined());
    await waitFor(() => expect(screen.getByTestId("meeting-announce")).toHaveTextContent("1 ligne mise à jour."));
  });

  it("dit que le suivi du temps est coupé et n'offre rien à envoyer", async () => {
    stub({ ...FINISHED, group_timesheet: { ...FINISHED.group_timesheet!, tracking_enabled: false } });
    renderPage("/meetings/40");
    fireEvent.click(await screen.findByRole("button", { name: "Remplir les timesheets" }));
    expect(screen.getByTestId("group-timesheets-tracking-off")).toHaveTextContent("Le suivi du temps est désactivé sur « Chantiers »");
    expect(screen.queryByTestId("group-timesheets-submit")).toBeNull();
  });

  it("ne se montre pas à qui n'organise pas", async () => {
    stub({ ...FINISHED, group_timesheet: null });
    renderPage("/meetings/40");
    await screen.findByRole("heading", { level: 1 });
    expect(screen.queryByTestId("group-timesheets")).toBeNull();
  });
});

describe("Cette réunion n'a pas eu lieu", () => {
  it("une réunion terminée par erreur se remet à venir depuis « ··· », après confirmation", async () => {
    const finished = { ...FINISHED, can_reset_meeting: true };
    const { calls } = stub(finished, { "/recordings/40/meeting_reset": { recording: { id: 40 } } }, { ...BASE, meeting_mode: true, can_organize: true, status: "upcoming" });
    renderPage("/meetings/40");
    fireEvent.click(await screen.findByTestId("meeting-organisation-trigger"));
    fireEvent.click(screen.getByRole("menuitem", { name: "Cette réunion n'a pas eu lieu…" }));
    const confirmation = await screen.findByTestId("meeting-reset-confirm");
    expect(confirmation).toHaveTextContent("Le compte rendu, les notes et les tâches restent.");
    expect(calls.some((c) => c.url.endsWith("/meeting_reset"))).toBe(false);
    fireEvent.click(within(confirmation).getByRole("button", { name: "Remettre à venir" }));
    await waitFor(() => expect(calls.some((c) => c.method === "POST" && c.url.endsWith("/recordings/40/meeting_reset"))).toBe(true));
  });

  it("sans le droit, le geste n'est pas offert", async () => {
    stub({ ...FINISHED, can_reset_meeting: false });
    renderPage("/meetings/40");
    fireEvent.click(await screen.findByTestId("meeting-organisation-trigger"));
    expect(screen.queryByTestId("meeting-reset")).toBeNull();
  });
});

describe("Le callout « Réunion terminée »", () => {
  it("dit à tout le monde que la réunion est terminée, sans geste pour qui n'en a pas le droit", async () => {
    stub({ ...FINISHED, ended_times: "Réunion terminée, de 09:57 à 09:58", can_reset_meeting: false, can_resume_meeting: false });
    renderPage("/meetings/40");
    const callout = await screen.findByTestId("meeting-ended");
    expect(callout).toHaveTextContent("Réunion terminée, de 09:57 à 09:58");
    expect(screen.queryByTestId("meeting-ended-resume")).toBeNull();
    expect(screen.queryByTestId("meeting-ended-reset")).toBeNull();
  });

  it("« Reprendre la réunion » la remet en cours", async () => {
    const { calls } = stub(
      { ...FINISHED, can_reset_meeting: true, can_resume_meeting: true },
      { "/recordings/40/meeting_resume": { recording: { id: 40 } } },
    );
    renderPage("/meetings/40");
    fireEvent.click(await screen.findByTestId("meeting-ended-resume"));
    await waitFor(() => expect(calls.some((c) => c.method === "POST" && c.url.endsWith("/recordings/40/meeting_resume"))).toBe(true));
  });

  it("« Elle n'a pas eu lieu » demande confirmation, puis la remet à venir", async () => {
    const { calls } = stub(
      { ...FINISHED, can_reset_meeting: true, can_resume_meeting: true },
      { "/recordings/40/meeting_reset": { recording: { id: 40 } } },
    );
    renderPage("/meetings/40");
    fireEvent.click(await screen.findByTestId("meeting-ended-reset"));
    const confirmation = await screen.findByTestId("meeting-ended-reset-confirm");
    expect(calls.some((c) => c.url.endsWith("/meeting_reset"))).toBe(false);
    fireEvent.click(within(confirmation).getByRole("button", { name: "Remettre à venir" }));
    await waitFor(() => expect(calls.some((c) => c.method === "POST" && c.url.endsWith("/recordings/40/meeting_reset"))).toBe(true));
  });
});
