import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { RetroAction, RetroNote, RetrospectivePage } from "../../api/projectRetrospectives";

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

const action = (id: number, title: string, extra: Partial<RetroAction> = {}): RetroAction => ({
  id,
  title,
  completed: false,
  assignees: ["Julie Exemple"],
  due_on: "2027-01-10",
  due_on_label: "10 janvier 2027",
  ...extra,
});

// A small server that keeps the actions, the thread, and creates the follow-up retro.
function serve(page: RetrospectivePage = PAGE, refuse: Record<string, [number, string]> = {}) {
  const state = structuredClone(page);
  const calls: Call[] = [];
  let next = 200;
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
      if (method === "POST" && path === "/recordings" && body.type === "Todo") {
        retro.actions.push(action(next++, body.title, { assignees: body.assignee_ids.length ? ["Julie Exemple"] : [], due_on: body.due_on }));
        retro.actions_list = { id: 99, title: "Tâches : Rétro de fin de projet" };
        return json({ recording: { id: next - 1 } }, 201);
      }
      if (method === "POST" && path === "/recordings" && body.type === "Retrospective") return json({ recording: { id: 62 } }, 201);
      if (method === "POST" && path === "/recordings/61/comments") {
        retro.comments.push({
          id: next++,
          author: "Léa Martin",
          created_at: new Date().toISOString(),
          created_label: "3 décembre 2026 à 10:00",
          body_html: body.body,
          voice_note: false,
        } as never);
        return json({ recording: { id: next - 1 } }, 201);
      }
      if (method === "POST" && path === "/recordings/61/boost") {
        retro.boosts.push({ id: next++, content: body.content, author: "Léa Martin", mine: true });
        return json({}, 201);
      }
      const m = path.match(/^\/recordings\/(\d+)$/);
      if (m && method === "PATCH" && "completed" in body) {
        const a = retro.actions.find((x) => x.id === Number(m[1]))!;
        a.completed = body.completed;
        return json({ recording: { id: a.id } });
      }
      if (m && method === "PATCH") return json({ recording: { id: 61 } });
      if (path.startsWith("/my/projects/7/retrospectives/62"))
        return json({ project_retrospective: { ...structuredClone(state), retrospective: { ...structuredClone(state.retrospective), id: 62, title: "Rétro de suivi à 1 an", kind: "follow_up", kind_label: "Suivi", steps: ["prep", "observations", "timeline", "aar", "kiss", "decisions", "follow"] } } });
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

describe("Rétrospective, décisions, suivi et fil", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("decides an action from the most voted track, through POST /recordings under the retro", async () => {
    const calls = serve();
    renderPage("/projets/7/retrospectives/61?step=decisions");
    await screen.findByRole("heading", { level: 2, name: "4. Décisions" });
    expect(screen.getByText("Aucune tâche décidée pour l'instant.")).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Voir la liste de tâches" })).not.toBeInTheDocument();

    const tracks = screen.getByRole("list", { name: /Pistes les plus votées/ });
    expect(within(tracks).getAllByRole("button").map((b) => b.textContent)).toEqual(["Le carnet de terrain partagé· 2 votes", "La visite à deux· 1 vote"]);
    fireEvent.click(within(tracks).getByRole("button", { name: /Le carnet de terrain partagé/ }));
    const title = screen.getByRole("textbox", { name: "Tâche" });
    expect(title).toHaveValue("Le carnet de terrain partagé");
    await waitFor(() => expect(title).toHaveFocus());

    fireEvent.click(screen.getByRole("button", { name: "Ajouter la tâche" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Donne une échéance à la tâche.");
    const due = screen.getByLabelText("Échéance");
    expect(due).toHaveAttribute("aria-invalid", "true");
    expect(title).not.toHaveAttribute("aria-invalid");
    await waitFor(() => expect(due).toHaveFocus());
    expect(calls.some((c) => c.method === "POST")).toBe(false);

    fireEvent.change(due, { target: { value: "2027-01-15" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter la tâche" }));
    await said("Tâche ajoutée au projet : « Le carnet de terrain partagé ».");
    const post = calls.find((c) => c.method === "POST")!;
    expect(post.hub).toBe("3");
    expect(post.body).toEqual({ type: "Todo", project_id: 7, parent_id: 61, title: "Le carnet de terrain partagé", due_on: "2027-01-15", assignee_ids: [] });
    const item = await screen.findByTestId("retro-action");
    expect(within(item).getByRole("link", { name: "Le carnet de terrain partagé" })).toHaveAttribute("href", "/projets/7/todos/200");
    expect(screen.getByRole("link", { name: "Voir la liste de tâches" })).toHaveAttribute("href", "/ouvrir/recording/99");
    await waitFor(() => expect(title).toHaveFocus());
    expect(title).toHaveValue("");
  });

  it("an empty action is refused on its fields, and said again when repeated", async () => {
    serve();
    renderPage("/projets/7/retrospectives/61?step=decisions");
    await screen.findByRole("heading", { level: 2, name: "4. Décisions" });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter la tâche" }));
    const first = await screen.findByRole("alert");
    expect(first).toHaveTextContent("Donne un intitulé et une échéance à la tâche.");
    expect(screen.getByRole("textbox", { name: "Tâche" })).toHaveAttribute("aria-describedby", "retro-action-error");
    fireEvent.click(screen.getByRole("button", { name: "Ajouter la tâche" }));
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(first));
  });

  it("three actions close the form; one is ticked through PATCH /recordings/:id", async () => {
    const page = structuredClone(PAGE);
    page.retrospective.actions = [action(101, "Valider la palette"), action(102, "Partager le carnet"), action(103, "Cadrer le devis", { completed: true })];
    page.retrospective.actions_list = { id: 99, title: "Tâches : Rétro de fin de projet" };
    const calls = serve(page);
    renderPage("/projets/7/retrospectives/61?step=decisions");
    expect(await screen.findByTestId("retro-actions-full")).toHaveTextContent("Les 3 tâches sont décidées.");
    expect(screen.queryByRole("button", { name: "Ajouter la tâche" })).not.toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 3, name: /Tâches décidées/ })).toHaveTextContent("(3 sur 3)");
    expect(screen.getByRole("checkbox", { name: "Fait : Cadrer le devis" })).toBeChecked();

    fireEvent.click(screen.getByRole("checkbox", { name: "Fait : Valider la palette" }));
    await said("« Valider la palette » est faite.");
    expect(calls.find((c) => c.method === "PATCH")!.body).toEqual({ completed: true });
    await waitFor(() => expect(screen.getByRole("checkbox", { name: "Fait : Valider la palette" })).toBeChecked());
  });

  it("a full list on the server is refused with an alert that takes the focus", async () => {
    serve(PAGE, { "POST /recordings": [422, "retro_actions_full"] });
    renderPage("/projets/7/retrospectives/61?step=decisions");
    await screen.findByRole("heading", { level: 2, name: "4. Décisions" });
    fireEvent.change(screen.getByRole("textbox", { name: "Tâche" }), { target: { value: "Une de trop" } });
    fireEvent.change(screen.getByLabelText("Échéance"), { target: { value: "2027-02-01" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter la tâche" }));
    const alert = await screen.findByTestId("meeting-alert");
    expect(alert).toHaveTextContent("3 tâches au plus");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(screen.getByRole("textbox", { name: "Tâche" })).not.toHaveAttribute("aria-invalid");
  });

  it("a person refused by the server is said on the « Responsable » field, which takes the focus", async () => {
    serve(PAGE, { "POST /recordings": [422, "not_project_members"] });
    renderPage("/projets/7/retrospectives/61?step=decisions");
    await screen.findByRole("heading", { level: 2, name: "4. Décisions" });
    fireEvent.change(screen.getByRole("textbox", { name: "Tâche" }), { target: { value: "Valider la palette" } });
    fireEvent.change(screen.getByLabelText("Échéance"), { target: { value: "2027-02-01" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter la tâche" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Cette personne ne voit pas ce projet : choisis un autre responsable.");
    const field = document.getElementById("retro-action-assignee")!;
    expect(field).toHaveAttribute("aria-invalid", "true");
    expect(field.getAttribute("aria-describedby")).toContain("retro-action-assignee-error");
    await waitFor(() => expect(field).toHaveFocus());
    expect(screen.queryByTestId("meeting-alert")).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Ajouter la tâche" }));
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(alert));
  });

  it("the follow step saves the checklist and the visit date, then prepares the follow-up retro", async () => {
    const calls = serve();
    renderPage("/projets/7/retrospectives/61?step=follow");
    await screen.findByRole("heading", { level: 2, name: "Suivi" });
    fireEvent.click(screen.getByRole("checkbox", { name: /Envoyer un mot de remerciement/ }));
    await waitFor(() => expect(calls.some((c) => c.method === "PATCH" && JSON.stringify(c.body) === JSON.stringify({ checklist: { thanks: true } }))).toBe(true));
    fireEvent.change(screen.getByLabelText("Date de la visite de suivi"), { target: { value: "2027-11-15" } });
    await waitFor(() => expect(calls.some((c) => c.method === "PATCH" && (c.body as { follow_up_on?: string }).follow_up_on === "2027-11-15")).toBe(true));

    fireEvent.click(screen.getByRole("button", { name: "Préparer la rétro de suivi" }));
    const h1 = await screen.findByRole("heading", { level: 1, name: "Rétro de suivi à 1 an" });
    expect(calls.find((c) => c.method === "POST")!.body).toEqual({
      type: "Retrospective",
      kind: "follow_up",
      project_id: 7,
      parent_id: 50,
      held_on: "2027-11-15",
      facilitator_id: "",
    });
    await said("Rétro de suivi créée, avec la même trame.");
    await waitFor(() => expect(h1).toHaveFocus());
    expect(within(screen.getByRole("navigation", { name: "Étapes de la rétrospective" })).getByRole("link", { name: "Observations" })).toBeInTheDocument();
  });

  it("a follow-up retro has its observations, and no « Préparer la rétro de suivi »", async () => {
    const page = structuredClone(PAGE);
    Object.assign(page.retrospective, { kind: "follow_up", steps: ["prep", "observations", "timeline", "aar", "kiss", "decisions", "follow"] });
    page.retrospective.follow_up_observations = { survival: "Huit plants sur dix", ownership: "", differently: "" };
    const calls = serve(page);
    renderPage("/projets/7/retrospectives/61?step=observations");
    await screen.findByRole("heading", { level: 2, name: "Observations" });
    const survival = screen.getByRole("textbox", { name: "Taux de reprise des plants, espèces qui ont souffert" });
    expect(survival).toHaveValue("Huit plants sur dix");
    fireEvent.change(survival, { target: { value: "Neuf plants sur dix" } });
    fireEvent.blur(survival);
    await waitFor(() =>
      expect(calls.find((c) => c.method === "PATCH")!.body).toEqual({ follow_up_observations: { survival: "Neuf plants sur dix" } }),
    );
    fireEvent.click(within(screen.getByRole("navigation", { name: "Étapes de la rétrospective" })).getByRole("link", { name: "Suivi" }));
    await screen.findByRole("heading", { level: 2, name: "Suivi" });
    expect(screen.queryByRole("button", { name: "Préparer la rétro de suivi" })).not.toBeInTheDocument();
  });

  it("the thread under the retro: a comment and a boost go through the spine, in the project's hub", async () => {
    const calls = serve();
    renderPage("/projets/7/retrospectives/61");
    await screen.findByRole("heading", { level: 2, name: "Commentaires" });
    expect(screen.getByText("Aucun commentaire pour l'instant.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Booster" }));
    await waitFor(() => expect(screen.getByText("Booster la rétro")).toBeInTheDocument());
    fireEvent.click(screen.getByRole("button", { name: "Booster avec 🙌" }));
    await said("Ton boost 🙌 est posé.");
    const boost = calls.find((c) => c.url.endsWith("/recordings/61/boost"))!;
    expect([boost.method, boost.hub, boost.body]).toEqual(["POST", "3", { content: "🙌" }]);
    expect(await screen.findByRole("list", { name: "Boosts" })).toHaveTextContent("🙌");
  });

  it("a reader reads the actions and the thread without the gestures", async () => {
    const page = structuredClone(PAGE);
    page.project.writable = false;
    page.members = [];
    Object.assign(page.retrospective, { can_comment: false, can_boost: false, actions: [action(101, "Valider la palette")] });
    page.retrospective.subscription = { ...page.retrospective.subscription, can_subscribe: false };
    serve(page);
    renderPage("/projets/7/retrospectives/61?step=decisions");
    await screen.findByRole("heading", { level: 2, name: "4. Décisions" });
    expect(screen.getByRole("checkbox", { name: "Fait : Valider la palette" })).toBeDisabled();
    expect(screen.queryByRole("button", { name: "Ajouter la tâche" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Booster" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Commenter" })).not.toBeInTheDocument();
  });
});
