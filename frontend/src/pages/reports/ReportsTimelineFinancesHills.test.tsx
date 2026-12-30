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
      if (url.endsWith("/me")) return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [], apercu_rapports: true } });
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

const timeline = (bars: unknown[]) => ({ weeks: 8, on: "2026-12-09", from: "2026-11-09", to: "2027-01-10", today_percent: 40, bars });
const bar = {
  project: { id: 4, name: "Verger nord" },
  starts_on: "2026-12-10",
  ends_on: "2026-12-20",
  offset_percent: 45,
  width_percent: 20,
  milestones: [
    { date: "2026-12-10", title: "Tailler les pommiers", kind: "todo", percent: 45 },
    { date: "2026-12-20", title: "Journée plantation", kind: "event", percent: 63 },
  ],
};

describe("Frise, Finances et Collines du hub", () => {
  // Le centre de la frise est « aujourd'hui » : on fige l'horloge (Date seule, les minuteries restent réelles
  // pour waitFor), sinon les dates attendues glissent d'un jour chaque nuit.
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(new Date("2026-12-09T12:00:00Z"));
  });

  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.useRealTimers();
  });

  it("frise : une ligne par projet, jalons en texte, repère d'aujourd'hui, fenêtre", async () => {
    const { urls } = stub({ "/reports/lineup": timeline([bar]) });
    renderPage("/reports/timeline");
    await waitFocus("heading", { level: 1, name: "Frise" });
    expect(urls[0]).toBe("/api/v1/reports/lineup?weeks=8");
    const row = screen.getByTestId("frise-ligne");
    expect(within(row).getByRole("link", { name: "Verger nord" })).toHaveAttribute("href", "/projects/4");
    expect(within(row).getByText("2 jalons")).toBeInTheDocument();
    expect(within(row).getAllByTestId("frise-jalon")).toHaveLength(2);
    expect(within(row).getByTestId("frise-aujourdhui-repere")).toHaveStyle({ left: "40%" });
    expect(within(row).getAllByTestId("frise-jalon-texte")[0]).toHaveTextContent("Tailler les pommiers");
    expect(within(row).getAllByTestId("frise-jalon-texte")[1]).toHaveTextContent("Événement");
    expect(screen.getByTestId("frise-fenetre")).toHaveTextContent("Du 9 novembre 2026 au 10 janvier 2027");
    const nav = screen.getByTestId("rapports-nav");
    expect(within(nav).getByRole("link", { name: "Frise" })).toHaveAttribute("aria-current", "page");
  });

  it("frise : ← et → déplacent la fenêtre de quatre semaines, « Aujourd'hui » revient", async () => {
    const { urls } = stub({ "/reports/lineup": timeline([bar]) });
    const router = renderPage("/reports/timeline?weeks=12");
    await waitFocus("heading", { level: 1, name: "Frise" });
    expect(urls[0]).toBe("/api/v1/reports/lineup?weeks=12");
    fireEvent.click(screen.getByTestId("frise-suivant"));
    await waitFor(() => expect(router.state.location.search).toBe("?weeks=12&on=2027-01-06"));
    await waitFor(() => expect(urls.at(-1)).toBe("/api/v1/reports/lineup?weeks=12&on=2027-01-06"));
    fireEvent.click(screen.getByTestId("frise-precedent"));
    await waitFor(() => expect(router.state.location.search).toBe("?weeks=12&on=2026-12-09")); // le centre se lit dans l'adresse (2027-01-06 moins 28 jours)
    fireEvent.click(screen.getByTestId("frise-aujourdhui"));
    await waitFor(() => expect(router.state.location.search).toBe("?weeks=12"));
  });

  it("frise : après un échec, le focus reste sur → et ← / → restent utilisables", async () => {
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) return ok({ me: { id: 1, name: "L", first_name: "L", last_name: "M", email: "l@exemple.org", kind: "member", current_hub: { id: 1, name: "H" }, hubs: [], grants: [], apercu_rapports: true } });
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      return url.includes("on=2027-01-06") ? ok({ error: { code: "boom" } }, 500) : ok(timeline([bar]));
    }));
    const router = renderPage("/reports/timeline?on=2026-12-09");
    await waitFocus("heading", { level: 1, name: "Frise" });
    const next = screen.getByTestId("frise-suivant");
    next.focus();
    fireEvent.click(next);
    expect(await screen.findByTestId("rapports-echec", {}, { timeout: 8000 })).toHaveTextContent("Impossible de charger ce rapport");
    expect(screen.getByTestId("frise-suivant")).toBe(next);
    expect(next).toBeEnabled();
    expect(next).toHaveFocus();
    expect(screen.getByTestId("frise-precedent")).toBeEnabled();
    fireEvent.click(screen.getByTestId("frise-precedent"));
    await waitFor(() => expect(router.state.location.search).toBe("?on=2026-12-09"));
    fireEvent.click(next);
    await waitFor(() => expect(router.state.location.search).toBe("?on=2027-01-06"));
  }, 20000);

  it("frise : l'état vide dit pourquoi", async () => {
    stub({ "/reports/lineup": timeline([]) });
    renderPage("/reports/timeline");
    expect(await screen.findByTestId("rapport-vide")).toHaveTextContent("Aucun projet n'a d'échéance ni d'événement sur cette fenêtre.");
  });

  it("frise : un échec se dit", async () => {
    stub({ "/reports/lineup": { error: { code: "boom" } } }, 500);
    renderPage("/reports/timeline");
    expect(await screen.findByTestId("rapports-echec", {}, { timeout: 8000 })).toHaveTextContent("Impossible de charger ce rapport");
  }, 15000);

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

  it("finances : totaux, solde négatif, deux tableaux, renvoi Academy et note des dépenses sans pôle", async () => {
    const { urls } = stub({ "/reports/finance": finances });
    renderPage("/reports/finances?year=2026");
    await waitFocus("heading", { level: 1, name: "Finances" });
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

  it("finances : après un échec au changement d'exercice, le sélecteur reste monté et le focus n'est pas sur BODY", async () => {
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) return ok({ me: { id: 1, name: "L", first_name: "L", last_name: "M", email: "l@exemple.org", kind: "member", current_hub: { id: 1, name: "H" }, hubs: [], grants: [], apercu_rapports: true } });
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      return url.includes("year=2025") ? ok({ error: { code: "boom" } }, 500) : ok(finances);
    }));
    const router = renderPage("/reports/finances?year=2026");
    await waitFocus("heading", { level: 1, name: "Finances" });
    const field = screen.getByRole("combobox", { name: "Exercice" });
    field.focus();
    fireEvent.change(field, { target: { value: "2025" } });
    fireEvent.keyDown(field, { key: "Enter" });
    await waitFor(() => expect(router.state.location.search).toBe("?year=2025"));
    expect(await screen.findByTestId("rapports-echec", {}, { timeout: 8000 })).toHaveTextContent("Impossible de charger ce rapport");
    expect(screen.getByRole("combobox", { name: "Exercice" })).toBeInTheDocument();
    expect(document.body).not.toBe(document.activeElement);
  }, 20000);

  it("finances : l'état vide des tableaux, sans note quand tout est rattaché", async () => {
    stub({ "/reports/finance": { ...finances, by_pole: [], by_project: [], unallocated_expenses_cents: 0 } });
    renderPage("/reports/finances");
    await waitFocus("heading", { level: 1, name: "Finances" });
    expect(screen.getAllByText("Aucune écriture sur cet exercice.")).toHaveLength(2);
    expect(screen.queryByTestId("finances-sans-pole")).toBeNull();
  });

  it("collines : une carte par projet vers ses tâches, avec ses listes", async () => {
    stub({
      "/reports/hilltop": {
        window_days: 90,
        cards: [{ project: { id: 4, name: "Verger nord" }, todoset_id: 9, updated_at: new Date(Date.now() - 3 * 86400000).toISOString(), lists: [{ id: 1, title: "Conception", position: 40, color: "#15803d" }] }],
      },
    });
    renderPage("/reports/hill-charts");
    await waitFocus("heading", { level: 1, name: "Collines" });
    const card = screen.getByTestId("collines-carte");
    expect(card).toHaveAttribute("href", "/projects/4/tasks");
    expect(within(card).getByText("Verger nord")).toBeInTheDocument();
    expect(within(card).getByTestId("collines-listes")).toHaveTextContent("Conception");
    expect(within(card).getByTestId("hill-dot")).toHaveAttribute("data-position", "40");
    expect(card).toHaveTextContent("Mis à jour il y a 3 jours");
  });

  it("collines : l'état vide dit la fenêtre", async () => {
    stub({ "/reports/hilltop": { window_days: 90, cards: [] } });
    renderPage("/reports/hill-charts");
    expect(await screen.findByTestId("collines-vide")).toHaveTextContent("Aucune liste suivie sur une colline ces 90 derniers jours.");
  });
});
