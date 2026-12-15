import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { SANS_FILTRE, useAgenda, type Agenda, type Evenement } from "../../api/agenda";
import { makeQueryClient } from "../../app/App";
import { GrilleSemaine } from "./GrilleSemaine";

// Wednesday 2 December 2026, 10:00–12:00 Brussels (UTC+1). The grid below is 8 h–19 h,
// 100 px an hour, columns of 100 px starting at x = 80.

const JOURS = ["2026-11-30", "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05", "2026-12-06"];

const ev = (extra: Partial<Evenement> = {}): Evenement => ({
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

function agendaDe(evenements: Evenement[]): Agenda {
  return {
    debut: JOURS[0]!,
    fin: JOURS[6]!,
    scope: "tout",
    show: "events",
    date: "2026-12-02",
    personne_id: null,
    q: null,
    favoris: false,
    hubs: [{ id: 1, name: "Semisto Wallonie" }],
    poles: [{ key: "transversal", label: "Transversal", color: "#5b5781" }],
    evenements,
    taches: [],
    conges: [],
    anniversaires: [],
    total: evenements.length,
    a_venir: { cette_semaine: [], semaine_prochaine: [], plus_tard: [] },
    abonnements: [],
  };
}

type Appel = { method: string; url: string; body: unknown; hub: string | null };

function rect(left: number, top: number, width: number, height: number): DOMRect {
  return { x: left, y: top, left, top, width, height, right: left + width, bottom: top + height, toJSON: () => ({}) };
}

const originalRect = HTMLElement.prototype.getBoundingClientRect;

function Semaine() {
  const agenda = useAgenda(JOURS[0]!, JOURS[6]!, SANS_FILTRE);
  if (!agenda.data) return <p>Chargement</p>;
  return (
    <GrilleSemaine
      jours={JOURS}
      donnees={agenda.data}
      evenements={agenda.data.evenements}
      taches={[]}
      aujourdhui="2026-12-02"
      nomDuHub={() => null}
    />
  );
}

function rendre(evenements: Evenement[], echec = false) {
  let courant = agendaDe(evenements);
  const appels: Appel[] = [];
  let reponse: ((r: Response) => void) | null = null;
  vi.stubGlobal(
    "fetch",
    vi.fn((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      if (method === "PATCH") {
        const headers = init?.headers as Record<string, string>;
        appels.push({ method, url, body: JSON.parse(String(init?.body)), hub: headers["X-Hub-Id"] ?? null });
        return new Promise<Response>((resolve) => {
          reponse = resolve;
        });
      }
      if (String(url).includes("/agenda")) return Promise.resolve(new Response(JSON.stringify({ agenda: courant }), { status: 200 }));
      return Promise.resolve(new Response("{}", { status: 200 }));
    }),
  );
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <Semaine />
    </QueryClientProvider>,
  );
  return {
    appels,
    resoudre: (status = echec ? 422 : 200) => {
      if (status === 200) {
        const corps = appels.at(-1)?.body as { schedule_entry: { starts_at: string; ends_at: string; all_day: boolean } };
        courant = agendaDe(
          courant.evenements.map((e) =>
            e.id === 7
              ? {
                  ...e,
                  all_day: corps.schedule_entry.all_day,
                  starts_at: corps.schedule_entry.starts_at.length > 16 ? corps.schedule_entry.starts_at : `${corps.schedule_entry.starts_at}:00+01:00`,
                  ends_at: corps.schedule_entry.ends_at ? `${corps.schedule_entry.ends_at}:00+01:00` : null,
                }
              : e,
          ),
        );
      }
      reponse?.(
        new Response(JSON.stringify(status === 200 ? { recording: { id: 7 } } : { error: { code: "read_only_project" } }), {
          status,
          headers: { "Content-Type": "application/json" },
        }),
      );
    },
  };
}

const bloc = () => screen.getByRole("link", { name: /Réunion des bénévoles|Stage/ }).closest("li") as HTMLElement;

function pointer(type: "down" | "move" | "up", cible: Element | Window, x: number, y: number) {
  const nom = type === "down" ? "pointerDown" : type === "move" ? "pointerMove" : "pointerUp";
  fireEvent[nom](cible, { clientX: x, clientY: y, pointerId: 1, button: 0, buttons: type === "up" ? 0 : 1 });
}

describe("glisser un événement sur la semaine", () => {
  beforeEach(() => {
    HTMLElement.prototype.getBoundingClientRect = function () {
      const zone = this.dataset.zone;
      const jour = this.dataset.jour;
      if (!zone || !jour) return rect(0, 0, 0, 0);
      const i = JOURS.indexOf(jour);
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
    const { appels, resoudre } = rendre([ev()]);
    const lien = await screen.findByRole("link", { name: /^Réunion des bénévoles/ });
    expect(lien).toHaveAttribute("draggable", "false");
    expect(lien.closest("[data-deplacable]")).toHaveAttribute("data-deplacable", "true");
    // Wednesday 10:00, then Thursday 14:00 (100 px per hour from 8 h, columns from x = 80).
    pointer("down", lien, 320, 600);
    pointer("move", window, 420, 1000);
    const apercu = await screen.findByTestId("grille-apercu");
    expect(apercu).toHaveTextContent("14:00 à 16:00");
    expect(screen.getAllByTestId("grille-cible").length).toBeGreaterThan(0);
    expect(bloc().style.top).toBe("6rem");
    pointer("up", window, 420, 1000);
    const clic = new MouseEvent("click", { bubbles: true, cancelable: true });
    lien.dispatchEvent(clic);
    expect(clic.defaultPrevented).toBe(true);
    await waitFor(() => expect(bloc().style.top).toBe("18rem"));
    expect(appels).toHaveLength(1);
    expect(appels[0]).toMatchObject({
      method: "PATCH",
      url: "/api/v1/recordings/7/schedule_entry",
      hub: "1",
      body: { recurring_scope: "this", schedule_entry: { starts_at: "2026-12-03T14:00", ends_at: "2026-12-03T16:00", all_day: false } },
    });
    expect(await screen.findByText("« Réunion des bénévoles » déplacé : jeudi 3 décembre, 14:00 à 16:00.")).toBeInTheDocument();
    resoudre();
  });

  it("un échec ramène l'événement où il était", async () => {
    const { resoudre } = rendre([ev()], true);
    const lien = await screen.findByRole("link", { name: /^Réunion des bénévoles/ });
    pointer("down", lien, 320, 600);
    pointer("move", window, 420, 1000);
    pointer("up", window, 420, 1000);
    await waitFor(() => expect(bloc().style.top).toBe("18rem"));
    resoudre(422);
    await waitFor(() => expect(bloc().style.top).toBe("6rem"));
    expect(await screen.findByText("Le déplacement de « Réunion des bénévoles » n'a pas abouti. Il est resté à sa place.")).toBeInTheDocument();
  });

  it("sans le droit d'écrire, rien ne se déplace", async () => {
    const { appels } = rendre([ev({ can_write: false })]);
    const lien = await screen.findByRole("link", { name: /^Réunion des bénévoles/ });
    expect(lien.closest("[data-deplacable]")).toBeNull();
    expect(lien).not.toHaveAttribute("title");
    pointer("down", lien, 320, 600);
    pointer("move", window, 420, 1000);
    pointer("up", window, 420, 1000);
    expect(appels).toHaveLength(0);
    expect(screen.queryByTestId("grille-apercu")).toBeNull();
  });

  it("Échap et un dépôt hors de la grille n'écrivent rien", async () => {
    const { appels } = rendre([ev()]);
    const lien = await screen.findByRole("link", { name: /^Réunion des bénévoles/ });
    pointer("down", lien, 320, 600);
    pointer("move", window, 420, 1000);
    await screen.findByTestId("grille-apercu");
    fireEvent.keyDown(window, { key: "Escape" });
    expect(screen.queryByTestId("grille-apercu")).toBeNull();
    expect(await screen.findByText("Déplacement annulé.")).toBeInTheDocument();
    pointer("up", window, 420, 1000);

    pointer("down", lien, 320, 600);
    pointer("move", window, 420, 1000);
    pointer("up", window, 10, 10);
    expect(appels).toHaveLength(0);
    expect(bloc().style.top).toBe("6rem");
  });

  it("reposer le bloc au même endroit n'écrit rien", async () => {
    const { appels } = rendre([ev()]);
    const lien = await screen.findByRole("link", { name: /^Réunion des bénévoles/ });
    pointer("down", lien, 320, 600);
    pointer("move", window, 350, 600);
    pointer("up", window, 350, 600);
    expect(appels).toHaveLength(0);
    expect(bloc().style.top).toBe("6rem");
  });

  it("une journée entière se déplace de quelques jours", async () => {
    const { appels, resoudre } = rendre([
      ev({ id: 7, title: "Stage", all_day: true, starts_at: "2026-12-04T00:00:00+01:00", ends_at: "2026-12-06T00:00:00+01:00", can_write: true }),
    ]);
    const lien = await screen.findByRole("link", { name: /^Stage/ });
    // Grab Friday, drop on Wednesday: the three-day span moves back two days.
    pointer("down", lien, 500, 30);
    pointer("move", window, 320, 30);
    pointer("up", window, 320, 30);
    await waitFor(() => expect(appels).toHaveLength(1));
    expect(appels[0]!.body).toMatchObject({
      recurring_scope: "this",
      schedule_entry: { starts_at: "2026-12-02T00:00", ends_at: "2026-12-04T00:00", all_day: true },
    });
    resoudre();
  });
});
