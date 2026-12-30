import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { FicheMembre, LigneMembre, ListeMembres } from "../../api/administratifMembres";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const LIBELLES: Record<string, string> = {
  member: "Membre", email: "E-mail", type: "Type", joined_on: "Membre depuis", effectif_since: "Effectif depuis", fee: "Cotisation",
  fee_due: "À régler", account: "Compte", address: "Domicile", left_on: "Sorti le",
};

const ligne = (id: number, extra: Partial<LigneMembre> = {}): LigneMembre => ({
  id, member: `Anna Exemple ${id}`, autres_adresses: 0, email: `anna${id}@exemple.org`, type: { cle: "adherent", libelle: "Adhérent" },
  joined_on: "2026-03-01", effectif_since: null,
  fee: { cle: "pending", libelle: "À régler", demande_le: "2026-10-02", payee_le: null, rappel_le: null },
  fee_due: 2_000, account: false, address: "Rue Exemple 1, 5000 Namur", address_multiligne: false, left_on: null,
  valeurs: { joined_on: "2026-03-01", address: "Rue Exemple 1, 5000 Namur" }, ...extra,
});

const LISTE: ListeMembres = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: false },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" },
    groupes: [{ cle: "association", libelle: "Association", entrees: [{ cle: "members", libelle: "Membres", url: "/app/administration/members?fiscal_year=2026", badge: null }] }],
    reglages: [],
  },
  colonnes: {
    table: "members",
    ordre: ["member", "email", "type", "joined_on", "effectif_since", "fee", "fee_due", "account", "address", "left_on"],
    masquees: ["email", "effectif_since", "left_on"],
    requises: ["member"],
    defaut: true,
    libelles: LIBELLES,
  },
  filtres: { membership_type: null, fee_status: null },
  compteurs: { types: { adherent: 1, effectif: 1 }, cotisations: { current: 1, pending: 1 } },
  lignes: [
    ligne(1, { autres_adresses: 2 }),
    ligne(2, {
      member: "Bruno Exemple", type: { cle: "effectif", libelle: "Effectif" }, fee: { cle: "current", libelle: "En ordre jusqu'au 31 déc. 2026", demande_le: null, payee_le: "2026-02-01", rappel_le: null },
      fee_due: null, account: true, address: "Rue Exemple 2\n5530 Yvoir", address_multiligne: true, valeurs: { joined_on: "2026-03-01", address: "Rue Exemple 2\n5530 Yvoir" },
    }),
  ],
  total: 2,
  totaux: { fee_due: 2_000 },
  aucun: false,
  options: {
    types: [{ cle: "adherent", libelle: "Adhérent" }, { cle: "effectif", libelle: "Effectif" }],
    cotisations: [{ cle: "current", libelle: "En ordre" }, { cle: "offered", libelle: "Offerte" }, { cle: "pending", libelle: "À régler" }, { cle: "overdue", libelle: "Échue" }, { cle: "none", libelle: "Aucune" }],
    sorties: [{ cle: "demission", libelle: "Démission" }, { cle: "exclusion", libelle: "Exclusion" }],
  },
  admin: false,
  demandes: [],
  prochaine_ag: null,
  envois: null,
  liens: { nouveau: "/app/administration/members?record=new", promouvoir: "/app/administration/members/promote", bareme: "/app/administration/members/fee-scale" },
};

const fiche = (extra: Partial<FicheMembre> = {}): FicheMembre => ({
  id: 1, nom: "Anna Exemple 1", email: "anna1@exemple.org", type: { cle: "adherent", libelle: "Adhérent" }, cotisation: { cle: "pending", libelle: "À régler" },
  joined_on: "2026-03-01", effectif_since: null, compte: false, compte_en_silence: false, structure: "Semisto ASBL",
  registre: { address: "Rue Exemple 1, 5000 Namur", left_on: null, leave_reason: null, raison: null },
  journal_types: [{ type: "Adhérent", effective_on: "2026-03-01" }, { type: "Effectif", effective_on: "2026-06-01" }, { type: "Adhérent", effective_on: "2026-10-01" }],
  cotisations: [{ id: 7, du: "2026-01-01", au: "2026-12-31", montant_cents: 2_000, statut: "à régler", payee_le: null }],
  a_regler: { id: 7, montant_cents: 2_000, du: "2026-01-01", au: "2026-12-31", demande_le: "2026-10-02", rappel_le: null, rappel_possible: true },
  adresses: { refus: null, principale: "anna1@exemple.org", secondaires: [{ id: 31, email: "anna.bis@exemple.org", confirmee: true }, { id: 32, email: "anna.ter@exemple.org", confirmee: false }] },
  ...extra,
});

type Appel = { url: string; method: string; body?: string };

function stub({
  grants = ["administratio"],
  liste = LISTE,
  listePour,
  membre = fiche(),
  refus,
}: { grants?: string[]; liste?: ListeMembres; listePour?: (url: string) => ListeMembres; membre?: FicheMembre; refus?: { code: string; messages?: string[]; champs?: Record<string, string[]> } } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, body: init?.body as string | undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/administration/columns/")) return ok({ colonnes: liste.colonnes });
      if (method !== "GET" && refus) return ok({ error: refus }, 422);
      if (method === "POST" && url.endsWith("/administratio/members")) return ok({ member_enrollment: { id: 2 } }, 201);
      if (url.includes("/field")) return ok({ ligne: { ...liste.lignes[0]!, joined_on: "2025-09-20", valeurs: { ...liste.lignes[0]!.valeurs, joined_on: "2025-09-20" } } });
      if (url.includes("/addresses")) return ok({ membre }, method === "POST" && /addresses$/.test(url) ? 201 : 200);
      if (url.includes("/administratio/members/")) return ok({});
      if (/\/my\/administration\/members\/\d+/.test(url)) return ok({ membre });
      if (url.includes("/my/administration/members")) return ok({ administratif_membres: listePour?.(url) ?? liste });
      return ok({});
    }),
  );
  return appels;
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

// Les formulaires de geste de la fiche (la section des adresses a le sien, toujours là).
const GESTES = /Changer le type|Marquer la cotisation payée|Domicile et sortie/;
const entetes = () => within(screen.getByTestId("tableau")).getAllByRole("columnheader").map((h) => h.textContent);
const ecritures = (appels: Appel[]) => appels.filter((a) => a.method !== "GET");

describe("Administratif, Membres", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("Ajouter un membre : le tiroir se remplit, part à l'API, puis ouvre la fiche du nouveau membre", async () => {
    const appels = stub();
    const router = renderPage("/administration/members?record=new");
    const formulaire = await screen.findByTestId("nouveau-membre");
    expect(screen.getByRole("heading", { level: 2, name: "Ajouter un membre" })).toBeInTheDocument();
    fireEvent.change(within(formulaire).getByLabelText("Nom"), { target: { value: "Camille Exemple" } });
    fireEvent.change(within(formulaire).getByLabelText("Adresse e-mail"), { target: { value: "camille@exemple.org" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Ajouter le membre" }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/administratio/members"))).toBe(true));
    const post = appels.find((a) => a.method === "POST" && a.url.endsWith("/administratio/members"))!;
    expect(JSON.parse(post.body!)).toMatchObject({ name: "Camille Exemple", email: "camille@exemple.org" });
    await waitFor(() => expect(router.state.location.search).toContain("record=2"));
  });

  it("Ajouter un membre : un refus du serveur se lit dans une alerte, le tiroir reste ouvert", async () => {
    stub({ refus: { code: "invalid", messages: ["Adresse e-mail invalide"] } });
    const router = renderPage("/administration/members?record=new");
    const formulaire = await screen.findByTestId("nouveau-membre");
    fireEvent.change(within(formulaire).getByLabelText("Nom"), { target: { value: "Camille Exemple" } });
    fireEvent.change(within(formulaire).getByLabelText("Adresse e-mail"), { target: { value: "camille@exemple.org" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Ajouter le membre" }));
    expect(await within(formulaire).findByRole("alert")).toBeInTheDocument();
    expect(within(formulaire).getByLabelText("Nom")).toHaveAttribute("aria-invalid", "true");
    expect(router.state.location.search).toContain("record=new");
  });

  it("le tableau : colonnes choisies, cotisation et suivi, à régler en pied, filtres de la v1", async () => {
    stub();
    const router = renderPage("/administration/members");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("heading", { level: 1, name: "Membres" })).toBeInTheDocument();
    expect(entetes()).toEqual(expect.arrayContaining(["Membre", "Type", "Membre depuis", "Cotisation", "À régler", "Compte", "Domicile"]));
    const [premiere, seconde] = screen.getAllByTestId("rangee");
    expect(within(premiere!).getByRole("link", { name: "Anna Exemple 1" })).toHaveAttribute("href", "/administration/members?record=1");
    expect(within(premiere!).getByText("+ 2 autres adresses")).toBeInTheDocument();
    expect(within(premiere!).getByText("Demande envoyée le 02/10/2026")).toBeInTheDocument();
    expect(within(seconde!).getByText("Payée le 01/02/2026")).toBeInTheDocument();
    expect(screen.getByTestId("pied").textContent).toMatch(/20,00\s?€/);
    expect(screen.getByRole("link", { name: "Nouveau membre" })).toHaveAttribute("href", "/administration/members?record=new");
    expect(screen.getByRole("link", { name: "Barème des cotisations" })).toHaveAttribute("href", "/administration/members/fee-scale");
    // Pas admin du hub : ni promotion, ni envois groupés, ni demandes à décider.
    expect(screen.queryByRole("link", { name: "Promouvoir des contacts" })).not.toBeInTheDocument();
    expect(screen.queryByTestId("envois-groupes")).not.toBeInTheDocument();
    expect(screen.queryByTestId("demandes-effectif")).not.toBeInTheDocument();

    fireEvent.click(within(screen.getByRole("navigation", { name: "Filtrer par type" })).getByRole("link", { name: "Effectif 1" }));
    await waitFor(() => expect(router.state.location.search).toBe("?membership_type=effectif"));
    fireEvent.click(within(screen.getByRole("navigation", { name: "Filtrer par cotisation" })).getByRole("link", { name: "À régler 1" }));
    await waitFor(() => expect(router.state.location.search).toBe("?membership_type=effectif&fee_status=pending"));
  });

  it("sans la lentille : accès réservé, aucune requête de liste", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administration/members");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/my/administration/members"))).toBe(false);
  });

  it("la date d'adhésion se corrige sur place ; un domicile sur plusieurs lignes est figé et dit pourquoi", async () => {
    const appels = stub();
    renderPage("/administration/members");
    await screen.findByTestId("tableau");
    const [premiere, seconde] = screen.getAllByTestId("rangee");
    expect(within(seconde!).queryByRole("button", { name: /modifier domicile/ })).toBeNull();
    expect(within(seconde!).getByText(/plusieurs lignes, corrige-le dans la fiche/)).toBeInTheDocument();

    fireEvent.click(within(premiere!).getByRole("button", { name: /modifier membre depuis/ }));
    const panneau = screen.getByRole("group", { name: "Modifier membre depuis" });
    fireEvent.change(panneau.querySelector("input")!, { target: { value: "2025-09-20" } });
    fireEvent.submit(panneau);
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(ecritures(appels)[0]!.url).toContain("/my/administration/members/1/field");
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({ field: "joined_on", value: "2025-09-20" });
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent(/Modification enregistrée \(membre depuis\)/));
  });

  it("la fiche : faits, journal daté des types (lu tel quel), cotisations", async () => {
    stub();
    renderPage("/administration/members?record=1");
    const f = await screen.findByTestId("fiche-membre");
    expect(screen.getByRole("dialog", { name: "Anna Exemple 1" })).toBeInTheDocument();
    const journal = within(f).getByTestId("journal-types");
    expect(within(journal).getAllByRole("listitem").map((li) => li.textContent)).toEqual([
      "Adhérentà partir du 01/03/2026",
      "Effectifà partir du 01/06/2026",
      "Adhérentà partir du 01/10/2026",
    ]);
    expect(within(f).getByTestId("cotisations")).toHaveTextContent(/Du 01\/01\/2026 au 31\/12\/2026/);
    expect(within(f).getByText("Semisto ASBL")).toBeInTheDocument();
  });

  it("changer le type : une date effective, par le geste daté de la v1", async () => {
    const appels = stub();
    renderPage("/administration/members?record=1");
    const f = await screen.findByTestId("fiche-membre");
    fireEvent.click(within(f).getByRole("button", { name: "Changer le type" }));
    const form = within(f).getByRole("form", { name: "Changer le type" });
    expect(within(form).getByLabelText("Type d'adhésion")).toHaveValue("effectif");
    fireEvent.change(within(form).getByLabelText("Date effective"), { target: { value: "2026-11-15" } });
    fireEvent.click(within(form).getByRole("button", { name: "Changer le type" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(ecritures(appels)[0]!.url).toBe("/api/v1/administratio/members/1/change_type");
    expect(ecritures(appels)[0]!.method).toBe("PATCH");
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({ membership_type: "effectif", effective_on: "2026-11-15" });
    expect(await within(f).findByText("Type changé : Effectif à partir du 15/11/2026.")).toBeInTheDocument();
    await waitFor(() => expect(within(f).getByRole("button", { name: "Changer le type" })).toHaveFocus());
  });

  it("marquer la cotisation payée à une date ; le rappel se confirme avant de partir", async () => {
    const appels = stub();
    renderPage("/administration/members?record=1");
    const f = await screen.findByTestId("fiche-membre");
    fireEvent.click(within(f).getByRole("button", { name: "Marquer payée" }));
    const paiement = within(f).getByRole("form", { name: "Marquer la cotisation payée" });
    expect(paiement.textContent).toMatch(/Cotisation de 20,00\s?€, période du 01\/01\/2026 au 31\/12\/2026\./);
    fireEvent.change(within(paiement).getByLabelText("Payée le"), { target: { value: "2026-10-15" } });
    fireEvent.click(within(paiement).getByRole("button", { name: "Marquer comme payée" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(ecritures(appels)[0]!.url).toBe("/api/v1/administratio/members/1/mark_fee_paid");
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({ paid_on: "2026-10-15" });

    fireEvent.click(await within(f).findByRole("button", { name: "Envoyer un rappel" }));
    const rappel = within(f).getByRole("form", { name: "Envoyer un rappel" });
    expect(rappel.textContent).toMatch(/Envoyer à anna1@exemple\.org un e-mail de rappel/);
    expect(within(rappel).getByRole("button", { name: "Envoyer le rappel" })).toHaveFocus();
    expect(ecritures(appels)).toHaveLength(1);
    fireEvent.click(within(rappel).getByRole("button", { name: "Envoyer le rappel" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(2));
    expect(ecritures(appels)[1]!.url).toBe("/api/v1/administratio/members/1/send_fee_reminder");
    expect(await within(f).findByText("Rappel envoyé à anna1@exemple.org.")).toBeInTheDocument();
  });

  it("le registre : une date de sortie exige une décision, avant tout envoi", async () => {
    const appels = stub();
    renderPage("/administration/members?record=1");
    const f = await screen.findByTestId("fiche-membre");
    fireEvent.click(within(f).getByRole("button", { name: "Domicile et sortie" }));
    const form = within(f).getByRole("form", { name: "Domicile et sortie" });
    fireEvent.change(within(form).getByLabelText("Date de sortie"), { target: { value: "2026-11-30" } });
    // Ce que le lecteur d'écran trouve en arrivant sur la décision.
    const decision = within(form).getByRole("combobox");
    let auFocus: { invalide: string | null; description: string } | null = null;
    decision.addEventListener("focus", () => {
      const ids = decision.getAttribute("aria-describedby")?.split(" ") ?? [];
      auFocus = { invalide: decision.getAttribute("aria-invalid"), description: ids.map((i) => document.getElementById(i)?.textContent ?? "").join(" ") };
    });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    expect(within(form).getByRole("alert")).toHaveTextContent(/Indique la décision de sortie/);
    await waitFor(() => expect(decision).toHaveFocus());
    expect(auFocus).toEqual({ invalide: "true", description: expect.stringMatching(/Indique la décision de sortie/) });
    expect(ecritures(appels)).toHaveLength(0);
    fireEvent.change(within(form).getByLabelText(/Décision/), { target: { value: "demission" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(ecritures(appels)[0]!.url).toBe("/api/v1/administratio/members/1/update_registry");
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({ address: "Rue Exemple 1, 5000 Namur", left_on: "2026-11-30", leave_reason: "demission" });
  });

  // Les anciennes pages v1 de geste (`edit_type`, `edit_fee`, `edit_registry`, `edit_emails`) redirigent vers le tiroir du
  // membre avec `?intent=` : le formulaire du geste s'ouvre, puis le geste quitte l'adresse (recharger ne le rouvre pas).
  it("?intent=type ouvre « Changer le type » dans le tiroir du membre, puis quitte l'adresse", async () => {
    const appels = stub();
    const router = renderPage("/administration/members?intent=type&record=1");
    const f = await screen.findByTestId("fiche-membre");
    expect(within(f).getByRole("form", { name: "Changer le type" })).toBeInTheDocument();
    expect(within(f).getByRole("button", { name: "Changer le type", expanded: true })).toBeInTheDocument();
    await waitFor(() => expect(router.state.location.search).toBe("?record=1"));
    expect(ecritures(appels)).toHaveLength(0);
  });

  it("?intent=payer ouvre « Marquer payée » quand une cotisation est à régler, et laisse la fiche telle quelle sinon", async () => {
    stub();
    renderPage("/administration/members?intent=payer&record=1");
    const f = await screen.findByTestId("fiche-membre");
    expect(within(f).getByRole("form", { name: "Marquer la cotisation payée" })).toBeInTheDocument();
    cleanup();
    stub({ membre: fiche({ a_regler: null }) });
    const router = renderPage("/administration/members?intent=payer&record=1");
    const g = await screen.findByTestId("fiche-membre");
    expect(within(g).queryByRole("form", { name: "Marquer la cotisation payée" })).toBeNull();
    expect(within(g).queryByRole("button", { name: "Marquer payée" })).toBeNull();
    await waitFor(() => expect(router.state.location.search).toBe("?record=1"));
  });

  it("?intent=registre ouvre « Domicile et sortie » avec le domicile du membre", async () => {
    stub();
    renderPage("/administration/members?intent=registre&record=1");
    const f = await screen.findByTestId("fiche-membre");
    const form = within(f).getByRole("form", { name: "Domicile et sortie" });
    expect(within(form).getByLabelText(/Domicile/)).toHaveValue("Rue Exemple 1, 5000 Namur");
  });

  it("?intent=adresses amène sur la section « Adresses e-mail » : son titre prend le focus", async () => {
    stub();
    renderPage("/administration/members?intent=adresses&record=1");
    const f = await screen.findByTestId("fiche-membre");
    const titre = within(within(f).getByTestId("adresses")).getByRole("heading", { name: "Adresses e-mail" });
    await waitFor(() => expect(titre).toHaveFocus());
    expect(within(f).queryByRole("form", { name: GESTES })).toBeNull();
  });

  it("un geste inconnu de l'adresse n'ouvre rien", async () => {
    stub();
    renderPage("/administration/members?intent=supprimer&record=1");
    const f = await screen.findByTestId("fiche-membre");
    expect(within(f).queryByRole("form", { name: GESTES })).toBeNull();
  });

  it("un geste refusé par le serveur : l'alerte prend le focus", async () => {
    stub({ refus: { code: "invalid", messages: ["Date effective invalide."] } });
    renderPage("/administration/members?record=1");
    const f = await screen.findByTestId("fiche-membre");
    fireEvent.click(within(f).getByRole("button", { name: "Changer le type" }));
    fireEvent.click(within(within(f).getByRole("form", { name: "Changer le type" })).getByRole("button", { name: "Changer le type" }));
    const alerte = await within(f).findByRole("alert");
    expect(alerte).toHaveTextContent("Date effective invalide.");
    await waitFor(() => expect(alerte).toHaveFocus());
  });

  it("les adresses : ajouter, rendre principale et retirer après confirmation", async () => {
    const appels = stub();
    renderPage("/administration/members?record=1");
    const f = await screen.findByTestId("fiche-membre");
    const section = within(f).getByTestId("adresses");
    expect(within(section).getByText("Principale")).toBeInTheDocument();
    expect(within(section).getByText("En attente de confirmation")).toBeInTheDocument();

    fireEvent.change(within(section).getByLabelText("Ajouter une adresse"), { target: { value: "anna.quater@exemple.org" } });
    fireEvent.click(within(section).getByRole("button", { name: "Ajouter l'adresse" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(ecritures(appels)[0]!.url).toBe("/api/v1/my/administration/members/1/addresses");
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({ email: "anna.quater@exemple.org" });
    expect(await within(section).findByText("Lien de confirmation envoyé à anna.quater@exemple.org.")).toBeInTheDocument();

    fireEvent.click(within(section).getByRole("button", { name: /^Rendre principale\s?: anna\.bis@exemple\.org$/ }));
    const conf = within(section).getByRole("group", { name: "Rendre principale" });
    expect(within(conf).getByRole("button", { name: "Rendre principale" })).toHaveFocus();
    fireEvent.click(within(conf).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(within(section).getByRole("button", { name: /^Rendre principale\s?: anna\.bis/ })).toHaveFocus());
    expect(ecritures(appels)).toHaveLength(1);

    fireEvent.click(within(section).getByRole("button", { name: /^Retirer\s?anna\.ter@exemple\.org$/ }));
    fireEvent.click(within(within(section).getByRole("group", { name: "Retirer l'adresse" })).getByRole("button", { name: "Retirer l'adresse" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(2));
    expect(ecritures(appels)[1]).toMatchObject({ url: "/api/v1/my/administration/members/1/addresses/32", method: "DELETE" });
    expect(await within(section).findByText("anna.ter@exemple.org est retirée.")).toBeInTheDocument();
  });

  it("une adresse refusée : le message du serveur, à côté du champ", async () => {
    stub({ refus: { code: "invalid", messages: ["E-mail n'est pas valide"], champs: { email: ["E-mail n'est pas valide"] } } });
    renderPage("/administration/members?record=1");
    const f = await screen.findByTestId("fiche-membre");
    const section = within(f).getByTestId("adresses");
    const champ = within(section).getByLabelText("Ajouter une adresse");
    fireEvent.change(champ, { target: { value: "pas-une-adresse" } });
    fireEvent.click(within(section).getByRole("button", { name: "Ajouter l'adresse" }));
    expect(await within(section).findByRole("alert")).toHaveTextContent("E-mail n'est pas valide");
    expect(champ).toHaveAttribute("aria-invalid", "true");
    await waitFor(() => expect(champ).toHaveFocus());
  });

  it("un renvoi refusé s'annonce sans marquer le champ d'ajout", async () => {
    stub({ refus: { code: "invalid", messages: ["Trop de liens envoyés, réessaie plus tard."] } });
    renderPage("/administration/members?record=1");
    const f = await screen.findByTestId("fiche-membre");
    const section = within(f).getByTestId("adresses");
    fireEvent.click(within(section).getByRole("button", { name: /^Renvoyer le lien/ }));
    expect(await within(section).findByRole("alert")).toHaveTextContent("Trop de liens envoyés");
    const champ = within(section).getByLabelText("Ajouter une adresse");
    expect(champ).not.toHaveAttribute("aria-invalid");
    expect(champ.getAttribute("aria-describedby")).not.toMatch(/refus/);
  });

  it("« Voir tous les membres » remet les filtres et pose le focus sur « Tous », jamais sur la page", async () => {
    stub({
      listePour: (url) =>
        url.includes("membership_type=") ? { ...LISTE, filtres: { membership_type: "effectif", fee_status: null }, lignes: [], total: 0 } : LISTE,
    });
    const router = renderPage("/administration/members?membership_type=effectif");
    fireEvent.click(await screen.findByRole("link", { name: "Voir tous les membres" }));
    await waitFor(() => expect(router.state.location.search).not.toMatch(/membership_type/));
    const tous = within(screen.getByRole("navigation", { name: "Filtrer par type" })).getByRole("link", { name: /^Tous/ });
    await waitFor(() => expect(tous).toHaveFocus());
    await screen.findByTestId("tableau");
    expect(document.activeElement).toBe(tous);
  });

  it("une personne qui a un compte gère ses adresses elle-même : ni ajout, ni retrait, ni principale ici, et l'écran dit pourquoi", async () => {
    stub({
      membre: fiche({
        compte: true,
        adresses: {
          refus: { code: "compte_gere_par_la_personne", message: "Cette personne a un compte My Semisto : elle gère elle-même ses adresses, depuis « Mon compte »." },
          principale: "anna1@exemple.org",
          secondaires: [{ id: 31, email: "anna.bis@exemple.org", confirmee: true }],
        },
      }),
    });
    renderPage("/administration/members?record=1");
    const f = await screen.findByTestId("fiche-membre");
    const section = within(f).getByTestId("adresses");
    expect(within(section).getByTestId("adresses-refus")).toHaveTextContent(/depuis « Mon compte »/);
    expect(within(section).getByText("anna.bis@exemple.org")).toBeInTheDocument();
    expect(within(section).queryByRole("button")).toBeNull();
    expect(within(section).queryByLabelText("Ajouter une adresse")).toBeNull();
  });

  // ── Ce que la page v1 `administratio/members` montrait (redirigée vers cet écran) ──

  it("la barre dit que l'exercice n'est pas lu ici, mais la structure se choisit et les filtres la gardent", async () => {
    const deux = { ...LISTE, contexte: { ...LISTE.contexte, structures: [{ id: 1, nom: "Semisto ASBL" }, { id: 2, nom: "Yggdrasil ASBL" }], structure: { id: 2, nom: "Yggdrasil ASBL" } } };
    stub({ liste: deux });
    renderPage("/administration/members?structure_id=2");
    await screen.findByTestId("tableau");
    expect(screen.getByTestId("exercice")).toHaveTextContent("Non filtré ici");
    expect(screen.getByTestId("structure")).toHaveTextContent("Filtre de cet écran");
    expect(screen.getByTestId("structure")).not.toHaveTextContent("Non filtré ici");
    // Les pastilles de type et de cotisation conservent la structure choisie.
    const type = within(screen.getByRole("navigation", { name: "Filtrer par type" }));
    expect(type.getByRole("link", { name: /^Tous/ })).toHaveAttribute("href", "/administration/members?structure_id=2");
    expect(type.getByRole("link", { name: "Effectif 1" })).toHaveAttribute("href", "/administration/members?structure_id=2&membership_type=effectif");
    expect(within(screen.getByRole("navigation", { name: "Filtrer par cotisation" })).getByRole("link", { name: "À régler 1" })).toHaveAttribute(
      "href",
      "/administration/members?structure_id=2&fee_status=pending",
    );
  });

  it("une structure seule n'a pas de sélecteur ; plusieurs en ont un", async () => {
    stub();
    renderPage("/administration/members");
    await screen.findByTestId("tableau");
    expect(within(screen.getByTestId("structure")).queryByRole("button")).toBeNull();
    cleanup();
    vi.unstubAllGlobals();
    stub({ liste: { ...LISTE, contexte: { ...LISTE.contexte, structures: [{ id: 1, nom: "Semisto ASBL" }, { id: 2, nom: "Yggdrasil ASBL" }] } } });
    renderPage("/administration/members");
    await screen.findByTestId("tableau");
    expect(within(screen.getByTestId("structure")).getByRole("button")).toBeInTheDocument();
  });

  it("la cotisation créée mais non envoyée dit « À régler » sans « Demande envoyée » ; le rappel déjà parti est daté", async () => {
    const attente = ligne(3, { member: "Cora Exemple", fee: { cle: "pending", libelle: "À régler", demande_le: null, payee_le: null, rappel_le: null } });
    const envoyee = ligne(4, { member: "Dan Exemple", fee: { cle: "pending", libelle: "À régler", demande_le: "2026-07-18", payee_le: null, rappel_le: "2026-08-02" } });
    const offerte = ligne(5, { member: "Eva Exemple", fee: { cle: "offered", libelle: "Offerte jusqu'au 31 déc. 2026", demande_le: null, payee_le: null, rappel_le: null }, fee_due: null });
    stub({ liste: { ...LISTE, lignes: [attente, envoyee, offerte], total: 3 } });
    renderPage("/administration/members");
    await screen.findByTestId("tableau");
    const [a, b, o] = screen.getAllByTestId("rangee");
    expect(within(a!).getByText("À régler")).toBeInTheDocument();
    expect(within(a!).queryByText(/Demande envoyée/)).toBeNull();
    expect(within(a!).queryByText(/Payée le/)).toBeNull();
    expect(within(b!).getByText("Demande envoyée le 18/07/2026")).toBeInTheDocument();
    expect(within(b!).getByText("Rappel envoyé le 02/08/2026")).toBeInTheDocument();
    expect(within(o!).getByText("Offerte jusqu'au 31 déc. 2026")).toBeInTheDocument();
  });

  it("le rappel : jamais proposé sans cotisation à régler ; une fois parti, la confirmation le dit", async () => {
    stub({ membre: fiche({ a_regler: null, cotisation: { cle: "current", libelle: "En ordre" } }) });
    renderPage("/administration/members?record=1");
    const f = await screen.findByTestId("fiche-membre");
    expect(within(f).queryByRole("button", { name: "Envoyer un rappel" })).toBeNull();
    expect(within(f).queryByRole("button", { name: "Marquer payée" })).toBeNull();
    cleanup();
    vi.unstubAllGlobals();
    stub({ membre: fiche({ a_regler: { ...fiche().a_regler!, rappel_le: "2026-08-02" } }) });
    renderPage("/administration/members?record=1");
    const g = await screen.findByTestId("fiche-membre");
    fireEvent.click(within(g).getByRole("button", { name: "Envoyer un rappel" }));
    expect(within(g).getByRole("form", { name: "Envoyer un rappel" }).textContent).toMatch(/Un rappel a déjà été envoyé le 02\/08\/2026/);
  });

  it("la liste filtrée sans résultat le dit ; un hub sans membre invite à en ajouter", async () => {
    stub({ liste: { ...LISTE, lignes: [], total: 0, aucun: true } });
    renderPage("/administration/members");
    expect(await screen.findByTestId("liste-vide")).toHaveTextContent("Aucun membre pour l'instant");
    cleanup();
    vi.unstubAllGlobals();
    stub({ liste: { ...LISTE, lignes: [], total: 0, filtres: { membership_type: "effectif", fee_status: null } } });
    renderPage("/administration/members?membership_type=effectif");
    expect(await screen.findByTestId("liste-vide")).toHaveTextContent("Aucun membre ne correspond à ces filtres.");
  });
});
