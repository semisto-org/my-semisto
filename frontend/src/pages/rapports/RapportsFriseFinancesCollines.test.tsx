import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { attendreFocus } from "../../test/attentes";
import { renderPage } from "../../test/hubSettings";
import { repondreSommaireVide } from "../../test/sommaireVide";

function stub(reponses: Record<string, unknown>, statut = 200) {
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
        return ok(reponses[cle], statut);
      }
      return ok({});
    }),
  );
  return { urls };
}

const frise = (bars: unknown[]) => ({ weeks: 8, on: "2026-12-09", from: "2026-11-09", to: "2027-01-10", today_percent: 40, bars });
const barre = {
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
    const { urls } = stub({ "/reports/lineup": frise([barre]) });
    renderPage("/rapports/frise");
    await attendreFocus("heading", { level: 1, name: "Frise" });
    expect(urls[0]).toBe("/api/v1/reports/lineup?weeks=8");
    const ligne = screen.getByTestId("frise-ligne");
    expect(within(ligne).getByRole("link", { name: "Verger nord" })).toHaveAttribute("href", "/projets/4");
    expect(within(ligne).getByText("2 jalons")).toBeInTheDocument();
    expect(within(ligne).getAllByTestId("frise-jalon")).toHaveLength(2);
    expect(within(ligne).getByTestId("frise-aujourdhui-repere")).toHaveStyle({ left: "40%" });
    expect(within(ligne).getAllByTestId("frise-jalon-texte")[0]).toHaveTextContent("Tailler les pommiers");
    expect(within(ligne).getAllByTestId("frise-jalon-texte")[1]).toHaveTextContent("Événement");
    expect(screen.getByTestId("frise-fenetre")).toHaveTextContent("Du 9 novembre 2026 au 10 janvier 2027");
    const nav = screen.getByTestId("rapports-nav");
    expect(within(nav).getByRole("link", { name: "Frise" })).toHaveAttribute("aria-current", "page");
  });

  it("frise : ← et → déplacent la fenêtre de quatre semaines, « Aujourd'hui » revient", async () => {
    const { urls } = stub({ "/reports/lineup": frise([barre]) });
    const router = renderPage("/rapports/frise?weeks=12");
    await attendreFocus("heading", { level: 1, name: "Frise" });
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
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      return url.includes("on=2027-01-06") ? ok({ error: { code: "boom" } }, 500) : ok(frise([barre]));
    }));
    const router = renderPage("/rapports/frise?on=2026-12-09");
    await attendreFocus("heading", { level: 1, name: "Frise" });
    const suivant = screen.getByTestId("frise-suivant");
    suivant.focus();
    fireEvent.click(suivant);
    expect(await screen.findByTestId("rapports-echec", {}, { timeout: 8000 })).toHaveTextContent("Impossible de charger ce rapport");
    expect(screen.getByTestId("frise-suivant")).toBe(suivant);
    expect(suivant).toBeEnabled();
    expect(suivant).toHaveFocus();
    expect(screen.getByTestId("frise-precedent")).toBeEnabled();
    fireEvent.click(screen.getByTestId("frise-precedent"));
    await waitFor(() => expect(router.state.location.search).toBe("?on=2026-12-09"));
    fireEvent.click(suivant);
    await waitFor(() => expect(router.state.location.search).toBe("?on=2027-01-06"));
  }, 20000);

  it("frise : l'état vide dit pourquoi", async () => {
    stub({ "/reports/lineup": frise([]) });
    renderPage("/rapports/frise");
    expect(await screen.findByTestId("rapport-vide")).toHaveTextContent("Aucun projet n'a d'échéance ni d'événement sur cette fenêtre.");
  });

  it("frise : un échec se dit", async () => {
    stub({ "/reports/lineup": { error: { code: "boom" } } }, 500);
    renderPage("/rapports/frise");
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
    renderPage("/rapports/finances?year=2026");
    await attendreFocus("heading", { level: 1, name: "Finances" });
    expect(urls[0]).toBe("/api/v1/reports/finance?year=2026");
    expect(screen.getByTestId("finances-recettes").textContent).toMatch(/^1 000,00 €$/);
    expect(screen.getByTestId("finances-solde").textContent).toMatch(/^−30\d?\d?,00 €$/);
    expect(screen.getByTestId("finances-solde")).toHaveClass("text-danger-700");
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
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      return url.includes("year=2025") ? ok({ error: { code: "boom" } }, 500) : ok(finances);
    }));
    const router = renderPage("/rapports/finances?year=2026");
    await attendreFocus("heading", { level: 1, name: "Finances" });
    const champ = screen.getByRole("combobox", { name: "Exercice" });
    champ.focus();
    fireEvent.change(champ, { target: { value: "2025" } });
    fireEvent.keyDown(champ, { key: "Enter" });
    await waitFor(() => expect(router.state.location.search).toBe("?year=2025"));
    expect(await screen.findByTestId("rapports-echec", {}, { timeout: 8000 })).toHaveTextContent("Impossible de charger ce rapport");
    expect(screen.getByRole("combobox", { name: "Exercice" })).toBeInTheDocument();
    expect(document.body).not.toBe(document.activeElement);
  }, 20000);

  it("finances : l'état vide des tableaux, sans note quand tout est rattaché", async () => {
    stub({ "/reports/finance": { ...finances, by_pole: [], by_project: [], unallocated_expenses_cents: 0 } });
    renderPage("/rapports/finances");
    await attendreFocus("heading", { level: 1, name: "Finances" });
    expect(screen.getAllByText("Aucune écriture sur cet exercice.")).toHaveLength(2);
    expect(screen.queryByTestId("finances-sans-pole")).toBeNull();
  });

  it("collines : une carte par projet vers son Hill Chart, avec ses listes", async () => {
    stub({
      "/reports/hilltop": {
        window_days: 90,
        cards: [{ project: { id: 4, name: "Verger nord" }, todoset_id: 9, updated_at: new Date(Date.now() - 3 * 86400000).toISOString(), lists: [{ id: 1, title: "Conception", position: 40, color: "#15803d" }] }],
      },
    });
    renderPage("/rapports/collines");
    await attendreFocus("heading", { level: 1, name: "Collines" });
    const carte = screen.getByTestId("collines-carte");
    expect(carte).toHaveAttribute("href", "/projets/4/taches/hill-chart");
    expect(within(carte).getByText("Verger nord")).toBeInTheDocument();
    expect(within(carte).getByTestId("collines-listes")).toHaveTextContent("Conception");
    expect(within(carte).getByTestId("hill-dot")).toHaveAttribute("data-position", "40");
    expect(carte).toHaveTextContent("Mis à jour il y a 3 jours");
  });

  it("collines : l'état vide dit la fenêtre", async () => {
    stub({ "/reports/hilltop": { window_days: 90, cards: [] } });
    renderPage("/rapports/collines");
    expect(await screen.findByTestId("collines-vide")).toHaveTextContent("Aucune liste suivie sur une colline ces 90 derniers jours.");
  });
});
