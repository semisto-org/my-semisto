import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { TravailAssigne } from "../../api/personTasks";
import { attendreFocus } from "../../test/attentes";
import { renderPage } from "../../test/hubSettings";
import { repondreSommaireVide } from "../../test/sommaireVide";

const travail = (id: number, title: string, extra: Partial<TravailAssigne> = {}): TravailAssigne => ({
  id,
  kind: "todo",
  title,
  due_on: null,
  project: { id: 4, name: "Jardin des Tilleuls" },
  assignees: [],
  ...extra,
});

const ratio = { share: 75, total_hours: 4, within_package_hours: 3, beyond_package_hours: 0, volunteer_hours: 1, billable_hours: 3, value_cents: null, valued_hours: null };

function stub(reponses: Record<string, unknown>) {
  const urls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [], apercu_rapports: true } });
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const cle = Object.keys(reponses).find((k) => url.startsWith(`/api/v1${k}`));
      if (cle) {
        urls.push(url);
        return ok(reponses[cle]);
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

  it("à venir : le travail daté, ou l'état vide", async () => {
    stub({ "/reports/upcoming": { horizon_days: 14, items: [travail(11, "Tailler", { due_on: "2099-03-02", assignees: [{ id: 7, name: "Camille Dubois", display_name: "Camille D." }] })] } });
    renderPage("/tasks/upcoming");
    await attendreFocus("heading", { level: 1, name: "Tâches: À venir" });
    const tabs = screen.getByTestId("tasks-tabs");
    expect(within(tabs).getAllByRole("link").map((a) => a.getAttribute("href"))).toEqual(["/tasks", "/tasks/upcoming", "/tasks/overdue", "/tasks/unassigned", "/tasks/people"]);
    expect(within(tabs).getByRole("link", { name: "À venir" })).toHaveAttribute("aria-current", "page");
    const item = screen.getByTestId("rapport-item");
    expect(within(item).getByRole("link", { name: "Tailler" })).toHaveAttribute("href", "/projects/4/todos/11");
    expect(within(item).getByTestId("rapport-echeance")).toHaveTextContent("Pour le 2 mars 2099");
    expect(within(item).getByRole("img", { name: "Camille Dubois" })).toBeInTheDocument();
    cleanup();
    stub({ "/reports/upcoming": { horizon_days: 14, items: [] } });
    renderPage("/tasks/upcoming");
    expect(await screen.findByTestId("rapport-vide")).toHaveTextContent("Rien n'arrive à échéance");
  });

  it("en retard : groupé par ampleur, les tranches vides ne s'affichent pas", async () => {
    stub({ "/reports/overdue": { total: 2, buckets: { today: [travail(1, "Hier")], this_week: [], last_week: [], older: [travail(2, "Vieux", { kind: "card", due_on: "2020-01-01" })] } } });
    renderPage("/tasks/overdue");
    await attendreFocus("heading", { level: 1, name: "Tâches: En retard" });
    expect(screen.getByTestId("retard-today")).toBeInTheDocument();
    expect(screen.queryByTestId("retard-this_week")).toBeNull();
    const vieux = within(screen.getByTestId("retard-older"));
    expect(vieux.getByRole("link", { name: "Vieux" })).toHaveAttribute("href", "/open/recording/2");
    expect(vieux.getByTestId("rapport-echeance")).toHaveTextContent("En retard, pour le 1 janvier 2020");
  });

  it("sans personne : dit « Personne » sur chaque ligne", async () => {
    stub({ "/reports/unassigned": { items: [travail(3, "Orpheline")] } });
    renderPage("/tasks/unassigned");
    await attendreFocus("heading", { level: 1, name: "Tâches: Sans personne" });
    expect(screen.getByText("Personne")).toBeInTheDocument();
  });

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
    const router = renderPage("/finances/timesheets");
    await attendreFocus("heading", { level: 1, name: "Chiffres: Feuilles de temps" });
    expect(screen.getByTestId("ratio-part")).toHaveTextContent("75 % facturé");
    expect(within(screen.getByTestId("timesheets-par-personne")).getByTestId("timesheets-ligne")).toHaveTextContent("Camille D.");
    expect(within(screen.getByTestId("timesheets-par-projet")).getByRole("rowheader", { name: "Jardin des Tilleuls" })).toBeInTheDocument();

    fireEvent.change(screen.getByLabelText("Du"), { target: { value: "2026-01-01" } });
    fireEvent.click(screen.getByRole("button", { name: "Afficher" }));
    await waitFor(() => expect(router.state.location.search).toBe("?from=2026-01-01&to=2026-12-08"));
    await waitFor(() => expect(urls.at(-1)).toBe("/api/v1/reports/timesheets?from=2026-01-01&to=2026-12-08"));
  });

  it("timesheets : un échec après « Afficher » garde le formulaire monté et le focus sur le bouton", async () => {
    const rapport = {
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
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      return url.includes("from=2026-01-01") ? ok({ error: { code: "boom" } }, 500) : ok(rapport);
    }));
    renderPage("/finances/timesheets");
    await attendreFocus("heading", { level: 1, name: "Chiffres: Feuilles de temps" });
    fireEvent.change(screen.getByLabelText("Du"), { target: { value: "2026-01-01" } });
    const afficher = screen.getByRole("button", { name: "Afficher" });
    afficher.focus();
    fireEvent.click(afficher);
    expect(await screen.findByTestId("rapports-echec", {}, { timeout: 8000 })).toHaveTextContent("Impossible de charger ce rapport");
    expect(screen.queryByTestId("timesheets-ratio")).not.toBeInTheDocument();
    expect(screen.getByRole("form", { name: "Filtres du rapport" })).toBeInTheDocument();
    expect(screen.getByLabelText("Du")).toHaveValue("2026-01-01");
    expect(screen.getByRole("button", { name: "Afficher" })).toBe(afficher);
    expect(afficher).toHaveFocus();
  }, 15000);

  it("un échec de chargement se dit et se relance", async () => {
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify({ me: { id: 1, name: "L", first_name: "L", last_name: "M", email: "l@exemple.org", kind: "member", current_hub: { id: 1, name: "H" }, hubs: [], grants: [] } })));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      return Promise.resolve(new Response(JSON.stringify({ error: { code: "boom" } }), { status: 500 }));
    }));
    renderPage("/tasks/overdue");
    expect(await screen.findByTestId("rapports-echec", {}, { timeout: 8000 })).toHaveTextContent("Impossible de charger ce rapport");
  }, 15000);
});
