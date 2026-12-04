import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient } from "../../app/App";
import type { RapportDesign as Donnees } from "../../api/projectDesignReporting";
import { RapportDesign } from "./RapportDesign";

const RAPPORT: Donnees = {
  projet: { id: 7, name: "Jardin-forêt comestible de Lise", hub_id: 2, interne: false, peut_ecrire: true, devis_saisi_cents: null },
  argent: {
    offre: {
      source: "designer",
      cents: 1_000_000,
      version: 2,
      acceptee_le: "2026-10-03",
      url: "https://designer.exemple.org/offres/14",
      heures_min: 80,
      heures_max: 100,
    },
    devis_cents: 1_000_000,
    facture_cents: 600_000,
    encaisse_cents: 400_000,
    recettes_rattachees: true,
    nombre_recettes: 2,
    contribution_cents: 60_000,
    contribution_taux: 11.1,
    prestations_cents: 540_000,
    alerte: null,
    depenses_cents: 20_000,
    depenses: [{ id: 1, nom: "Plants", fournisseur: "Pépinière Exemple", date: "2026-11-03", note: "haie", montant_cents: 20_000 }],
    marge_base_cents: 940_000,
    marge_cents: 920_000,
  },
  temps: {
    heures: { label: null, facturable: 6, hors_forfait: 2, semos: 4, total: 12 },
    part_prevue: 12,
    par_heure_cents: 76_667,
    taux_reference_cents: 6_000,
    valeur_hors_forfait_cents: 12_000,
    par_personne: [
      { label: "Léa Martin", facturable: 6, hors_forfait: 2, semos: 0, total: 8 },
      { label: "Tom Exemple", facturable: 0, hors_forfait: 0, semos: 4, total: 4 },
    ],
    par_phase: [
      { label: "Esquisse", facturable: 6, hors_forfait: 2, semos: 0, total: 8 },
      { label: null, facturable: 0, hors_forfait: 0, semos: 4, total: 4 },
    ],
    par_mois: [
      { label: "2026-10", facturable: 6, hors_forfait: 0, semos: 0, total: 6 },
      { label: "2026-11", facturable: 0, hors_forfait: 2, semos: 4, total: 6 },
    ],
  },
};

type Appel = { method: string; url: string; body: unknown; hub: string | null };

function serve(donnees: Donnees, patch: (body: Record<string, unknown>) => Response = () => new Response("{}", { status: 200 })) {
  const appels: Appel[] = [];
  let courant = structuredClone(donnees);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ method, url, body, hub: headers["X-Hub-Id"] ?? null });
      if (method === "PATCH") {
        const r = patch(body);
        if (r.ok && body.design_kind) courant = { ...courant, projet: { ...courant.projet, interne: body.design_kind === "interne" } };
        if (r.ok && "design_quote_euros" in body) courant = { ...courant, projet: { ...courant.projet, devis_saisi_cents: 600_000 } };
        return Promise.resolve(r);
      }
      return Promise.resolve(new Response(JSON.stringify({ project_design_reporting: structuredClone(courant) }), { status: 200 }));
    }),
  );
  return appels;
}

function rendre() {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RapportDesign projetId={7} />
    </QueryClientProvider>,
  );
}

const nb = (t: string | null | undefined) => (t ?? "").replace(/[  ]/g, " ");

describe("Reporting d'un projet de design", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'argent : offre, facturé avec la contribution, encaissé, comme la v1", async () => {
    const appels = serve(RAPPORT);
    rendre();
    const offre = await screen.findByTestId("reporting-design-quote");
    expect(appels[0]!.url).toBe("/api/v1/my/projects/7/reporting/design");
    expect(nb(offre.textContent)).toContain("Offre acceptée10 000 €");
    expect(offre.textContent).toContain("Offre 2 du Designer, acceptée le 3 octobre 2026");
    const lien = within(offre).getByRole("link", { name: /^Ouvrir l'offre\s*\(nouvel onglet\)$/ });
    expect(lien.getAttribute("href")).toBe("https://designer.exemple.org/offres/14");
    expect(lien.getAttribute("target")).toBe("_blank");

    const facture = screen.getByTestId("reporting-design-invoiced");
    expect(nb(facture.textContent)).toContain("6 000 €");
    expect(facture.textContent).toContain("2 recettes rattachées au projet");
    expect(nb(screen.getByTestId("reporting-design-contribution").textContent)).toBe("5 400 € de prestations + 600 € de contribution à Semisto (11,1 %)");
    expect(nb(screen.getByTestId("reporting-design-received").textContent)).toContain("Reste à encaisser : 2 000 €");
  });

  it("dépenses ventilées, ce que le projet apporte, ce que les prestations laissent", async () => {
    serve(RAPPORT);
    rendre();
    const depenses = await screen.findByTestId("reporting-design-expenses");
    expect(nb(within(depenses).getByRole("listitem").textContent)).toBe("PlantsPépinière Exemple · 3 nov · haie200 €");
    expect(nb(screen.getByTestId("reporting-design-brought").textContent)).toContain("600 €");
    const marge = screen.getByTestId("reporting-design-margin");
    expect(nb(marge.textContent)).toContain("9 200 €");
    expect(nb(marge.textContent)).toContain("Prestations de l'offre (9 400 €) moins 200 € de dépenses");
  });

  it("sans devis ni recette : des tirets, et la marge dit le lien qui manque, jamais une perte", async () => {
    serve({
      ...RAPPORT,
      argent: {
        ...RAPPORT.argent,
        offre: null,
        devis_cents: null,
        facture_cents: 0,
        encaisse_cents: 0,
        recettes_rattachees: false,
        nombre_recettes: 0,
        contribution_cents: 0,
        contribution_taux: null,
        prestations_cents: 0,
        marge_base_cents: null,
        marge_cents: null,
        depenses: [],
        depenses_cents: 0,
      },
    });
    rendre();
    const offre = await screen.findByTestId("reporting-design-quote");
    expect(offre.textContent).toContain("Aucune offre acceptée, ni dans le Designer ni dans My Semisto");
    expect(screen.getByTestId("reporting-design-invoiced").textContent).toContain("Aucune recette rattachée au projet");
    expect(screen.queryByTestId("reporting-design-brought")).toBeNull();
    expect(screen.getByTestId("reporting-design-margin").textContent).toContain("Ce n'est pas une perte : c'est un lien qui manque.");
    expect(screen.getByText("Aucune dépense ventilée sur ce projet.")).toBeTruthy();
  });

  it("l'alerte de perte se dit avec ses montants", async () => {
    serve({ ...RAPPORT, argent: { ...RAPPORT.argent, alerte: { niveau: "loss", pourcentage: 150, depenses_cents: 150_000, devis_cents: 100_000 } } });
    rendre();
    expect(nb((await screen.findByTestId("reporting-design-loss-alert")).textContent)).toBe(
      "En perte · Les dépenses ventilées dépassent l'offre : 1 500 € pour 1 000 €, soit 500 € de perte à ce stade.",
    );
  });

  it("le temps : la répartition dite en clair, le prévu, par heure, hors forfait, Semos", async () => {
    serve(RAPPORT);
    rendre();
    expect(await screen.findByRole("img", { name: (n) => nb(n) === "6 h facturables, 2 h hors forfait, 4 h en Semos" })).toBeTruthy();
    expect(nb(screen.getByTestId("reporting-design-planned").textContent)).toContain("80 h à 100 h");
    expect(nb(screen.getByTestId("reporting-design-planned").textContent)).toContain("12 h passées, Semos compris : 12 % du maximum prévu (trait).");
    expect(nb(screen.getByTestId("reporting-design-per-hour").textContent)).toContain("767 €/h");
    expect(nb(screen.getByTestId("reporting-design-per-hour").textContent)).toContain("Repère du Design Lab : 60 €/h (trait).");
    expect(nb(screen.getByTestId("reporting-design-beyond").textContent)).toContain("120 € au taux de référence, si elles sont facturées.");
    expect(nb(screen.getByTestId("reporting-design-semos").textContent)).toContain("33 %");
  });

  it("par personne, par phase (« Sans phase »), et mois par mois en tableau", async () => {
    serve(RAPPORT);
    rendre();
    const phase = await screen.findByTestId("reporting-design-by_phase");
    expect(within(phase).getByText("Sans phase")).toBeTruthy();
    expect(nb(within(screen.getByTestId("reporting-design-by_person")).getAllByRole("listitem")[0]!.textContent)).toBe("Léa Martin8 h · 8 h fact. · 0 h Semos");
    const tableau = screen.getByRole("table", { name: "Heures par mois" });
    expect(
      within(tableau)
        .getAllByRole("rowheader")
        .map((c) => c.textContent),
    ).toEqual(["octobre 2026", "novembre 2026"]);
  });

  it("aucune heure : la phrase de la v1, sans graphiques", async () => {
    serve({
      ...RAPPORT,
      temps: { ...RAPPORT.temps, heures: { label: null, facturable: 0, hors_forfait: 0, semos: 0, total: 0 }, par_personne: [], par_phase: [], par_mois: [] },
    });
    rendre();
    expect(await screen.findByText("Aucune heure déclarée sur ce projet.")).toBeTruthy();
    expect(screen.queryByTestId("reporting-design-by-month")).toBeNull();
  });

  it("saisir le montant du devis : PATCH du projet dans son hub, puis le relit", async () => {
    const appels = serve(RAPPORT);
    rendre();
    fireEvent.click(await screen.findByText("Saisir le montant du devis"));
    fireEvent.change(screen.getByLabelText("Montant du devis, en euros HT"), { target: { value: "6 000" } });
    const enregistrer = screen.getByRole("button", { name: "Enregistrer" });
    enregistrer.focus();
    fireEvent.click(enregistrer);
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    expect(appels.find((a) => a.method === "PATCH")).toEqual({ method: "PATCH", url: "/api/v1/projects/7", body: { design_quote_euros: "6 000" }, hub: "2" });
    expect(await screen.findByText("Montant du devis enregistré.")).toBeTruthy();
    expect(await screen.findByText("Modifier le montant")).toBeTruthy();
    // Le <details> s'est refermé sous le bouton : le focus revient au <summary>, jamais au <body>.
    expect(screen.getByText("Modifier le montant")).toHaveFocus();
  });

  it("un montant illisible : l'explication de la v1, annoncée, et le focus au champ", async () => {
    serve(RAPPORT, () => new Response(JSON.stringify({ error: { code: "validation_failed" } }), { status: 422 }));
    rendre();
    fireEvent.click(await screen.findByText("Saisir le montant du devis"));
    const champ = screen.getByLabelText("Montant du devis, en euros HT");
    fireEvent.change(champ, { target: { value: "beaucoup" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Ce montant ne se lit pas : un nombre jusqu'à 20 millions, par exemple 4 250 ou 4250,50.");
    expect(champ).toHaveFocus();
    expect(champ).toHaveAttribute("aria-invalid", "true");
    // Un second refus redonne le focus au champ, qui porte déjà son message.
    screen.getByRole("button", { name: "Enregistrer" }).focus();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(champ).toHaveFocus());
    expect(champ.getAttribute("aria-describedby")).toContain(screen.getByRole("alert").id);
    fireEvent.change(champ, { target: { value: "4 250" } });
    expect(screen.queryByRole("alert")).toBeNull();
  });

  it("« Projet interne » : la case écrit design_kind ; sans accès au projet, un badge et aucun geste", async () => {
    const appels = serve(RAPPORT);
    rendre();
    const caseInterne = await screen.findByRole("checkbox", { name: "Projet interne, sans client facturé" });
    fireEvent.click(caseInterne);
    await waitFor(() => expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ design_kind: "interne" }));
    await waitFor(() => expect(screen.getByRole("checkbox", { name: "Projet interne, sans client facturé" })).toBeChecked());
    cleanup();
    vi.unstubAllGlobals();

    serve({ ...RAPPORT, projet: { ...RAPPORT.projet, peut_ecrire: false, interne: true } });
    rendre();
    expect(await screen.findByTestId("reporting-design-internal-badge")).toHaveTextContent("Projet interne");
    expect(screen.queryByRole("checkbox")).toBeNull();
    expect(screen.queryByText("Saisir le montant du devis")).toBeNull();
  });
});
