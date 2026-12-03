import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { MyTimesheets, TimesheetEntry } from "../api/myTimesheets";
import { attendreFocus } from "../test/attentes";
import { renderPage } from "../test/hubSettings";
import { repondreSommaireVide } from "../test/sommaireVide";

const ligne = (id: number, worked_on: string, extra: Partial<TimesheetEntry> = {}): TimesheetEntry => ({
  id,
  worked_on,
  project: { id: 4, name: "Verger" },
  description: "Taille",
  hours: 2,
  nature: "billable",
  kilometers: 0,
  kilometers_locked: false,
  edit_url: `/timesheets/${id}/edit`,
  ...extra,
});

const annee: MyTimesheets = {
  from: "2026-01-01",
  to: "2026-11-18",
  preset: "year",
  ratio: { share: 75, total_hours: 8, within_package_hours: 5, beyond_package_hours: 1, volunteer_hours: 2, billable_hours: 6, value_cents: 25000, valued_hours: 5 },
  by_project: [
    { project_id: 4, name: "Verger", hours: 6, within_package_hours: 5, beyond_package_hours: 1, volunteer_hours: 0, reporting_url: "/projects/4/reporting" },
    { project_id: 5, name: "Potager", hours: 2, within_package_hours: 0, beyond_package_hours: 0, volunteer_hours: 2, reporting_url: null },
  ],
  entries: [
    ligne(11, "2026-11-10", { nature: "beyond_package", hours: 1, kilometers: 12, kilometers_locked: true }),
    ligne(10, "2026-11-03", { hours: 5 }),
    ligne(9, "2026-06-01", { nature: "volunteer", project: { id: 5, name: "Potager" }, description: null }),
  ],
  csv_url: "/my/timesheets.csv?from=2026-01-01&preset=year&to=2026-11-18",
};

function stub(reponse: (p: URLSearchParams) => MyTimesheets) {
  const appels: URLSearchParams[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.startsWith("/api/v1/my/timesheets/report")) {
        const p = new URLSearchParams(url.split("?")[1] ?? "");
        appels.push(p);
        return ok({ my_timesheets: reponse(p) });
      }
      return ok({});
    }),
  );
  return { appels };
}

describe("Mes heures", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la part facturée, le résumé par projet, le détail par mois avec son sous-total, l'export et la modification dans la v1", async () => {
    stub(() => annee);
    renderPage("/my/timesheets");
    await attendreFocus("heading", { level: 1, name: "Mes heures" });
    expect(screen.getByRole("link", { name: "Cette année" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("status")).toHaveTextContent("3 lignes du 1 janvier 2026 au 18 novembre 2026");
    const ratio = screen.getByRole("region", { name: "Facturé vs bénévole" });
    expect(within(ratio).getByTestId("ratio-part")).toHaveTextContent("75 % facturé");
    expect(within(ratio).getByTestId("ratio-valeur")).toHaveTextContent("250,00 €");

    const projets = screen.getAllByTestId("mes-heures-projet");
    expect(projets.map((p) => within(p).getByRole("heading").textContent)).toEqual(["Verger", "Potager"]);
    expect(within(projets[0]!).getByRole("link", { name: "Reporting du projet Verger" })).toHaveAttribute("href", "/projects/4/reporting");
    expect(within(projets[1]!).queryByRole("link")).toBeNull();

    const mois = screen.getAllByTestId("mes-heures-mois");
    expect(mois.map((m) => within(m).getByRole("heading").textContent)).toEqual(["novembre 2026 · 2 lignes", "juin 2026 · 1 ligne"]);
    expect(within(mois[0]!).getByTestId("mes-heures-sous-total")).toHaveTextContent("6 h facturables · 0 h bénévoles · 12 km");
    expect(within(mois[0]!).getByText("Facturable · hors forfait")).toBeInTheDocument();
    expect(within(mois[0]!).getByText(/déjà remboursés dans une note de frais/)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Modifier la ligne du 10 novembre 2026, Verger" })).toHaveAttribute("href", "/timesheets/11/edit");
    expect(screen.getByRole("link", { name: "Exporter en CSV" })).toHaveAttribute("href", annee.csv_url);
  });

  it("un preset et des dates libres changent la plage dans l'adresse ; une plage à l'envers est dite sur son champ, sans requête", async () => {
    const { appels } = stub((p) => (p.get("preset") === "month" ? { ...annee, from: "2026-11-01", preset: "month" } : p.get("from") ? { ...annee, from: p.get("from")!, to: p.get("to")!, preset: null } : annee));
    renderPage("/my/timesheets");
    fireEvent.click(await screen.findByRole("link", { name: "Ce mois-ci" }));
    await waitFor(() => expect(screen.getByRole("link", { name: "Ce mois-ci" })).toHaveAttribute("aria-current", "page"));
    const du = screen.getByLabelText("Du");
    await waitFor(() => expect(du).toHaveValue("2026-11-01"));

    const au = screen.getByLabelText("Au");
    fireEvent.change(du, { target: { value: "2026-11-10" } });
    fireEvent.change(au, { target: { value: "2026-11-02" } });
    const avant = appels.length;
    fireEvent.click(screen.getByRole("button", { name: "Afficher" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Le dernier jour ne peut pas précéder le premier.");
    await waitFor(() => expect(au).toHaveFocus());
    expect(au).toHaveAttribute("aria-invalid", "true");
    expect(au).toHaveAccessibleDescription("Le dernier jour ne peut pas précéder le premier.");
    expect(appels.length).toBe(avant);

    fireEvent.change(au, { target: { value: "2026-11-15" } });
    expect(au).not.toHaveAttribute("aria-invalid");
    fireEvent.click(screen.getByRole("button", { name: "Afficher" }));
    await waitFor(() => expect(Object.fromEntries(appels[appels.length - 1] ?? [])).toEqual({ from: "2026-11-10", to: "2026-11-15" }));
    await waitFor(() => expect(screen.getByRole("link", { name: "Ce mois-ci" })).not.toHaveAttribute("aria-current"));
  });

  it("une période vide : ni « 0 % », ni export, et le détail le dit", async () => {
    stub(() => ({ ...annee, ratio: { ...annee.ratio, share: null, total_hours: 0, value_cents: null, valued_hours: null }, by_project: [], entries: [] }));
    renderPage("/my/timesheets");
    expect(await screen.findByTestId("mes-heures-vide")).toHaveTextContent("Aucun temps enregistré sur cette période.");
    expect(screen.getByTestId("ratio-vide")).toHaveTextContent("Aucune heure sur cette période.");
    expect(screen.queryByRole("link", { name: "Exporter en CSV" })).toBeNull();
    expect(screen.queryByText(/%/)).toBeNull();
  });
});
