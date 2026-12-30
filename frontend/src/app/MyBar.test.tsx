import { QueryClientProvider } from "@tanstack/react-query";
import { act, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { BarrePourToi } from "../pages/PanneauPourToi";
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
      { id: 101, title: "Confirmer les outils", type: "Todo", due_on: "2026-11-30", project: "Chantier fictif", project_id: 3, hub_id: 1, list: null, prioritaire: false, completable: true, in_todoset: true, lien: "/projects/3/todos/101" },
      { id: 102, title: "Vérifier le budget", type: "Todo", due_on: "2026-12-01", project: "Verger", project_id: 3, hub_id: 1, list: null, prioritaire: false, completable: true, in_todoset: true, lien: "/projects/3/todos/102" },
      { id: 103, title: "Relire la lettre", type: "Todo", due_on: null, project: "Verger", project_id: 3, hub_id: 1, list: null, prioritaire: true, completable: true, in_todoset: true, lien: "/projects/3/todos/103" },
      { id: 104, title: "Préparer samedi", type: "Todo", due_on: "2026-12-04", project: "Verger", project_id: 3, hub_id: 1, list: null, prioritaire: false, completable: true, in_todoset: true, lien: "/projects/3/todos/104" },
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
      if (u.endsWith("/my/bookmarks"))
        return reply({
          bookmarks: [{ bookmark_id: 5, id: 55, detail: null, type: "Message", type_label: "Message", title: "Plan de plantation", project: "Verger", project_id: 3, lien: "/projects/3/messages/55" }],
        });
      if (u.endsWith("/my/timesheets/form")) return reply({ timesheet_form: { today: "2026-12-01", note_max: 200, designer_url: "https://exemple.org", groups: [], today_entries: [{ id: 9, project: "Verger", hours: 2.5, nature: "volunteer" }] } });
      if (u.endsWith("/my/notes") && init.method === "PUT")
        return reply({ note: { id: 1, title: "Mes notes", position: 0, body: "<p>Commander du BRF</p>", updated_at: null, editable_here: true } });
      if (u.endsWith("/my/notes"))
        return reply({
          note: { id: 1, title: "Mes notes", position: 0, body: "<p>Commander du BRF</p>", updated_at: null, editable_here: true },
          tabs: [
            { id: 1, title: "Mes notes", position: 0, body: "<p>Commander du BRF</p>", updated_at: null, editable_here: true },
            { id: 2, title: "Academy", position: 1, body: "<p>Le cours de greffe</p>", updated_at: null, editable_here: true },
          ],
        });
      return reply({ error: { code: "not_found" } }, 404);
    }),
  );
}

function barrePourToi(total: number): BarrePourToi {
  return { ouvert: false, ouvrir: () => {}, fermer: () => {}, total, large: true };
}

function renderBar({ docked = false, notifications }: { docked?: boolean; notifications?: number } = {}) {
  const router = createMemoryRouter(
    [
      { path: "/", element: <><button type="button">Ailleurs</button><MyBar docked={docked} pourToi={notifications === undefined ? undefined : barrePourToi(notifications)} /></> },
      { path: "/my/tasks", element: <p>Page Mes tâches</p> },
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
  it("is collapsed by default: the avatar, the notification count, and no dot when nothing starts within the hour", async () => {
    renderBar({ notifications: 4 });
    const b = await bar();
    expect(b).toHaveAttribute("data-state", "collapsed");
    const trigger = await within(b).findByRole("button", { name: "Dérouler My Bar, 4 notifications" });
    const badge = within(trigger).getByTestId("my-bar-notifications");
    expect(badge).toHaveTextContent("4");
    // Beside the avatar with the « Pour toi » bell, so it says what it counts.
    expect(badge.querySelector("svg")).not.toBeNull();
    expect(trigger).toHaveAttribute("title", "Dérouler My Bar · 4 notifications Pour toi");
    // Today's tasks (3) are not counted on the bar.
    expect(within(trigger).queryByText("3")).toBeNull();
    expect(trigger.querySelector(":scope > span:last-child path")).toHaveAttribute("d", "M9 5l7 7-7 7");
    expect(within(b).queryByTestId("my-bar-dot")).toBeNull();
    expect(within(b).queryByRole("button", { name: /Messagerie|Pour toi/ })).toBeNull();
  });

  it("hides the red badge without notifications, even when tasks are due today", async () => {
    renderBar({ notifications: 0 });
    const b = await bar();
    await waitFor(() => expect(calls.some((c) => c.url.endsWith("/my/bar"))).toBe(true));
    await act(async () => {});
    expect(within(b).getByRole("button", { name: "Dérouler My Bar" })).toBeInTheDocument();
    expect(within(b).queryByTestId("my-bar-notifications")).toBeNull();
  });

  it("says one notification in the singular", async () => {
    renderBar({ notifications: 1 });
    const b = await bar();
    expect(await within(b).findByRole("button", { name: "Dérouler My Bar, 1 notification" })).toBeInTheDocument();
    expect(within(b).getByTestId("my-bar-notifications")).toHaveTextContent("1");
  });

  it("caps the notification circle at 99+", async () => {
    renderBar({ notifications: 120 });
    const b = await bar();
    const trigger = await within(b).findByRole("button", { name: "Dérouler My Bar, 120 notifications" });
    expect(within(trigger).getByTestId("my-bar-notifications")).toHaveTextContent("99+");
  });

  it("lights its dot when an event starts within the hour", async () => {
    vi.setSystemTime(new Date("2026-12-01T12:30:00Z")); // 13:30, Coordination Academy at 14:00
    renderBar({ notifications: 2 });
    const b = await bar();
    await waitFor(() => expect(within(b).getByTestId("my-bar-dot")).toBeInTheDocument());
    expect(within(b).getByRole("button", { name: "Dérouler My Bar, 2 notifications, Coordination Academy à 14:00" })).toBeInTheDocument();
  });

  it("unfolds on the avatar, folds on the left arrow, and remembers the choice", async () => {
    renderBar();
    const b = await unfold();
    expect(b).toHaveAttribute("data-state", "expanded");
    expect(window.localStorage.getItem(EXPANDED_KEY)).toBe("1");
    for (const name of [/^Tâches/, "Agenda", "Signets", "Notes", "Heures"]) expect(within(b).getByRole("button", { name })).toBeInTheDocument();
    // « Pour toi » is wired by the Shell (side panel); without it the bar still unfolds.
    await waitFor(() => expect(within(b).getByRole("button", { name: /^Tâches/ })).toHaveFocus());
    const replier = within(b).getByRole("button", { name: "Replier My Bar" });
    expect(replier.querySelector("path")).toHaveAttribute("d", "M15 5l-7 7 7 7");
    fireEvent.click(replier);
    expect(window.localStorage.getItem(EXPANDED_KEY)).toBe("0");
    await waitFor(() => expect(screen.getByRole("button", { name: /^Dérouler My Bar/ })).toHaveFocus());
  });

  it("opens unfolded next time when it was left so", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    expect(await bar()).toHaveAttribute("data-state", "expanded");
  });

  it("does not count tasks on Tâches", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    const b = await bar();
    await waitFor(() => expect(calls.some((c) => c.url.endsWith("/my/bar"))).toBe(true));
    await act(async () => {});
    expect(within(b).getByRole("button", { name: "Tâches" })).toHaveTextContent(/^Tâches$/);
    // Not a member of the association: no wallet, and the server is not asked.
    expect(within(b).queryByTestId("my-bar-semos")).toBeNull();
    expect(calls.some((c) => c.url.endsWith("/my/semos/wallet"))).toBe(false);
  });

  it("shows the Semos balance, which opens the wallet", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    const semos = { my_semos: { etat: "portefeuille", aujourdhui: "2026-12-01", portefeuille: { balance_cents: 1250 }, activation: null } };
    const rest = globalThis.fetch;
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init?: RequestInit) => {
        if (String(url).endsWith("/me")) return Promise.resolve(new Response(JSON.stringify({ me: { ...ME.me, asbl_member: true } }), { status: 200 }));
        if (String(url).endsWith("/my/semos/wallet")) return Promise.resolve(new Response(JSON.stringify(semos), { status: 200 }));
        return rest(url, init);
      }),
    );
    renderBar();
    const link = await within(await bar()).findByRole("link", { name: "Mon portefeuille, 12,5 Semos" });
    expect(link).toHaveAttribute("href", "/semos");
  });

  it("the name opens account settings", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    const lien = await within(await bar()).findByRole("link", { name: "Léa, compte et réglages" });
    expect(lien).toHaveAttribute("href", "/account");
  });

  it("shows the uploaded photo on the account link when /me carries avatar_url", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    const withPhoto = {
      me: { ...ME.me, avatar_url: "/rails/active_storage/representations/avatar.png" },
    };
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
        const u = String(url);
        calls.push({ url: u, method: init.method ?? "GET", body: init.body as string | undefined });
        const reply = (b: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(b), { status }));
        if (u.endsWith("/me")) return reply(withPhoto);
        if (u.endsWith("/my/bar")) return reply(BAR);
        return reply({ error: { code: "not_found" } }, 404);
      }),
    );
    renderBar();
    const lien = await within(await bar()).findByRole("link", { name: "Léa, compte et réglages" });
    expect(lien.querySelector("img")).toHaveAttribute("src", "/rails/active_storage/representations/avatar.png");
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
    const panel = await screen.findByRole("dialog", { name: "Mon agenda" });
    await waitFor(() => expect(within(panel).getByRole("heading", { name: "Mon agenda" })).toHaveFocus());

    fireEvent.click(within(b).getByRole("button", { name: "Signets" }));
    expect(await screen.findByRole("dialog", { name: "Mes signets" })).toBeInTheDocument();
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
    expect(within(pill).getByRole("link", { name: /Bientôt.*Coordination Academy/ })).toHaveAttribute("href", "/events/11");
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
    const panel = await screen.findByRole("dialog", { name: "Mon agenda" });
    await within(panel).findByText("Aujourd'hui, mardi 1er décembre");
    expect(within(panel).getByText("Demain, mercredi 2")).toBeInTheDocument();
    const [past, next] = within(panel).getAllByTestId("my-bar-event");
    expect(past).toHaveAttribute("data-state", "over");
    expect(within(past!).getByRole("link", { name: "Réunion de coordination" }).className).toContain("line-through");
    expect(within(past!).getByRole("link", { name: "Réunion de coordination" })).toHaveAttribute("href", "/events/10");
    expect(past).toHaveTextContent("Terminé");
    expect(next).toHaveAttribute("data-state", "next");
    expect(next).toHaveTextContent("Dans 2 h 45 · visio");
    expect(within(next!).getByRole("link", { name: "Coordination Academy" })).toHaveAttribute("href", "/events/11");
    expect(within(next!).getByRole("link", { name: /Rejoindre/ })).toHaveAttribute("href", "https://meet.exemple.org/abc");
    expect(within(panel).getByRole("link", { name: /Ouvrir l'agenda/ })).toHaveAttribute("href", "/agenda");
  });

  it("the Tasks panel spans the bar, keeps priorities and new task on top, then the chips", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    fireEvent.click(within(await bar()).getByRole("button", { name: /^Tâches/ }));
    const panel = await screen.findByRole("dialog", { name: "Mes tâches" });
    expect(panel).toHaveAttribute("data-span", "bar");
    expect(panel.className).toContain("left-[88px]");
    expect(panel.className).toContain("right-6");

    const nouveau = within(panel).getByRole("button", { name: /Nouvelle tâche/ });
    const prioritaires = await within(panel).findByRole("region", { name: "Tâches prioritaires" });
    const chips = within(panel).getByRole("group", { name: "Quelles tâches" });
    expect(nouveau.compareDocumentPosition(prioritaires) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(prioritaires.compareDocumentPosition(chips) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(within(prioritaires).getByText(/flèche ↑/)).toBeInTheDocument();
    expect(within(prioritaires).getByText("Relire la lettre")).toBeInTheDocument();

    const aujourd = within(panel).getByRole("list", { name: "Pour aujourd'hui" });
    expect(within(aujourd).getByRole("link", { name: "Confirmer les outils" })).toHaveAttribute("href", "/projects/3/todos/101");
    expect(within(aujourd).getByRole("link", { name: "Vérifier le budget" })).toHaveAttribute("href", "/projects/3/todos/102");
    expect(within(aujourd).queryByText("Relire la lettre")).toBeNull();
    expect(within(aujourd).queryByText("Préparer samedi")).toBeNull();
    expect(within(aujourd).getByText(/En retard d'un jour/)).toBeInTheDocument();
    expect(within(prioritaires).getByRole("link", { name: "Relire la lettre" })).toHaveAttribute("href", "/projects/3/todos/103");

    fireEvent.click(within(panel).getByRole("button", { name: /^En retard/ }));
    expect(within(panel).queryByRole("list", { name: "Pour aujourd'hui" })).toBeNull();
    expect(within(panel).getByRole("list", { name: "En retard" })).toHaveTextContent("Confirmer les outils");
    expect(within(panel).queryByText("Vérifier le budget")).toBeNull();
    expect(within(prioritaires).getByText("Relire la lettre")).toBeInTheDocument();
    fireEvent.click(within(panel).getByRole("button", { name: "Cette semaine" }));
    expect(within(panel).getByRole("list", { name: "Cette semaine" })).toHaveTextContent("Préparer samedi");
    fireEvent.click(within(panel).getByRole("button", { name: "Pour aujourd'hui" }));

    fireEvent.click(within(prioritaires).getByRole("button", { name: "Retirer « Relire la lettre » des tâches prioritaires" }));
    await waitFor(() => expect(calls.some((c) => c.url.endsWith("/recordings/103/up_next") && c.method === "DELETE")).toBe(true));
    fireEvent.click(within(panel).getByRole("button", { name: "Mettre « Vérifier le budget » dans les tâches prioritaires" }));
    await waitFor(() => expect(calls.some((c) => c.url.endsWith("/recordings/102/up_next") && c.method === "POST")).toBe(true));

    fireEvent.click(within(panel).getByRole("checkbox", { name: "Terminer « Vérifier le budget »" }));
    await waitFor(() => expect(calls.some((c) => c.url.endsWith("/recordings/102") && c.method === "PATCH" && c.body === JSON.stringify({ completed: true }))).toBe(true));

    fireEvent.click(nouveau);
    expect(nouveau).toHaveAttribute("aria-expanded", "true");
    const field = await within(panel).findByLabelText("Intitulé de la tâche");
    fireEvent.change(field, { target: { value: "Arroser les semis" } });
    fireEvent.click(within(panel).getByRole("combobox", { name: "Projet de la tâche" }));
    fireEvent.click(within(panel).getByRole("option", { name: "Verger" }));
    fireEvent.click(within(panel).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => {
      const post = calls.find((c) => c.url.endsWith("/my/tasks") && c.method === "POST");
      expect(JSON.parse(post!.body!)).toMatchObject({ title: "Arroser les semis", destination: "project", project_id: 3, due_on: null });
    });
    expect(within(panel).getByRole("link", { name: "Toutes mes tâches" })).toHaveAttribute("href", "/my/tasks");
  });

  it("the Bookmarks panel opens each target; the Hours panel gives today's total and « Noter des heures »", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    const b = await bar();
    fireEvent.click(within(b).getByRole("button", { name: "Signets" }));
    const signets = await screen.findByRole("dialog", { name: "Mes signets" });
    expect(await within(signets).findByRole("link", { name: /Plan de plantation/ })).toHaveAttribute("href", "/projects/3/messages/55");

    fireEvent.click(within(b).getByRole("button", { name: "Heures" }));
    const heures = await screen.findByRole("dialog", { name: "Mes heures" });
    await waitFor(() => expect(within(heures).getByTestId("my-bar-hours-total")).toHaveTextContent(/2,5\s*h/));
    expect(within(heures).getByRole("link", { name: "Noter des heures" })).toHaveAttribute("href", "/my/timesheets?nouveau=1");
  });

  it("the Notes panel spans the My Bar and lists each note as a tab", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar();
    const b = await bar();
    fireEvent.click(within(b).getByRole("button", { name: "Notes" }));
    const panel = await screen.findByRole("dialog", { name: "Mes notes" });
    expect(panel).toHaveAttribute("data-span", "bar");
    expect(panel.className).toContain("left-[88px]");
    expect(panel.className).toContain("right-6");
    expect(panel.className).not.toContain("w-[440px]");
    expect(panel.className).not.toContain("w-[540px]");
    expect(await within(panel).findByRole("tab", { name: "Mes notes" })).toHaveAttribute("aria-selected", "true");
    expect(within(panel).getByRole("tab", { name: "Academy" })).toHaveAttribute("aria-selected", "false");
    expect(within(panel).getByRole("button", { name: "Nouvel onglet" })).toBeInTheDocument();
    expect(within(panel).getByRole("button", { name: "Renommer l'onglet" })).toBeInTheDocument();
    expect(within(panel).getByRole("button", { name: "Supprimer l'onglet" })).toBeInTheDocument();
    expect(within(panel).queryByRole("link", { name: /Ouvrir mes notes/ })).toBeNull();

    fireEvent.click(within(b).getByRole("button", { name: "Agenda" }));
    const agenda = await screen.findByRole("dialog", { name: "Mon agenda" });
    expect(agenda).toHaveAttribute("data-span", "button");
    expect(agenda.className).toContain("w-[440px]");
  });

  it("the Notes panel keeps the docked bar's right edge", async () => {
    window.localStorage.setItem(EXPANDED_KEY, "1");
    renderBar({ docked: true });
    fireEvent.click(within(await bar()).getByRole("button", { name: "Notes" }));
    const panel = await screen.findByRole("dialog", { name: "Mes notes" });
    expect(panel.className).toContain("right-[calc(26rem+2.5rem)]");
    expect(panel.className).toContain("left-[88px]");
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
