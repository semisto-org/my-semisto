import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { scheduleQuery, type ScheduleContent, type DueDate, type Schedule } from "../../api/administrationSchedule";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = (grants: string[]) => ({
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const openActions = { fait: true, sans_objet: true, ecarter: false, rouvrir: false, supprimer: false, modifier: false };

const ech = (id: string, title: string, extra: Partial<DueDate> = {}): DueDate => ({
  id,
  cle: id.split("-")[0]!,
  periode: id.includes("-") ? id.split("-").slice(1).join("-") : "",
  titre: title,
  detail: null,
  aide: null,
  echeance: "2026-04-25",
  etat: "todo",
  etat_libelle: "À faire",
  source: null,
  provenance: null,
  fait_le: null,
  fait_par: null,
  note: null,
  propre: false,
  ligne_id: null,
  lien: null,
  gestes: openActions,
  ...extra,
});

const T1 = ech("vat_return-T1", "Déclaration TVA T1 2026", {
  etat: "late",
  etat_libelle: "En retard",
  aide: "À déposer sur Intervat.",
  lien: "/app/administration/vat?fiscal_year=2026&quarter=2026-T1&structure_id=1",
});
const ASSETS = ech("patrimony_tax", "Taxe sur le patrimoine 2027", { echeance: "2027-03-31", gestes: { ...openActions, ecarter: true } });
const LISTING = ech("client_listing", "Listing clients TVA 2026", {
  echeance: "2027-03-31",
  etat: "done",
  etat_libelle: "Fait",
  source: "manual",
  provenance: "Coché le 02/03/2027 par Léa Martin",
  ligne_id: 4,
  note: "Déposé sur Intervat",
  gestes: { fait: false, sans_objet: false, ecarter: false, rouvrir: true, supprimer: false, modifier: false },
});
const OWN = ech("custom-9", "Déposer les statuts modifiés", {
  cle: "custom",
  periode: "",
  echeance: "2026-05-15",
  propre: true,
  ligne_id: 9,
  detail: "Au greffe",
  gestes: { ...openActions, supprimer: true, modifier: true },
});

const content = (dueDates: DueDate[], extra: Partial<ScheduleContent> = {}): ScheduleContent => ({
  structure: { id: 1, nom: "Semisto ASBL" },
  exercice: { annee: 2026, libelle: "2026", du: "2026-01-01", au: "2026-12-31" },
  sous_titre: "Les obligations administratives de Semisto ASBL pour l'exercice 2026.",
  aucune_structure: null,
  franchise: null,
  compteurs: { faites: 1, a_faire: 3, en_retard: 1, sans_objet: 0, progression: 25 },
  prochaine: { id: T1.id, titre: T1.titre, echeance: T1.echeance },
  mois: [
    { cle: "2026-04", libelle: "Avril 2026", echeances: dueDates.filter((x) => x.echeance?.startsWith("2026-04")) },
    { cle: "2026-05", libelle: "Mai 2026", echeances: dueDates.filter((x) => x.echeance?.startsWith("2026-05")) },
    { cle: "2027-03", libelle: "Mars 2027", echeances: dueDates.filter((x) => x.echeance?.startsWith("2027-03")) },
  ].filter((m) => m.echeances.length),
  ecartees: [],
  ...extra,
});

const SHELL: Pick<Schedule, "contexte" | "barre"> = {
  contexte: {
    structures: [
      { id: 1, nom: "Semisto ASBL" },
      { id: 2, nom: "Pépinière-école ASBL" },
    ],
    structure: { id: 1, nom: "Semisto ASBL" },
    exercice: 2026,
    exercices: [{ annee: 2026, cloture: false }],
    admin: true,
  },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" },
    groupes: [
      {
        cle: "rapports",
        libelle: "Rapports",
        entrees: [{ cle: "deadlines", libelle: "Échéancier", url: "/app/administration/deadlines?fiscal_year=2026&structure_id=1" }],
      },
    ],
    reglages: [],
  },
};

const BASE = content([T1, OWN, ASSETS, LISTING]);

type Call = { url: string; method: string; body?: string };
type Writing = (url: string, method: string, body: Record<string, unknown>) => Promise<Response> | null;

const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));

function stub({ grants = ["administratio"], data = BASE, ecrire: write }: { grants?: string[]; data?: ScheduleContent; ecrire?: Writing } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body as string | undefined });
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/administration/deadlines") && method !== "GET") {
        const body = init?.body ? (JSON.parse(init.body as string) as Record<string, unknown>) : {};
        return write?.(url, method, body) ?? ok({ echeancier: data, message: "Enregistré." });
      }
      if (url.includes("/my/administration/deadlines")) return ok({ echeancier: { ...SHELL, ...data } });
      return ok({});
    }),
  );
  return calls;
}

const writings = (calls: Call[]) => calls.filter((a) => a.method !== "GET" && a.url.includes("/deadlines"));

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const rowLink = (title: string) => within(screen.getByTestId("echeances")).getByRole("link", { name: new RegExp(`^${title}`) });
const row = (title: string) => rowLink(title).closest("li")!;
const record = () => within(screen.getByTestId("fiche-echeance"));

describe("Administratif, Échéancier", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'adresse de l'API ne garde que la structure et l'exercice", () => {
    expect(scheduleQuery(new URLSearchParams("structure_id=1&fiscal_year=2026&deadline=custom-9&new=1"))).toBe(
      "/my/administration/deadlines?structure_id=1&fiscal_year=2026",
    );
  });

  it("sans la lentille, l'accès est réservé et rien n'est demandé", async () => {
    const calls = stub({ grants: [] });
    renderPage("/administration/deadlines");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/my/administration/deadlines"))).toBe(false);
  });

  it("les échéances mois par mois, leur état, d'où il vient, et le lien vers l'écran v2 de la TVA", async () => {
    stub({ data: { ...BASE, franchise: null, ecartees: [{ cle: "budget_approval", libelle: "Vote du budget", ligne_id: 12 }] } });
    renderPage("/administration/deadlines?structure_id=1&fiscal_year=2026");
    expect(await screen.findByRole("heading", { level: 1, name: "Échéancier" })).toBeInTheDocument();
    await screen.findByTestId("echeances");
    expect(screen.getByRole("heading", { level: 2, name: "Avril 2026" })).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 2, name: "Mars 2027" })).toBeInTheDocument();
    expect(screen.getByTestId("compteur-retard")).toHaveTextContent("dont 1 en retard");
    expect(screen.getByRole("progressbar", { name: "Part de l'exercice faite" })).toHaveAttribute("aria-valuenow", "25");

    const t1 = within(row("Déclaration TVA T1 2026"));
    expect(t1.getByTestId("etat")).toHaveTextContent("En retard");
    expect(t1.getByRole("link", { name: "Ouvrir : Déclaration TVA T1 2026" })).toHaveAttribute(
      "href",
      "/administration/vat?fiscal_year=2026&quarter=2026-T1&structure_id=1",
    );
    expect(t1.getByRole("button", { name: /Fait : Déclaration TVA T1 2026/ })).toBeInTheDocument();

    const listing = within(row("Listing clients TVA 2026"));
    expect(listing.getByTestId("provenance")).toHaveTextContent("Coché le 02/03/2027 par Léa Martin");
    expect(listing.queryByRole("button", { name: /Fait/ })).toBeNull();

    const dismissed = within(screen.getByTestId("ecartees"));
    expect(dismissed.getByRole("heading", { name: "Ne concerne pas Semisto ASBL" })).toBeInTheDocument();
    expect(dismissed.getByRole("button", { name: "Réactiver : Vote du budget" })).toBeInTheDocument();
  });

  it("une structure en franchise le dit ; un hub sans structure aussi", async () => {
    stub({ data: { ...BASE, franchise: "Yggdrasil ASBL est en franchise de TVA : ni déclarations trimestrielles, ni listing clients." } });
    renderPage("/administration/deadlines");
    expect(await screen.findByTestId("franchise")).toHaveTextContent("franchise de TVA");
    cleanup();
    vi.unstubAllGlobals();
    stub({ data: { ...content([]), structure: null, aucune_structure: "Ce hub n'a encore aucune structure." } });
    renderPage("/administration/deadlines");
    expect(await screen.findByTestId("aucune-structure")).toBeInTheDocument();
    expect(screen.queryByTestId("ajouter")).toBeNull();
  });

  it("« Fait » d'un clic : l'état part pour l'exercice, c'est annoncé, et le focus va au titre de la ligne", async () => {
    const T1Done = { ...T1, etat: "done" as const, etat_libelle: "Fait", source: "manual" as const, gestes: { ...LISTING.gestes } };
    const calls = stub({ ecrire: () => ok({ echeancier: content([T1Done, OWN, ASSETS, LISTING]), message: "Échéance marquée faite." }, 201) });
    renderPage("/administration/deadlines?structure_id=1&fiscal_year=2026");
    fireEvent.click(await screen.findByRole("button", { name: /Fait : Déclaration TVA T1 2026/ }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Échéance marquée faite."));
    expect(writings(calls)).toHaveLength(1);
    expect(writings(calls)[0]).toMatchObject({ url: "/api/v1/my/administration/deadlines", method: "POST" });
    expect(JSON.parse(writings(calls)[0]!.body!)).toEqual({ structure_id: 1, key: "vat_return", year: 2026, period: "T1", status: "done" });
    await waitFor(() => expect(document.activeElement).toBe(rowLink("Déclaration TVA T1 2026")));
    expect(within(row("Déclaration TVA T1 2026")).getByTestId("etat")).toHaveTextContent("Fait");
  });

  it("un refus d'un clic se dit dans une alerte qui prend le focus", async () => {
    stub({ ecrire: () => ok({ error: { code: "invalid", messages: ["Statut n'est pas inclus dans la liste"] } }, 422) });
    renderPage("/administration/deadlines");
    fireEvent.click(await screen.findByRole("button", { name: /Fait : Déclaration TVA T1 2026/ }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Statut n'est pas inclus dans la liste");
    await waitFor(() => expect(document.activeElement).toBe(alert));
  });

  it("le tiroir : titre focalisé, fait à une date avec une note ; Annuler rend le focus au bouton", async () => {
    const calls = stub();
    renderPage("/administration/deadlines?structure_id=1&fiscal_year=2026&deadline=vat_return-T1");
    const title = await screen.findByRole("heading", { level: 2, name: "Déclaration TVA T1 2026" });
    await waitFor(() => expect(document.activeElement).toBe(title));
    expect(record().getByText("À déposer sur Intervat.")).toBeInTheDocument();

    const mark = record().getByRole("button", { name: "Marquer fait" });
    fireEvent.click(mark);
    expect(mark).toHaveAttribute("aria-expanded", "true");
    await waitFor(() => expect(document.activeElement).toBe(record().getByLabelText("Fait le")));
    fireEvent.click(record().getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(record().getByRole("button", { name: "Marquer fait" })));

    fireEvent.click(record().getByRole("button", { name: "Marquer fait" }));
    fireEvent.change(record().getByLabelText("Fait le"), { target: { value: "2026-04-20" } });
    fireEvent.change(record().getByLabelText("Note"), { target: { value: "Déposée par la trésorière" } });
    fireEvent.click(record().getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(JSON.parse(writings(calls)[0]!.body!)).toEqual({
      structure_id: 1,
      key: "vat_return",
      year: 2026,
      period: "T1",
      status: "done",
      done_on: "2026-04-20",
      notes: "Déposée par la trésorière",
    });
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 2, name: "Déclaration TVA T1 2026" })));
  });

  it("« Ne concerne pas la structure » : l'exclusion part pour toujours, le tiroir se ferme sur la voisine", async () => {
    const calls = stub({
      ecrire: () => ok({ echeancier: content([T1, OWN, LISTING]), message: "Cette obligation ne s'affichera plus pour la structure." }, 201),
    });
    const router = renderPage("/administration/deadlines?structure_id=1&fiscal_year=2026&deadline=patrimony_tax");
    fireEvent.click(await screen.findByRole("button", { name: "Ne concerne pas Semisto ASBL" }));
    await waitFor(() => expect(router.state.location.search).not.toContain("deadline="));
    expect(JSON.parse(writings(calls)[0]!.body!)).toEqual({
      structure_id: 1,
      key: "patrimony_tax",
      year: 0,
      period: "",
      status: "not_applicable",
      fiscal_year: 2026,
    });
    await waitFor(() => expect(document.activeElement).toBe(rowLink("Listing clients TVA 2026")));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Cette obligation ne s'affichera plus pour la structure.");
  });

  it("remettre à faire : une obligation retire sa ligne, une échéance propre repasse à faire", async () => {
    const calls = stub();
    renderPage("/administration/deadlines?structure_id=1&fiscal_year=2026&deadline=client_listing");
    fireEvent.click(await screen.findByRole("button", { name: "Remettre à faire" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(writings(calls)[0]).toMatchObject({ url: "/api/v1/my/administration/deadlines/4?fiscal_year=2026", method: "DELETE" });
  });

  it("une échéance propre : modifier, puis supprimer après confirmation (le bouton prend le focus)", async () => {
    const calls = stub();
    const router = renderPage("/administration/deadlines?structure_id=1&fiscal_year=2026&deadline=custom-9");
    fireEvent.click(await screen.findByRole("button", { name: "Modifier" }));
    const title = record().getByLabelText("Intitulé");
    expect(title).toHaveValue("Déposer les statuts modifiés");
    fireEvent.change(title, { target: { value: "Statuts au greffe" } });
    fireEvent.click(record().getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(writings(calls)[0]).toMatchObject({ url: "/api/v1/my/administration/deadlines/9", method: "PATCH" });
    expect(JSON.parse(writings(calls)[0]!.body!)).toEqual({ title: "Statuts au greffe", due_on: "2026-05-15", notes: "Au greffe" });
    await waitFor(() => expect(document.activeElement).toBe(record().getByRole("button", { name: "Modifier" })));

    fireEvent.click(record().getByRole("button", { name: "Supprimer" }));
    const confirm = record().getByRole("button", { name: "Supprimer cette échéance" });
    await waitFor(() => expect(document.activeElement).toBe(confirm));
    expect(record().getByText("« Déposer les statuts modifiés » quittera l'échéancier de cet exercice.")).toBeInTheDocument();
    fireEvent.click(confirm);
    await waitFor(() => expect(writings(calls)).toHaveLength(2));
    expect(writings(calls)[1]).toMatchObject({ url: "/api/v1/my/administration/deadlines/9?fiscal_year=2026", method: "DELETE" });
    await waitFor(() => expect(router.state.location.search).not.toContain("deadline="));
  });

  it("ajouter une échéance : les champs manquants sont dits et focalisés après le rendu, puis l'ajout part", async () => {
    const NEW = ech("custom-15", "Rapport d'agrément", { cle: "custom", periode: "", echeance: "2026-05-30", propre: true, ligne_id: 15 });
    const calls = stub({ ecrire: () => ok({ echeancier: content([T1, OWN, NEW, ASSETS, LISTING]), message: "Échéance ajoutée." }, 201) });
    const router = renderPage("/administration/deadlines?structure_id=1&fiscal_year=2026");
    fireEvent.click(await screen.findByRole("link", { name: "Ajouter une échéance" }));
    const drawer = within(await screen.findByTestId("fiche-nouvelle"));
    await waitFor(() => expect(document.activeElement).toBe(drawer.getByLabelText("Intitulé")));
    fireEvent.click(drawer.getByRole("button", { name: "Ajouter" }));
    const title = drawer.getByLabelText("Intitulé");
    expect(title).toHaveAttribute("aria-invalid", "true");
    expect(title).toHaveAccessibleDescription("Indique l'intitulé de l'échéance.");
    expect(drawer.getByLabelText("Échéance")).toHaveAccessibleDescription("Indique la date de l'échéance.");
    expect(drawer.getByTestId("annonce-refus").textContent).toMatch(/Indique l'intitulé/);
    await waitFor(() => expect(document.activeElement).toBe(title));
    expect(writings(calls)).toHaveLength(0);

    fireEvent.change(title, { target: { value: "  Rapport d'agrément " } });
    fireEvent.change(drawer.getByLabelText("Échéance"), { target: { value: "2026-05-30" } });
    fireEvent.click(drawer.getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(JSON.parse(writings(calls)[0]!.body!)).toEqual({
      structure_id: 1,
      key: "custom",
      year: 2026,
      title: "Rapport d'agrément",
      due_on: "2026-05-30",
      notes: "",
    });
    await waitFor(() => expect(router.state.location.search).not.toContain("new="));
    await waitFor(() => expect(document.activeElement).toBe(rowLink("Rapport d'agrément")));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Échéance ajoutée.");
  });

  it("réactiver une obligation écartée retire l'exclusion", async () => {
    const calls = stub({ data: { ...BASE, ecartees: [{ cle: "budget_approval", libelle: "Vote du budget", ligne_id: 12 }] } });
    renderPage("/administration/deadlines?structure_id=1&fiscal_year=2026");
    fireEvent.click(await screen.findByRole("button", { name: "Réactiver : Vote du budget" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(writings(calls)[0]).toMatchObject({ url: "/api/v1/my/administration/deadlines/12?fiscal_year=2026", method: "DELETE" });
  });
});
