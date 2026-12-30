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
  status: "ended",
  type: null, previous: null, next: null,
  organizers: ["Léa Martin"], participants: ["Léa Martin"], attendees: [],
  agenda: [], meeting_notes: [], my_note: null, actions: [], task_targets: null,
  minutes: null,
  minutes_gestures: { source: "", by_hand: false, can_request: true, can_share: false, public_link: null },
  creator: null, created_at: null, recurrence_label: null, ended_times: null, type_links: [], last_time: null, transcript: null,
  comments: [], can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
  subscription: { sentence: "Personne ne sera prévenu quand quelqu'un commentera.", subscribers: [], subscribed: false, can_subscribe: false, candidates: [] },
};

type Call = { method: string; path: string; body: unknown };

// `nova` : how many rereads before Nova's text lands, after a request.
function serve(base: MeetingPage, refuse: Record<string, [number, string]> = {}, nova = 1) {
  const state: MeetingPage = structuredClone(base);
  const calls: Call[] = [];
  let waiting = -1;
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
      if (method === "GET" && path === "/my/meetings/40") {
        if (waiting >= 0 && waiting-- === 0) {
          state.minutes = { html: "<p>Par Nova</p>", by_nova: true, retouched: false, template: "Classique", edited_by: null, edited_at: null, nova_stamp: "le 3 décembre à 10 h 05 · gabarit « Classique »", edit_stamp: null };
          state.minutes_gestures = { ...state.minutes_gestures!, by_hand: false, source: "<p>Par Nova</p>" };
        }
        return ok({ meeting: structuredClone(state) });
      }
      if (method === "PATCH" && path === "/recordings/40/minutes") {
        state.minutes = body.minutes
          ? { html: body.minutes, by_nova: false, retouched: false, template: null, edited_by: "Léa Martin", edited_at: "2026-12-03T10:05:00+01:00", nova_stamp: null, edit_stamp: "Écrit par Léa Martin le 3 décembre à 10 h 05" }
          : null;
        state.minutes_gestures = { ...state.minutes_gestures!, by_hand: !!body.minutes, source: body.minutes };
        return ok({});
      }
      if (method === "POST" && path === "/recordings/40/minutes") {
        waiting = nova;
        return ok({ status: "queued" }, 202);
      }
      if (path === "/recordings/40/minutes/share") return ok(null, 204);
      if (path === "/recordings/40/public_link" && state.minutes_gestures?.public_link) {
        const active = method === "POST" ? true : !!body.active;
        state.minutes_gestures.public_link = { link: { active, path: "/public/jetonExemple" } };
        return ok({ public_link: { active } }, method === "POST" ? 201 : 200);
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

// Le presse-papiers seul : remplacer tout `navigator` éteindrait `onLine`, et
// le client de requêtes se croirait hors ligne.
function presse(clipboard: { writeText: (t: string) => Promise<void> }) {
  Object.defineProperty(navigator, "clipboard", { value: clipboard, configurable: true });
}

afterEach(() => {
  cleanup();
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

describe("Meeting minutes", () => {
  it("writing the minutes: the editor opens on them alone, saving announces and gives the focus back", async () => {
    const calls = serve(BASE);
    renderPage();
    expect(await screen.findByText("Pas encore de compte rendu.")).toBeInTheDocument();
    press(screen.getByRole("button", { name: "Écrire le compte rendu" }));
    const editor = await screen.findByRole("textbox", { name: "Le compte rendu" });
    await waitFor(() => expect(document.activeElement).toBe(editor));
    editor.innerHTML = "<p>On garde l'enveloppe.</p>";
    fireEvent.input(editor);
    press(screen.getByRole("button", { name: "Enregistrer le compte rendu" }));
    await waitFor(() => expect(said()).toHaveTextContent("Le compte rendu est enregistré."));
    expect(calls.at(-1)).toEqual({ method: "PATCH", path: "/recordings/40/minutes", body: { minutes: "<p>On garde l'enveloppe.</p>" } });
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Modifier le compte rendu"));
    expect(screen.getByText("Écrit par Léa Martin le 3 décembre à 10 h 05.")).toBeInTheDocument();
    expect(within(screen.getByTestId("meeting-minutes")).getByText("On garde l'enveloppe.")).toBeInTheDocument();
  });

  it("Escape closes the editor without saving", async () => {
    const calls = serve(BASE);
    renderPage();
    press(await screen.findByRole("button", { name: "Écrire le compte rendu" }));
    const editor = await screen.findByRole("textbox", { name: "Le compte rendu" });
    fireEvent.keyDown(editor, { key: "Escape" });
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Écrire le compte rendu"));
    expect(calls).toHaveLength(0);
  });

  it("asking Nova says it is on its way, then that its text has arrived", async () => {
    const calls = serve(BASE, {}, 1);
    renderPage();
    press(await screen.findByRole("button", { name: "Demander à Nova" }));
    await waitFor(() => expect(said()).toHaveTextContent("Nova rédige le compte rendu"));
    expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/minutes", body: {} });
    expect(document.activeElement).toHaveAccessibleName("Demander à Nova");
    expect(document.activeElement).toHaveAttribute("aria-disabled", "true");
    await waitFor(() => expect(said()).toHaveTextContent("Le compte rendu de Nova est arrivé."), { timeout: 8000 });
    expect(screen.getByText("Rédigé par Nova, le 3 décembre à 10 h 05 · gabarit « Classique ».")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Redemander à Nova" })).toBeInTheDocument();
  }, 12000);

  it("minutes written by hand are replaced only after a confirmation; Escape is « Annuler »", async () => {
    const calls = serve({
      ...BASE,
      minutes: { html: "<p>À la main</p>", by_nova: false, retouched: false, template: null, edited_by: "Léa Martin", edited_at: null, nova_stamp: null, edit_stamp: null },
      minutes_gestures: { source: "<p>À la main</p>", by_hand: true, can_request: true, can_share: false, public_link: null },
    });
    renderPage();
    press(await screen.findByRole("button", { name: "Demander à Nova" }));
    const group = await screen.findByRole("group", { name: "Remplacer le compte rendu existant ?" });
    await waitFor(() => expect(document.activeElement).toBe(within(group).getByRole("button", { name: "Remplacer" })));
    fireEvent.keyDown(document.activeElement!, { key: "Escape" });
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Demander à Nova"));
    expect(calls).toHaveLength(0);
    press(screen.getByRole("button", { name: "Demander à Nova" }));
    press(await screen.findByRole("button", { name: "Remplacer" }));
    await waitFor(() => expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/minutes", body: { force: true } }));
  });

  it("a refusal from Nova's door is an alert that takes the focus, read again on a repeat", async () => {
    serve(BASE, { "POST /recordings/40/minutes": [403, "organizers_only"] });
    renderPage();
    press(await screen.findByRole("button", { name: "Demander à Nova" }));
    const alert = await screen.findByTestId("minutes-alert");
    expect(alert).toHaveTextContent("Seuls les organisateurs, les participants et les admins du hub demandent le compte rendu à Nova.");
    expect(document.activeElement).toBe(alert);
    expect(screen.getByRole("region", { name: "Compte rendu" })).toContainElement(alert);
    expect(screen.queryByTestId("meeting-alert")).not.toBeInTheDocument();
    press(screen.getByRole("button", { name: "Demander à Nova" }));
    await waitFor(() => expect(screen.getByTestId("minutes-alert")).not.toBe(alert));
  });

  it("sharing has its own refusal, said next to the minutes", async () => {
    serve(
      {
        ...BASE,
        minutes: { html: "<p>Par Nova</p>", by_nova: true, retouched: false, template: null, edited_by: null, edited_at: null, nova_stamp: null, edit_stamp: null },
        minutes_gestures: { source: "<p>Par Nova</p>", by_hand: false, can_request: true, can_share: true, public_link: null },
      },
      { "POST /recordings/40/minutes/share": [403, "organizers_only"] },
    );
    renderPage();
    press(await screen.findByRole("button", { name: "Partager le compte rendu" }));
    const alert = await screen.findByTestId("minutes-alert");
    expect(alert).toHaveTextContent("Seuls les organisateurs partagent le compte rendu.");
    expect(document.activeElement).toBe(alert);
  });

  it("when Nova takes too long, the wait ends and says to come back later", async () => {
    serve(BASE, {}, 10_000);
    renderPage();
    const request = await screen.findByRole("button", { name: "Demander à Nova" });
    vi.useFakeTimers({ shouldAdvanceTime: true });
    press(request);
    await waitFor(() => expect(screen.getByTestId("minutes-waiting")).toBeInTheDocument());
    await vi.advanceTimersByTimeAsync(4000 * 47);
    await waitFor(() => expect(said()).toHaveTextContent("Nova n'a pas encore fini : recharge la page plus tard."));
    expect(screen.queryByTestId("minutes-waiting")).not.toBeInTheDocument();
  }, 15000);

  it("organizers share Nova's minutes again; a reader gets no gesture", async () => {
    const calls = serve({
      ...BASE,
      minutes: {
        html: "<p>Par Nova</p>", by_nova: false, retouched: true, template: null, edited_by: "Tom Exemple", edited_at: "2026-12-03T10:05:00+01:00",
        nova_stamp: "le 2 décembre à 17 h 32", edit_stamp: "Retouché par Tom Exemple le 3 décembre à 10 h 05",
      },
      minutes_gestures: { source: "<p>Par Nova</p>", by_hand: true, can_request: true, can_share: true, public_link: null },
    });
    renderPage();
    expect(await screen.findByText("Rédigé par Nova, le 2 décembre à 17 h 32. Retouché par Tom Exemple le 3 décembre à 10 h 05.")).toBeInTheDocument();
    press(screen.getByRole("button", { name: "Partager le compte rendu" }));
    await waitFor(() => expect(said()).toHaveTextContent("Les participants sont prévenus du compte rendu."));
    expect(calls.at(-1)).toMatchObject({ method: "POST", path: "/recordings/40/minutes/share" });
    expect(document.activeElement).toHaveAccessibleName("Partager le compte rendu");
    cleanup();

    serve({ ...BASE, can_write: false, minutes_gestures: null });
    renderPage();
    expect(await screen.findByText("Pas encore de compte rendu.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /compte rendu|Nova/ })).not.toBeInTheDocument();
  });
  it("the public link of the minutes: get it, copy it, open it, disable and enable it again, the focus following", async () => {
    const writeText = vi.fn().mockResolvedValue(undefined);
    presse({ writeText });
    const calls = serve({
      ...BASE,
      minutes: { html: "<p>Décisions.</p>", by_nova: false, retouched: false, template: null, edited_by: "Léa Martin", edited_at: "2026-12-03T10:05:00+01:00", nova_stamp: null, edit_stamp: null },
      minutes_gestures: { source: "<p>Décisions.</p>", by_hand: true, can_request: false, can_share: false, public_link: { link: null } },
    });
    renderPage();
    const block = await screen.findByTestId("minutes-public-link");
    expect(within(block).getByRole("heading", { name: "Lien public du compte rendu" })).toBeInTheDocument();
    expect(block).toHaveTextContent("La personne qui reçoit ce lien lit le compte rendu, sans compte.");
    press(within(block).getByRole("button", { name: "Obtenir un lien public" }));
    await waitFor(() => expect(said()).toHaveTextContent("Lien public du compte rendu créé."));
    expect(calls.at(-1)).toMatchObject({ method: "POST", path: "/recordings/40/public_link" });
    const url = `${window.location.origin}/public/jetonExemple`;
    expect(await screen.findByLabelText("Adresse du lien public")).toHaveValue(url);
    expect(screen.getByTestId("minutes-link-status")).toHaveTextContent("Actif");
    expect(screen.getByTestId("minutes-link-open")).toHaveAttribute("href", "/public/jetonExemple");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("minutes-link-copy")));

    press(screen.getByTestId("minutes-link-copy"));
    await waitFor(() => expect(writeText).toHaveBeenCalledWith(url));
    await waitFor(() => expect(said()).toHaveTextContent("Lien public du compte rendu copié."));

    press(screen.getByRole("button", { name: "Désactiver le lien" }));
    await waitFor(() => expect(screen.getByTestId("minutes-link-status")).toHaveTextContent("Désactivé"));
    expect(calls.at(-1)).toEqual({ method: "PATCH", path: "/recordings/40/public_link", body: { active: false } });
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Réactiver le lien"));
    press(screen.getByRole("button", { name: "Réactiver le lien" }));
    await waitFor(() => expect(screen.getByTestId("minutes-link-status")).toHaveTextContent("Actif"));
    expect(calls.at(-1)).toEqual({ method: "PATCH", path: "/recordings/40/public_link", body: { active: true } });
  });

  it("during an impersonation, getting the public link is refused in words, next to the minutes, with the focus", async () => {
    serve(
      {
        ...BASE,
        minutes: { html: "<p>Décisions.</p>", by_nova: false, retouched: false, template: null, edited_by: "Léa Martin", edited_at: "2026-12-03T10:05:00+01:00", nova_stamp: null, edit_stamp: null },
        minutes_gestures: { source: "<p>Décisions.</p>", by_hand: true, can_request: false, can_share: false, public_link: { link: null } },
      },
      { "POST /recordings/40/public_link": [403, "impersonation_refused"] },
    );
    renderPage();
    press(await screen.findByTestId("minutes-link-create"));
    const alert = await screen.findByTestId("minutes-alert");
    expect(alert).toHaveTextContent("Pendant une prise d'identité, on n'ouvre ni ne rouvre de lien public : fais-le en ton nom propre.");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(screen.getByTestId("minutes-link-create")).toBeInTheDocument();
  });

  it("no public link block when there is nothing to share", async () => {
    serve(BASE);
    renderPage();
    await screen.findByText("Pas encore de compte rendu.");
    expect(screen.queryByTestId("minutes-public-link")).not.toBeInTheDocument();
  });
});
