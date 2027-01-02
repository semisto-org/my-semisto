import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { waitFocus } from "../../test/waitFor";
import { renderPage } from "../../test/hubSettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

function stub(answers: Record<string, unknown>, status = 200) {
  const urls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [], reports_preview: true } });
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const key = Object.keys(answers).find((k) => url.startsWith(`/api/v1${k}`));
      if (key) {
        urls.push(url);
        return ok(answers[key], status);
      }
      return ok({});
    }),
  );
  return { urls };
}

describe("Chiffres, par projet", () => {
  // L'exercice par défaut est celui d'« aujourd'hui » : on fige l'horloge (Date seule, les minuteries restent réelles
  // pour waitFor), sinon il change au Nouvel An.
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(new Date("2026-12-09T12:00:00Z"));
  });

  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.useRealTimers();
  });

  const finances = {
    year: 2026,
    years: [2026, 2025],
    total_revenues_cents: 100000,
    total_expenses_cents: 130000,
    balance_cents: -30000,
    unallocated_expenses_cents: 21000,
    by_pole: [{ label: "Design Lab", revenues_cents: 100000, expenses_cents: 30000, balance_cents: 70000 }],
    by_project: [{ label: "Verger nord", revenues_cents: 0, expenses_cents: 40000, balance_cents: -40000 }],
  };

  it("totaux, solde négatif, deux tableaux, renvoi Academy et note des dépenses sans pôle", async () => {
    const { urls } = stub({ "/reports/finance": finances });
    renderPage("/finances/projects?year=2026");
    await waitFocus("heading", { level: 1, name: "Chiffres: Par design ou activité" });
    expect(urls[0]).toBe("/api/v1/reports/finance?year=2026");
    expect(screen.getByTestId("finances-recettes").textContent).toMatch(/^1 000,00 €$/);
    expect(screen.getByTestId("finances-solde").textContent).toMatch(/^−30\d?\d?,00 €$/);
    expect(screen.getByTestId("finances-solde")).toHaveClass("text-ton-erreur");
    expect(within(screen.getByTestId("finances-par-pole")).getByRole("rowheader", { name: "Design Lab" })).toBeInTheDocument();
    expect(within(screen.getByTestId("finances-par-projet")).getByRole("rowheader", { name: "Verger nord" })).toBeInTheDocument();
    expect(screen.getByTestId("finances-sans-pole")).toHaveTextContent("210,00");
    expect(within(screen.getByTestId("finances-academy")).getByRole("link", { name: "Ouvrir le bilan Academy" })).toHaveAttribute("href", "/academy/reporting/finances");
    expect(screen.getByRole("combobox", { name: "Exercice" })).toHaveValue("2026");
  });

  it("après un échec au changement d'exercice, le sélecteur reste monté et le focus n'est pas sur BODY", async () => {
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) return ok({ me: { id: 1, name: "L", first_name: "L", last_name: "M", email: "l@exemple.org", kind: "member", current_hub: { id: 1, name: "H" }, hubs: [], grants: [], reports_preview: true } });
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      return url.includes("year=2025") ? ok({ error: { code: "boom" } }, 500) : ok(finances);
    }));
    const router = renderPage("/finances/projects?year=2026");
    await waitFocus("heading", { level: 1, name: "Chiffres: Par design ou activité" });
    const field = screen.getByRole("combobox", { name: "Exercice" });
    field.focus();
    fireEvent.change(field, { target: { value: "2025" } });
    fireEvent.keyDown(field, { key: "Enter" });
    await waitFor(() => expect(router.state.location.search).toBe("?year=2025"));
    expect(await screen.findByTestId("rapports-echec", {}, { timeout: 8000 })).toHaveTextContent("Impossible de charger ce rapport");
    expect(screen.getByRole("combobox", { name: "Exercice" })).toBeInTheDocument();
    expect(document.body).not.toBe(document.activeElement);
  }, 20000);

  it("l'état vide des tableaux, sans note quand tout est rattaché", async () => {
    stub({ "/reports/finance": { ...finances, by_pole: [], by_project: [], unallocated_expenses_cents: 0 } });
    renderPage("/finances/projects");
    await waitFocus("heading", { level: 1, name: "Chiffres: Par design ou activité" });
    expect(screen.getAllByText("Aucune écriture sur cet exercice.")).toHaveLength(2);
    expect(screen.queryByTestId("finances-sans-pole")).toBeNull();
  });
});
