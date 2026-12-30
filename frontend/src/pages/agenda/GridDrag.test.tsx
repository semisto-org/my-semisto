import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { WITHOUT_FILTER, useAgenda, type Agenda, type Event } from "../../api/agenda";
import { makeQueryClient } from "../../app/App";
import { WeekGrid } from "./WeekGrid";

// Wednesday 2 December 2026, 10:00–12:00 Brussels (UTC+1). The grid below is 8 h–19 h,
// 100 px an hour, columns of 100 px starting at x = 80.

const DAYS = ["2026-11-30", "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05", "2026-12-06"];

const ev = (extra: Partial<Event> = {}): Event => ({
  id: 7,
  title: "Réunion des bénévoles",
  starts_at: "2026-12-02T09:00:00Z",
  ends_at: "2026-12-02T11:00:00Z",
  all_day: false,
  location: "Les 4 Sources",
  cancelled: false,
  project: "Verger",
  project_id: 5,
  archived: false,
  hub_id: 1,
  pole: "transversal",
  organizers: ["Julie Collin"],
  participants: 2,
  people_count: 2,
  mine: true,
  organizes: false,
  openable: true,
  website_url: null,
  en_cours: false,
  can_write: true,
  ...extra,
});

function agendaOf(events: Event[]): Agenda {
  return {
    debut: DAYS[0]!,
    fin: DAYS[6]!,
    scope: "tout",
    show: "events",
    date: "2026-12-02",
    personne_id: null,
    q: null,
    favoris: false,
    hubs: [{ id: 1, name: "Semisto Wallonie" }],
    poles: [{ key: "transversal", label: "Transversal", color: "#5b5781" }],
    evenements: events,
    taches: [],
    conges: [],
    anniversaires: [],
    total: events.length,
    a_venir: { cette_semaine: [], semaine_prochaine: [], plus_tard: [] },
    abonnements: [],
  };
}

type Call = { method: string; url: string; body: unknown; hub: string | null };

function rect(left: number, top: number, width: number, height: number): DOMRect {
  return { x: left, y: top, left, top, width, height, right: left + width, bottom: top + height, toJSON: () => ({}) };
}

const originalRect = HTMLElement.prototype.getBoundingClientRect;

function Week() {
  const agenda = useAgenda(DAYS[0]!, DAYS[6]!, WITHOUT_FILTER);
  if (!agenda.data) return <p>Chargement</p>;
  return (
    <WeekGrid
      jours={DAYS}
      data={agenda.data}
      evenements={agenda.data.evenements}
      taches={[]}
      aujourdhui="2026-12-02"
      hubName={() => null}
    />
  );
}

function renderView(events: Event[], failure = false) {
  let current = agendaOf(events);
  const calls: Call[] = [];
  let answer: ((r: Response) => void) | null = null;
  vi.stubGlobal(
    "fetch",
    vi.fn((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      if (method === "PATCH") {
        const headers = init?.headers as Record<string, string>;
        calls.push({ method, url, body: JSON.parse(String(init?.body)), hub: headers["X-Hub-Id"] ?? null });
        return new Promise<Response>((resolve) => {
          answer = resolve;
        });
      }
      if (String(url).includes("/agenda")) return Promise.resolve(new Response(JSON.stringify({ agenda: current }), { status: 200 }));
      return Promise.resolve(new Response("{}", { status: 200 }));
    }),
  );
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <Week />
    </QueryClientProvider>,
  );
  return {
    calls,
    resolve: (status = failure ? 422 : 200) => {
      if (status === 200) {
        const body = calls.at(-1)?.body as { schedule_entry: { starts_at: string; ends_at: string; all_day: boolean } };
        current = agendaOf(
          current.evenements.map((e) =>
            e.id === 7
              ? {
                  ...e,
                  all_day: body.schedule_entry.all_day,
                  starts_at: body.schedule_entry.starts_at.length > 16 ? body.schedule_entry.starts_at : `${body.schedule_entry.starts_at}:00+01:00`,
                  ends_at: body.schedule_entry.ends_at ? `${body.schedule_entry.ends_at}:00+01:00` : null,
                }
              : e,
          ),
        );
      }
      answer?.(
        new Response(JSON.stringify(status === 200 ? { recording: { id: 7 } } : { error: { code: "read_only_project" } }), {
          status,
          headers: { "Content-Type": "application/json" },
        }),
      );
    },
  };
}

const block = () => screen.getByRole("link", { name: /Réunion des bénévoles|Stage/ }).closest("li") as HTMLElement;

function pointer(type: "down" | "move" | "up", target: Element | Window, x: number, y: number) {
  const name = type === "down" ? "pointerDown" : type === "move" ? "pointerMove" : "pointerUp";
  fireEvent[name](target, { clientX: x, clientY: y, pointerId: 1, button: 0, buttons: type === "up" ? 0 : 1 });
}

describe("glisser un événement sur la semaine", () => {
  beforeEach(() => {
    HTMLElement.prototype.getBoundingClientRect = function () {
      const zone = this.dataset.zone;
      const day = this.dataset.day;
      if (!zone || !day) return rect(0, 0, 0, 0);
      const i = DAYS.indexOf(day);
      if (zone === "heures") return rect(80 + i * 100, 400, 100, 1100);
      return rect(80 + i * 100, 20, 100, 40);
    };
  });

  afterEach(() => {
    cleanup();
    HTMLElement.prototype.getBoundingClientRect = originalRect;
    vi.unstubAllGlobals();
  });

  it("dépose l'événement sur un autre jour et une autre heure, et l'écrit tout de suite", async () => {
    const { calls, resolve } = renderView([ev()]);
    const link = await screen.findByRole("link", { name: /^Réunion des bénévoles/ });
    expect(link).toHaveAttribute("draggable", "false");
    expect(link.closest("[data-movable]")).toHaveAttribute("data-movable", "true");
    // Wednesday 10:00, then Thursday 14:00 (100 px per hour from 8 h, columns from x = 80).
    pointer("down", link, 320, 600);
    pointer("move", window, 420, 1000);
    const preview = await screen.findByTestId("grille-apercu");
    expect(preview).toHaveTextContent("14:00 à 16:00");
    expect(screen.getAllByTestId("grille-cible").length).toBeGreaterThan(0);
    expect(block().style.top).toBe("6rem");
    pointer("up", window, 420, 1000);
    const click = new MouseEvent("click", { bubbles: true, cancelable: true });
    link.dispatchEvent(click);
    expect(click.defaultPrevented).toBe(true);
    await waitFor(() => expect(block().style.top).toBe("18rem"));
    expect(calls).toHaveLength(1);
    expect(calls[0]).toMatchObject({
      method: "PATCH",
      url: "/api/v1/recordings/7/schedule_entry",
      hub: "1",
      body: { recurring_scope: "this", schedule_entry: { starts_at: "2026-12-03T14:00", ends_at: "2026-12-03T16:00", all_day: false } },
    });
    expect(await screen.findByText("« Réunion des bénévoles » déplacé : jeudi 3 décembre, 14:00 à 16:00.")).toBeInTheDocument();
    resolve();
  });

  it("un échec ramène l'événement où il était", async () => {
    const { resolve } = renderView([ev()], true);
    const link = await screen.findByRole("link", { name: /^Réunion des bénévoles/ });
    pointer("down", link, 320, 600);
    pointer("move", window, 420, 1000);
    pointer("up", window, 420, 1000);
    await waitFor(() => expect(block().style.top).toBe("18rem"));
    resolve(422);
    await waitFor(() => expect(block().style.top).toBe("6rem"));
    expect(await screen.findByText("Le déplacement de « Réunion des bénévoles » n'a pas abouti. Il est resté à sa place.")).toBeInTheDocument();
  });

  it("sans le droit d'écrire, rien ne se déplace", async () => {
    const { calls } = renderView([ev({ can_write: false })]);
    const link = await screen.findByRole("link", { name: /^Réunion des bénévoles/ });
    expect(link.closest("[data-movable]")).toBeNull();
    expect(link).not.toHaveAttribute("title");
    pointer("down", link, 320, 600);
    pointer("move", window, 420, 1000);
    pointer("up", window, 420, 1000);
    expect(calls).toHaveLength(0);
    expect(screen.queryByTestId("grille-apercu")).toBeNull();
  });

  it("Échap et un dépôt hors de la grille n'écrivent rien", async () => {
    const { calls } = renderView([ev()]);
    const link = await screen.findByRole("link", { name: /^Réunion des bénévoles/ });
    pointer("down", link, 320, 600);
    pointer("move", window, 420, 1000);
    await screen.findByTestId("grille-apercu");
    fireEvent.keyDown(window, { key: "Escape" });
    expect(screen.queryByTestId("grille-apercu")).toBeNull();
    expect(await screen.findByText("Déplacement annulé.")).toBeInTheDocument();
    pointer("up", window, 420, 1000);

    pointer("down", link, 320, 600);
    pointer("move", window, 420, 1000);
    pointer("up", window, 10, 10);
    expect(calls).toHaveLength(0);
    expect(block().style.top).toBe("6rem");
  });

  it("reposer le bloc au même endroit n'écrit rien", async () => {
    const { calls } = renderView([ev()]);
    const link = await screen.findByRole("link", { name: /^Réunion des bénévoles/ });
    pointer("down", link, 320, 600);
    pointer("move", window, 350, 600);
    pointer("up", window, 350, 600);
    expect(calls).toHaveLength(0);
    expect(block().style.top).toBe("6rem");
  });

  it("une journée entière se déplace de quelques jours", async () => {
    const { calls, resolve } = renderView([
      ev({ id: 7, title: "Stage", all_day: true, starts_at: "2026-12-04T00:00:00+01:00", ends_at: "2026-12-06T00:00:00+01:00", can_write: true }),
    ]);
    const link = await screen.findByRole("link", { name: /^Stage/ });
    // Grab Friday, drop on Wednesday: the three-day span moves back two days.
    pointer("down", link, 500, 30);
    pointer("move", window, 320, 30);
    pointer("up", window, 320, 30);
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]!.body).toMatchObject({
      recurring_scope: "this",
      schedule_entry: { starts_at: "2026-12-02T00:00", ends_at: "2026-12-04T00:00", all_day: true },
    });
    resolve();
  });
});
