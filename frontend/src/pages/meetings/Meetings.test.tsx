import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { beforeEach, afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MeetingPage, MeetingTypeDetail } from "../../api/meetings";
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

const MEETING: MeetingPage = {
  event: { ics_url: "/schedule_entries/1/ical", google_sync: null, page: null, can_create_page: false, registrations: null, logistics: null, can_cancel: false, can_reinstate: false, can_resync_google: false },
  id: 40,
  title: "Réunion d'équipe : novembre",
  url_v1: "/schedule_entries/40",
  project: { id: 11, name: "Coordination", url: "/app/projects/11" },
  when_label: "mardi 1 décembre 2026, 9 h 00 à 11 h 00",
  location: "Salle du verger",
  training_location: null,
  video_url: "https://meet.exemple.org/abc",
  meeting_link_offer: null,
  meet_presence: false,
  notes_html: null,
  cancelled: null,
  meeting_mode: true,
  can_organize: false,
  can_write: false,
  owner_options: [],
  people: [],
  status: "running",
  started_at: "2026-12-01T09:00:00+01:00",
  starts_at: "2026-12-01T09:00:00+01:00",
  type: { id: 7, name: "Réunion d'équipe", url: "/app/meetings/types/7" },
  previous: { id: 39, title: "Réunion d'équipe : octobre", date_label: "3 novembre 2026", url: "/app/meetings/39" },
  next: null,
  organizers: ["Léa Martin"],
  participants: ["Léa Martin", "Tom Exemple"],
  attendees: [],
  agenda: [
    { id: 1, kind: "point", title: "Budget 2027", duration_minutes: 20, owner: "Léa Martin", owner_id: 1, state: "covered", description_html: "<div>Les <strong>chiffres</strong></div>", note_html: "<div>On garde l'enveloppe.<script>alert(1)</script></div>" },
    { id: 2, kind: "pause", title: "Pause", duration_minutes: 10, owner: null, owner_id: null, state: "pause", description_html: null, note_html: null },
  ],
  meeting_notes: [{ id: 5, author: "Tom Exemple", mine: false, html: "<div>Mes notes</div>", updated_label: "1 décembre 2026 à 10:12" }],
  actions: [
    { id: 8, body: "Demander un second devis", assignees: [], assignee_ids: [], added_by: null, state: "outstanding", carried: true, todo: null, no_access: null },
    { id: 9, body: "Relancer la commune", assignees: ["Tom Exemple"], assignee_ids: [2], added_by: null, state: "todo_open", carried: false, todo: { location: "Bureau · Suivis", list_id: 30, url: "/app/projects/12/todos/31" }, no_access: null },
  ],
  my_note: null,
  task_targets: null,
  minutes: null,
  minutes_gestures: null,
  creator: null, created_at: null, recurrence_label: null, ended_times: null, type_links: [], last_time: null, transcript: null,
  comments: [], can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
  subscription: { sentence: "Personne ne sera prévenu quand quelqu'un commentera.", subscribers: [], subscribed: false, can_subscribe: false, candidates: [] },
};

const TYPE: MeetingTypeDetail = {
  id: 7, name: "Réunion d'équipe", description: "Chaque premier mardi.", links: [{ id: 1, label: "Le tableau partagé", url: "https://pad.exemple.org", internal: false }],
  total_actions: 3, settled_actions: 2,
  editions: [{ recording_id: 40, title: "Réunion d'équipe : novembre", starts_at: "2026-12-01T09:00:00+01:00", meeting_started_at: null, meeting_ended_at: null, actions_total: 3, actions_settled: 2, completion_percent: 67 }],
  decisions: [{ recording_id: 39, edition_title: "Réunion d'équipe : octobre", starts_at: "2026-11-03T09:00:00+01:00", decision: "On garde l'enveloppe." }],
};

function stub(answers: Record<string, unknown>) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const path = url.replace(/^\/api\/v1/, "");
      return path in answers ? ok(answers[path]) : ok({ error: { code: "not_found" } }, 404);
    }),
  );
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Meetings", () => {
  it("lists the meeting types of the hub", async () => {
    stub({ "/meeting_types": { meeting_types: [{ id: 7, name: "Réunion d'équipe", description: "Chaque premier mardi.", links: [] }] } });
    renderPage("/meetings");
    expect(await screen.findByRole("link", { name: "Réunion d'équipe" })).toHaveAttribute("href", "/meetings/types/7");
  });

  it("a type page: its links, its editions with their tasks done, the decisions register", async () => {
    stub({ "/meeting_types/7": { meeting_type: TYPE } });
    renderPage("/meetings/types/7");
    expect(await screen.findByRole("heading", { name: "Réunion d'équipe", level: 1 })).toBeInTheDocument();
    expect(screen.getByTestId("meeting-type-tally")).toHaveTextContent("1 édition · 2 faites sur 3");
    expect(screen.getByRole("link", { name: /Le tableau partagé/ })).toHaveAttribute("target", "_blank");
    const editings = within(screen.getByTestId("meeting-type-editions"));
    expect(editings.getByRole("link", { name: "Réunion d'équipe : novembre" })).toHaveAttribute("href", "/meetings/40");
    expect(editings.getByText(/2 faites sur 3/)).toBeInTheDocument();
    expect(within(screen.getByTestId("meeting-type-decisions")).getByText("On garde l'enveloppe.")).toBeInTheDocument();
  });

  it("a type page: the summary of an edition's minutes sits under its link, nothing when there is none", async () => {
    const other = { ...TYPE.editions[0], recording_id: 41, title: "Réunion d'équipe : décembre", recap_summary: null };
    stub({ "/meeting_types/7": { meeting_type: { ...TYPE, editions: [{ ...TYPE.editions[0], recap_summary: "On a planté la haie nord." }, other] } } });
    renderPage("/meetings/types/7");
    await screen.findByRole("heading", { name: "Réunion d'équipe", level: 1 });
    const summaries = screen.getAllByTestId("meeting-type-edition-summary");
    expect(summaries).toHaveLength(1);
    expect(summaries[0]).toHaveTextContent("On a planté la haie nord.");
  });

  it("a meeting page reads its facts, agenda, notes and tasks", async () => {
    stub({ "/my/meetings/40": { meeting: MEETING } });
    renderPage("/meetings/40");
    expect(await screen.findByRole("heading", { name: "Réunion d'équipe : novembre", level: 1 })).toBeInTheDocument();
    expect(screen.getByTestId("meeting-columns")).toHaveAttribute("data-notes-wide", "false");
    expect(screen.getByTestId("meeting-running-since")).toBeInTheDocument();
    expect(screen.getByTestId("meeting-notes-column")).toHaveClass("lg:col-span-2", "lg:sticky");
    expect(screen.getByRole("button", { name: "Agrandir les notes" })).toHaveAttribute("aria-pressed", "false");
    expect(screen.getByTestId("meeting-who")).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /Mode projection/ })).toBeNull();
    expect(screen.queryByRole("link", { name: "Ouvrir l'écran complet" })).toBeNull();
    expect(screen.getByRole("link", { name: /Rejoindre/ })).toHaveAttribute("href", "https://meet.exemple.org/abc");
    expect(screen.getByTestId("meeting-facts")).not.toHaveTextContent("Projet");
    expect(screen.queryByRole("link", { name: "Coordination" })).toBeNull();
    expect(screen.getByRole("link", { name: /Édition précédente : Réunion d'équipe : octobre/ })).toHaveAttribute("href", "/meetings/39");

    const card = screen.getByTestId("meeting-agenda-card");
    expect(card).toContainElement(screen.getByTestId("meeting-agenda"));
    const agenda = within(screen.getByTestId("meeting-agenda"));
    // Running: the covered points fold into one line, opened on demand.
    const processed = agenda.getByTestId("agenda-done-toggle");
    expect(processed).toHaveTextContent("1 point traité · Budget 2027");
    expect(agenda.queryByRole("heading", { name: "Budget 2027", level: 3 })).toBeNull();
    fireEvent.click(processed);
    expect(processed).toHaveAttribute("aria-expanded", "true");
    expect(agenda.getByRole("heading", { name: "Budget 2027", level: 3 })).toHaveClass("font-bold", "text-texte-discret");
    expect(agenda.getByRole("heading", { name: "Budget 2027", level: 3 })).not.toHaveClass("line-through");
    const point = agenda.getByTestId("agenda-point");
    // The description waits behind « Détails ».
    expect(point).not.toHaveTextContent("Les chiffres");
    fireEvent.click(within(point).getByRole("button", { name: "Détails de « Budget 2027 »" }));
    expect(point).toHaveTextContent("Les chiffres");
    expect(point).not.toHaveTextContent("On garde l'enveloppe");
    expect(point.querySelector("script")).toBeNull();
    expect(screen.getByTestId("agenda-covered-count")).toHaveTextContent("1 sur 1 point traité");
    expect(screen.queryByRole("button", { name: "À propos de l'ordre du jour" })).not.toBeInTheDocument();

    const notesCard = screen.getByTestId("meeting-notes-card");
    expect(notesCard).toContainElement(screen.getByRole("heading", { name: "Notes de Tom Exemple", level: 3 }));
    expect(notesCard).toContainElement(screen.getByRole("button", { name: "À propos des notes de séance" }));
    const tasksCard = screen.getByTestId("meeting-tasks-card");
    const tasks = within(screen.getByTestId("meeting-tasks"));
    expect(tasksCard).toContainElement(screen.getByTestId("meeting-tasks"));
    expect(tasks.getByText("porteur à définir")).toBeInTheDocument();
    expect(tasks.getByText("Reprise de la dernière fois")).toBeInTheDocument();
    expect(tasks.getByRole("link", { name: "Tâche créée dans Bureau · Suivis" })).toHaveAttribute("href", "/projects/12/todos/31");
    // The minutes come once the meeting has ended (v1); a reader gets no gesture.
    expect(screen.queryByRole("heading", { name: "Compte rendu" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Terminer la réunion|Ajouter un point|Marquer|Ajouter une tâche|Réglé|Ranger/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("textbox", { name: "Mes notes" })).not.toBeInTheDocument();
  });

  it("an ended meeting without minutes says so", async () => {
    stub({ "/my/meetings/40": { meeting: { ...MEETING, status: "ended" } } });
    renderPage("/meetings/40");
    expect(await screen.findByText("Pas encore de compte rendu.")).toBeInTheDocument();
    const card = screen.getByTestId("meeting-agenda-card");
    const help = within(card).getByRole("button", { name: "À propos de l'ordre du jour" });
    expect(card).toContainElement(help);
    fireEvent.click(help);
    expect(screen.getByTestId("aide-contextuelle-contenu")).toHaveTextContent(
      "L'ordre du jour est aux mains des organisateurs : il se met à jour en direct chez tout le monde. Un sujet à proposer ? Juste en dessous, « Propositions ».",
    );
  });

  it("rich text: its headings sit under the section, its links read as links, a long URL stays in its card", async () => {
    const url = "https://pad.exemple.org/" + "un-tres-long-chemin-sans-espace-".repeat(6);
    stub({
      "/my/meetings/40": {
        meeting: {
          ...MEETING,
          status: "ended",
          meeting_notes: [{ id: 5, author: "Tom Exemple", html: `<div>Voir <a href="${url}">${url}</a></div>`, updated_label: "1 décembre 2026 à 10:12" }],
          minutes: { html: "<h1>Décisions</h1><ul><li>On garde l'enveloppe.</li></ul>", by_nova: false, retouched: false, template: null, edited_by: "Léa Martin", edited_at: null, nova_stamp: null, edit_stamp: null },
        },
      },
    });
    renderPage("/meetings/40");
    expect(await screen.findByRole("heading", { name: "Décisions", level: 3 })).toBeInTheDocument();
    expect(screen.queryAllByRole("heading", { level: 1 })).toHaveLength(1);
    const link = screen.getByRole("link", { name: url });
    expect(link.closest("article")).toHaveClass("min-w-0");
    let holder: HTMLElement | null = link;
    while (holder && !holder.className.includes("[&_a]:underline")) holder = holder.parentElement;
    expect(holder, "the rich text container styles its links").not.toBeNull();
  });

  it("a cancelled event outside meeting mode: the banner, no agenda nor minutes", async () => {
    stub({ "/my/meetings/40": { meeting: { ...MEETING, cancelled: { reason: "Grève des trains.", by: "Léa Martin" }, meeting_mode: false, status: null, video_url: null, agenda: [], previous: null } } });
    renderPage("/events/40");
    expect(await screen.findByTestId("meeting-cancelled")).toHaveTextContent(/Cet événement est annulé\.\s*Grève des trains\. Annulé par Léa Martin\./);
    expect(screen.queryByRole("heading", { name: "Ordre du jour" })).not.toBeInTheDocument();
    expect(screen.queryByRole("heading", { name: "Compte rendu" })).not.toBeInTheDocument();
  });

  it("unknown meeting: says so", async () => {
    stub({});
    renderPage("/meetings/41");
    expect(await screen.findByText("Cette réunion est introuvable")).toBeInTheDocument();
    expect(screen.getByText(/n'y as pas accès/)).toBeInTheDocument();
  });
});
