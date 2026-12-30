import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Assembly, Governance, AssemblyList, Mandate } from "../../api/administrationGovernance";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants,
  },
});

const FRAME = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: { id: 1, nom: "Semisto ASBL" }, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: true },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" },
    groupes: [
      {
        cle: "association",
        libelle: "Association",
        entrees: [
          { cle: "general_assemblies", libelle: "Assemblées générales", url: "/app/administration/assemblies?fiscal_year=2026", badge: null },
          { cle: "governance", libelle: "Gouvernance", url: "/app/administration/governance?fiscal_year=2026", badge: null },
        ],
      },
    ],
    reglages: [],
  },
};

const ag = (id: number, extra: Partial<Assembly> = {}): Assembly => ({
  id, held_on: "2026-04-20", title: null, notes: null, structure: { id: 1, nom: "Semisto ASBL" }, documents: [], suppression: null, ...extra,
});

const ASSEMBLIES: AssemblyList = {
  ...FRAME,
  prochaine: { ...ag(3, { held_on: "2026-12-15", notes: "Ordre du jour : comptes", documents: [{ id: 9, nom: "convocation.pdf", url: "/rails/active_storage/blobs/x/convocation.pdf" }] }), jours: 12 },
  lignes: [ag(2, { title: "AG ordinaire de printemps", suppression: "Cette AG a approuvé les comptes 2025 : elle ne se supprime pas." }), ag(1, { held_on: "2025-04-20" })],
  aucune: false,
  structures: [{ id: 1, nom: "Semisto ASBL" }],
  structure_defaut: 1,
};

const mandate = (id: number, extra: Partial<Mandate> = {}): Mandate => ({
  id, full_name: `Maëlle Exemple ${id}`, role: { cle: "tresorier", libelle: "Trésorier·ère" }, member_id: null, starts_on: "2026-01-10", ends_on: "2027-01-10",
  ended_on: null, published_on: null, appointed_by_assembly_id: null, nomme_par: null, notes: null, alertes: [], ...extra,
});

const GOUV: Governance = {
  ...FRAME,
  structure: { id: 1, nom: "Semisto ASBL" },
  admin: true,
  conseil: {
    en_fonction: [mandate(1, { alertes: [{ cle: "to_publish", libelle: "À publier" }, { cle: "expiring", libelle: "À renouveler" }], nomme_par: "nommé·e par l'AG du 20/04/2026" })],
    termines: [mandate(2, { full_name: "Ancien Exemple", role: { cle: "president", libelle: "Président·e" }, starts_on: "2022-01-01", ended_on: "2025-06-30" })],
  },
  comptes: [{ id: 5, titre: "Exercice 2025", etape: "to_approve", texte: "À approuver en AG avant le 30 juin 2026.", en_retard: true, url: "/app/administration/fiscal-years?record=5" }],
  ubo: { statut: "never", texte: "Aucune confirmation du registre UBO n'est encore inscrite.", confirme_le: null, echeance: null },
  registre: { effectifs: 2, pdf: "/administratio/governance/registry?structure_id=1", sans_domicile: [{ id: 7, nom: "Zoé Exemple", url: "/app/administration/members?record=7" }] },
  options: {
    roles: [{ cle: "president", libelle: "Président·e" }, { cle: "tresorier", libelle: "Trésorier·ère" }, { cle: "administrateur", libelle: "Administrateur·rice" }],
    structures: [{ cle: "1", libelle: "Semisto ASBL" }],
    membres: [{ cle: "11", libelle: "Bruno Exemple" }, { cle: "12", libelle: "Élise Exemple" }],
    assemblees: [{ cle: "2", libelle: "AG ordinaire de printemps" }],
  },
};

type Call = { url: string; method: string; body?: string };

function stub({
  gouv = GOUV,
  assemblees: assemblies = ASSEMBLIES,
  refus: refusal,
}: { gouv?: Governance; assemblees?: AssemblyList; refus?: { code: string; messages?: string[]; champs?: Record<string, string[]> } } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body as string | undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(["administratio"]));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (method !== "GET" && refusal) return ok({ error: refusal }, 422);
      if (url.includes("/governance/ubo")) {
        gouv = { ...gouv, ubo: { statut: "ok", texte: "Registre confirmé le 3 décembre 2026.", confirme_le: "2026-12-03", echeance: "2027-12-03" } };
        return ok({ administratif_gouvernance: gouv });
      }
      if (url.includes("/administratio/mandates")) return method === "DELETE" ? ok(null, 204) : ok({ board_mandate: { id: 1 } }, method === "POST" ? 201 : 200);
      if (url.includes("/administratio/general_assemblies")) return method === "DELETE" ? ok(null, 204) : ok({ assembly: { id: 2 } }, method === "POST" ? 201 : 200);
      if (url.includes("/my/administration/governance")) return ok({ administratif_gouvernance: gouv });
      if (url.includes("/my/administration/assemblies")) return ok({ administratif_assemblees: assemblies });
      return ok({});
    }),
  );
  return calls;
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const writings = (calls: Call[]) => calls.filter((a) => a.method !== "GET");

describe("Administratif, Gouvernance", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("sans la lentille : accès réservé, aucune requête", async () => {
    const calls: Call[] = [];
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) => {
        calls.push({ url, method: "GET" });
        if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(me([])), { status: 200 }));
        return answerEmptyTableOfContents(url) ?? Promise.resolve(new Response("{}", { status: 200 }));
      }),
    );
    renderPage("/administration/governance");
    expect((await screen.findAllByText(/réservé/i))[0]).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/my/administration/governance"))).toBe(false);
  });

  it("le conseil en fonction avec ce qui demande un geste, l'historique, les comptes, l'UBO et le registre", async () => {
    stub();
    renderPage("/administration/governance");
    const advice = await screen.findByTestId("conseil");
    const inFunction = within(advice).getByRole("list", { name: "Mandats en fonction" });
    expect(within(inFunction).getByText("Maëlle Exemple 1")).toBeInTheDocument();
    expect(within(inFunction).getByText("nommé·e par l'AG du 20/04/2026")).toBeInTheDocument();
    expect(within(inFunction).getByText("Pas encore")).toBeInTheDocument();
    expect(within(within(inFunction).getByRole("list", { name: "À faire" })).getAllByRole("listitem").map((l) => l.textContent)).toEqual(["À publier", "À renouveler"]);
    expect(within(advice).getByText("1 mandat terminé")).toBeInTheDocument();
    expect(within(advice).getByText(/Ancien Exemple · Président·e · 01\/01\/2022 au 30\/06\/2025/)).toBeInTheDocument();

    const accounts = screen.getByTestId("comptes");
    const fiscalYear = within(accounts).getByRole("link", { name: /^Exercice 2025/ });
    expect(fiscalYear).toHaveAttribute("href", "/administration/fiscal-years?record=5");
    expect(fiscalYear).toHaveTextContent("Exercice 2025 En retard : À approuver en AG avant le 30 juin 2026.");
    expect(screen.getByTestId("ubo-texte")).toHaveTextContent("Aucune confirmation du registre UBO");
    const registre = screen.getByTestId("registre");
    expect(within(registre).getByText("2 membres effectifs")).toBeInTheDocument();
    expect(within(registre).getByRole("link", { name: "Registre des membres (PDF)" })).toHaveAttribute("href", "/administratio/governance/registry?structure_id=1");
    expect(within(registre).getByRole("link", { name: "Zoé Exemple" })).toHaveAttribute("href", "/administration/members?record=7");
  });

  it("sans structure : un état vide, sans geste", async () => {
    stub({ gouv: { ...GOUV, structure: null, ubo: null, registre: null, conseil: { en_fonction: [], termines: [] }, comptes: [], options: null } });
    renderPage("/administration/governance");
    expect(await screen.findByTestId("sans-structure")).toHaveTextContent("Aucune structure pour l'instant");
    expect(screen.queryByRole("link", { name: "Nouveau mandat" })).toBeNull();
  });

  it("un membre lit sans gestes : ni inscrire, ni modifier, ni confirmer l'UBO", async () => {
    stub({ gouv: { ...GOUV, admin: false, options: null } });
    renderPage("/administration/governance");
    await screen.findByTestId("conseil");
    expect(screen.queryByRole("link", { name: "Nouveau mandat" })).toBeNull();
    expect(screen.queryByRole("link", { name: /^Modifier/ })).toBeNull();
    expect(screen.queryByRole("form", { name: "Inscrire la confirmation UBO" })).toBeNull();
  });

  it("l'UBO : la confirmation datée s'inscrit et l'écran suit", async () => {
    const calls = stub();
    renderPage("/administration/governance");
    const form = await screen.findByRole("form", { name: "Inscrire la confirmation UBO" });
    fireEvent.change(within(form).getByLabelText("Confirmé le"), { target: { value: "2026-12-01" } });
    fireEvent.click(within(form).getByRole("button", { name: "Inscrire la confirmation" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(writings(calls)[0]).toMatchObject({ url: "/api/v1/my/administration/governance/ubo", method: "POST" });
    expect(JSON.parse(writings(calls)[0]!.body!)).toEqual({ structure_id: 1, confirmed_on: "2026-12-01" });
    await waitFor(() => expect(screen.getByTestId("ubo-texte")).toHaveTextContent("Registre confirmé le 3 décembre 2026."));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Confirmation du registre UBO inscrite.");
  });

  it("l'UBO refusé : le champ est marqué, le message s'annonce, le focus y va", async () => {
    stub({ refus: { code: "invalid", messages: ["Cette date n'est pas lisible."] } });
    renderPage("/administration/governance");
    const form = await screen.findByRole("form", { name: "Inscrire la confirmation UBO" });
    const field = within(form).getByLabelText("Confirmé le");
    fireEvent.click(within(form).getByRole("button", { name: "Inscrire la confirmation" }));
    expect(await within(form).findByRole("alert")).toHaveTextContent("Cette date n'est pas lisible.");
    expect(field).toHaveAttribute("aria-invalid", "true");
    await waitFor(() => expect(field).toHaveFocus());
  });

  it("inscrire un mandat : membre et AG se cherchent, la date de début et la fonction partent", async () => {
    const calls = stub();
    const router = renderPage("/administration/governance");
    fireEvent.click(await screen.findByRole("link", { name: "Nouveau mandat" }));
    const record = await screen.findByTestId("fiche-mandat");
    const member = within(record).getByRole("combobox", { name: "Membre" });
    fireEvent.focus(member);
    fireEvent.change(member, { target: { value: "elise" } });
    fireEvent.click(await within(record).findByRole("option", { name: "Élise Exemple" }));
    fireEvent.change(within(record).getByRole("combobox", { name: "Fonction" }), { target: { value: "administrateur" } });
    fireEvent.change(within(record).getByLabelText("Début du mandat"), { target: { value: "2026-05-01" } });
    const assembly = within(record).getByRole("combobox", { name: "Nommé·e par l'AG" });
    fireEvent.focus(assembly);
    fireEvent.change(assembly, { target: { value: "printemps" } });
    fireEvent.click(await within(record).findByRole("option", { name: "AG ordinaire de printemps" }));
    fireEvent.click(within(record).getByRole("button", { name: "Enregistrer le mandat" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(writings(calls)[0]).toMatchObject({ url: "/api/v1/administratio/mandates", method: "POST" });
    expect(JSON.parse(writings(calls)[0]!.body!)).toMatchObject({
      structure_id: "1", member_id: "12", full_name: "", role: "administrateur", starts_on: "2026-05-01", appointed_by_assembly_id: "2", ended_on: "",
    });
    await waitFor(() => expect(router.state.location.search).toBe(""));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Mandat de Élise Exemple inscrit.");
  });

  it("clore un mandat : la fin effective se saisit ; la suppression dit qu'elle n'est que pour une erreur de saisie", async () => {
    const calls = stub();
    renderPage("/administration/governance?record=1");
    const record = await screen.findByTestId("fiche-mandat");
    expect(within(record).getByRole("heading", { name: "Modifier le mandat de Maëlle Exemple 1" })).toBeInTheDocument();
    const remove = within(record).getByRole("button", { name: "Supprimer ce mandat" });
    expect(remove).toHaveAccessibleDescription(/Seulement pour une erreur de saisie/);
    fireEvent.click(remove);
    const conf = within(record).getByRole("group", { name: "Supprimer le mandat" });
    expect(within(conf).getByRole("button", { name: "Supprimer le mandat" })).toHaveFocus();
    fireEvent.click(within(conf).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(within(record).getByRole("button", { name: "Supprimer ce mandat" })).toHaveFocus());
    expect(writings(calls)).toHaveLength(0);

    fireEvent.change(within(record).getByLabelText("Fin effective"), { target: { value: "2026-11-30" } });
    fireEvent.click(within(record).getByRole("button", { name: "Enregistrer le mandat" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(writings(calls)[0]).toMatchObject({ url: "/api/v1/administratio/mandates/1", method: "PATCH" });
    expect(JSON.parse(writings(calls)[0]!.body!)).toMatchObject({ ended_on: "2026-11-30", full_name: "Maëlle Exemple 1" });
  });

  it("supprimer un mandat (erreur de saisie) : le focus va au mandat voisin, l'historique se déplie", async () => {
    const calls = stub();
    renderPage("/administration/governance?record=1");
    const record = await screen.findByTestId("fiche-mandat");
    await waitFor(() => expect(within(record).getByRole("heading", { level: 2 })).toHaveFocus());
    fireEvent.click(within(record).getByRole("button", { name: "Supprimer ce mandat" }));
    fireEvent.click(within(within(record).getByRole("group", { name: "Supprimer le mandat" })).getByRole("button", { name: "Supprimer le mandat" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(writings(calls)[0]).toMatchObject({ url: "/api/v1/administratio/mandates/1", method: "DELETE" });
    await waitFocus("link", { name: /^Modifier\s?le mandat de Ancien Exemple$/ });
    expect(screen.getByTestId("mandats-termines")).toHaveAttribute("open");
    expect(screen.getByTestId("mandats-termines")).toContainElement(document.activeElement as HTMLElement);
  });

  it("un mandat refusé : l'alerte prend le focus, le champ en cause est marqué", async () => {
    stub({ refus: { code: "invalid", messages: ["Fin effective ne peut pas précéder le début"], champs: { ended_on: ["ne peut pas précéder le début"] } } });
    renderPage("/administration/governance?record=1");
    const record = await screen.findByTestId("fiche-mandat");
    fireEvent.click(within(record).getByRole("button", { name: "Enregistrer le mandat" }));
    const alert = await within(record).findByRole("alert");
    expect(alert).toHaveTextContent("Fin effective ne peut pas précéder le début");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(within(record).getByLabelText("Fin effective")).toHaveAttribute("aria-invalid", "true");
  });
});

describe("Administratif, Assemblées générales", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la prochaine AG en avant, les autres de la plus récente à la plus ancienne, leurs documents", async () => {
    stub();
    renderPage("/administration/assemblies");
    const next = await screen.findByTestId("prochaine");
    expect(next).toHaveTextContent("dans 12 jours");
    expect(next).toHaveTextContent("mardi 15 décembre 2026");
    expect(within(next).getByRole("link", { name: "convocation.pdf" })).toHaveAttribute("href", "/rails/active_storage/blobs/x/convocation.pdf");
    const list = screen.getByTestId("assemblees");
    expect(within(list).getAllByRole("listitem").filter((li) => li.dataset.cle).map((li) => li.dataset.cle)).toEqual(["2", "1"]);
    expect(within(list).getByText("AG ordinaire de printemps")).toBeInTheDocument();
  });

  it("une AG qui a approuvé des comptes ne se supprime pas : le tiroir dit pourquoi", async () => {
    stub();
    renderPage("/administration/assemblies?record=2");
    const record = await screen.findByTestId("fiche-assemblee");
    expect(within(record).getByTestId("suppression-refusee")).toHaveTextContent("a approuvé les comptes");
    expect(within(record).queryByRole("button", { name: "Supprimer l'AG" })).toBeNull();
  });

  it("créer une AG : date, titre, notes ; le tiroir se ferme et l'annonce le dit", async () => {
    const calls = stub();
    const router = renderPage("/administration/assemblies");
    fireEvent.click((await screen.findAllByRole("link", { name: "Nouvelle AG" }))[0]!);
    const record = await screen.findByTestId("fiche-assemblee");
    fireEvent.change(within(record).getByLabelText("Date de l'AG"), { target: { value: "2027-03-20" } });
    fireEvent.change(within(record).getByLabelText("Titre (optionnel)"), { target: { value: "AG 2027" } });
    fireEvent.click(within(record).getByRole("button", { name: "Créer l'AG" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(writings(calls)[0]).toMatchObject({ url: "/api/v1/administratio/general_assemblies", method: "POST" });
    expect(JSON.parse(writings(calls)[0]!.body!)).toEqual({ held_on: "2027-03-20", title: "AG 2027", notes: "", structure_id: "1", documents: [] });
    await waitFor(() => expect(router.state.location.search).toBe(""));
    expect(screen.getByTestId("annonce")).toHaveTextContent("AG du 20/03/2027 créée.");
  });

  it("deux structures : ouvrir ?record=new, choisir la seconde dans le sélecteur, le POST porte son structure_id", async () => {
    const calls = stub({
      assemblees: { ...ASSEMBLIES, structures: [{ id: 1, nom: "Semisto ASBL" }, { id: 2, nom: "Yggdrasil ASBL" }], structure_defaut: 1 },
    });
    renderPage("/administration/assemblies?record=new");
    const record = await screen.findByTestId("fiche-assemblee");
    const structure = within(record).getByLabelText("Structure");
    expect(structure).toHaveValue("1");
    fireEvent.change(structure, { target: { value: "2" } });
    fireEvent.change(within(record).getByLabelText("Date de l'AG"), { target: { value: "2027-05-08" } });
    fireEvent.click(within(record).getByRole("button", { name: "Créer l'AG" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(writings(calls)[0]).toMatchObject({ url: "/api/v1/administratio/general_assemblies", method: "POST" });
    expect(JSON.parse(writings(calls)[0]!.body!)).toMatchObject({ held_on: "2027-05-08", structure_id: "2" });
  });

  it("supprimer l'AG puis annuler : le focus revient au bouton « Supprimer l'AG »", async () => {
    stub();
    renderPage("/administration/assemblies?record=1");
    const record = await screen.findByTestId("fiche-assemblee");
    fireEvent.click(within(record).getByRole("button", { name: "Supprimer l'AG" }));
    const conf = within(record).getByRole("group", { name: "Supprimer l'AG" });
    expect(within(conf).getByRole("button", { name: "Supprimer l'AG" })).toHaveFocus();
    fireEvent.click(within(conf).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(within(record).getByRole("button", { name: "Supprimer l'AG" })).toHaveFocus());
  });

  it("retirer un document : après confirmation, un par un", async () => {
    const calls = stub();
    renderPage("/administration/assemblies?record=3");
    const record = await screen.findByTestId("fiche-assemblee");
    // La règle de la page v1 d'édition (bug du 23/07/2026) : « Enregistrer » est dans le formulaire de l'AG, les « Retirer »
    // des documents n'y sont pas (un bouton de retrait dans le formulaire éjecterait ou déclencherait son envoi).
    const form = record.querySelector("form")!;
    expect(within(form).getByRole("button", { name: "Enregistrer" })).toBeInTheDocument();
    expect(within(record).getByRole("button", { name: /^Retirer\s?convocation\.pdf$/ })).toBeInTheDocument();
    expect(form.contains(within(record).getByRole("button", { name: /^Retirer\s?convocation\.pdf$/ }))).toBe(false);
    fireEvent.click(within(record).getByRole("button", { name: /^Retirer\s?convocation\.pdf$/ }));
    fireEvent.click(within(within(record).getByRole("group", { name: "Retirer le document" })).getByRole("button", { name: "Retirer le document" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(writings(calls)[0]).toMatchObject({ url: "/api/v1/administratio/general_assemblies/3/documents/9", method: "DELETE" });
  });
});
