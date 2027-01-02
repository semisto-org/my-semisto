import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { HubChoice, Open } from "../api/myTasks";

// Les gestes de la popup v1 de « Mes tâches » : création rapide (projet,
// réunion, rappel), déplacer une to-do, ranger un rappel, archiver.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const TWO_HUBS = [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }];

const task = (id: number, title: string, extra: Partial<Open["tasks"][number]> = {}) => ({
  id, title, type: "Todo", due_on: "2026-12-01", project: "Chantier participatif", project_id: 5, hub_id: 1, list: "Préparatifs",
  priority: false, completable: true, movable: true, place: "list:40", ...extra,
});

const OPEN: Open = {
  date: "2026-12-01",
  hubs: TWO_HUBS,
  tasks: [
    task(11, "Confirmer les outils"),
    task(12, "Sous-tâche de carte", { movable: false, place: null, list: null }),
  ],
  reminders: [{ id: 3, title: "Rappeler Julie", due_on: "2026-12-01", hub_id: 1, completed_at: null }],
};

const CHOICE: HubChoice[] = [
  {
    id: 1, name: "Semisto Wallonie",
    projects: [{ id: 5, name: "Chantier participatif" }],
    meetings: [{ id: 70, title: "Cercle pépinière", date: "2026-12-08", organizes: true }],
    destinations: [{ project: "Chantier participatif", entries: [
      { value: "project:5", label: "Tâches libres" },
      { value: "list:40", label: "Préparatifs" },
      { value: "list:41", label: "Récolte" },
    ] }],
  },
  {
    id: 2, name: "Semisto Catalunya",
    projects: [{ id: 6, name: "Newsletter" }],
    meetings: [{ id: 71, title: "Cercle comms", date: "2026-12-10", organizes: false }],
    destinations: [{ project: "Newsletter", entries: [{ value: "project:6", label: "Tâches libres" }] }],
  },
];

type Call = { url: string; method: string; headers: Record<string, string>; body: unknown };

function stub(answers: Record<string, [unknown, number]> = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      calls.push({ url, method, headers: (init.headers ?? {}) as Record<string, string>, body: init.body ? JSON.parse(String(init.body)) : null });
      const json = (data: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(data), { status }));
      const key = `${method} ${url.replace(/^.*\/api\/v1/, "")}`;
      if (answers[key]) return json(...answers[key]);
      if (url.endsWith("/me")) return json(ME);
      if (url.endsWith("/account")) return json({ account: { notifications: { weekly_tasks_email_enabled: false } }, choices: {}, timesheet_ratio: null });
      if (url.endsWith("/my/tasks/choices")) return json({ my_task_choices: { hubs: CHOICE } });
      if (url.endsWith("/my/tasks") && method === "GET") return json({ my_tasks: OPEN });
      if (url.endsWith("/my/reminders/3") && method === "GET") return json({ personal_reminder: { id: 3, title: "Rappeler Julie", due_on: "2026-12-01", completed: false, completed_at: null, notes_html: null, notes_source_html: "", saved_message_id: null } });
      if (key === "POST /my/tasks") return json({ my_task: { destination: "project", message: "Tâche ajoutée à « Chantier participatif ».", id: 90, url: "/app/projects/5/todos/90" } }, 201);
      if (/^PATCH \/my\/tasks\/\d+\/move$/.test(key)) return json({ my_task: { id: 11, place: "Chantier participatif › Récolte", message: "Tâche déplacée vers « Chantier participatif › Récolte »." } });
      if (method !== "GET") return json({}, 201);
      return json({}, 404);
    }),
  );
  return calls;
}

function renderPage(entry = "/my/tasks?view=all") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const statusValue = () => document.querySelector<HTMLElement>("p.sr-only[role=status]")!;

async function choose(name: string, option: RegExp | string, inside: HTMLElement = document.body) {
  const combo = await within(inside).findByRole("combobox", { name: name });
  fireEvent.click(combo);
  fireEvent.click(within(inside).getByRole("option", { name: option }));
}

async function openActions(title: string) {
  fireEvent.click(await screen.findByRole("button", { name: `Autres gestes pour « ${title} »` }));
  return screen.getByTestId("gestes-ligne");
}

describe("Mes tâches : les gestes", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("Nouvelle tâche ouvre le formulaire ; un titre vide est refusé sur son champ", async () => {
    const calls = stub();
    renderPage();
    const button = await screen.findByRole("button", { name: /Nouvelle tâche/ });
    fireEvent.click(button);
    expect(button).toHaveAttribute("aria-expanded", "true");
    const title = await screen.findByLabelText("Intitulé de la tâche");
    await waitFor(() => expect(title).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Écris d'abord ce qu'il y a à faire.");
    expect(title).toHaveAttribute("aria-invalid", "true");
    expect(calls.some((a) => a.method === "POST")).toBe(false);
  });

  it("dans un projet : choisi dans une liste cherchable par hub, envoyé avec le hub du projet, annoncé", async () => {
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: /Nouvelle tâche/ }));
    const title = await screen.findByLabelText("Intitulé de la tâche");
    fireEvent.change(title, { target: { value: "Tailler les pommiers" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Choisis une équipe ou une activité.");
    expect(screen.getByRole("combobox", { name: "Équipe ou activité de la tâche" })).toHaveAttribute("aria-invalid", "true");

    const combo = screen.getByRole("combobox", { name: "Équipe ou activité de la tâche" });
    fireEvent.change(combo, { target: { value: "news" } });
    expect(screen.queryByRole("option", { name: /Chantier/ })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("option", { name: "Semisto Catalunya › Newsletter" }));
    fireEvent.change(screen.getByLabelText("Échéance (facultative)"), { target: { value: "2026-12-12" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));

    await waitFor(() => expect(calls.some((a) => a.method === "POST")).toBe(true));
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.url).toMatch(/\/api\/v1\/my\/tasks$/);
    expect(post.body).toEqual({ title: "Tailler les pommiers", destination: "project", due_on: "2026-12-12", project_id: 6, schedule_entry_id: null });
    expect(post.headers["X-Hub-Id"]).toBe("2");
    await waitFor(() => expect(statusValue()).toHaveTextContent("Tâche ajoutée à « Chantier participatif »."));
    expect(screen.getByRole("link", { name: "Ouvrir" })).toHaveAttribute("href", "/projects/5/todos/90");
    expect(title).toHaveValue("");
    await waitFor(() => expect(title).toHaveFocus());
  });

  it("pour une réunion : le rôle se lit dans le choix, la date ne part pas", async () => {
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: /Nouvelle tâche/ }));
    fireEvent.change(await screen.findByLabelText("Intitulé de la tâche"), { target: { value: "Budget" } });
    fireEvent.click(screen.getByRole("radio", { name: "Pour une réunion" }));
    expect(screen.queryByLabelText("Échéance (facultative)")).not.toBeInTheDocument();
    await choose("Réunion de la tâche", /Cercle comms .*\(tu participes\)/);
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST")).toBe(true));
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.body).toEqual({ title: "Budget", destination: "meeting", due_on: null, project_id: null, schedule_entry_id: 71 });
    expect(post.headers["X-Hub-Id"]).toBe("2");
  });

  it("un rappel perso : avec plusieurs hubs, on choisit le sien", async () => {
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: /Nouvelle tâche/ }));
    fireEvent.change(await screen.findByLabelText("Intitulé de la tâche"), { target: { value: "Appeler" } });
    fireEvent.click(screen.getByRole("radio", { name: "Rappel perso" }));
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Choisis le hub du rappel.");
    await choose("Hub du rappel", "Semisto Wallonie", screen.getByTestId("nouvelle-tache"));
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST")).toBe(true));
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.body).toMatchObject({ title: "Appeler", destination: "reminder", project_id: null, schedule_entry_id: null });
    expect(post.headers["X-Hub-Id"]).toBe("1");
  });

  it("un refus du serveur dit la phrase du modèle ; Fermer rend le focus au bouton", async () => {
    stub({ "POST /my/tasks": [{ error: { code: "invalid", messages: ["Ce n’est pas possible ici : tu n’as pas les droits nécessaires."] } }, 422] });
    renderPage();
    const button = await screen.findByRole("button", { name: /Nouvelle tâche/ });
    fireEvent.click(button);
    fireEvent.change(await screen.findByLabelText("Intitulé de la tâche"), { target: { value: "X" } });
    await choose("Équipe ou activité de la tâche", "Semisto Wallonie › Chantier participatif");
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("tu n’as pas les droits nécessaires");
    fireEvent.click(screen.getByRole("button", { name: "Fermer" }));
    await waitFor(() => expect(button).toHaveFocus());
    expect(button).toHaveAttribute("aria-expanded", "false");
  });

  it("déplacer une to-do : destinations cherchables du hub de la ligne, sans l'endroit actuel, annoncé", async () => {
    const calls = stub();
    renderPage();
    const actions = await openActions("Confirmer les outils");
    fireEvent.click(within(actions).getByRole("button", { name: "Déplacer" }));
    const combo = await within(actions).findByRole("combobox", { name: "Chercher une équipe, une activité ou une liste…" });
    await waitFor(() => expect(combo).toHaveFocus());
    fireEvent.click(combo);
    const names = within(actions).getAllByRole("option").map((o) => o.textContent);
    expect(names).toEqual(["Choisir une liste…", "Chantier participatif › Tâches libres", "Chantier participatif › Récolte"]);
    fireEvent.click(within(actions).getByRole("option", { name: "Chantier participatif › Récolte" }));
    fireEvent.click(within(actions).getByRole("button", { name: "Déplacer" }));
    await waitFor(() => expect(calls.some((a) => a.method === "PATCH")).toBe(true));
    const patch = calls.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/api\/v1\/my\/tasks\/11\/move$/);
    expect(patch.body).toEqual({ destination: "list:41" });
    expect(patch.headers["X-Hub-Id"]).toBe("1");
    await waitFor(() => expect(statusValue()).toHaveTextContent("Tâche déplacée vers « Chantier participatif › Récolte »."));
    await waitFor(() => expect(screen.getByRole("button", { name: "Autres gestes pour « Confirmer les outils »" })).toHaveFocus());
  });

  it("déplacer sans destination : l'erreur est sur le champ, rien ne part", async () => {
    const calls = stub();
    renderPage();
    const actions = await openActions("Confirmer les outils");
    fireEvent.click(within(actions).getByRole("button", { name: "Déplacer" }));
    await within(actions).findByRole("combobox");
    fireEvent.click(within(actions).getByRole("button", { name: "Déplacer" }));
    expect(await within(actions).findByRole("alert")).toHaveTextContent("Choisis une liste.");
    expect(within(actions).getByRole("combobox")).toHaveAttribute("aria-invalid", "true");
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("ranger un rappel depuis son tiroir : il naît en tâche dans la liste choisie", async () => {
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Rappeler Julie" }));
    const drawer = await screen.findByTestId("panneau-rappel");
    fireEvent.click(await within(drawer).findByRole("button", { name: "En faire une tâche" }));
    const actions = within(drawer).getByTestId("gestes-ligne");
    expect(within(actions).getByText(/Il devient une tâche là où tu le ranges/)).toBeInTheDocument();
    await choose("Chercher une équipe, une activité ou une liste…", "Chantier participatif › Préparatifs", actions);
    fireEvent.click(within(actions).getByRole("button", { name: "Ranger" }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST")).toBe(true));
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.url).toMatch(/\/api\/v1\/my\/reminders\/3\/move$/);
    expect(post.body).toEqual({ destination: "list:40" });
    await waitFor(() => expect(statusValue()).toHaveTextContent("Rappel rangé dans « Chantier participatif › Préparatifs »."));
  });

  it("archiver au clic : sans confirmation, le geste de la spine part, annoncé", async () => {
    const calls = stub();
    renderPage();
    const actions = await openActions("Sous-tâche de carte");
    expect(within(actions).queryByRole("button", { name: "Déplacer" })).not.toBeInTheDocument();
    const archive = within(actions).getByRole("button", { name: "Archiver" });
    await waitFor(() => expect(archive).toHaveFocus());
    fireEvent.click(archive);
    expect(within(actions).queryByRole("group")).not.toBeInTheDocument();
    await waitFor(() => expect(calls.some((a) => a.method === "POST")).toBe(true));
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.url).toMatch(/\/api\/v1\/recordings\/12\/archive$/);
    expect(post.headers["X-Hub-Id"]).toBe("1");
    await waitFor(() => expect(statusValue()).toHaveTextContent("« Sous-tâche de carte » est archivée."));
  });

  it("deux créations identiques de suite : la seconde est redite (l'annonce se vide puis revient)", async () => {
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: /Nouvelle tâche/ }));
    const title = await screen.findByLabelText("Intitulé de la tâche");
    fireEvent.change(screen.getByRole("combobox", { name: "Équipe ou activité de la tâche" }), { target: { value: "news" } });
    fireEvent.click(screen.getByRole("option", { name: "Semisto Catalunya › Newsletter" }));
    const message = "Tâche ajoutée à « Chantier participatif ».";
    for (const n of [1, 2]) {
      fireEvent.change(title, { target: { value: "Tailler les pommiers" } });
      fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
      if (n === 2) await waitFor(() => expect(statusValue()).toBeEmptyDOMElement());
      await waitFor(() => expect(statusValue()).toHaveTextContent(message));
      await waitFor(() => expect(calls.filter((a) => a.method === "POST")).toHaveLength(n));
    }
  });
});
