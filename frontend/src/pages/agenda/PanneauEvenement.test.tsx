import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { Agenda, Evenement } from "../../api/agenda";
import type { MeetingPage } from "../../api/meetings";
import { makeQueryClient, routes } from "../../app/App";

// #381 : un clic ou Entrée sur un événement ouvre le panneau latéral sans quitter la semaine. Le panneau lit la
// page de l'événement dans le hub de l'événement, et n'en montre jamais plus qu'elle.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 2, name: "Semisto Bruxelles", role: "member", default: false }],
    grants: [],
  },
};

const ev = (id: number, title: string, extra: Partial<Evenement> = {}): Evenement => ({
  id, title, starts_at: "2026-12-02T09:00:00Z", ends_at: "2026-12-02T11:00:00Z", all_day: false, location: "Les 4 Sources",
  cancelled: false, project: "Chantier participatif", project_id: 5, archived: false, hub_id: 1, pole: "transversal",
  organizers: ["Julie Collin"], participants: 2, people_count: 2, mine: false, organizes: false, openable: true, website_url: null, en_cours: false, ...extra,
});

const AGENDA: Agenda = {
  debut: "2026-11-30", fin: "2026-12-06", scope: "tout", show: "events", date: "2026-12-02", personne_id: null, q: null, favoris: false,
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Bruxelles" }],
  poles: [{ key: "transversal", label: "Transversal", color: "#5b5781" }, { key: "academy", label: "Academy", color: "#b01a19" }],
  evenements: [
    ev(1, "Réunion des bénévoles"),
    ev(2, "Coordination Europe", { hub_id: 2, starts_at: "2026-12-03T09:00:00Z", ends_at: "2026-12-03T10:00:00Z" }),
    ev(3, "Taille d'hiver", { pole: "academy", openable: false, website_url: "https://www.exemple.org/taille", starts_at: "2026-12-04T09:00:00Z", ends_at: "2026-12-04T11:00:00Z" }),
  ],
  taches: [], conges: [], anniversaires: [], total: 3,
  a_venir: { cette_semaine: [], semaine_prochaine: [], plus_tard: [] },
  abonnements: [],
};

const page = (id: number, extra: Partial<MeetingPage> = {}) =>
  ({
    id, title: id === 1 ? "Réunion des bénévoles" : "Coordination Europe", url_v1: `/schedule_entries/${id}`,
    project: { id: 5, name: "Chantier participatif", url: "/app/projets/5" },
    when_label: "Mercredi 2 décembre 2026, 10 h 00 à 12 h 00", location: "Les 4 Sources", video_url: null,
    notes_html: "<div>Apporter des gants.</div>", cancelled: null, can_write: true, can_organize: true,
    organizers: ["Julie Collin"], participants: ["Julie Collin", "Louis Berger"], attendees: [],
    event: { ics_url: `/schedule_entries/${id}/ical`, google_sync: null, page: null, can_create_page: false, registrations: null, logistics: null, can_cancel: false, can_reinstate: false, can_resync_google: false, can_delete: true, in_series: false },
    ...extra,
  }) as MeetingPage;

let appels: { url: string; method: string; hub: string | null }[] = [];
function stub(pages: Record<number, MeetingPage | number> = { 1: page(1), 2: page(2) }) {
  appels = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = new Headers(init.headers);
      appels.push({ url, method: init.method ?? "GET", hub: headers.get("X-Hub-Id") });
      const ok = (corps: unknown, status = 200) => Promise.resolve(new Response(status === 204 ? null : JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.includes("/agenda/filtres")) return ok({ filtres: { personnes: [], projets: [] } });
      if (url.includes("/agenda")) return ok({ agenda: AGENDA });
      const m = url.match(/\/my\/meetings\/(\d+)$/);
      if (m) {
        const p = pages[Number(m[1])];
        return typeof p === "number" ? ok({ error: { code: "not_found" } }, p) : ok({ meeting: p });
      }
      if (/\/recordings\/\d+\/schedule_entry/.test(url) && init.method === "DELETE") return ok(null, 204);
      return ok({}, 404);
    }),
  );
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/agenda?vue=semaine&date=2026-12-02"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Agenda, panneau d'un événement", () => {
  beforeEach(() => {
    vi.stubGlobal("matchMedia", (q: string) => ({ matches: q.includes("min-width"), media: q, addEventListener: () => {}, removeEventListener: () => {} }));
  });
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("un clic ouvre le panneau sans quitter l'agenda : titre, projet, quand, lieu, participants, notes, actions", async () => {
    stub();
    const router = renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog", { name: "Réunion des bénévoles" });
    expect(router.state.location.pathname).toBe("/agenda");
    expect(await within(panneau).findByText("Chantier participatif")).toBeInTheDocument();
    expect(within(panneau).getByText("Mercredi 2 décembre 2026, 10 h 00 à 12 h 00")).toBeInTheDocument();
    expect(within(panneau).getByText("Les 4 Sources")).toBeInTheDocument();
    expect(within(panneau).getByText("2 participants")).toBeInTheDocument();
    expect(within(panneau).getByText("Julie Collin, Louis Berger")).toBeInTheDocument();
    expect(within(panneau).getByText("Apporter des gants.")).toBeInTheDocument();
    expect(within(panneau).getByRole("link", { name: "+ Ajouter à mon agenda" })).toHaveAttribute("href", "/schedule_entries/1/ical");
    expect(within(panneau).getByRole("link", { name: "Voir le détail" })).toHaveAttribute("href", "/ouvrir/recording/1");
    expect(within(panneau).getByRole("link", { name: "Modifier" })).toHaveAttribute("href", "/events/1/edit");
  });

  it("la page est lue dans le hub de l'événement ; ailleurs que le hub courant, « Modifier » reste sur la page", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Coordination Europe/ }));
    const panneau = await screen.findByRole("dialog", { name: "Coordination Europe" });
    await within(panneau).findByText("Chantier participatif");
    expect(appels.find((a) => a.url.endsWith("/my/meetings/2"))?.hub).toBe("2");
    expect(within(panneau).queryByRole("link", { name: "Modifier" })).toBeNull();
  });

  it("sans droit d'écrire ni de supprimer, ni « Modifier » ni « Supprimer »", async () => {
    stub({ 1: page(1, { can_write: false, event: { ...page(1).event, can_delete: false } }) });
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog");
    await within(panneau).findByText("Chantier participatif");
    expect(within(panneau).queryByRole("link", { name: "Modifier" })).toBeNull();
    expect(within(panneau).queryByRole("button", { name: /Supprimer/ })).toBeNull();
  });

  it("« Supprimer » demande confirmation, puis supprime et referme le panneau", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog");
    fireEvent.click(await within(panneau).findByRole("button", { name: "Supprimer" }));
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);
    const confirmation = within(panneau).getByRole("group", { name: "Supprimer cet événement ?" });
    fireEvent.click(within(confirmation).getByRole("button", { name: "Oui, supprimer" }));
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    const del = appels.find((a) => a.method === "DELETE");
    expect(del?.url).toContain("/recordings/1/schedule_entry?recurring_scope=this");
    expect(del?.hub).toBe("1");
  });

  it("une série propose ses trois portées", async () => {
    stub({ 1: page(1, { event: { ...page(1).event, in_series: true } }) });
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog");
    for (const n of ["Supprimer cet événement", "Supprimer celui-ci et les suivants", "Supprimer toute la série"]) expect(await within(panneau).findByRole("button", { name: n })).toBeInTheDocument();
  });

  it("« Fermer » referme le panneau ; une page refusée le dit et garde « Voir le détail »", async () => {
    stub({ 1: 404 });
    renderPage();
    fireEvent.click(await screen.findByRole("link", { name: /^Réunion des bénévoles/ }));
    const panneau = await screen.findByRole("dialog");
    expect(await within(panneau).findByRole("alert")).toHaveTextContent("ne s'ouvre pas ici");
    expect(within(panneau).getByRole("link", { name: "Voir le détail" })).toBeInTheDocument();
    fireEvent.click(within(panneau).getByRole("button", { name: "Fermer" }));
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("un clic modifié (nouvel onglet) garde le lien ; une séance vitrine garde sa page publique", async () => {
    stub();
    renderPage();
    const lien = await screen.findByRole("link", { name: /^Réunion des bénévoles/ });
    fireEvent.click(lien, { metaKey: true });
    expect(screen.queryByRole("dialog")).toBeNull();
    const vitrine = screen.getByRole("link", { name: /^Taille d'hiver/ });
    expect(vitrine).toHaveAttribute("target", "_blank");
    fireEvent.click(vitrine);
    expect(screen.queryByRole("dialog")).toBeNull();
  });
  it("Échap referme le panneau et rend le focus à l'événement qui l'a ouvert", async () => {
    stub();
    renderPage();
    const lien = await screen.findByRole("link", { name: /^Réunion des bénévoles/ });
    lien.focus();
    fireEvent.click(lien);
    const panneau = await screen.findByRole("dialog");
    fireEvent.keyDown(panneau, { key: "Escape" });
    expect(screen.queryByRole("dialog")).toBeNull();
    await waitFor(() => expect(document.activeElement).toBe(lien));
  });

  it("au téléphone, la liste ouvre le même panneau (plein écran)", async () => {
    vi.stubGlobal("matchMedia", (q: string) => ({ matches: false, media: q, addEventListener: () => {}, removeEventListener: () => {} }));
    stub();
    renderPage();
    const mercredi = await screen.findByRole("region", { name: "Mercredi 2 décembre" });
    fireEvent.click(within(mercredi).getByRole("link", { name: /Réunion des bénévoles/ }));
    expect(await screen.findByRole("dialog", { name: "Réunion des bénévoles" })).toBeInTheDocument();
  });
});
