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

const BASE: MeetingPage = {
  event: { ics_url: "/schedule_entries/1/ical", google_sync: null, page: null, can_create_page: false, registrations: null, logistics: null, can_cancel: false, can_reinstate: false, can_resync_google: false },
  id: 40,
  title: "Réunion d'équipe : novembre",
  url_v1: "/schedule_entries/40",
  project: { id: 11, name: "Coordination", url: "/app/projets/11" },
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
  comments: [], comments_closed: false, can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
  subscription: { sentence: "Personne ne sera prévenu quand quelqu'un commentera.", subscribers: [], subscribed: false, can_subscribe: false, candidates: [] },
};

type Call = { method: string; path: string; body: unknown };

function serve(base: MeetingPage, refuse: Record<string, [number, string]> = {}) {
  const state: MeetingPage = structuredClone(base);
  const calls: Call[] = [];
  let n = 100;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const path = url.replace(/^\/api\/v1/, "");
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      if (method !== "GET") calls.push({ method, path, body });
      const refus = refuse[`${method} ${path}`];
      if (refus) return ok({ error: { code: refus[1] } }, refus[0]);
      if (method === "GET" && path === "/my/meetings/40") return ok({ meeting: structuredClone(state) });
      if (method === "POST" && path === "/recordings/40/comments") {
        state.comments.push({ id: n++, author: "Léa Martin", created_at: "2026-12-03T15:00:00+01:00", created_label: "3 décembre 2026 à 15:00", body_html: body.body, voice_note: false, ...MENU });
        return ok({}, 201);
      }
      if (method === "POST" && path === "/recordings/40/boost") {
        state.boosts.push({ id: n++, content: body.content, author: "Léa Martin", mine: true });
        return ok({}, 201);
      }
      if (method === "DELETE" && path === "/recordings/40/boost") {
        state.boosts = state.boosts.filter((b) => b.id !== body.boost_id);
        return ok(null, 204);
      }
      if (method === "DELETE" && /^\/recordings\/\d+$/.test(path)) {
        state.comments = state.comments.filter((c) => `/recordings/${c.id}` !== path);
        return ok(null, 204);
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

const MENU = { boosts: [], can_boost: false, can_edit: false, can_trash: false, bookmarked: false, notified: [] };
const COMMENTS: MeetingPage["comments"] = [
  { id: 1, author: "Tom Exemple", created_at: "2026-12-01T08:30:00+01:00", created_label: "1 décembre 2026 à 08:30", body_html: "<p>Je serai en retard.</p>", voice_note: false, ...MENU },
  { id: 2, author: "Léa Martin", created_at: "2026-12-01T09:40:00+01:00", created_label: "1 décembre 2026 à 09:40", body_html: "<p>Le lien du tableau.</p>", voice_note: false, ...MENU },
  { id: 3, author: null, created_at: "2026-12-01T12:00:00+01:00", created_label: "1 décembre 2026 à 12:00", body_html: null, voice_note: true, ...MENU },
];
const SEPARATORS = [
  { label: "Pendant la réunion", at: "2026-12-01T09:00:00+01:00" },
  { label: "Après la réunion", at: "2026-12-01T11:00:00+01:00" },
];

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Meeting thread", () => {
  it("reads the thread with its « Pendant / Après » separators, and posts a comment that takes the focus", async () => {
    const calls = serve({ ...BASE, status: "ended", can_comment: true, comments: COMMENTS, thread_separators: SEPARATORS });
    renderPage();
    const fil = within(await screen.findByRole("region", { name: "Commentaires" }));
    // The separators are not counted as comments: three comments, two separators, in order.
    const items = fil.getAllByRole("listitem").map((li) => li.textContent);
    expect(items).toHaveLength(3);
    expect(items[0]).toContain("Je serai en retard.");
    expect(items[1]).toContain("Le lien du tableau.");
    expect(items[2]).toContain("note vocale");
    // Each comment has its ••• menu, and the subscribers block closes the thread.
    expect(fil.getByRole("button", { name: "Actions sur le commentaire de Tom Exemple" })).toHaveAttribute("aria-expanded", "false");
    expect(fil.getByRole("region", { name: "Abonnés" })).toHaveTextContent("Personne ne sera prévenu quand quelqu'un commentera.");
    const seps = fil.getAllByTestId("thread-separator");
    expect(seps.map((x) => x.textContent)).toEqual(["Pendant la réunion", "Après la réunion"]);
    for (const sep of seps) {
      expect(sep).toHaveAttribute("role", "presentation");
      expect(within(sep).getByText(sep.textContent ?? "")).not.toHaveAttribute("aria-hidden");
    }
    const ordre = Array.from(screen.getByTestId("meeting-thread").children).map((li) => (li.getAttribute("role") === "presentation" ? "separator" : "comment"));
    expect(ordre).toEqual(["comment", "separator", "comment", "separator", "comment"]);

    press(fil.getByRole("button", { name: "Commenter" }));
    const alerte = await fil.findByRole("alert");
    expect(alerte).toHaveTextContent("Écris ton commentaire avant de le publier.");
    const editeur = fil.getByRole("textbox", { name: "Ajouter un commentaire" });
    expect(editeur).toHaveAttribute("aria-invalid", "true");
    await waitFor(() => expect(document.activeElement).toBe(editeur));

    editeur.innerHTML = "<p>Merci pour la séance.</p>";
    fireEvent.input(editeur);
    press(fil.getByRole("button", { name: "Commenter" }));
    await waitFor(() => expect(said()).toHaveTextContent("Commentaire publié."));
    expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/comments", body: { body: "<p>Merci pour la séance.</p>" } });
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Merci pour la séance."));
  });

  it("trashing one's comment hands the focus to the « Commentaires » heading, never to the body", async () => {
    const mine = { ...COMMENTS[1]!, can_trash: true };
    serve({ ...BASE, status: "ended", can_comment: true, comments: [COMMENTS[0]!, mine] });
    renderPage();
    const fil = within(await screen.findByRole("region", { name: "Commentaires" }));
    press(fil.getByRole("button", { name: "Actions sur le commentaire de Léa Martin" }));
    press(fil.getByRole("button", { name: "Mettre à la corbeille" }));
    press(within(fil.getByRole("group", { name: /corbeille du projet/ })).getByRole("button", { name: "Mettre à la corbeille" }));
    const titre = fil.getByRole("heading", { level: 2, name: "Commentaires" });
    await waitFor(() => expect(document.activeElement).toBe(titre));
    await waitFor(() => expect(fil.queryByText("Le lien du tableau.")).not.toBeInTheDocument());
    expect(document.activeElement).toBe(titre);
  });

  it("a separator with nothing before it is not drawn; a reader reads without a composer; a closed thread says so", async () => {
    serve({ ...BASE, comments: COMMENTS.slice(1, 2), thread_separators: SEPARATORS });
    renderPage();
    const fil = within(await screen.findByRole("region", { name: "Commentaires" }));
    expect(fil.queryByTestId("thread-separator")).not.toBeInTheDocument();
    expect(fil.queryByRole("textbox")).not.toBeInTheDocument();
    cleanup();

    serve({ ...BASE, comments_closed: true });
    renderPage();
    expect(await screen.findByText("La discussion est close : on ne peut plus commenter.")).toBeInTheDocument();
    expect(screen.getByText("Aucun commentaire pour l'instant.")).toBeInTheDocument();
  });

  it("a server refusal on a comment is said without marking the field invalid", async () => {
    serve({ ...BASE, can_comment: true }, { "POST /recordings/40/comments": [500, ""] });
    renderPage();
    const fil = within(await screen.findByRole("region", { name: "Commentaires" }));
    const editeur = fil.getByRole("textbox", { name: "Ajouter un commentaire" });
    editeur.innerHTML = "<p>Bonjour</p>";
    fireEvent.input(editeur);
    press(fil.getByRole("button", { name: "Commenter" }));
    expect(await fil.findByRole("alert")).toHaveTextContent("Ton texte est gardé.");
    expect(editeur).not.toHaveAttribute("aria-invalid");
    expect(editeur).toHaveTextContent("Bonjour");
  });

  it("a meeting shows who is notified without opt-out or people manager", async () => {
    serve({
      ...BASE,
      can_comment: true,
      can_write: true,
      subscription: {
        sentence: "2 personnes seront prévenues quand quelqu'un commentera.",
        subscribers: [
          { id: 1, name: "Léa Martin" },
          { id: 2, name: "Tom Exemple" },
        ],
        subscribed: true,
        can_subscribe: true,
        can_opt_out: false,
        can_manage_people: false,
        candidates: [
          { id: 1, name: "Léa Martin", subscribed: true, locked: true },
          { id: 2, name: "Tom Exemple", subscribed: true, locked: true },
        ],
      },
    });
    renderPage();
    const abonnes = within(await screen.findByRole("region", { name: "Abonnés" }));
    expect(abonnes.getByText("2 personnes seront prévenues quand quelqu'un commentera.")).toBeInTheDocument();
    expect(abonnes.getByRole("list")).toHaveTextContent("Léa Martin");
    expect(abonnes.queryByRole("button", { name: "Ne pas me notifier" })).not.toBeInTheDocument();
    expect(abonnes.queryByRole("button", { name: "Ajouter/retirer des personnes…" })).not.toBeInTheDocument();
  });
});
