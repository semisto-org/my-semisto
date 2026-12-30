import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { AssignedWork } from "../../api/personTasks";
import { waitFocus } from "../../test/waitFor";
import { renderPage } from "../../test/hubSettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const work = (id: number, title: string, extra: Partial<AssignedWork> = {}): AssignedWork => ({
  id,
  kind: "todo",
  title,
  due_on: null,
  project: { id: 4, name: "Jardin des Tilleuls" },
  assignees: [],
  ...extra,
});

const ratio = { share: 75, total_hours: 4, within_package_hours: 3, beyond_package_hours: 0, volunteer_hours: 1, billable_hours: 3, value_cents: null, valued_hours: null };

function stub(answers: Record<string, unknown>) {
  const urls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [], apercu_rapports: true } });
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const key = Object.keys(answers).find((k) => url.startsWith(`/api/v1${k}`));
      if (key) {
        urls.push(url);
        return ok(answers[key]);
      }
      return ok({});
    }),
  );
  return { urls };
}

describe("Rapports du hub", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la synthèse donne le total, les projets liés à leur reporting et la barre des rapports", async () => {
    stub({ "/reports/overview": { total_hours: 12.5, projects: [{ id: 4, name: "Jardin des Tilleuls", hours: 12.5 }, { id: 5, name: "Verger", hours: 0 }] } });
    renderPage("/reports");
    await waitFocus("heading", { level: 1, name: "Rapports" });
    expect(screen.getByTestId("rapports-total")).toHaveTextContent("12,5 h");
    const rows = screen.getAllByTestId("rapports-projet");
    expect(within(rows[0]!).getByRole("link", { name: "Jardin des Tilleuls" })).toHaveAttribute("href", "/projects/4/reporting");
    const nav = screen.getByTestId("rapports-nav");
    expect(within(nav).getByRole("link", { name: "À venir" })).toHaveAttribute("href", "/reports/upcoming");
    expect(within(nav).getByRole("link", { name: "Frise" })).toHaveAttribute("href", "/reports/timeline");
    expect(within(nav).getByRole("link", { name: "Finances" })).toHaveAttribute("href", "/reports/finances");
    expect(within(nav).getByRole("link", { name: "Synthèse" })).toHaveAttribute("aria-current", "page");
  });

  it("à venir : le travail daté, ou l'état vide", async () => {
    stub({ "/reports/upcoming": { horizon_days: 14, items: [work(11, "Tailler", { due_on: "2099-03-02", assignees: [{ id: 7, name: "Camille Dubois", display_name: "Camille D." }] })] } });
    renderPage("/reports/upcoming");
    await waitFocus("heading", { level: 1, name: "À venir" });
    const item = screen.getByTestId("rapport-item");
    expect(within(item).getByRole("link", { name: "Tailler" })).toHaveAttribute("href", "/projects/4/todos/11");
    expect(within(item).getByTestId("rapport-echeance")).toHaveTextContent("Pour le 2 mars 2099");
    expect(within(item).getByText("Camille D.")).toBeInTheDocument();
    cleanup();
    stub({ "/reports/upcoming": { horizon_days: 14, items: [] } });
    renderPage("/reports/upcoming");
    expect(await screen.findByTestId("rapport-vide")).toHaveTextContent("Rien n'arrive à échéance");
  });

  it("en retard : groupé par ampleur, les tranches vides ne s'affichent pas", async () => {
    stub({ "/reports/overdue": { total: 2, buckets: { today: [work(1, "Hier")], this_week: [], last_week: [], older: [work(2, "Vieux", { kind: "card", due_on: "2020-01-01" })] } } });
    renderPage("/reports/overdue");
    await waitFocus("heading", { level: 1, name: "En retard" });
    expect(screen.getByTestId("retard-today")).toBeInTheDocument();
    expect(screen.queryByTestId("retard-this_week")).toBeNull();
    const old = within(screen.getByTestId("retard-older"));
    expect(old.getByRole("link", { name: "Vieux" })).toHaveAttribute("href", "/open/recording/2");
    expect(old.getByTestId("rapport-echeance")).toHaveTextContent("En retard, pour le 1 janvier 2020");
  });

  it("non assignés : dit « Personne » sur chaque ligne", async () => {
    stub({ "/reports/unassigned": { items: [work(3, "Orpheline")] } });
    renderPage("/reports/unassigned");
    await waitFocus("heading", { level: 1, name: "Non assignés" });
    expect(screen.getByText("Personne")).toBeInTheDocument();
  });

  it("débit : totaux, tableau et filtres dans la requête", async () => {
    const { urls } = stub({ "/reports/throughput": { days: 7, kind: "todo", series: [{ date: "2026-12-01", added: 2, completed: 1 }, { date: "2026-12-02", added: 0, completed: 3 }] } });
    renderPage("/reports/throughput?days=7&kind=todo");
    await waitFocus("heading", { level: 1, name: "Débit" });
    expect(urls[0]).toBe("/api/v1/reports/throughput?days=7&kind=todo");
    expect(screen.getByTestId("debit-crees")).toHaveTextContent("2");
    expect(screen.getByTestId("debit-termines")).toHaveTextContent("4");
    fireEvent.change(screen.getByLabelText("Période"), { target: { value: "90" } });
    await waitFor(() => expect(urls.at(-1)).toBe("/api/v1/reports/throughput?days=90&kind=todo"));
  });

  it("débit : un échec après un changement de filtre remplace les anciens chiffres", async () => {
    const series = { days: 7, kind: "all", series: [{ date: "2026-12-01", added: 2, completed: 1 }] };
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) return ok({ me: { id: 1, name: "L", first_name: "L", last_name: "M", email: "l@exemple.org", kind: "member", current_hub: { id: 1, name: "H" }, hubs: [], grants: [], apercu_rapports: true } });
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      return url.includes("days=90") ? ok({ error: { code: "boom" } }, 500) : ok(series);
    }));
    renderPage("/reports/throughput?days=7");
    await waitFocus("heading", { level: 1, name: "Débit" });
    expect(screen.getByTestId("debit-crees")).toHaveTextContent("2");
    fireEvent.change(screen.getByLabelText("Période"), { target: { value: "90" } });
    expect(await screen.findByTestId("rapports-echec", {}, { timeout: 8000 })).toHaveTextContent("Impossible de charger ce rapport");
    expect(screen.queryByTestId("debit-crees")).not.toBeInTheDocument();
  }, 15000);

  it("timesheets : ratio, tableaux, et « Afficher » pose les filtres dans l'adresse", async () => {
    const { urls } = stub({
      "/reports/timesheets": {
        from: "2026-11-08", to: "2026-12-08", person_id: null, project_id: null,
        people: [{ id: 7, display_name: "Camille D." }],
        projects: [{ id: 4, name: "Jardin des Tilleuls" }],
        ratio,
        by_person: [{ id: 7, label: "Camille D.", hours: 4, within_package_hours: 3, beyond_package_hours: 0, volunteer_hours: 1 }],
        by_project: [{ id: 4, label: "Jardin des Tilleuls", hours: 4, within_package_hours: 3, beyond_package_hours: 0, volunteer_hours: 1 }],
      },
    });
    const router = renderPage("/reports/timesheets");
    await waitFocus("heading", { level: 1, name: "Feuilles de temps" });
    expect(screen.getByTestId("ratio-part")).toHaveTextContent("75 % facturé");
    expect(within(screen.getByTestId("timesheets-par-personne")).getByTestId("timesheets-ligne")).toHaveTextContent("Camille D.");
    expect(within(screen.getByTestId("timesheets-par-projet")).getByRole("rowheader", { name: "Jardin des Tilleuls" })).toBeInTheDocument();

    fireEvent.change(screen.getByLabelText("Du"), { target: { value: "2026-01-01" } });
    fireEvent.click(screen.getByRole("button", { name: "Afficher" }));
    await waitFor(() => expect(router.state.location.search).toBe("?from=2026-01-01&to=2026-12-08"));
    await waitFor(() => expect(urls.at(-1)).toBe("/api/v1/reports/timesheets?from=2026-01-01&to=2026-12-08"));
  });

  it("timesheets : un échec après « Afficher » garde le formulaire monté et le focus sur le bouton", async () => {
    const report = {
      from: "2026-11-08", to: "2026-12-08", person_id: null, project_id: null,
      people: [{ id: 7, display_name: "Camille D." }],
      projects: [{ id: 4, name: "Jardin des Tilleuls" }],
      ratio,
      by_person: [{ id: 7, label: "Camille D.", hours: 4, within_package_hours: 3, beyond_package_hours: 0, volunteer_hours: 1 }],
      by_project: [],
    };
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) return ok({ me: { id: 1, name: "L", first_name: "L", last_name: "M", email: "l@exemple.org", kind: "member", current_hub: { id: 1, name: "H" }, hubs: [], grants: [], apercu_rapports: true } });
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      return url.includes("from=2026-01-01") ? ok({ error: { code: "boom" } }, 500) : ok(report);
    }));
    renderPage("/reports/timesheets");
    await waitFocus("heading", { level: 1, name: "Feuilles de temps" });
    fireEvent.change(screen.getByLabelText("Du"), { target: { value: "2026-01-01" } });
    const show = screen.getByRole("button", { name: "Afficher" });
    show.focus();
    fireEvent.click(show);
    expect(await screen.findByTestId("rapports-echec", {}, { timeout: 8000 })).toHaveTextContent("Impossible de charger ce rapport");
    expect(screen.queryByTestId("timesheets-ratio")).not.toBeInTheDocument();
    expect(screen.getByRole("form", { name: "Filtres du rapport" })).toBeInTheDocument();
    expect(screen.getByLabelText("Du")).toHaveValue("2026-01-01");
    expect(screen.getByRole("button", { name: "Afficher" })).toBe(show);
    expect(show).toHaveFocus();
  }, 15000);

  it("débit : « Réessayer » reste monté et focalisé pendant la relance", async () => {
    const series = { days: 7, kind: "all", series: [{ date: "2026-12-01", added: 2, completed: 1 }] };
    let attempts90 = 0;
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) return ok({ me: { id: 1, name: "L", first_name: "L", last_name: "M", email: "l@exemple.org", kind: "member", current_hub: { id: 1, name: "H" }, hubs: [], grants: [], apercu_rapports: true } });
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (!url.includes("days=90")) return ok(series);
      attempts90 += 1;
      // Les essais automatiques échouent ; la relance manuelle ne répond jamais.
      return attempts90 <= 4 ? ok({ error: { code: "boom" } }, 500) : new Promise<Response>(() => {});
    }));
    renderPage("/reports/throughput?days=7");
    await waitFocus("heading", { level: 1, name: "Débit" });
    fireEvent.change(screen.getByLabelText("Période"), { target: { value: "90" } });
    expect(await screen.findByTestId("rapports-echec", {}, { timeout: 8000 })).toHaveTextContent("Impossible de charger ce rapport");
    const retry = screen.getByRole("button", { name: "Réessayer" });
    retry.focus();
    fireEvent.click(retry);
    await waitFor(() => expect(retry).toHaveTextContent("Nouvel essai…"));
    expect(retry).toBeInTheDocument();
    expect(retry).toHaveFocus();
    expect(screen.queryByTestId("debit-crees")).not.toBeInTheDocument();
  }, 20000);

  it("un échec de chargement se dit et se relance", async () => {
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify({ me: { id: 1, name: "L", first_name: "L", last_name: "M", email: "l@exemple.org", kind: "member", current_hub: { id: 1, name: "H" }, hubs: [], grants: [] } })));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      return Promise.resolve(new Response(JSON.stringify({ error: { code: "boom" } }), { status: 500 }));
    }));
    renderPage("/reports");
    expect(await screen.findByTestId("rapports-echec", {}, { timeout: 8000 })).toHaveTextContent("Impossible de charger la synthèse");
  }, 15000);
});
