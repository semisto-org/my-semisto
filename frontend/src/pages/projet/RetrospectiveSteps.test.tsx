import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { RetroNote, RetrospectivePage } from "../../api/projectRetrospectives";

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const grid = (rows: string[], cols: string[]) => Object.fromEntries(rows.map((r) => [r, Object.fromEntries(cols.map((c) => [c, ""]))]));
const note = (id: number, kind: string, text: string, extra: Partial<RetroNote> = {}): RetroNote => ({
  id,
  kind,
  text,
  author: "Julie Exemple",
  mine: false,
  votes_count: 0,
  voted: false,
  ...extra,
});

const PAGE: RetrospectivePage = {
  project: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3, writable: true },
  board: { id: 50, title: "Rétrospectives" },
  members: [{ id: 2, name: "Julie Exemple" }],
  retrospective: {
    id: 61,
    title: "Rétro de fin de projet",
    kind: "end_of_project",
    kind_label: "Fin de projet",
    held_on: null,
    held_on_label: null,
    facilitator: null,
    steps: ["prep", "timeline", "aar", "kiss", "decisions", "follow"],
    project_sheet: grid(["client"], ["planned", "actual"]),
    client_rating: "",
    client_liked: "",
    client_wished: "",
    key_moments: "",
    tensions: "La palette végétale",
    aar: { ...grid(["time_budget", "expectations", "quality", "collaboration"], ["planned", "happened", "why", "lesson"]), quality: { planned: "", happened: "", why: "", lesson: "Valider plus tôt" } },
    checklist: {},
    follow_up_on: null,
    follow_up_observations: {},
    notes: [
      note(81, "high", "La visite de terrain"),
      note(82, "low", "Le devis sous-estimé"),
      note(83, "keep", "La visite à deux", { votes_count: 1 }),
      note(84, "keep", "Le carnet de terrain partagé", { votes_count: 2, voted: true }),
      note(85, "stop", "Les réunions sans ordre du jour"),
    ],
    votes_left: 2,
    votes_per_person: 3,
    max_actions: 3,
    actions: [],
    comments: [],
    comments_closed: false,
    can_comment: true,
    boosts: [],
    can_boost: true,
    subscription: { sentence: "Personne n'est prévenu.", subscribers: [], subscribed: false, can_subscribe: true, candidates: [] },
    actions_list: null,
  },
};

type Call = { url: string; method: string; body?: Record<string, unknown>; hub?: string };

// A small server that keeps the notes, the votes and the tokens left.
function serve(page: RetrospectivePage = PAGE, refuse: Record<string, [number, string]> = {}) {
  const state = structuredClone(page);
  const calls: Call[] = [];
  let next = 90;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      const body = init.body ? JSON.parse(init.body as string) : undefined;
      const path = url.replace(/^\/api\/v1/, "");
      calls.push({ url, method, body, hub: headers["X-Hub-Id"] });
      const json = (b: unknown, status = 200) => Promise.resolve(new Response(status === 204 ? null : JSON.stringify(b), { status }));
      if (url.endsWith("/me")) return json(ME);
      const r = refuse[`${method} ${path}`];
      if (r) return json({ error: { code: r[1] } }, r[0]);
      const retro = state.retrospective;
      if (method === "POST" && path === "/recordings") {
        retro.notes.push(note(next++, body.kind, body.title, { author: "Léa Martin", mine: true }));
        return json({ recording: { id: next } }, 201);
      }
      const m = path.match(/^\/recordings\/(\d+)$/);
      if (m && method === "DELETE") {
        retro.notes = retro.notes.filter((n) => n.id !== Number(m[1]));
        return json(null, 204);
      }
      if (m && method === "PATCH" && "voted" in body) {
        const n = retro.notes.find((x) => x.id === Number(m[1]))!;
        if (body.voted && !n.voted) {
          n.voted = true;
          n.votes_count += 1;
          retro.votes_left -= 1;
        } else if (!body.voted && n.voted) {
          n.voted = false;
          n.votes_count -= 1;
          retro.votes_left += 1;
        }
        return json({ recording: { id: n.id } });
      }
      if (m && method === "PATCH") return json({ recording: { id: 61 } });
      if (path.startsWith("/my/projects/7/retrospectives/61")) return json({ project_retrospective: structuredClone(state) });
      return json({});
    }),
  );
  return calls;
}

function renderPage(entry: string) {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: [entry] })} />
    </QueryClientProvider>,
  );
}

const said = (text: string) => waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === text)).toBe(true));

describe("Rétrospective, étapes 1 à 3", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("Timeline: the green and red notes, sticking one keeps the focus in its field, taking one off sends it to the trash", async () => {
    const calls = serve();
    renderPage("/projets/7/retrospectives/61?step=timeline");
    const high = await screen.findByRole("region", { name: "Moments forts" });
    const low = screen.getByRole("region", { name: "Moments difficiles" });
    expect(within(high).getByText("La visite de terrain")).toBeInTheDocument();
    expect(within(low).getByText("Le devis sous-estimé")).toBeInTheDocument();
    expect(screen.getByRole("textbox", { name: "Les zones de tension" })).toHaveValue("La palette végétale");

    const field = within(high).getByRole("textbox", { name: "Nouveau post-it : Moments forts" });
    fireEvent.click(within(high).getByRole("button", { name: "Coller" }));
    expect(await within(high).findByRole("alert")).toHaveTextContent("Écris le post-it avant de le coller.");
    expect(field).toHaveAttribute("aria-invalid", "true");
    await waitFor(() => expect(field).toHaveFocus());
    expect(calls.some((c) => c.method === "POST")).toBe(false);
    const first = within(high).getByRole("alert");
    fireEvent.click(within(high).getByRole("button", { name: "Coller" }));
    await waitFor(() => expect(within(high).getByRole("alert")).not.toBe(first));

    fireEvent.change(field, { target: { value: "La présentation au client" } });
    expect(field).not.toHaveAttribute("aria-invalid");
    fireEvent.click(within(high).getByRole("button", { name: "Coller" }));
    await said("Post-it collé dans « Moments forts ».");
    expect(calls.find((c) => c.method === "POST")).toMatchObject({
      hub: "3",
      body: { type: "RetroNote", project_id: 7, parent_id: 61, kind: "high", title: "La présentation au client" },
    });
    expect(await within(high).findByText("La présentation au client")).toBeInTheDocument();
    expect(field).toHaveValue("");
    await waitFor(() => expect(field).toHaveFocus());

    fireEvent.click(within(low).getByRole("button", { name: "Retirer le post-it « Le devis sous-estimé »" }));
    await said("Le post-it « Le devis sous-estimé » est dans la corbeille du projet.");
    expect(calls.at(-2)).toMatchObject({ method: "DELETE", url: "/api/v1/recordings/82" });
    await waitFor(() => expect(within(low).queryByText("Le devis sous-estimé")).not.toBeInTheDocument());
    await waitFor(() => expect(within(low).getByRole("textbox", { name: "Nouveau post-it : Moments difficiles" })).toHaveFocus());
  });

  it("AAR: four axes, four questions each, a field saves itself into its cell", async () => {
    const calls = serve();
    renderPage("/projets/7/retrospectives/61?step=aar");
    await screen.findByRole("heading", { level: 2, name: "2. After Action Review" });
    expect(screen.getAllByRole("group").map((g) => g.querySelector("legend")?.textContent)).toEqual([
      "Temps et budget",
      "Attentes client vs livré",
      "Qualité du travail (terrain, palette végétale, phasage)",
      "Collaboration dans l'équipe",
    ]);
    const lesson = screen.getByRole("textbox", { name: "Qualité du travail (terrain, palette végétale, phasage) : Que retient-on ?" });
    expect(lesson).toHaveValue("Valider plus tôt");
    const why = screen.getByRole("textbox", { name: "Temps et budget : Pourquoi l'écart ?" });
    fireEvent.change(why, { target: { value: "Le terrain était plus grand" } });
    fireEvent.blur(why);
    await waitFor(() =>
      expect(calls.find((c) => c.method === "PATCH")).toMatchObject({ url: "/api/v1/recordings/61", body: { aar: { time_budget: { why: "Le terrain était plus grand" } } } }),
    );
  });

  it("KISS: the most voted first, voting and withdrawing a token, the focus stays on the button", async () => {
    const calls = serve();
    renderPage("/projets/7/retrospectives/61?step=kiss");
    const keep = await screen.findByRole("region", { name: "Keep : on garde" });
    expect(within(keep).getAllByTestId("retro-note").map((n) => n.firstChild?.textContent)).toEqual(["Le carnet de terrain partagé", "La visite à deux"]);
    expect(screen.getByTestId("retro-votes-left")).toHaveTextContent("Il te reste 2 gommettes.");
    const mine = within(keep).getByRole("button", { name: "2 votes pour « Le carnet de terrain partagé »" });
    expect(mine).toHaveAttribute("aria-pressed", "true");

    const other = within(keep).getByRole("button", { name: "1 vote pour « La visite à deux »" });
    other.focus();
    fireEvent.click(other);
    await said("Vote posé pour « La visite à deux ». Il te reste 1 gommette.");
    expect(calls.find((c) => c.method === "PATCH")).toMatchObject({ url: "/api/v1/recordings/83", body: { voted: true }, hub: "3" });
    const now = await within(keep).findByRole("button", { name: "2 votes pour « La visite à deux »" });
    expect(now).toHaveAttribute("aria-pressed", "true");
    await waitFor(() => expect(now).toHaveFocus());
    expect(screen.getByTestId("retro-votes-left")).toHaveTextContent("Il te reste 1 gommette.");

    const carnet = within(keep).getByRole("button", { name: "2 votes pour « Le carnet de terrain partagé »" });
    fireEvent.click(carnet);
    await said("Vote retiré pour « Le carnet de terrain partagé ». Il te reste 2 gommettes.");
  });

  it("KISS: with no token left, a vote is refused before reaching the server, and the refusal takes the focus", async () => {
    const calls = serve({ ...PAGE, retrospective: { ...PAGE.retrospective, votes_left: 0 } });
    renderPage("/projets/7/retrospectives/61?step=kiss");
    const stop = await screen.findByRole("region", { name: "Stop : on arrête" });
    expect(screen.getByTestId("retro-votes-left")).toHaveTextContent("Tes gommettes sont toutes posées.");
    const b = within(stop).getByRole("button", { name: "0 vote pour « Les réunions sans ordre du jour »" });
    expect(b).toHaveAttribute("aria-disabled", "true");
    fireEvent.click(b);
    const alert = await screen.findByTestId("meeting-alert");
    expect(alert).toHaveTextContent("Tu as déjà posé tes 3 gommettes : retire-en une pour voter ailleurs.");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(calls.some((c) => c.method === "PATCH")).toBe(false);
  });

  it("a server refusal of a note says why and takes the focus; the text stays", async () => {
    serve(PAGE, { "POST /recordings": [403, "read_only_project"] });
    renderPage("/projets/7/retrospectives/61?step=kiss");
    const start = await screen.findByRole("region", { name: "Start : on commence" });
    const field = within(start).getByRole("textbox", { name: "Nouveau post-it : Start : on commence" });
    fireEvent.change(field, { target: { value: "Faire valider la palette" } });
    fireEvent.click(within(start).getByRole("button", { name: "Coller" }));
    const alert = await screen.findByTestId("meeting-alert");
    expect(alert).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(field).toHaveValue("Faire valider la palette");
    expect(field).not.toHaveAttribute("aria-invalid");
  });

  it("a reader reads the notes and their votes, without a field, a vote or a trash button", async () => {
    serve({ ...PAGE, project: { ...PAGE.project, writable: false }, members: [] });
    renderPage("/projets/7/retrospectives/61?step=kiss");
    const keep = await screen.findByRole("region", { name: "Keep : on garde" });
    expect(within(keep).getByText("2 votes")).toBeInTheDocument();
    expect(within(keep).queryByRole("button")).not.toBeInTheDocument();
    expect(within(keep).queryByRole("textbox")).not.toBeInTheDocument();
    expect(screen.queryByTestId("retro-votes-left")).not.toBeInTheDocument();
  });
});
