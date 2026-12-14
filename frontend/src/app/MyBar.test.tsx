import { QueryClientProvider } from "@tanstack/react-query";
import { act, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient } from "./App";
import { EXPANDED_KEY, MyBar } from "./MyBar";

// The My Bar (issue #380). Fictional people only.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea.martin@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [], espace_membre: false,
  },
};

const event = (id: number, title: string, starts: string, ends: string | null, extra: Record<string, unknown> = {}) => ({
  id, title, starts_at: starts, ends_at: ends, all_day: false, location: null, cancelled: false, project: "Verger", project_id: 3,
  archived: false, hub_id: 1, pole: "transversal", organizers: [], participants: 1, mine: true, organizes: false, openable: true,
  website_url: null, en_cours: false, ended: false, video_url: null, ...extra,
});

const BAR = {
  my_bar: {
    date: "2026-12-01",
    tasks: { today: 3, overdue: 1, week: 1 },
    next_event: {
      id: 11, title: "Coordination Academy", starts_at: "2026-12-01T14:00:00+01:00", ends_at: "2026-12-01T15:00:00+01:00",
      location: null, video_url: "https://meet.exemple.org/abc", openable: true, hub_id: 1, state: "soon",
    },
    poles: [{ key: "transversal", label: "Transversal", color: "#5b5781" }],
    events: [
      event(10, "Réunion de coordination", "2026-12-01T09:00:00+01:00", "2026-12-01T10:00:00+01:00"),
      event(11, "Coordination Academy", "2026-12-01T14:00:00+01:00", "2026-12-01T15:00:00+01:00", { video_url: "https://meet.exemple.org/abc" }),
      event(12, "Les midis de Semisto", "2026-12-02T12:00:00+01:00", null),
    ],
    hours_today: 2.5,
  },
};

const TASKS = {
  my_tasks: {
    date: "2026-12-01",
    hubs: [{ id: 1, name: "Semisto Wallonie" }],
    taches: [
      { id: 101, title: "Confirmer les outils", type: "Todo", due_on: "2026-11-30", project: "Chantier fictif", project_id: 3, hub_id: 1, list: null, prioritaire: false, completable: true },
      { id: 102, title: "Vérifier le budget", type: "Todo", due_on: "2026-12-01", project: "Verger", project_id: 3, hub_id: 1, list: null, prioritaire: false, completable: true },
      { id: 103, title: "Relire la lettre", type: "Todo", due_on: null, project: "Verger", project_id: 3, hub_id: 1, list: null, prioritaire: true, completable: true },
      { id: 104, title: "Préparer samedi", type: "Todo", due_on: "2026-12-04", project: "Verger", project_id: 3, hub_id: 1, list: null, prioritaire: false, completable: true },
    ],
    rappels: [],
  },
};

let calls: { url: string; method: string; body?: string }[] = [];

function stubFetch() {
  calls = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const u = String(url);
      calls.push({ url: u, method: init.method ?? "GET", body: init.body as string | undefined });
      const reply = (b: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(b), { status }));
      if (u.endsWith("/me")) return reply(ME);
      if (u.endsWith("/my/bar")) return reply(BAR);
      if (u.endsWith("/my/tasks/choices")) return reply({ my_task_choices: { hubs: [{ id: 1, name: "Semisto Wallonie", projects: [{ id: 3, name: "Verger" }], meetings: [], destinations: [] }] } });
      if (u.endsWith("/my/tasks") && init.method === "POST") return reply({ my_task: { destination: "project", message: "Ajoutée aux tâches libres de Verger." } }, 201);
      if (u.endsWith("/my/tasks")) return reply(TASKS);
      if (u.includes("/recordings/")) return reply({});
      if (u.endsWith("/my/bookmarks")) return reply({ bookmarks: [{ id: 55, type: "Message", type_label: "Message", title: "Plan de plantation", project: "Verger", project_id: 3 }] });
      if (u.endsWith("/my/timesheets/form")) return reply({ timesheet_form: { today: "2026-12-01", note_max: 200, designer_url: "https://exemple.org", groups: [], today_entries: [{ id: 9, project: "Verger", hours: 2.5, nature: "volunteer" }] } });
      return reply({ error: { code: "not_found" } }, 404);
    }),
  );
}

function renderBar({ docked = false } = {}) {
  const router = createMemoryRouter(
    [
      { path: "/", element: <><button type="button">Ailleurs</button><MyBar docked={docked} /></> },
      { path: "/taches", element: <p>Page Mes tâches</p> },
    ],
    { initialEntries: ["/"] },
  );
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const desktop = (matches: boolean) =>
  vi.stubGlobal("matchMedia", (q: string) => ({ matches: matches && q === "(min-width: 768px)", media: q, addEventListener() {}, removeEventListener() {} }));

beforeEach(() => {
  // 2026-12-01 at 11:15 in Brussels; only Date is faked, timers stay real.
  vi.useFakeTimers({ toFake: ["Date"], now: new Date("2026-12-01T10:15:00Z") });
  window.localStorage.clear();
  desktop(true);
  stubFetch();
});

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

const bar = () => screen.findByRole("navigation", { name: "My Bar" });
const unfold = async () => {
  fireEvent.click(await screen.findByRole("button", { name: /^Dérouler My Bar/ }));
  return bar();
};

describe("the My Bar", () => {
  it("is collapsed by default: the avatar, today's count, and no dot when nothing starts within the hour", async () => {
    renderBar();
    const b = await bar();
    expect(b).toHaveAttribute("data-state", "collapsed");
    await waitFor(() => expect(within(b).getByRole("button", { name: "Dérouler My Bar, 3 tâches pour aujourd'hui" })).toBeInTheDocument());
    expect(within(b).queryByTestId("my-bar-dot")).toBeNull();
    expect(within(b).queryByRole("button", { name: /Messagerie|Pour toi/ })).toBeNull();
  });

  it("lights its dot when an event starts within the hour", async () => {
    vi.setSystemTime(new Date("2026-12-01T12:30:00Z")); // 13:30, Coordination Academy at 14:00
    renderBar();
    const b = await bar();
    await waitFor(() => expect(within(b).getByTestId("my-bar-dot")).toBeInTheDocument());
    expect(within(b).getByRole("button", { name: /Coordination Academy à 14:00/ })).toBeInTheDocument();
  });

  it("unfolds on the avatar, folds on the chevron, and remembers the choice", async () => {
    renderBar();
    const b = await unfold();
    expect(b).toHaveAttribute("data-state", "expanded");
    expect(window.localStorage.getItem(EXPANDED_KEY)).toBe("1");
    for (const name of [/^Tâches/, "Agenda", "Signets", "Notes", "Heures"]) expect(within(b).getByRole("button", { name })).toBeInTheDocument();
    await waitFor(() => expect(within(b).getByRole("button", { name: /^Tâches/ })).toHaveFocus());
    fireEvent.click(within(b).getByRole("button", { name: "Replier My Bar" }));
    expect(window.localStorage.getItem(EXPANDED_KEY)).toBe("0");
    await waitFor(() => expect(screen.getByRole("button", { name: /^Dérouler My Bar/ })).toHaveFocus());
  });

  it("opens unfolded next time when it was left so", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    expect(await bar()).toHaveAttribute("data-state", "expanded");
  });

  it("is not rendered on a phone, and asks nothing of the server there", async () => {
    desktop(false);
    renderBar();
    await screen.findByRole("button", { name: "Ailleurs" });
    expect(screen.queryByRole("navigation", { name: "My Bar" })).toBeNull();
    expect(calls.some((c) => c.url.endsWith("/my/bar"))).toBe(false);
  });

  it("one panel at a time; Escape closes it and gives the focus back to its button", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    const b = await bar();
    const agenda = within(b).getByRole("button", { name: "Agenda" });
    fireEvent.click(agenda);
    expect(agenda).toHaveAttribute("aria-expanded", "true");
    const panel = await screen.findByRole("dialog", { name: "Agenda" });
    await waitFor(() => expect(within(panel).getByRole("heading", { name: "Agenda" })).toHaveFocus());

    fireEvent.click(within(b).getByRole("button", { name: "Signets" }));
    expect(await screen.findByRole("dialog", { name: "Signets" })).toBeInTheDocument();
    expect(screen.getAllByRole("dialog")).toHaveLength(1);
    expect(agenda).toHaveAttribute("aria-expanded", "false");

    fireEvent.keyDown(document, { key: "Escape" });
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    await waitFor(() => expect(within(b).getByRole("button", { name: "Signets" })).toHaveFocus());
  });

  it("a second click or a click elsewhere closes the panel", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    const b = await bar();
    const hours = within(b).getByRole("button", { name: "Heures" });
    fireEvent.click(hours);
    await screen.findByRole("dialog", { name: "Mes heures" });
    fireEvent.click(hours);
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());

    fireEvent.click(hours);
    await screen.findByRole("dialog", { name: "Mes heures" });
    fireEvent.pointerDown(document.body);
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    await waitFor(() => expect(hours).toHaveFocus());
  });

  it("the pill says « Bientôt » before the start, « En cours » during it, with the video button", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    const pill = await screen.findByTestId("my-bar-event-pill");
    expect(pill).toHaveAttribute("data-state", "soon");
    expect(pill).toHaveTextContent("Bientôt");
    expect(pill).toHaveTextContent("14:00 · Coordination Academy");
    expect(within(pill).getByRole("link", { name: "Rejoindre la visio « Coordination Academy »" })).toHaveAttribute("href", "https://meet.exemple.org/abc");
  });

  it("the pill is « En cours » during the event", async () => {
    vi.setSystemTime(new Date("2026-12-01T13:30:00Z")); // 14:30
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    const pill = await screen.findByTestId("my-bar-event-pill");
    expect(pill).toHaveAttribute("data-state", "ongoing");
    expect(pill).toHaveTextContent("En cours");
  });

  it("no pill without an event still to come today", async () => {
    vi.setSystemTime(new Date("2026-12-01T15:00:00Z")); // 16:00
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    await bar();
    await waitFor(() => expect(calls.some((c) => c.url.endsWith("/my/bar"))).toBe(true));
    await act(async () => {});
    expect(screen.queryByTestId("my-bar-event-pill")).toBeNull();
  });

  it("the pill follows the server's next event only (one source)", async () => {
    const sansSuivant = { my_bar: { ...BAR.my_bar, next_event: null } };
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) =>
      Promise.resolve(new Response(JSON.stringify(String(url).endsWith("/me") ? ME : String(url).endsWith("/my/bar") ? sansSuivant : {}), { status: 200 })),
    ));
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    await bar();
    await act(async () => {});
    expect(screen.queryByTestId("my-bar-event-pill")).toBeNull();
  });

  it("a cancelled event is announced as cancelled, its text keeps its contrast", async () => {
    const annule = { my_bar: { ...BAR.my_bar, events: [event(20, "Atelier annulé", "2026-12-01T16:00:00+01:00", null, { cancelled: true })] } };
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) =>
      Promise.resolve(new Response(JSON.stringify(String(url).endsWith("/me") ? ME : String(url).endsWith("/my/bar") ? annule : {}), { status: 200 })),
    ));
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    fireEvent.click(within(await bar()).getByRole("button", { name: "Agenda" }));
    const row = await screen.findByTestId("my-bar-event");
    expect(row).toHaveTextContent("(annulé)");
    expect(row).not.toHaveTextContent("(terminé)");
    expect(row.className).not.toContain("opacity");
  });

  it("the Agenda panel strikes a finished event and highlights the next one with « Rejoindre »", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    fireEvent.click(within(await bar()).getByRole("button", { name: "Agenda" }));
    const panel = await screen.findByRole("dialog", { name: "Agenda" });
    await within(panel).findByText("Aujourd'hui, mardi 1er décembre");
    expect(within(panel).getByText("Demain, mercredi 2")).toBeInTheDocument();
    const [past, next] = within(panel).getAllByTestId("my-bar-event");
    expect(past).toHaveAttribute("data-state", "over");
    expect(within(past!).getByRole("link", { name: "Réunion de coordination" }).className).toContain("line-through");
    expect(past).toHaveTextContent("Terminé");
    expect(next).toHaveAttribute("data-state", "next");
    expect(next).toHaveTextContent("Dans 2 h 45 · visio");
    expect(within(next!).getByRole("link", { name: /Rejoindre/ })).toHaveAttribute("href", "https://meet.exemple.org/abc");
    expect(within(panel).getByRole("link", { name: /Ouvrir l'agenda/ })).toHaveAttribute("href", "/agenda");
  });

  it("the Tasks panel: three tabs, ticking completes, the quick add creates a free task", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    fireEvent.click(within(await bar()).getByRole("button", { name: /^Tâches/ }));
    const panel = await screen.findByRole("dialog", { name: "Tâches" });
    await within(panel).findByText("Confirmer les outils");
    expect(within(panel).getByText("Vérifier le budget")).toBeInTheDocument();
    expect(within(panel).getByText("Relire la lettre")).toBeInTheDocument();
    expect(within(panel).queryByText("Préparer samedi")).toBeNull();
    expect(within(panel).getByText(/En retard d'un jour/)).toBeInTheDocument();

    fireEvent.click(within(panel).getByRole("button", { name: /^En retard/ }));
    expect(within(panel).queryByText("Vérifier le budget")).toBeNull();
    fireEvent.click(within(panel).getByRole("button", { name: "Cette semaine" }));
    expect(within(panel).getByText("Préparer samedi")).toBeInTheDocument();
    fireEvent.click(within(panel).getByRole("button", { name: "Pour aujourd'hui" }));

    fireEvent.click(within(panel).getByRole("checkbox", { name: "Terminer « Vérifier le budget »" }));
    await waitFor(() => expect(calls.some((c) => c.url.endsWith("/recordings/102") && c.method === "PATCH" && c.body === JSON.stringify({ completed: true }))).toBe(true));

    const field = within(panel).getByRole("textbox", { name: "Ajouter une tâche" });
    await waitFor(() => expect(within(panel).getByRole("combobox", { name: "Dans" })).toHaveValue("project:1:3"));
    fireEvent.change(field, { target: { value: "Arroser les semis" } });
    fireEvent.click(within(panel).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => {
      const post = calls.find((c) => c.url.endsWith("/my/tasks") && c.method === "POST");
      expect(JSON.parse(post!.body!)).toMatchObject({ title: "Arroser les semis", destination: "project", project_id: 3, due_on: "2026-12-01" });
    });
    expect(within(panel).getByRole("link", { name: /Tout voir/ })).toHaveAttribute("href", "/taches");
  });

  it("the Bookmarks panel opens each target; the Hours panel gives today's total and « Noter des heures »", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    const b = await bar();
    fireEvent.click(within(b).getByRole("button", { name: "Signets" }));
    const signets = await screen.findByRole("dialog", { name: "Signets" });
    expect(await within(signets).findByRole("link", { name: /Plan de plantation/ })).toHaveAttribute("href", "/ouvrir/recording/55");

    fireEvent.click(within(b).getByRole("button", { name: "Heures" }));
    const heures = await screen.findByRole("dialog", { name: "Mes heures" });
    await waitFor(() => expect(within(heures).getByTestId("my-bar-hours-total")).toHaveTextContent(/2,5\s*h/));
    expect(within(heures).getByRole("link", { name: "Noter des heures" })).toHaveAttribute("href", "/my/timesheets?nouveau=1");
  });

  it("stops at the left of the docked Messagerie", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar({ docked: true });
    const b = await bar();
    expect(b).toHaveAttribute("data-docked");
    expect(b.className).toContain("right-[calc(26rem+2.5rem)]");
    expect(b.className).toContain("print:hidden");
  });
});
