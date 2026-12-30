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

const BASE: MeetingPage = {
  event: { ics_url: "/schedule_entries/1/ical", google_sync: null, page: null, can_create_page: false, registrations: null, logistics: null, can_cancel: false, can_reinstate: false, can_resync_google: false },
  id: 40,
  title: "Réunion d'équipe : novembre",
  url_v1: "/schedule_entries/40",
  project: { id: 11, name: "Coordination", url: "/app/projects/11" },
  training_location: null,
  when_label: null, location: null, video_url: null, meeting_link_offer: null,
  meet_presence: false, notes_html: null, cancelled: null,
  meeting_mode: true, can_organize: true, can_write: true, owner_options: [], people: [],
  status: "upcoming",
  type: null, previous: null, next: null,
  organizers: ["Léa Martin"], participants: ["Léa Martin"], attendees: [],
  agenda: [], meeting_notes: [], my_note: null, actions: [], task_targets: null,
  minutes: null,
  minutes_gestures: null,
  creator: null, created_at: null, recurrence_label: null, ended_times: null, type_links: [], last_time: null, transcript: null,
  comments: [], can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
  subscription: { sentence: "Personne ne sera prévenu quand quelqu'un commentera.", subscribers: [], subscribed: false, can_subscribe: false, candidates: [] },
};

type Call = { method: string; path: string; body: unknown };

const PROPS: NonNullable<MeetingPage["proposals"]> = {
  items: [
    { id: 1, title: "Le local à vélos", description: "Deux lignes.\nPas plus.", author: "Tom Exemple", mine: false, postponed_from: null, refused: false, refused_by: null, refusal_note: null, supporters: [], supported: false, can_support: true },
    { id: 2, title: "La fête d'automne", description: null, author: "Léa Martin", mine: true, postponed_from: "reporté du 3 novembre 2026", refused: false, refused_by: null, refusal_note: null, supporters: [], supported: false, can_support: false },
  ],
  can_propose: true,
  closed_notice: null,
  can_decide: false,
  can_accept: false,
  postpone_to: null,
  postpone_unavailable: null,
  title_max: 200,
  description_max: 2000,
  refusal_note_max: 2000,
};
const ORGANIZATION = { ...PROPS, can_decide: true, can_accept: true, postpone_to: "Ce point rejoindra les propositions de « Réunion d'équipe : janvier », le 5 janvier 2027." };

function serve(base: MeetingPage, refuse: Record<string, [number, string]> = {}) {
  const state: MeetingPage = structuredClone(base);
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const path = url.replace(/^\/api\/v1/, "");
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      if (method !== "GET") calls.push({ method, path, body });
      const refusal = refuse[`${method} ${path}`];
      if (refusal) return ok({ error: { code: refusal[1] } }, refusal[0]);
      if (method === "GET" && path === "/my/meetings/40") return ok({ meeting: structuredClone(state) });
      const p = state.proposals!;
      if (method === "POST" && path === "/recordings/40/agenda_proposals") {
        p.items.push({ id: 9, title: body.title, description: body.description || null, author: "Léa Martin", mine: true, postponed_from: null, refused: false, refused_by: null, refusal_note: null, supporters: [], supported: false, can_support: false });
        return ok({}, 201);
      }
      const note = path.match(/^\/recordings\/40\/agenda_proposals\/(\d+)\/(refuse|refusal_note|support)$/);
      if (note) {
        const it = p.items.find((x) => x.id === Number(note[1]))!;
        if (note[2] === "support") {
          it.supported = method === "POST";
          it.supporters = it.supported ? ["Léa Martin"] : [];
        } else {
          it.refused = true;
          it.refused_by = "Léa Martin";
          it.refusal_note = body.note || null;
        }
        return ok({ agenda_proposal: {} });
      }
      const action = path.match(/^\/recordings\/40\/agenda_proposals\/(\d+)(?:\/(accept|postpone))?$/);
      if (action) {
        const id = Number(action[1]);
        const it = p.items.find((x) => x.id === id);
        p.items = p.items.filter((x) => x.id !== id);
        if (action[2] === "accept") state.agenda.push({ id: 50, kind: "point", title: it!.title, duration_minutes: null, owner: null, owner_id: null, state: "pending", description_html: null, note_html: null });
        if (action[2] === "postpone") return ok({ agenda_proposal: {}, postponed_to: { title: "Réunion d'équipe : janvier" } });
        return ok(action[2] ? {} : null, action[2] ? 201 : 204);
      }
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return calls;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/meetings/40"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

function press(el: HTMLElement) {
  el.focus();
  fireEvent.click(el);
}

const said = () => screen.getByTestId("meeting-announce");
const section = async () => within(await screen.findByRole("region", { name: "Propositions" }));

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Meeting proposals", () => {
  it("a participant reads the proposals, proposes one (a title is required) and withdraws their own", async () => {
    const calls = serve({ ...BASE, proposals: structuredClone(PROPS) });
    renderPage();
    const s = await section();
    expect(s.getByRole("heading", { level: 3, name: "Propositions" })).toBeInTheDocument();
    expect(s.queryByText(/en attente/)).not.toBeInTheDocument();
    expect(s.getByText("Proposé par Tom Exemple")).toBeInTheDocument();
    expect(s.getByText(/reporté du 3 novembre 2026/)).toBeInTheDocument();
    expect(s.queryByRole("button", { name: /Ajouter à l'ordre du jour|Reporter|Supprimer/ })).not.toBeInTheDocument();

    const propose = s.getByRole("button", { name: "Proposer un point" });
    expect(propose).toHaveClass("bg-encre", "rounded-full");
    expect(propose.querySelector(".bg-bourgeon")?.getAttribute("aria-hidden")).toBe("true");
    press(propose);
    const title = await s.findByRole("textbox", { name: "Le point que tu proposes" });
    await waitFor(() => expect(document.activeElement).toBe(title));
    press(s.getByRole("button", { name: "Proposer" }));
    expect(await s.findByRole("alert")).toHaveTextContent("Donne un titre au point que tu proposes.");
    expect(title).toHaveAttribute("aria-invalid", "true");
    expect(title).toHaveAttribute("aria-describedby", "proposal-error");
    fireEvent.change(title, { target: { value: "Le compost" } });
    expect(title).not.toHaveAttribute("aria-invalid");
    fireEvent.change(s.getByRole("textbox", { name: /De quoi s'agit-il/ }), { target: { value: "Qui le retourne ?" } });
    press(s.getByRole("button", { name: "Proposer" }));
    await waitFor(() => expect(said()).toHaveTextContent("Ta proposition « Le compost » est déposée."));
    expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/agenda_proposals", body: { title: "Le compost", description: "Qui le retourne ?" } });
    await waitFor(() => expect(document.activeElement).toBe(s.getByRole("textbox", { name: "Le point que tu proposes" })));
    fireEvent.keyDown(document.activeElement!, { key: "Escape" });
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Proposer un point"));

    press(s.getByRole("button", { name: "Retirer : La fête d'automne" }));
    const group = await s.findByRole("group", { name: "Retirer ta proposition ?" });
    await waitFor(() => expect(document.activeElement).toBe(within(group).getByRole("button", { name: "Retirer" })));
    fireEvent.keyDown(document.activeElement!, { key: "Escape" });
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Retirer : La fête d'automne"));
    press(s.getByRole("button", { name: "Retirer : La fête d'automne" }));
    press(await s.findByRole("button", { name: "Retirer" }));
    await waitFor(() => expect(said()).toHaveTextContent("Ta proposition est retirée."));
    expect(calls.at(-1)).toMatchObject({ method: "DELETE", path: "/recordings/40/agenda_proposals/2" });
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Propositions"));
  });

  it("an organizer adds a proposal to the agenda, postpones one where the confirmation says, or deletes one", async () => {
    const calls = serve({ ...BASE, proposals: structuredClone(ORGANIZATION) });
    renderPage();
    const s = await section();
    press(s.getByRole("button", { name: "Ajouter à l'ordre du jour : Le local à vélos" }));
    await waitFor(() => expect(said()).toHaveTextContent("« Le local à vélos » rejoint l'ordre du jour."));
    expect(calls.at(-1)).toMatchObject({ method: "POST", path: "/recordings/40/agenda_proposals/1/accept" });
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Propositions"));

    press(s.getByRole("button", { name: "Reporter : La fête d'automne" }));
    const group = await s.findByRole("group", { name: "Reporter à la prochaine réunion ?" });
    expect(group).toHaveAccessibleDescription("Ce point rejoindra les propositions de « Réunion d'équipe : janvier », le 5 janvier 2027.");
    press(within(group).getByRole("button", { name: "Reporter" }));
    await waitFor(() => expect(said()).toHaveTextContent("Reporté à « Réunion d'équipe : janvier »."));
    expect(screen.getByText("Aucune proposition pour l'instant.")).toBeInTheDocument();
  });

  it("an organizer deleting their own proposal hears the word of the question; a server failure does not blame the title", async () => {
    const calls = serve({ ...BASE, proposals: structuredClone(ORGANIZATION) }, { "POST /recordings/40/agenda_proposals": [500, ""] });
    renderPage();
    const s = await section();
    press(s.getByRole("button", { name: "Supprimer : La fête d'automne" }));
    const group = await s.findByRole("group", { name: "Supprimer cette proposition ?" });
    press(within(group).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(said()).toHaveTextContent("La proposition est supprimée."));
    expect(calls.at(-1)).toMatchObject({ method: "DELETE", path: "/recordings/40/agenda_proposals/2" });

    press(s.getByRole("button", { name: "Proposer un point" }));
    const title = await s.findByRole("textbox", { name: "Le point que tu proposes" });
    fireEvent.change(title, { target: { value: "Le compost" } });
    press(s.getByRole("button", { name: "Proposer" }));
    const alert = await s.findByRole("alert");
    expect(title).not.toHaveAttribute("aria-invalid");
    await waitFor(() => expect(document.activeElement).toBe(alert));
    expect(title).toHaveValue("Le compost");
  });

  it("without a next meeting, the postponement says why and offers only « Fermer »; a refusal takes the focus", async () => {
    serve({ ...BASE, proposals: { ...ORGANIZATION, postpone_to: null, postpone_unavailable: "Aucune prochaine réunion « Réunion d'équipe » n'est planifiée : planifie-la d'abord pour y reporter ce point." } }, {
      "DELETE /recordings/40/agenda_proposals/1": [403, "organizers_only"],
    });
    renderPage();
    const s = await section();
    press(s.getByRole("button", { name: "Reporter : Le local à vélos" }));
    const group = await s.findByRole("group", { name: "Reporter à la prochaine réunion ?" });
    expect(group).toHaveAccessibleDescription(/Aucune prochaine réunion/);
    expect(within(group).queryByRole("button", { name: "Reporter" })).not.toBeInTheDocument();
    const close = within(group).getByRole("button", { name: "Fermer" });
    await waitFor(() => expect(document.activeElement).toBe(close));
    press(close);
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Reporter : Le local à vélos"));

    press(s.getByRole("button", { name: "Supprimer : Le local à vélos" }));
    press(await s.findByRole("button", { name: "Supprimer" }));
    const alert = await screen.findByTestId("meeting-alert");
    expect(alert).toHaveTextContent("Seuls les organisateurs de la réunion valident, suppriment ou reportent une proposition.");
    expect(document.activeElement).toBe(alert);
  });

  it("closed with the meeting: no new proposal, the notice says so; nothing at all for a reader without proposals", async () => {
    serve({ ...BASE, status: "ended", proposals: { ...PROPS, can_propose: false, closed_notice: "Réunion terminée : plus de nouvelle proposition." } });
    renderPage();
    const s = await section();
    expect(s.getByText("Réunion terminée : plus de nouvelle proposition.")).toBeInTheDocument();
    expect(s.queryByRole("button", { name: "Proposer un point" })).not.toBeInTheDocument();
    cleanup();

    serve({ ...BASE, proposals: { ...PROPS, items: [], can_propose: false } });
    renderPage();
    await screen.findByRole("heading", { level: 1 });
    expect(screen.queryByRole("region", { name: "Propositions" })).not.toBeInTheDocument();
  });

  it("an organizer refuses a point with a note, edits it, then deletes it; the point stays, marked refused", async () => {
    const calls = serve({ ...BASE, proposals: structuredClone(ORGANIZATION) });
    renderPage();
    const s = await section();
    press(s.getByRole("button", { name: "Refuser : Le local à vélos" }));
    const note = await s.findByRole("textbox", { name: /Pourquoi ce point n'est-il pas retenu/ });
    await waitFor(() => expect(document.activeElement).toBe(note));
    fireEvent.change(note, { target: { value: "Déjà tranché en octobre." } });
    press(s.getByRole("button", { name: "Refuser le point" }));
    await waitFor(() => expect(said()).toHaveTextContent("Le point est refusé : son auteur est prévenu."));
    expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/agenda_proposals/1/refuse", body: { note: "Déjà tranché en octobre." } });
    const refusal = await s.findByTestId("proposal-refusal");
    expect(refusal).toHaveTextContent("Refusé");
    expect(refusal).toHaveTextContent("Déjà tranché en octobre.");
    expect(s.queryByRole("button", { name: "Refuser : Le local à vélos" })).not.toBeInTheDocument();

    press(s.getByRole("button", { name: "Modifier la note de refus : Le local à vélos" }));
    const editing = await s.findByRole("textbox", { name: "La note de refus" });
    expect(editing).toHaveValue("Déjà tranché en octobre.");
    fireEvent.change(editing, { target: { value: "On en reparle en janvier." } });
    press(s.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(said()).toHaveTextContent("La note de refus est enregistrée."));
    expect(calls.at(-1)).toEqual({ method: "PATCH", path: "/recordings/40/agenda_proposals/1/refusal_note", body: { note: "On en reparle en janvier." } });

    press(await s.findByRole("button", { name: "Supprimer la note de refus : Le local à vélos" }));
    await waitFor(() => expect(said()).toHaveTextContent("La note de refus est supprimée."));
    expect(calls.at(-1)).toEqual({ method: "PATCH", path: "/recordings/40/agenda_proposals/1/refusal_note", body: { note: "" } });
    await waitFor(() => expect(s.getByTestId("proposal-refusal")).toHaveTextContent("Sans note."));
  });

  it("a participant supports another's point and withdraws it; never their own", async () => {
    const calls = serve({ ...BASE, proposals: structuredClone(PROPS) });
    renderPage();
    const s = await section();
    const thumb = s.getByRole("button", { name: /Soutenir ce point : Le local à vélos/ });
    expect(thumb).toHaveAttribute("aria-pressed", "false");
    expect(s.queryByRole("button", { name: /Soutenir ce point : La fête d'automne/ })).not.toBeInTheDocument();
    press(thumb);
    await waitFor(() => expect(said()).toHaveTextContent("Ton soutien est ajouté."));
    expect(calls.at(-1)).toMatchObject({ method: "POST", path: "/recordings/40/agenda_proposals/1/support" });
    const removed = await s.findByRole("button", { name: /Retirer mon soutien : Le local à vélos\. Soutenu par Léa Martin/ });
    expect(removed).toHaveAttribute("aria-pressed", "true");
    press(removed);
    await waitFor(() => expect(said()).toHaveTextContent("Ton soutien est retiré."));
    expect(calls.at(-1)).toMatchObject({ method: "DELETE", path: "/recordings/40/agenda_proposals/1/support" });
  });
});
