import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Contribution, PageFinances } from "../../api/academyFinances";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants: [],
  },
};

const tab = (key: string, label: string, url: string) => ({ key: key, label: label, url, account: null, balance_cents: null });

const POLE: Contribution = {
  kind: "pole", status: "open", closed_on: null, closed_by: null, net_cents: 70000, drift_cents: 0, can_close: true, can_reopen: false,
  figures: { net_cents: 70000, common_pot_cents: 35000, pole_pot_cents: 35000 },
  pole: { label: "Academy", rate_percent: 50, pole_rate_percent: 50, common_pot_cents: 35000, pole_pot_cents: 35000 },
};

const PAGE: PageFinances = {
  id: 4,
  header: {
    session: {
      project_id: 11, name: "Concevoir sa forêt comestible", track: { key: "open", label: "Inscriptions ouvertes" }, type: null,
      from: "2027-01-09", until: "2027-01-10", location: "Les 4 Sources", facilitators: [], canceled: false, day_of: null,
    },
    tabs: [tab("inscrits", "Inscrit·es", "/app/academy/sessions/4"), tab("finances", "Bilan", "/app/academy/sessions/4/finances")],
    settings: "/app/academy/sessions/4/settings",
  },
  anything: true,
  summary: {
    collected_cents: 96800, collected_excl_vat_cents: 80000, pending_cents: 0, other_revenue_cents: 12100, other_revenue_excl_vat_cents: 10000, vat_rate: 21, expenses_cents: 20000, net_cents: 70000,
    expected_cents: 120000, outstanding_cents: 40000, discounts_cents: 0,
  },
  contribution: POLE,
  registrations: [
    { id: 201, name: "Bruno EXEMPLE", url: "/app/academy/sessions/4/registrations/201", status: "confirmed", status_label: "Confirmé·e", category: "Plein tarif", packs: [], expected_cents: 60000, paid_cents: 20000, last_paid_on: "2026-11-01", outstanding_cents: 40000 },
    { id: 202, name: "Ada EXEMPLE", url: "/app/academy/sessions/4/registrations/202", status: "registered", status_label: "Inscrit·e", category: "Plein tarif", packs: ["Pack hiver"], expected_cents: 60000, paid_cents: 60000, last_paid_on: "2026-11-01", outstanding_cents: 0 },
  ],
  revenues: [{ id: 301, name: "Subside régional", date: "2026-11-02", amount_cents: 10000 }],
  expenses: [{ id: 401, name: "Location de la salle", date: "2026-11-15", category: "Logistique", amount_cents: 20000, total_excl_vat_cents: 60000 }],
  record_expense_url: "/app/administration/expenses?record=new",
};

type Writing = { url: string; methode: string; body: unknown };
type Answer = [unknown, number];

// Le serveur du test garde l'état : une clôture réussie se relit fermée.
function stub(page: PageFinances = PAGE, answers: { close?: Answer; reopen?: Answer } = {}) {
  const writings: Writing[] = [];
  let state = structuredClone(page);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const path = url.replace(/^\/api\/v1/, "");
      if (init?.method && init.method !== "GET") {
        writings.push({ url: path, methode: init.method, body: init.body ? JSON.parse(String(init.body)) : null });
        const [r, s] = (init.method === "POST" ? answers.close : answers.reopen) ?? [{}, init.method === "POST" ? 201 : 200];
        if (s < 300 && state.contribution) {
          state = {
            ...state,
            contribution:
              init.method === "POST"
                ? { ...state.contribution, status: "closed", closed_on: "2026-12-03", closed_by: "Léa Martin", can_close: false, can_reopen: true, figures: null }
                : { ...state.contribution, status: "open", closed_on: null, closed_by: null, can_close: true, can_reopen: false, figures: POLE.figures },
          };
        }
        return ok(r, s);
      }
      if (path === "/my/academy/sessions/4/finances") return ok({ academy_session_finances: state });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { writings };
}

function renderPage(entry = "/academy/sessions/4/finances") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Academy, le Bilan d'une session", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("reads like v1: four figures, expected and outstanding, the contribution, then each table", async () => {
    stub();
    renderPage();
    const summary = await screen.findByTestId("bilan-resume");
    expect(summary).toHaveTextContent(/Encaissé\s*800\s€\s*968\s€ TVA comprise/);
    expect(summary).toHaveTextContent(/Autres recettes\s*100\s€/);
    expect(summary).toHaveTextContent(/Dépenses\s*200\s€/);
    expect(summary).toHaveTextContent(/Solde net\s*700\s€/);
    expect(screen.getByTestId("bilan-attendu")).toHaveTextContent(/Reste à encaisser\s*400\s€/);
    const contribution = screen.getByTestId("bilan-contribution");
    expect(contribution).toHaveTextContent("Estimation : le bilan est encore ouvert");
    expect(contribution).toHaveTextContent(/Pot commun \(50 %\)\s*350\s€/);
    expect(screen.getByRole("link", { name: "Argent" })).toHaveAttribute("aria-current", "page");

    const rows = screen.getAllByTestId("bilan-inscription");
    expect(rows.map((l) => within(l).getByRole("link").textContent)).toEqual(["Bruno EXEMPLE", "Ada EXEMPLE"]);
    expect(within(rows[0]!).getByRole("link")).toHaveAttribute("href", "/academy/sessions/4/registrations/201");
    expect(rows[1]).toHaveTextContent("Inscrit·e");
    expect(rows[1]).toHaveTextContent("Pack hiver");
    expect(screen.getByTestId("bilan-recette")).toHaveTextContent("Subside régional");
    expect(screen.getByTestId("bilan-depense")).toHaveTextContent(/part de 600\s€/);
    expect(screen.getByRole("link", { name: "Saisir une dépense" })).toHaveAttribute("href", "/administration/expenses?record=new");
  });

  it("closes after an inline confirmation, sending the figures read; the title takes the focus", async () => {
    const { writings } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Clôturer le bilan" }));
    const confirmation = screen.getByTestId("confirmer-cloture");
    expect(confirmation).toHaveTextContent(/350\s€.*au pot commun/);
    fireEvent.click(within(confirmation).getByRole("button", { name: "Clôturer le bilan" }));

    await waitFor(() => expect(screen.getByTestId("bilan-annonce")).toHaveTextContent("Bilan clôturé"));
    await waitFor(() => expect(screen.getByTestId("bilan-etat")).toHaveTextContent("Bilan clôturé le 3 décembre 2026 par Léa Martin"));
    await waitFocus("heading", { name: "Contribution au pot commun" });
    expect(writings).toEqual([{ url: "/participant_lists/4/finance_closing", methode: "POST", body: { figures: POLE.figures } }]);
    expect(screen.getByRole("button", { name: "Rouvrir le bilan" })).toBeInTheDocument();
  });

  it("figures that moved are refused in an alert that takes the focus; nothing is frozen", async () => {
    stub(PAGE, { close: [{ error: { code: "figures_changed", figures: { net_cents: 65000 } } }, 409] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Clôturer le bilan" }));
    fireEvent.click(within(screen.getByTestId("confirmer-cloture")).getByRole("button", { name: "Clôturer le bilan" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Le bilan a bougé depuis l'ouverture de la page");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(screen.getByTestId("bilan-contribution")).toHaveAttribute("data-status", "open");
  });

  it("a closed balance that moved says by how much, and an admin reopens it", async () => {
    const closed: PageFinances = {
      ...PAGE,
      contribution: { ...POLE, status: "closed", closed_on: "2026-11-20", closed_by: "Léa Martin", drift_cents: -5000, can_close: false, can_reopen: true, figures: null },
    };
    const { writings } = stub(closed);
    renderPage();
    expect(await screen.findByTestId("bilan-ecart")).toHaveTextContent(/baissé de 50\s€/);
    fireEvent.click(screen.getByRole("button", { name: "Rouvrir le bilan" }));
    const confirmation = screen.getByTestId("confirmer-reouverture");
    fireEvent.click(within(confirmation).getByRole("button", { name: "Rouvrir le bilan" }));
    await waitFor(() => expect(screen.getByTestId("bilan-annonce")).toHaveTextContent("Bilan rouvert"));
    await waitFor(() => expect(screen.getByTestId("bilan-contribution")).toHaveAttribute("data-status", "open"));
    expect(writings.map((e) => e.methode)).toEqual(["DELETE"]);
  });

  it("a member without the right reads the figures, with no gesture and no Administratif link", async () => {
    stub({ ...PAGE, contribution: { ...POLE, can_close: false }, record_expense_url: null });
    renderPage();
    await screen.findByTestId("bilan-contribution");
    expect(screen.queryByRole("button", { name: "Clôturer le bilan" })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Saisir une dépense" })).not.toBeInTheDocument();
    expect(screen.getByText(/La clôture revient à un admin du hub/)).toBeInTheDocument();
  });

  it("the Semisto Experience statement shows its split", async () => {
    stub({
      ...PAGE,
      contribution: {
        kind: "experience", status: "open", closed_on: null, closed_by: null, net_cents: 70000, drift_cents: 0, can_close: true, can_reopen: false,
        figures: { net_cents: 70000, trainer_cents: 42000, pole_cents: 14000, project_cents: 14000 },
        experience: {
          rule: { effective_from: "2026-10-01", trainer_percent: 60, pole_percent: 20, project_percent: 20 }, pot_name: "Verger partagé",
          revenue_cents: 80000, reimbursed_cents: 10000, net_cents: 70000, trainer_cents: 42000, pole_cents: 14000, project_cents: 14000,
          invoice_cents: 52000, cancelled: false, uncovered_cents: 0,
        },
      },
    });
    renderPage();
    const countdown = await screen.findByTestId("bilan-decompte");
    expect(countdown).toHaveTextContent(/Pot « Verger partagé » \(20 %\)\s*140\s€/);
    expect(countdown).toHaveTextContent(/À facturer par le ou la formateur·rice \(part et frais\)\s*520\s€/);
    fireEvent.click(screen.getByRole("button", { name: "Clôturer le bilan" }));
    expect(screen.getByTestId("confirmer-cloture")).toHaveTextContent(/420\s€.*formateur·rice/);
  });

  it("nothing moved yet: an empty state, still with the Administratif link", async () => {
    stub({ ...PAGE, anything: false, registrations: [], revenues: [], expenses: [] });
    renderPage();
    expect(await screen.findByTestId("bilan-vide")).toHaveTextContent("Aucun mouvement pour cette formation");
    expect(screen.getByRole("link", { name: "Saisir une dépense" })).toBeInTheDocument();
  });

  it("cancelling the confirmation gives the focus back to the button that opened it", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Clôturer le bilan" }));
    fireEvent.click(within(screen.getByTestId("confirmer-cloture")).getByRole("button", { name: "Annuler" }));
    await waitFocus("button", { name: "Clôturer le bilan" });
  });

  it("an empty balance that was closed, once reopened, keeps its section and the focus", async () => {
    stub({
      ...PAGE, anything: false, registrations: [], revenues: [], expenses: [],
      contribution: { ...POLE, net_cents: 0, status: "closed", closed_on: "2026-11-20", closed_by: "Léa Martin", can_close: false, can_reopen: true, figures: null },
    });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Rouvrir le bilan" }));
    fireEvent.click(within(screen.getByTestId("confirmer-reouverture")).getByRole("button", { name: "Rouvrir le bilan" }));
    await waitFor(() => expect(screen.getByTestId("bilan-contribution")).toHaveAttribute("data-status", "open"));
    await waitFocus("heading", { name: "Contribution au pot commun" });
    expect(document.activeElement).not.toBe(document.body);
  });

  it("an unknown session says so", async () => {
    stub();
    renderPage("/academy/sessions/99/finances");
    expect(await screen.findByText("Cette session est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });
});
