import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Contribution, PageFinances } from "../../api/academyFinances";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { attendreFocus } from "../../test/attentes";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants: [],
  },
};

const onglet = (cle: string, libelle: string, url: string) => ({ cle, libelle, url, compte: null, solde_cents: null });

const POLE: Contribution = {
  kind: "pole", status: "open", closed_on: null, closed_by: null, net_cents: 70000, drift_cents: 0, can_close: true, can_reopen: false,
  figures: { net_cents: 70000, common_pot_cents: 35000, pole_pot_cents: 35000 },
  pole: { label: "Academy", rate_percent: 50, pole_rate_percent: 50, common_pot_cents: 35000, pole_pot_cents: 35000 },
};

const PAGE: PageFinances = {
  id: 4,
  entete: {
    session: {
      projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "open", libelle: "Inscriptions ouvertes" }, type: null,
      du: "2027-01-09", au: "2027-01-10", lieu: "Les 4 Sources", animateurs: [], annulee: false, jour_j: null,
    },
    onglets: [onglet("inscrits", "Inscrit·es", "/app/academy/sessions/4"), onglet("finances", "Bilan", "/app/academy/sessions/4/finances")],
    reglages: "/app/academy/sessions/4/settings",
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
  record_expense_url: "/app/administration/expenses?piece=nouvelle",
};

type Ecriture = { url: string; methode: string; corps: unknown };
type Reponse = [unknown, number];

// Le serveur du test garde l'état : une clôture réussie se relit fermée.
function stub(page: PageFinances = PAGE, reponses: { close?: Reponse; reopen?: Reponse } = {}) {
  const ecritures: Ecriture[] = [];
  let etat = structuredClone(page);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const chemin = url.replace(/^\/api\/v1/, "");
      if (init?.method && init.method !== "GET") {
        ecritures.push({ url: chemin, methode: init.method, corps: init.body ? JSON.parse(String(init.body)) : null });
        const [r, s] = (init.method === "POST" ? reponses.close : reponses.reopen) ?? [{}, init.method === "POST" ? 201 : 200];
        if (s < 300 && etat.contribution) {
          etat = {
            ...etat,
            contribution:
              init.method === "POST"
                ? { ...etat.contribution, status: "closed", closed_on: "2026-12-03", closed_by: "Léa Martin", can_close: false, can_reopen: true, figures: null }
                : { ...etat.contribution, status: "open", closed_on: null, closed_by: null, can_close: true, can_reopen: false, figures: POLE.figures },
          };
        }
        return ok(r, s);
      }
      if (chemin === "/my/academy/sessions/4/finances") return ok({ academy_session_finances: etat });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { ecritures };
}

function renderPage(entree = "/academy/sessions/4/finances") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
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
    const resume = await screen.findByTestId("bilan-resume");
    expect(resume).toHaveTextContent(/Encaissé\s*800\s€\s*968\s€ TVA comprise/);
    expect(resume).toHaveTextContent(/Autres recettes\s*100\s€/);
    expect(resume).toHaveTextContent(/Dépenses\s*200\s€/);
    expect(resume).toHaveTextContent(/Solde net\s*700\s€/);
    expect(screen.getByTestId("bilan-attendu")).toHaveTextContent(/Reste à encaisser\s*400\s€/);
    const contribution = screen.getByTestId("bilan-contribution");
    expect(contribution).toHaveTextContent("Estimation : le bilan est encore ouvert");
    expect(contribution).toHaveTextContent(/Pot commun \(50 %\)\s*350\s€/);
    expect(screen.getByRole("link", { name: "Argent" })).toHaveAttribute("aria-current", "page");

    const lignes = screen.getAllByTestId("bilan-inscription");
    expect(lignes.map((l) => within(l).getByRole("link").textContent)).toEqual(["Bruno EXEMPLE", "Ada EXEMPLE"]);
    expect(within(lignes[0]!).getByRole("link")).toHaveAttribute("href", "/academy/sessions/4/registrations/201");
    expect(lignes[1]).toHaveTextContent("Inscrit·e");
    expect(lignes[1]).toHaveTextContent("Pack hiver");
    expect(screen.getByTestId("bilan-recette")).toHaveTextContent("Subside régional");
    expect(screen.getByTestId("bilan-depense")).toHaveTextContent(/part de 600\s€/);
    expect(screen.getByRole("link", { name: "Saisir une dépense" })).toHaveAttribute("href", "/administration/expenses?piece=nouvelle");
  });

  it("closes after an inline confirmation, sending the figures read; the title takes the focus", async () => {
    const { ecritures } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Clôturer le bilan" }));
    const confirmation = screen.getByTestId("confirmer-cloture");
    expect(confirmation).toHaveTextContent(/350\s€.*au pot commun/);
    fireEvent.click(within(confirmation).getByRole("button", { name: "Clôturer le bilan" }));

    await waitFor(() => expect(screen.getByTestId("bilan-annonce")).toHaveTextContent("Bilan clôturé"));
    await waitFor(() => expect(screen.getByTestId("bilan-etat")).toHaveTextContent("Bilan clôturé le 3 décembre 2026 par Léa Martin"));
    await attendreFocus("heading", { name: "Contribution au pot commun" });
    expect(ecritures).toEqual([{ url: "/participant_lists/4/finance_closing", methode: "POST", corps: { figures: POLE.figures } }]);
    expect(screen.getByRole("button", { name: "Rouvrir le bilan" })).toBeInTheDocument();
  });

  it("figures that moved are refused in an alert that takes the focus; nothing is frozen", async () => {
    stub(PAGE, { close: [{ error: { code: "figures_changed", figures: { net_cents: 65000 } } }, 409] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Clôturer le bilan" }));
    fireEvent.click(within(screen.getByTestId("confirmer-cloture")).getByRole("button", { name: "Clôturer le bilan" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Le bilan a bougé depuis l'ouverture de la page");
    await waitFor(() => expect(alerte).toHaveFocus());
    expect(screen.getByTestId("bilan-contribution")).toHaveAttribute("data-status", "open");
  });

  it("a closed balance that moved says by how much, and an admin reopens it", async () => {
    const ferme: PageFinances = {
      ...PAGE,
      contribution: { ...POLE, status: "closed", closed_on: "2026-11-20", closed_by: "Léa Martin", drift_cents: -5000, can_close: false, can_reopen: true, figures: null },
    };
    const { ecritures } = stub(ferme);
    renderPage();
    expect(await screen.findByTestId("bilan-ecart")).toHaveTextContent(/baissé de 50\s€/);
    fireEvent.click(screen.getByRole("button", { name: "Rouvrir le bilan" }));
    const confirmation = screen.getByTestId("confirmer-reouverture");
    fireEvent.click(within(confirmation).getByRole("button", { name: "Rouvrir le bilan" }));
    await waitFor(() => expect(screen.getByTestId("bilan-annonce")).toHaveTextContent("Bilan rouvert"));
    await waitFor(() => expect(screen.getByTestId("bilan-contribution")).toHaveAttribute("data-status", "open"));
    expect(ecritures.map((e) => e.methode)).toEqual(["DELETE"]);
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
    const decompte = await screen.findByTestId("bilan-decompte");
    expect(decompte).toHaveTextContent(/Pot « Verger partagé » \(20 %\)\s*140\s€/);
    expect(decompte).toHaveTextContent(/À facturer par le ou la formateur·rice \(part et frais\)\s*520\s€/);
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
    await attendreFocus("button", { name: "Clôturer le bilan" });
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
    await attendreFocus("heading", { name: "Contribution au pot commun" });
    expect(document.activeElement).not.toBe(document.body);
  });

  it("an unknown session says so", async () => {
    stub();
    renderPage("/academy/sessions/99/finances");
    expect(await screen.findByText("Cette session est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });
});
