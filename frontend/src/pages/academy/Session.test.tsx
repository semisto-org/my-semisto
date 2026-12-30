import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { RegistrationDetails, PageSession } from "../../api/academySession";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { dates, euros as eurosRaw } from "./Session";
import { waitFocus } from "../../test/waitFor";

// toHaveTextContent ramène les espaces insécables à une espace simple.
const euros = (c: number) => eurosRaw(c).replace(/\s/g, " ");

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const registered = (id: number, name: string, x: Partial<RegistrationDetails> = {}, p: Partial<RegistrationDetails["paiement"]> = {}): RegistrationDetails => ({
  id, participant_id: id + 1000, nom: name, fiche: `/participants/${id}/edit`, statut: "registered", statut_libelle: "Inscrit",
  email: null, telephone: null, covoiturage: null, photos: false, tarif: null, promo: null, question: null, reponse: null,
  paiement: { etat: "unpaid", libelle: "Rien reçu", attente_jours: null, place_liberee: false, echeance_en_retard: false, paye_cents: 0, du_cents: 30000, lien_ouvert: null, trop_percu_cents: 0, ...p },
  echeancier: null,
  ...x,
});

const tab = (key: string, label: string, url: string, account: number | null = null, balance_cents: number | null = null) => ({ cle: key, libelle: label, url, compte: account, solde_cents: balance_cents });

const PAGE: PageSession = {
  id: 4,
  lecture: false,
  session: {
    projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "open", libelle: "Inscriptions ouvertes" },
    type: { id: 2, nom: "Formation longue", couleur: "#3B82F6", url: "/app/academy/types/2/sessions" },
    du: "2027-01-09", au: "2027-06-13", lieu: "Les 4 Sources", animateurs: ["Fanny Exemple", "Marc Exemple"], annulee: false, jour_j: null,
  },
  onglets: [
    tab("overview", "Aperçu", "/app/academy/sessions/4/overview"),
    tab("inscrits", "Inscrit·es", "/app/academy/sessions/4"),
    tab("tasks", "Tâches", "/app/academy/sessions/4/tasks", 3),
    tab("finances", "Bilan", "/participant_lists/4/finances", null, 125000),
  ],
  reglages: "/app/academy/sessions/4/settings",
  places: { prises: 2, capacite: 20, libres: 18, en_attente_acompte: 1 },
  prix: { base_cents: 145000, acompte_cents: 30000, tva: null, autres_tarifs: 0, packs: 1, modifier: "/app/academy/sessions/4/pricing" },
  resume: { inscriptions: 5, confirmees: 1, a_confirmer: 2, liste_attente: 1, encaisse_cents: 175000, attendu_cents: 435000, reste_cents: 260000, reste_partiel: 1, reste_sans_paiement: 1 },
  inscriptions: [
    registered(
      101, "Alice EXEMPLE",
      { statut: "confirmed", statut_libelle: "Confirmé", email: "alice@exemple.org", telephone: "+32 470 00 00 00", photos: true,
        covoiturage: { cle: "offering", libelle: "Propose une place", depart: "Namur" } },
      { etat: "settled", libelle: "Soldé", paye_cents: 145000, du_cents: 145000, method: { key: "bancontact", label: "Bancontact", received_on: "2026-12-18" } },
    ),
    registered(
      102, "Bruno EXEMPLE",
      { promo: { code: "AMIS10", remise_cents: 14500, avant_cents: 145000 }, reponse: "Un verger", question: "Ton jardin ?",
        echeancier: { echeances: [
          { id: 1, libelle: "Acompte", montant_cents: 30000, echeance: "2026-11-01", etat: "paid", payee: true, etat_libelle: "Payée", unmarkable: true },
          { id: 2, libelle: "Solde", montant_cents: 100500, echeance: "2026-12-01", etat: "overdue", payee: false, etat_libelle: "En retard", unmarkable: false },
        ], reste_cents: 100500, total_cents: 130500,
        retard: { en_retard_cents: 100500, echeances: 1, depuis: "2026-12-01", jours: 15, relances: 2, derniere_relance: "2026-12-11", prochaine_relance: "2026-12-18", relance_coupee: false } } },
      { etat: "partial", libelle: "Acompte reçu", paye_cents: 30000, du_cents: 130500, echeance_en_retard: true, method: { key: "transfer", label: "Virement", received_on: "2026-11-02" } },
    ),
  ],
  a_traiter: [registered(103, "Carla EXEMPLE", {}, { attente_jours: 40, place_liberee: true })],
  liste_attente: [registered(104, "Dora EXEMPLE", { statut: "waitlist", statut_libelle: "Liste d'attente" })],
  annulees: [registered(105, "Emile EXEMPLE", { statut: "cancelled", statut_libelle: "Annulé" }, { etat: "refund_due", libelle: "À rembourser", paye_cents: 30000, du_cents: 0 })],
  jours_a_traiter: 30,
  inscription_publique: { mode: "open", mode_libelle: "Ouverte", lien: "http://exemple.org/inscription/abc", apercu: "/inscription/abc" },
  emails_auto: { prevus: [{ genre: "reminder", libelle: "Rappel de séance", date: "2027-01-07" }], url: "/participant_lists/4/emails" },
  formulaire: {
    tarifs: [{ id: 31, libelle: "Participation" }, { id: 32, libelle: "Tarif réduit" }],
    statuts: [
      { cle: "registered", libelle: "Inscrit" }, { cle: "confirmed", libelle: "Confirmé" },
      { cle: "waitlist", libelle: "Liste d'attente" }, { cle: "cancelled", libelle: "Annulé" },
    ],
    genres_paiement: [{ cle: "deposit", libelle: "Acompte" }, { cle: "balance", libelle: "Solde" }, { cle: "full", libelle: "Total" }],
    payment_methods: [{ key: "transfer", label: "Virement" }, { key: "cash", label: "Espèces" }, { key: "bancontact", label: "Bancontact" }, { key: "other", label: "Autre" }],
    plan_reminder_days: { before: 7, after: 3 },
    plan_cc_email: "formations@exemple.org",
  },
};

type Writing = { methode: string; url: string; corps: unknown };
let writings: Writing[] = [];
let writingAnswer: (e: Writing) => [unknown, number] = () => [{}, 200];

function stub(status = 200, page: PageSession = PAGE) {
  const calls: string[] = [];
  writings = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push(url);
      const method = init?.method ?? "GET";
      if (method !== "GET") {
        const e = { methode: method, url: url.replace(/^.*\/api\/v1/, ""), corps: init?.body ? JSON.parse(String(init.body)) : null };
        writings.push(e);
        const [body, s] = writingAnswer(e);
        return Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      }
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      // Après une écriture, la page relue diffère (comme en vrai) : le focus attend cette relecture.
      const reread = writings.length ? { ...page, resume: { ...page.resume, inscriptions: page.resume.inscriptions + writings.length } } : page;
      if (url.endsWith("/funnel"))
        return ok({ configured: false, since: "2026-11-01", form_tracked_since: "2026-12-17", registrations: { total: 5, online: 4 }, page: null, form: null, sources: [], error: null });
      if (url.includes("/my/academy/sessions/")) return status === 200 ? ok({ academy_session: reread }) : ok({ error: { code: "not_found" } }, status);
      return ok({});
    }),
  );
  return calls;
}

function renderPage(entry = "/academy/sessions/4") {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: [entry] })} />
    </QueryClientProvider>,
  );
}

const menuAction = (row: HTMLElement, name: string, action: string) => {
  fireEvent.click(within(row).getByRole("button", { name: `Plus de gestes pour ${name}` }));
  fireEvent.click(within(row).getByRole("menuitem", { name: action }));
};
const rowsOf = async (group = "inscriptions") => within(await screen.findByTestId(group)).getAllByTestId("inscrit");
const filter = (name: RegExp) => screen.getByRole("button", { name: name });

describe("Academy, page d'une session (Inscrit·es)", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    writingAnswer = () => [{}, 200];
  });

  it("l'en-tête, le fil d'Ariane et les onglets : Inscrit·es ici, le reste en v1", async () => {
    const calls = stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Concevoir sa forêt comestible" })).toBeInTheDocument();
    expect(calls.some((u) => u.endsWith("/api/v1/my/academy/sessions/4"))).toBe(true);

    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Academy" })).toHaveAttribute("href", "/academy");

    expect(screen.getByTestId("parcours")).toHaveTextContent("Étape 2 sur 5 : inscriptions");
    expect(screen.getByText("9 janvier au 13 juin 2027, Les 4 Sources, avec Fanny Exemple et Marc Exemple")).toBeInTheDocument();
    expect(screen.getByTestId("prix")).toHaveTextContent("2 places prises sur 20");

    const tabs = screen.getByRole("navigation", { name: "Pages de la session" });
    expect(within(tabs).getByRole("link", { name: "Participant·es" })).toHaveAttribute("aria-current", "page");
    expect(within(tabs).getByRole("link", { name: "Participant·es" })).toHaveAttribute("href", "/academy/sessions/4");
    expect(within(tabs).getByRole("link", { name: "Vue d'ensemble" })).toHaveAttribute("href", "/academy/sessions/4/overview");
    expect(within(tabs).getByRole("link", { name: "Organisation" })).toHaveAttribute("href", "/academy/sessions/4/tasks");
    expect(within(tabs).getByRole("link", { name: "Argent" })).toHaveAttribute("href", "/participant_lists/4/finances");
    expect(within(tabs).getByRole("link", { name: "Réglages" })).toHaveAttribute("href", "/academy/sessions/4/settings");
  });

  it("le salon de la session s'ouvre dans la Messagerie ; plusieurs salons se nomment ; aucun, pas de bouton", async () => {
    stub(200, { ...PAGE, session: { ...PAGE.session, salons: [{ nom: "Groupe Focus", url: "/app/messaging/channel/77" }] } });
    renderPage();
    expect(await screen.findByRole("link", { name: "Salon de la session" })).toHaveAttribute("href", "/messaging/channel/77");
    cleanup();

    stub(200, {
      ...PAGE,
      session: { ...PAGE.session, salons: [{ nom: "Groupe Focus", url: "/app/messaging/channel/77" }, { nom: "Coulisses", url: "/app/messaging/channel/78" }] },
    });
    renderPage();
    expect(await screen.findByRole("link", { name: "Salon « Coulisses »" })).toHaveAttribute("href", "/messaging/channel/78");
    cleanup();

    stub();
    renderPage();
    await screen.findByRole("heading", { level: 1, name: "Concevoir sa forêt comestible" });
    expect(screen.queryByTestId("session-salon")).toBeNull();
  });

  it("le prix, et les filtres qui comptent ce qui attend un geste", async () => {
    stub();
    renderPage();
    expect(await screen.findByTestId("prix")).toHaveTextContent(`${euros(145000)} · acompte ${euros(30000)} · 1 pack`);
    expect(screen.getByRole("link", { name: "Modifier le prix" })).toHaveAttribute("href", "/academy/sessions/4/pricing");
    const filters = within(screen.getByRole("group", { name: "Filtrer les inscriptions" })).getAllByRole("button");
    // À encaisser : 1 005 € de Bruno et 300 € de Carla.
    expect(filters.map((f) => f.textContent?.replace(/\s/g, " "))).toEqual(["Toutes 3", "À confirmer 2", `À encaisser 2 · ${euros(130500)}`, "À traiter 1", "Liste d'attente 1"]);
    expect(filters[0]).toHaveAttribute("aria-pressed", "true");

    fireEvent.click(filter(/^À confirmer/));
    expect((await rowsOf()).map((l) => l.querySelector("[data-name]")?.textContent)).toEqual(["Bruno EXEMPLE", "Carla EXEMPLE"]);
    expect(filter(/^À confirmer/)).toHaveAttribute("aria-pressed", "true");
  });

  it("un filtre vide le dit ; sans liste d'attente ni ligne à traiter, ces filtres n'existent pas", async () => {
    stub(200, { ...PAGE, inscriptions: [PAGE.inscriptions[0]!], a_traiter: [], liste_attente: [] });
    renderPage();
    await rowsOf();
    expect(screen.queryByRole("button", { name: /^(Liste d'attente|À traiter)/ })).toBeNull();
    fireEvent.click(filter(/^À encaisser 0/));
    expect(screen.getByText("Personne ici pour le moment.")).toBeInTheDocument();
  });

  it("une ligne : qui, le moyen de paiement en icône et en mots, où en est l'argent", async () => {
    stub();
    renderPage();
    const [alice, bruno] = (await rowsOf()) as [HTMLElement, HTMLElement];
    expect(within(alice).getByRole("link", { name: "Alice EXEMPLE" })).toHaveAttribute("href", "/participants/101/edit");
    expect(within(alice).getByRole("link", { name: "Écrire à alice@exemple.org" })).toHaveAttribute("href", "mailto:alice@exemple.org");
    expect(within(alice).getByRole("link", { name: "Appeler le +32 470 00 00 00" })).toHaveAttribute("href", "tel:+32470000000");
    expect(alice).toHaveTextContent("Covoiturage : propose une place (Namur)");
    expect(within(alice).getByTestId("statut")).toHaveTextContent("Confirmé");
    expect(within(alice).getByTestId("montants").textContent?.replace(/\s/g, " ")).toBe(euros(145000));
    expect(within(alice).getByTestId("moyen")).toHaveTextContent("Bancontact · 18 déc.");
    expect(within(alice).queryByTestId("alerte-paiement")).toBeNull();

    expect(within(bruno).getByTestId("statut")).toHaveTextContent("À confirmer");
    expect(bruno).toHaveTextContent(`Code AMIS10 : −${euros(14500)}`);
    expect(bruno).toHaveTextContent("« Un verger »");
    expect(within(bruno).getByTestId("montants")).toHaveTextContent(`${euros(30000)} sur ${euros(130500)}`);
    expect(within(bruno).getByTestId("moyen")).toHaveTextContent("Virement · 1 échéance sur 2");
    expect(within(bruno).getByTestId("alerte-paiement")).toHaveTextContent(`${euros(100500)} en retard de 15 jours`);
  });

  it("le moyen choisi, l'argent pas encore là, le refus de photo, un pack et une gratuité se lisent", async () => {
    stub(200, {
      ...PAGE,
      inscriptions: [
        registered(111, "Gil EXEMPLE", { photo_refused: true }, { method: { key: "transfer", label: "Virement", received_on: null }, attente_jours: 3 }),
        registered(112, "Hana EXEMPLE", {}, { etat: "covered", libelle: "Payé par Alice EXEMPLE" }),
        registered(113, "Ivo EXEMPLE", {}, { etat: "free", libelle: null, du_cents: 0 }),
        registered(114, "Jo EXEMPLE"),
      ],
    });
    renderPage();
    const [gil, hana, ivo, jo] = (await rowsOf()) as HTMLElement[];
    expect(gil).toHaveTextContent("Virement choisi, pas encore reçu");
    expect(gil).toHaveTextContent("Attendu depuis 3 jours");
    expect(gil).toHaveTextContent("Ne pas photographier");
    expect(hana).toHaveTextContent("Payé par Alice EXEMPLE");
    expect(hana).not.toHaveTextContent("photographier");
    expect(within(hana!).getByRole("button", { name: "Confirmer l'inscription de Hana EXEMPLE" })).toBeInTheDocument();
    expect(ivo).toHaveTextContent("Gratuit");
    expect(jo).toHaveTextContent("Rien reçu");
  });

  it("à traiter, liste d'attente, annulées repliées avec leurs remboursements", async () => {
    stub();
    renderPage();
    const carla = (await rowsOf())[2]!;
    expect(carla).toHaveTextContent("Attendu depuis 40 jours");
    expect(carla).toHaveTextContent("Place libérée");
    fireEvent.click(filter(/^À traiter/));
    expect(screen.getByText(/Rien reçu depuis plus de 30 jours/)).toBeInTheDocument();
    expect(await rowsOf()).toHaveLength(1);
    fireEvent.click(filter(/^Liste d'attente/));
    const dora = (await rowsOf())[0]!;
    expect(dora).toHaveTextContent("Dora EXEMPLE");
    expect(dora).toHaveTextContent("Rien à payer pour l'instant");
    expect(within(dora).queryByRole("button", { name: /^Encaisser/ })).toBeNull();

    const cancelled = screen.getByTestId("annulees");
    expect(cancelled).not.toHaveAttribute("open");
    expect(within(cancelled).getByText("1 inscription annulée")).toBeInTheDocument();
    expect(cancelled).toHaveTextContent("1 à rembourser");
    fireEvent.click(within(cancelled).getByText("1 inscription annulée"));
    expect(cancelled).toHaveAttribute("open");
  });

  it("le lien d'inscription publique et ce qui partira tout seul", async () => {
    stub();
    renderPage();
    const block = await screen.findByTestId("inscription-publique");
    expect(block).toHaveTextContent("ouverte");
    expect(within(block).getByRole("link", { name: "Voir le formulaire" })).toHaveAttribute("href", "/inscription/abc");
    const emails = screen.getByTestId("emails-auto");
    expect(emails).toHaveTextContent("Rappel de séance · 7 janv.");
    expect(within(emails).getByRole("link", { name: "Voir les e-mails" })).toHaveAttribute("href", "/participant_lists/4/emails");
  });

  it("en lecture seule : ni Réglages ni « Modifier le prix »", async () => {
    stub(200, { ...PAGE, lecture: true, reglages: null, prix: { ...PAGE.prix, modifier: null } });
    renderPage();
    await screen.findByRole("heading", { level: 1 });
    expect(screen.queryByRole("link", { name: "Réglages" })).toBeNull();
    expect(screen.queryByRole("link", { name: "Modifier le prix" })).toBeNull();
  });

  it("introuvable ou interdit : un message, aucune donnée", async () => {
    stub(404);
    renderPage();
    expect(await screen.findByText("Cette session est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
    expect(screen.queryByTestId("inscrit")).toBeNull();
  });

  it("une erreur serveur propose de réessayer", async () => {
    stub(500);
    renderPage();
    expect(await screen.findByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });

  it("les dates et les montants, sans tiret cadratin", () => {
    expect(dates("2027-01-09", "2027-01-09")).toBe("9 janvier 2027");
    expect(dates("2027-01-09", "2027-01-10")).toBe("9 au 10 janvier 2027");
    expect(dates(null, null)).toBeNull();
    expect(eurosRaw(145000)).toBe("1\u202f450\u00a0€");
    expect(eurosRaw(1250)).toBe("12,50\u00a0€");
  });

  // ── A2b : les gestes ────────────────────────────────────────────────────

  it("inscrire quelqu'un : le formulaire v1, envoyé au point existant, puis annoncé", async () => {
    stub();
    writingAnswer = () => [{ participant: { recording_id: 120 } }, 201];
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Inscrire quelqu'un" }));
    const form = screen.getByRole("form", { name: "Inscrire quelqu'un à la main" });
    fireEvent.change(within(form).getByLabelText("Prénom"), { target: { value: "Hugo" } });
    fireEvent.change(within(form).getByLabelText("Nom"), { target: { value: "Exemple" } });
    fireEvent.change(within(form).getByLabelText("E-mail"), { target: { value: "hugo@exemple.org" } });
    fireEvent.change(within(form).getByLabelText("Tarif"), { target: { value: "32" } });
    fireEvent.change(within(form).getByLabelText("Statut"), { target: { value: "confirmed" } });
    fireEvent.click(within(form).getByRole("button", { name: "Inscrire" }));
    await waitFor(() => expect(writings).toHaveLength(1));
    expect(writings[0]).toEqual({
      methode: "POST",
      url: "/participant_lists/4/participants",
      corps: { first_name: "Hugo", last_name: "Exemple", email: "hugo@exemple.org", participant_category_id: 32, status: "confirmed" },
    });
    await waitFor(() => expect(screen.queryByRole("form", { name: "Inscrire quelqu'un à la main" })).toBeNull());
    expect(await screen.findByText("Hugo Exemple est inscrit·e.")).toBeInTheDocument();
    // La nouvelle ligne n'est pas dans la page relue du test : le focus revient au bouton, jamais au corps.
    await waitFocus("button", { name: "Inscrire quelqu'un" });
  });

  it("« Annuler » referme le formulaire et rend le focus au bouton", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Inscrire quelqu'un" }));
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFocus("button", { name: "Inscrire quelqu'un" });
    expect(screen.queryByRole("form", { name: "Inscrire quelqu'un à la main" })).toBeNull();
  });

  it("un doublon d'inscription se dit en français, le formulaire reste ouvert", async () => {
    stub();
    writingAnswer = () => [{ error: { code: "participant_already_registered" } }, 422];
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Inscrire quelqu'un" }));
    const form = screen.getByRole("form", { name: "Inscrire quelqu'un à la main" });
    fireEvent.change(within(form).getByLabelText("E-mail"), { target: { value: "alice@exemple.org" } });
    fireEvent.click(within(form).getByRole("button", { name: "Inscrire" }));
    expect(await within(form).findByRole("alert")).toHaveTextContent("Cette personne est déjà inscrite à la session.");
  });

  it("confirmer d'un clic quand c'est payé ; les autres statuts sont dans « ··· »", async () => {
    const paid = { ...PAGE.inscriptions[0]!, statut: "registered" as const };
    stub(200, { ...PAGE, inscriptions: [paid, PAGE.inscriptions[1]!] });
    renderPage();
    const [alice, bruno] = (await rowsOf()) as [HTMLElement, HTMLElement];
    expect(within(bruno).queryByRole("button", { name: /^Confirmer/ })).toBeNull();
    fireEvent.click(within(alice).getByRole("button", { name: "Confirmer l'inscription de Alice EXEMPLE" }));
    await waitFor(() => expect(writings).toEqual([{ methode: "PATCH", url: "/participants/101", corps: { status: "confirmed" } }]));
    expect(await screen.findByText("Alice EXEMPLE : Confirmé.")).toBeInTheDocument();

    menuAction(bruno, "Bruno EXEMPLE", "Mettre en liste d'attente");
    await waitFor(() => expect(writings.at(-1)).toEqual({ methode: "PATCH", url: "/participants/102", corps: { status: "waitlist" } }));
    expect(await screen.findByText("Bruno EXEMPLE : En attente d'une place.")).toBeInTheDocument();
    await waitFocus("link", { name: "Bruno EXEMPLE" });
  });

  it("la ligne qui quitte le filtre ouvert : le geste s'annonce et le focus va au filtre", async () => {
    const paid = { ...PAGE.inscriptions[0]!, statut: "registered" as const };
    const before: PageSession = { ...PAGE, inscriptions: [paid, PAGE.inscriptions[1]!] };
    const calls = stub(200, before);
    const read = globalThis.fetch;
    vi.stubGlobal("fetch", (url: string, init?: RequestInit) =>
      writings.length && url.includes("/my/academy/sessions/4") && !url.endsWith("/funnel") ? Promise.resolve(new Response(JSON.stringify({ academy_session: PAGE }))) : read(url, init),
    );
    renderPage();
    await rowsOf();
    expect(calls.length).toBeGreaterThan(0);
    fireEvent.click(filter(/^À confirmer 3/));
    const button = screen.getByRole("button", { name: "Confirmer l'inscription de Alice EXEMPLE" });
    button.focus();
    fireEvent.click(button);
    expect(await screen.findByText("Alice EXEMPLE : Confirmé.")).toBeInTheDocument();
    await waitFocus("button", { name: "À confirmer 2" });
  });

  it("annuler une inscription demande une confirmation ; « Garder » ne change rien", async () => {
    stub();
    renderPage();
    const bruno = (await rowsOf())[1]!;
    menuAction(bruno, "Bruno EXEMPLE", "Annuler l'inscription");
    const group = () => within(bruno).getByRole("group", { name: /^Annuler l'inscription de Bruno EXEMPLE \? 300\s€ seront à rembourser\./ });
    expect(within(group()).getByRole("button", { name: "Oui, annuler" })).toHaveFocus();
    fireEvent.click(within(group()).getByRole("button", { name: "Garder" }));
    expect(within(bruno).getByRole("button", { name: "Plus de gestes pour Bruno EXEMPLE" })).toHaveFocus();
    expect(writings).toHaveLength(0);

    menuAction(bruno, "Bruno EXEMPLE", "Annuler l'inscription");
    fireEvent.click(within(group()).getByRole("button", { name: "Oui, annuler" }));
    await waitFor(() => expect(writings).toEqual([{ methode: "PATCH", url: "/participants/102", corps: { status: "cancelled" } }]));
    await waitFocus("link", { name: "Bruno EXEMPLE" });
  });

  it("si la personne va ailleurs pendant le geste, le focus ne lui est pas repris", async () => {
    stub();
    renderPage();
    menuAction((await rowsOf())[1]!, "Bruno EXEMPLE", "Mettre en liste d'attente");
    const elsewhere = screen.getByRole("button", { name: "Inscrire quelqu'un" });
    elsewhere.focus();
    expect(await screen.findByText("Bruno EXEMPLE : En attente d'une place.")).toBeInTheDocument();
    await new Promise((r) => setTimeout(r, 100));
    expect(elsewhere).toHaveFocus();
  });

  it("encaisser : le montant proposé, comment il est arrivé, un seul appel, puis la boîte se ferme", async () => {
    stub();
    writingAnswer = () => [{ payment: { id: 77 } }, 201];
    renderPage();
    const bruno = (await rowsOf())[1]!;
    fireEvent.click(within(bruno).getByRole("button", { name: "Encaisser pour Bruno EXEMPLE" }));
    const box = within(bruno).getByRole("dialog", { name: "Encaisser un paiement de Bruno EXEMPLE" });
    const amount = within(box).getByLabelText("Montant reçu (€)");
    expect(amount).toHaveValue("1005");
    expect(amount).toHaveFocus();
    expect(within(box).getAllByRole("radio").map((r) => (r as HTMLInputElement).value)).toEqual(["transfer", "cash", "bancontact", "other"]);
    expect(within(box).getByRole("radio", { name: "Virement" })).toBeChecked();
    fireEvent.change(amount, { target: { value: "250,50" } });
    fireEvent.click(within(box).getByRole("radio", { name: "Espèces" }));
    fireEvent.click(within(box).getByRole("button", { name: "Enregistrer le paiement" }));
    await waitFor(() =>
      expect(writings).toEqual([{ methode: "POST", url: "/payments", corps: { participant_id: 1102, amount_cents: 25050, kind: "balance", status: "paid", payment_method: "cash" } }]),
    );
    expect(await screen.findByText(/encaissés pour Bruno EXEMPLE\./)).toBeInTheDocument();
    await waitFor(() => expect(within(bruno).queryByRole("dialog")).toBeNull());
  });

  it("encaisser : le genre suit le montant, Échap et un clic dehors ferment", async () => {
    stub();
    writingAnswer = () => [{ payment: { id: 78 } }, 201];
    renderPage();
    const carla = (await rowsOf())[2]!;
    const button = within(carla).getByRole("button", { name: "Encaisser pour Carla EXEMPLE" });
    fireEvent.click(button);
    fireEvent.keyDown(within(carla).getByRole("dialog"), { key: "Escape" });
    expect(within(carla).queryByRole("dialog")).toBeNull();
    expect(button).toHaveFocus();
    fireEvent.click(button);
    fireEvent.mouseDown(document.body);
    expect(within(carla).queryByRole("dialog")).toBeNull();

    fireEvent.click(button);
    fireEvent.change(within(carla).getByLabelText("Montant reçu (€)"), { target: { value: "100" } });
    fireEvent.click(within(carla).getByRole("button", { name: "Enregistrer le paiement" }));
    await waitFor(() => expect(writings.at(-1)).toMatchObject({ corps: { amount_cents: 10000, kind: "deposit" } }));
    await waitFor(() => expect(within(carla).queryByRole("dialog")).toBeNull());
    fireEvent.click(button);
    fireEvent.click(within(carla).getByRole("button", { name: "Enregistrer le paiement" }));
    await waitFor(() => expect(writings.at(-1)).toMatchObject({ corps: { amount_cents: 30000, kind: "full" } }));
  });

  it("un lien de paiement encore ouvert : encaisser à la main le signale, « Annuler le lien » le retire après confirmation", async () => {
    const page: PageSession = {
      ...PAGE,
      inscriptions: [PAGE.inscriptions[0]!, { ...PAGE.inscriptions[1]!, paiement: { ...PAGE.inscriptions[1]!.paiement, lien_ouvert: { id: 88, montant_cents: 100500 } } }],
    };
    stub(200, page);
    writingAnswer = (e) => (e.url === "/payments" ? [{ payment: { id: 77 } }, 201] : [{ payment: { id: 88, status: "cancelled" } }, 200]);
    renderPage();
    const bruno = within(await screen.findByTestId("inscriptions")).getAllByTestId("inscrit")[1]!;
    fireEvent.click(within(bruno).getByRole("button", { name: "Encaisser pour Bruno EXEMPLE" }));
    const panel = within(bruno).getByTestId("encaisser");
    const warning = within(panel).getByTestId("lien-ouvert");
    expect(warning).toHaveTextContent("Un lien de paiement est encore ouvert");
    expect(warning).toHaveTextContent(/1\s?005\s?€ payables en ligne/);

    fireEvent.click(within(panel).getByRole("button", { name: "Enregistrer le paiement" }));
    expect(await screen.findByText(/encaissés pour Bruno EXEMPLE\. Un lien de paiement est encore ouvert\./)).toBeInTheDocument();
    // Rien n'est annulé tout seul.
    expect(writings.map((e) => e.url)).toEqual(["/payments"]);

    fireEvent.click(within(warning).getByRole("button", { name: "Annuler le lien" }));
    const question = within(warning).getByRole("group", { name: /Annuler le lien de paiement de 1\s?005\s?€ pour Bruno EXEMPLE \?/ });
    await waitFor(() => expect(within(question).getByRole("button", { name: "Annuler le lien" })).toHaveFocus());
    fireEvent.click(within(question).getByRole("button", { name: "Garder le lien" }));
    await waitFor(() => expect(within(warning).getByRole("button", { name: "Annuler le lien" })).toHaveFocus());
    expect(writings).toHaveLength(1);

    fireEvent.click(within(warning).getByRole("button", { name: "Annuler le lien" }));
    fireEvent.click(within(warning).getByRole("group").querySelector("button")!);
    await waitFor(() => expect(writings.at(-1)).toEqual({ methode: "POST", url: "/payments/88/cancel", corps: null }));
    expect(await screen.findByText("Lien de paiement annulé pour Bruno EXEMPLE.")).toBeInTheDocument();
  });

  it("un trop-perçu (lien annulé payé quand même) se signale sur la ligne, à rembourser", async () => {
    const page: PageSession = {
      ...PAGE,
      inscriptions: [PAGE.inscriptions[0]!, { ...PAGE.inscriptions[1]!, paiement: { ...PAGE.inscriptions[1]!.paiement, etat: "settled", paye_cents: 60000, du_cents: 30000, trop_percu_cents: 30000 } }],
    };
    stub(200, page);
    renderPage();
    const rows = within(await screen.findByTestId("inscriptions")).getAllByTestId("inscrit");
    expect(within(rows[1]!).getByTestId("alerte-paiement")).toHaveTextContent(/Trop-perçu de 300\s?€ à rembourser/);
    expect(within(rows[0]!).queryByTestId("alerte-paiement")).toBeNull();
  });

  it("un lien qui ne s'annule pas (virement en route) : le refus se dit en français", async () => {
    const page: PageSession = {
      ...PAGE,
      inscriptions: [PAGE.inscriptions[0]!, { ...PAGE.inscriptions[1]!, paiement: { ...PAGE.inscriptions[1]!.paiement, lien_ouvert: { id: 88, montant_cents: 100500 } } }],
    };
    stub(200, page);
    writingAnswer = () => [{ error: { code: "transfer_in_flight" } }, 422];
    renderPage();
    const bruno = within(await screen.findByTestId("inscriptions")).getAllByTestId("inscrit")[1]!;
    fireEvent.click(within(bruno).getByRole("button", { name: "Encaisser pour Bruno EXEMPLE" }));
    const warning = within(bruno).getByTestId("lien-ouvert");
    fireEvent.click(within(warning).getByRole("button", { name: "Annuler le lien" }));
    fireEvent.click(within(warning).getByRole("group").querySelector("button")!);
    expect(await within(warning).findByRole("alert")).toHaveTextContent("La personne a déjà lancé un virement par ce lien");
  });

  it("encaisser : un montant vide ou illisible est refusé sur place", async () => {
    stub();
    renderPage();
    const alice = (await rowsOf())[0]!;
    menuAction(alice, "Alice EXEMPLE", "Encaisser un paiement");
    const amount = within(alice).getByLabelText("Montant reçu (€)");
    expect(amount).toHaveValue("");
    fireEvent.click(within(alice).getByRole("button", { name: "Enregistrer le paiement" }));
    expect(amount).toHaveFocus();
    expect(amount).toHaveAccessibleDescription("Indique un montant plus grand que zéro.");
    // « 1.234 » ne se lit pas (ni 1,23 € ni 1 234 €) : refusé sur place, comme au serveur.
    fireEvent.change(amount, { target: { value: "1.234" } });
    fireEvent.click(within(alice).getByRole("button", { name: "Enregistrer le paiement" }));
    expect(within(alice).getByRole("alert")).toBeInTheDocument();
    expect(writings).toHaveLength(0);
  });

  it("relancer l'acompte : sur une ligne qui l'attend, et le refus du jour se dit", async () => {
    stub();
    writingAnswer = () => [{ sent_to: "carla@exemple.org" }, 200];
    renderPage();
    const [alice, , carla] = (await rowsOf()) as [HTMLElement, HTMLElement, HTMLElement];
    menuAction(carla, "Carla EXEMPLE", "Relancer l'acompte");
    await waitFor(() => expect(writings).toEqual([{ methode: "POST", url: "/participants/103/remind_deposit", corps: null }]));
    expect(await screen.findByText("Relance envoyée à carla@exemple.org.")).toBeInTheDocument();

    writingAnswer = () => [{ error: { code: "deposit_reminder_already_today" } }, 409];
    menuAction(carla, "Carla EXEMPLE", "Relancer l'acompte");
    expect(await within(carla).findByRole("alert")).toHaveTextContent("Une relance est déjà partie aujourd'hui pour cette inscription.");

    fireEvent.click(within(alice).getByRole("button", { name: "Plus de gestes pour Alice EXEMPLE" }));
    expect(within(alice).queryByRole("menuitem", { name: "Relancer l'acompte" })).toBeNull();
  });

  it("marquer une échéance payée : seules les échéances non payées se cochent", async () => {
    stub();
    renderPage();
    const bruno = within(await screen.findByTestId("inscriptions")).getAllByTestId("inscrit")[1]!;
    menuAction(bruno, "Bruno EXEMPLE", "Échéancier");
    const buttons = within(bruno).getAllByRole("button", { name: /^Marquer payée/ });
    expect(buttons).toHaveLength(1);
    expect(within(bruno).getByRole("button", { name: "Modifier l'échéancier" })).toHaveAttribute("aria-expanded", "false");
    expect(within(bruno).getByTestId("retard-echeancier")).toHaveTextContent("relancé·e 2 fois, dernière le 11 déc. · prochaine relance le 18 déc.");
    fireEvent.click(buttons[0]!);
    await waitFor(() => expect(writings).toEqual([{ methode: "POST", url: "/participants/102/payment_plan/installments/2/mark_paid", corps: null }]));
    // Le geste ne laisse pas le focus au corps : la prochaine échéance à cocher, ou le titre.
    await waitFor(() => expect(document.activeElement?.hasAttribute("data-mark-paid") || document.activeElement?.hasAttribute("data-schedule-title")).toBe(true));
  });

  it("un échéancier choisi par la personne : le prélèvement automatique se lit, un refus aussi, rien à cocher pendant un prélèvement en cours", async () => {
    const bruno0 = PAGE.inscriptions[1]!;
    const page: PageSession = {
      ...PAGE,
      inscriptions: [
        PAGE.inscriptions[0]!,
        {
          ...bruno0,
          echeancier: {
            echeances: [
              { id: 1, libelle: "Mensualité 1 sur 3", montant_cents: 15000, echeance: "2026-12-16", etat: "paid", payee: true, etat_libelle: "Payée", unmarkable: false, prelevement: null },
              { id: 2, libelle: "Mensualité 2 sur 3", montant_cents: 15000, echeance: "2027-01-16", etat: "overdue", payee: false, etat_libelle: "En retard", unmarkable: false,
                prelevement: { etat: "failed", libelle: "Prélèvement refusé", motif: "Fonds insuffisants" } },
              { id: 3, libelle: "Mensualité 3 sur 3", montant_cents: 15000, echeance: "2027-02-16", etat: "upcoming", payee: false, etat_libelle: "À venir", unmarkable: false,
                prelevement: { etat: "processing", libelle: "Prélèvement en cours", motif: null } },
            ],
            reste_cents: 30000,
            total_cents: 45000,
            retard: null,
            self_service: true,
            prelevement_auto: { moyen: "Visa •••• 4242" },
          },
        },
      ],
    };
    stub(200, page);
    renderPage();
    const bruno = within(await screen.findByTestId("inscriptions")).getAllByTestId("inscrit")[1]!;
    menuAction(bruno, "Bruno EXEMPLE", "Échéancier");
    expect(within(bruno).getByText(/prélèvement automatique sur Visa •••• 4242/)).toBeInTheDocument();
    const debits = within(bruno).getAllByTestId("plan-debit");
    expect(debits.map((d) => d.textContent)).toEqual(["Prélèvement refusé", "Prélèvement en cours"]);
    expect(within(bruno).getByText("Motif : Fonds insuffisants")).toBeInTheDocument();
    // Seule l'échéance refusée se coche à la main ; celle en cours de prélèvement attend Stripe.
    expect(within(bruno).getAllByRole("button", { name: /^Marquer payée/ })).toHaveLength(1);
  });

  it("en lecture seule : aucun geste", async () => {
    stub(200, { ...PAGE, lecture: true, reglages: null, formulaire: null, prix: { ...PAGE.prix, modifier: null } });
    renderPage();
    await screen.findByRole("heading", { level: 1 });
    expect(screen.queryByRole("button", { name: "Inscrire quelqu'un" })).toBeNull();
    expect(screen.queryByRole("button", { name: /Encaisser/ })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Plus de gestes pour Alice EXEMPLE" }));
    expect(screen.getAllByRole("menuitem").map((m) => m.textContent)).toEqual(["Voir la fiche", "Écrire un e-mail"]);
    expect(screen.getAllByText("Confirmé").length).toBeGreaterThan(0);
  });

  it("la réponse au formulaire se lit entière, avec la question", async () => {
    stub();
    renderPage();
    const bruno = within(await screen.findByTestId("inscriptions")).getAllByTestId("inscrit")[1]!;
    const answer = within(bruno).getByTestId("reponse");
    expect(answer).not.toHaveAttribute("open");
    fireEvent.click(within(answer).getByText("« Un verger »", { selector: "span" }));
    expect(answer).toHaveAttribute("open");
    expect(answer).toHaveTextContent("Ton jardin ?");
  });

  it("des séances passées : le badge ne dit plus Ouverte et le lien disparaît", async () => {
    stub(200, {
      ...PAGE,
      inscription_publique: { mode: "past", mode_libelle: "Séances passées", lien: null, apercu: null },
    });
    renderPage();
    const block = await screen.findByTestId("inscription-publique");
    expect(block).toHaveTextContent("séances passées");
    expect(block).not.toHaveTextContent("ouverte");
    expect(screen.queryByRole("button", { name: "Copier le lien d'inscription" })).toBeNull();
    expect(within(block).queryByRole("link")).toBeNull();
    expect(block).toHaveTextContent("Les séances sont passées : on ne peut plus s'inscrire.");
  });

  it("copier le lien d'inscription, sans quitter la page", async () => {
    const write = vi.fn().mockResolvedValue(undefined);
    stub();
    vi.stubGlobal("navigator", { ...navigator, clipboard: { writeText: write } });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Copier le lien d'inscription" }));
    await waitFor(() => expect(write).toHaveBeenCalledWith("http://exemple.org/inscription/abc"));
    expect(await screen.findByRole("button", { name: "Lien copié" })).toBeInTheDocument();
  });

  it("arriver par « Inscrire quelqu'un » ouvre le formulaire ; `?filter=` ouvre la liste sur ce filtre", async () => {
    stub();
    renderPage("/academy/sessions/4?register=1&filter=confirm");
    expect(await screen.findByRole("form", { name: "Inscrire quelqu'un à la main" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Inscrire quelqu'un" })).toHaveAttribute("aria-expanded", "true");
    expect(screen.getByRole("button", { name: /^À confirmer/ })).toHaveAttribute("aria-pressed", "true");
  });

  it("la copie refusée par le navigateur montre le lien à sélectionner", async () => {
    stub();
    vi.stubGlobal("navigator", { ...navigator, clipboard: { writeText: vi.fn().mockRejectedValue(new Error("non")) } });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Copier le lien d'inscription" }));
    expect(await screen.findByLabelText("Lien d'inscription publique")).toHaveValue("http://exemple.org/inscription/abc");
  });
});

describe("Academy, l'échéancier d'une inscription (dans « Encaisser »)", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    writingAnswer = () => [{}, 200];
  });

  const row = async (group: string, i: number) => within(await screen.findByTestId(group)).getAllByTestId("inscrit")[i]!;

  it("poser un échéancier : un montant illisible est refusé sur son champ, puis les lignes partent telles quelles", async () => {
    stub();
    writingAnswer = () => [{ payment_plan: {} }, 201];
    renderPage();
    const carla = await row("inscriptions", 2);
    menuAction(carla, "Carla EXEMPLE", "Échéancier");
    const form = within(carla).getByRole("form", { name: "Poser l'échéancier de Carla EXEMPLE" });
    const amounts = within(form).getAllByLabelText("Montant (€)");
    expect(amounts).toHaveLength(2);
    // Opening the plan does not move the focus into the plan form.
    expect(amounts[0]).not.toHaveFocus();

    fireEvent.change(amounts[0]!, { target: { value: "100" } });
    fireEvent.change(amounts[1]!, { target: { value: "1.234" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer l'échéancier" }));
    await waitFor(() => expect(amounts[1]).toHaveFocus());
    expect(amounts[1]).toHaveAttribute("aria-invalid", "true");
    expect(amounts[1]).toHaveAccessibleDescription(/^Échéance 2 : le montant ne se lit pas/);
    expect(writings).toHaveLength(0);
    // The same refusal again is announced again: a new alert, not the old one left in place.
    const first = within(form).getByRole("alert");
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer l'échéancier" }));
    await waitFor(() => expect(within(form).getByRole("alert")).not.toBe(first));
    expect(within(form).getByRole("alert")).toHaveTextContent(/^Échéance 2 : le montant ne se lit pas/);

    fireEvent.change(amounts[1]!, { target: { value: "200,50" } });
    expect(amounts[1]).not.toHaveAttribute("aria-invalid");
    fireEvent.change(within(form).getAllByLabelText("Date de l'échéance")[1]!, { target: { value: "2027-01-05" } });
    fireEvent.change(within(form).getAllByLabelText("Libellé (facultatif)")[1]!, { target: { value: "Solde" } });
    expect(within(form).getByTestId("plan-live-total")).toHaveTextContent(`Total ${euros(30050)} · montant dû ${euros(30000)}`);
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter une échéance" }));
    await waitFor(() => expect(within(form).getAllByLabelText("Montant (€)")[2]).toHaveFocus());

    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer l'échéancier" }));
    await waitFor(() => expect(writings).toHaveLength(1));
    expect(writings[0]).toEqual({
      methode: "POST",
      url: "/participants/103/payment_plan",
      corps: { installments: [{ amount_cents: 10000, due_on: "", label: "" }, { amount_cents: 20050, due_on: "2027-01-05", label: "Solde" }, { amount_euros: "", due_on: "", label: "" }] },
    });
    expect(await screen.findByText("Échéancier de Carla EXEMPLE enregistré.")).toBeInTheDocument();
    await waitFor(() => expect(within(carla).getByRole("heading", { name: "Échéancier" })).toHaveFocus());
  });

  it("le refus du serveur sur une ligne va sur son champ ; un montant sans date ni libellé seulement, c'est une ligne à compléter", async () => {
    stub();
    writingAnswer = () => [{ error: { code: "invalid_payment_plan", message: "Échéance 1 : la date ne se lit pas.", field: "installments.0.due_on" } }, 422];
    renderPage();
    const carla = await row("inscriptions", 2);
    menuAction(carla, "Carla EXEMPLE", "Échéancier");
    const form = within(carla).getByRole("form", { name: "Poser l'échéancier de Carla EXEMPLE" });
    fireEvent.change(within(form).getAllByLabelText("Libellé (facultatif)")[1]!, { target: { value: "Solde" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer l'échéancier" }));
    const second = within(form).getAllByLabelText("Montant (€)")[1]!;
    await waitFor(() => expect(second).toHaveFocus());
    expect(second).toHaveAccessibleDescription("Échéance 2 : indique son montant, ou vide la ligne.");

    fireEvent.change(within(form).getAllByLabelText("Libellé (facultatif)")[1]!, { target: { value: "" } });
    fireEvent.change(within(form).getAllByLabelText("Montant (€)")[0]!, { target: { value: "300" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer l'échéancier" }));
    const date = within(form).getAllByLabelText("Date de l'échéance")[0]!;
    await waitFor(() => expect(date).toHaveFocus());
    expect(date).toHaveAttribute("aria-invalid", "true");
    expect(date).toHaveAccessibleDescription("Échéance 1 : la date ne se lit pas.");
  });

  it("un échéancier posé : le modifier, l'envoyer, décocher un paiement coché à la main, le retirer après confirmation", async () => {
    stub();
    renderPage();
    const bruno = await row("inscriptions", 1);
    menuAction(bruno, "Bruno EXEMPLE", "Échéancier");
    expect(within(bruno).queryByTestId("plan-total-mismatch")).toBeNull();

    const edit = within(bruno).getByRole("button", { name: "Modifier l'échéancier" });
    fireEvent.click(edit);
    const form = within(bruno).getByRole("form", { name: "Modifier l'échéancier de Bruno EXEMPLE" });
    const amounts = within(form).getAllByLabelText("Montant (€)");
    expect(amounts.map((m) => (m as HTMLInputElement).value)).toEqual(["300", "1005"]);
    await waitFor(() => expect(amounts[0]).toHaveFocus());
    fireEvent.click(within(form).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(edit).toHaveFocus());

    writingAnswer = () => [{ sent_to: "bruno@exemple.org" }, 200];
    fireEvent.click(within(bruno).getByRole("button", { name: "Envoyer l'échéancier" }));
    expect(await screen.findByText("Échéancier envoyé à bruno@exemple.org, copie à formations@exemple.org.")).toBeInTheDocument();
    expect(writings.at(-1)).toEqual({ methode: "POST", url: "/participants/102/payment_plan/deliver", corps: null });

    writingAnswer = () => [{ payment_plan: {} }, 200];
    fireEvent.click(within(bruno).getByRole("button", { name: new RegExp(`^Annuler le paiement coché de ${eurosRaw(30000)}, `) }));
    await waitFor(() => expect(writings.at(-1)).toEqual({ methode: "POST", url: "/participants/102/payment_plan/installments/1/unmark_paid", corps: null }));

    const remove = within(bruno).getByRole("button", { name: "Retirer l'échéancier de Bruno EXEMPLE" });
    fireEvent.click(remove);
    await waitFor(() => expect(within(bruno).getByText(/^Retirer l'échéancier de Bruno EXEMPLE \?/)).toHaveFocus());
    fireEvent.click(within(bruno).getByRole("button", { name: "Garder l'échéancier" }));
    await waitFor(() => expect(within(bruno).getByRole("button", { name: "Retirer l'échéancier de Bruno EXEMPLE" })).toHaveFocus());

    // A refused removal gives the focus back to « Retirer », never to « Modifier » in its place.
    writingAnswer = () => [{ error: { code: "invalid_payment_plan", message: "Refusé." } }, 422];
    fireEvent.click(within(bruno).getByRole("button", { name: "Retirer l'échéancier de Bruno EXEMPLE" }));
    fireEvent.click(within(bruno).getByRole("button", { name: "Retirer l'échéancier" }));
    await waitFor(() => expect(within(bruno).getByRole("button", { name: "Retirer l'échéancier de Bruno EXEMPLE" })).toHaveFocus());
    expect(within(bruno).getByRole("button", { name: "Modifier l'échéancier" })).toHaveAttribute("aria-expanded", "false");

    writingAnswer = () => [{}, 200];
    fireEvent.click(within(bruno).getByRole("button", { name: "Retirer l'échéancier de Bruno EXEMPLE" }));
    fireEvent.click(within(bruno).getByRole("button", { name: "Retirer l'échéancier" }));
    await waitFor(() => expect(writings.at(-1)).toEqual({ methode: "DELETE", url: "/participants/102/payment_plan", corps: null }));
    expect(await screen.findByText("Échéancier de Bruno EXEMPLE retiré.")).toBeInTheDocument();
    await waitFor(() => expect(within(bruno).getByRole("heading", { name: "Échéancier" })).toHaveFocus());
  });

  it("arriver par ?collect= : « Encaisser » est ouvert sur cette ligne, le focus sur le montant", async () => {
    stub();
    renderPage("/academy/sessions/4?collect=102");
    const bruno = await row("inscriptions", 1);
    await waitFor(() => expect(within(bruno).getByLabelText("Montant reçu (€)")).toHaveFocus());
    expect(within(bruno).getByRole("button", { name: "Encaisser pour Bruno EXEMPLE" })).toHaveAttribute("aria-expanded", "true");
    fireEvent.click(within(bruno).getByRole("button", { name: "Voir son échéancier" }));
    expect(within(bruno).getByRole("heading", { name: "Échéancier" })).toHaveFocus();
    cleanup();

    // Une personne en liste d'attente : la page s'ouvre sur ce filtre.
    stub();
    renderPage("/academy/sessions/4?collect=104");
    expect(within(await row("inscriptions", 0)).getByRole("dialog", { name: "Encaisser un paiement de Dora EXEMPLE" })).toBeInTheDocument();
  });
});
