import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Agenda, Evenement } from "../api/agenda";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const ev = (id: number, title: string, extra: Partial<Evenement> = {}): Evenement => ({
  id, title, starts_at: "2026-12-02T09:00:00Z", ends_at: "2026-12-02T11:00:00Z", all_day: false, location: "Les 4 Sources",
  cancelled: false, project: "Chantier participatif", project_id: 5, archived: false, hub_id: 1, pole: "transversal",
  organizers: ["Julie Collin"], participants: 4, mine: false, organizes: false, openable: true, website_url: null, ...extra,
});

const SEMAINE: Agenda = {
  debut: "2026-11-30", fin: "2026-12-06", scope: "tout", date: "2026-12-01",
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  poles: [
    { key: "academy", label: "Academy", color: "#b01a19" },
    { key: "transversal", label: "Transversal", color: "#5b5781" },
  ],
  evenements: [
    ev(1, "Réunion des bénévoles", { mine: true }),
    ev(2, "Taille d'hiver", { pole: "academy", openable: false, website_url: "https://exemple.org/taille", starts_at: "2026-12-03T08:00:00Z", ends_at: "2026-12-03T16:00:00Z" }),
    ev(3, "Coordination Europe", { hub_id: 2, starts_at: "2026-12-04T15:00:00Z", ends_at: null, location: null }),
    ev(4, "Chantier annulé", { cancelled: true, archived: true, starts_at: "2026-12-05T08:00:00Z" }),
    ev(5, "Stage de trois jours", { all_day: true, starts_at: "2026-12-04T00:00:00Z", ends_at: "2026-12-06T00:00:00Z" }),
  ],
  conges: [{ hub_id: 1, du: "2026-12-04", au: "2026-12-06", label: "Congé d'hiver" }],
  anniversaires: [{ date: "2026-12-02", name: "Julie Collin" }],
};

function stub(agenda: Agenda | null = SEMAINE) {
  const urls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      urls.push(url);
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      if (!agenda) return Promise.resolve(new Response("{}", { status: 500 }));
      return Promise.resolve(new Response(JSON.stringify({ agenda }), { status: 200 }));
    }),
  );
  return urls;
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

describe("Agenda", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("semaine : demande la semaine du jour visé, tous hubs, et range chaque événement à son jour", async () => {
    const urls = stub();
    renderPage("/agenda?date=2026-12-02");
    const mercredi = await screen.findByRole("region", { name: "Mercredi 2 décembre" });
    expect(urls.some((u) => u.endsWith("/agenda?debut=2026-11-30&fin=2026-12-06&scope=tout"))).toBe(true);
    expect(screen.getByRole("heading", { level: 2, name: "30 novembre au 6 décembre 2026" })).toBeInTheDocument();
    expect(within(mercredi).getByRole("link", { name: "Réunion des bénévoles" })).toHaveAttribute("href", "/ouvrir/recording/1");
    expect(within(mercredi).getByText("Tu y participes")).toBeInTheDocument();
    expect(within(mercredi).getByText("Anniversaire de Julie Collin")).toBeInTheDocument();
    expect(within(screen.getByRole("region", { name: "Mardi 1 décembre" })).getByText("Aujourd'hui")).toBeInTheDocument();
  });

  it("« Nouvel événement » ouvre le composer de la v2", async () => {
    stub();
    renderPage("/agenda?date=2026-12-02");
    expect(await screen.findByRole("link", { name: "Nouvel événement" })).toHaveAttribute("href", "/events/new");
  });

  it("une séance de vitrine mène à la page de l'activité, pas à la session", async () => {
    stub();
    renderPage("/agenda?date=2026-12-02");
    const jeudi = await screen.findByRole("region", { name: "Jeudi 3 décembre" });
    const lien = within(jeudi).getByRole("link", { name: /Taille d'hiver/ });
    expect(lien).toHaveAttribute("href", "https://exemple.org/taille");
    expect(lien).toHaveAttribute("target", "_blank");
  });

  it("un événement de plusieurs jours tombe sur chacun ; annulé reste visible et nommé", async () => {
    stub();
    renderPage("/agenda?date=2026-12-02");
    await screen.findByRole("region", { name: "Vendredi 4 décembre" });
    for (const jour of ["Vendredi 4 décembre", "Samedi 5 décembre", "Dimanche 6 décembre"]) {
      expect(within(screen.getByRole("region", { name: jour })).getByText("Stage de trois jours")).toBeInTheDocument();
    }
    const samedi = screen.getByRole("region", { name: "Samedi 5 décembre" });
    expect(within(samedi).getByText("Annulé")).toBeInTheDocument();
    expect(within(samedi).getByText("Chantier annulé").closest("p")).toHaveClass("line-through");
    expect(within(samedi).getByText("Projet archivé")).toBeInTheDocument();
  });

  it("les congés scolaires s'annoncent en bandeau, et le hub d'un événement quand on en a plusieurs", async () => {
    stub();
    renderPage("/agenda?date=2026-12-02");
    expect(await screen.findByText(/Congé d'hiver, du 4 au 6 décembre 2026/)).toBeInTheDocument();
    const vendredi = screen.getByRole("region", { name: "Vendredi 4 décembre" });
    expect(within(vendredi).getByText("Semisto Catalunya")).toBeInTheDocument();
  });

  it("la légende filtre par pôle et par hub, et dit que la vue est filtrée", async () => {
    stub();
    renderPage("/agenda?date=2026-12-02");
    const poles = await screen.findByRole("group", { name: "Pôles affichés" });
    fireEvent.click(within(poles).getByRole("button", { name: "Academy" }));
    expect(screen.queryByText("Taille d'hiver")).not.toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("1 événement(s) masqué(s)");
    fireEvent.click(within(screen.getByRole("group", { name: "Hubs affichés" })).getByRole("button", { name: "Semisto Catalunya" }));
    expect(screen.queryByText("Coordination Europe")).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Tout afficher" }));
    expect(screen.getByText("Taille d'hiver")).toBeInTheDocument();
  });

  it("mon agenda : la portée part dans la requête", async () => {
    const urls = stub({ ...SEMAINE, scope: "moi", evenements: [] , anniversaires: []});
    renderPage("/agenda?date=2026-12-02&scope=moi");
    expect(await screen.findByText("Rien à ton agenda cette semaine.")).toBeInTheDocument();
    expect(urls.some((u) => u.endsWith("scope=moi"))).toBe(true);
    expect(screen.getByRole("button", { name: "Mon agenda" })).toHaveAttribute("aria-pressed", "true");
  });

  it("mois : la grille couvre les semaines du mois, et un jour choisi se détaille dessous", async () => {
    const urls = stub({ ...SEMAINE, debut: "2026-11-30", fin: "2027-01-03" });
    renderPage("/agenda?vue=mois&date=2026-12-15");
    expect(await screen.findByRole("heading", { level: 2, name: "Décembre 2026" })).toBeInTheDocument();
    expect(urls.some((u) => u.endsWith("/agenda?debut=2026-11-30&fin=2027-01-03&scope=tout"))).toBe(true);
    fireEvent.click(await screen.findByRole("button", { name: /^Jeudi 3 décembre, 1 événement/ }));
    const detail = screen.getByRole("region", { name: "Jeudi 3 décembre" });
    expect(within(detail).getByRole("link", { name: /Taille d'hiver/ })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: /^Vendredi 4 décembre, 2 événements, congé scolaire/ })).toBeInTheDocument();
  });

  it("dit quand l'agenda ne charge pas", async () => {
    stub(null);
    renderPage("/agenda?date=2026-12-02");
    expect(await screen.findByText("Impossible de charger l'agenda.", {}, { timeout: 5000 })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });
});
