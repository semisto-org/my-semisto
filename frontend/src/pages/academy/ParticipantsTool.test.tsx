import type { Mock } from "vitest";
import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Registration } from "../../api/academyRegistration";
import type { RegistrationDetails, PageSession } from "../../api/academySession";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// L'ancien outil Participants posé sur un projet qui n'est PAS une session Academy : sa liste et la fiche d'une
// inscription réutilisent les écrans de la session (`Session`, `Registration`), sans ce qui est propre à une session.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const RECORD_URL = "/app/projects/11/participants/4/registrations";

const registered = (id: number, name: string, x: Partial<RegistrationDetails> = {}): RegistrationDetails => ({
  id, participant_id: id + 1000, nom: name, fiche: `${RECORD_URL}/${id}`, statut: "registered", statut_libelle: "Inscrit",
  email: null, telephone: null, covoiturage: null, photos: false, tarif: null, promo: null, question: null, reponse: null,
  paiement: { etat: "unpaid", libelle: "Rien reçu", attente_jours: null, place_liberee: false, echeance_en_retard: false, paye_cents: 0, du_cents: 30000, lien_ouvert: null, trop_percu_cents: 0 },
  echeancier: null,
  ...x,
});

const PAGE: PageSession = {
  id: 4,
  lecture: false,
  outil: { projet: { id: 11, nom: "Cercle jardinage" }, titre: "Participants" },
  session: { projet_id: 11, nom: "Cercle jardinage", parcours: { cle: "", libelle: "" }, type: null, du: null, au: null, lieu: null, animateurs: [], annulee: false, jour_j: null },
  onglets: [],
  reglages: null,
  places: { prises: 1, capacite: 8, libres: 7, en_attente_acompte: 0 },
  prix: { base_cents: 25000, acompte_cents: null, tva: null, autres_tarifs: 0, packs: 0, modifier: null },
  resume: { inscriptions: 2, confirmees: 1, a_confirmer: 1, liste_attente: 0, encaisse_cents: 0, attendu_cents: 60000, reste_cents: 60000, reste_partiel: 0, reste_sans_paiement: 2 },
  inscriptions: [registered(101, "Alice EXEMPLE", { statut: "confirmed", statut_libelle: "Confirmé" }), registered(102, "Bruno EXEMPLE")],
  a_traiter: [],
  liste_attente: [],
  annulees: [],
  jours_a_traiter: 30,
  inscription_publique: { mode: "", mode_libelle: "", lien: null, apercu: null },
  emails_auto: { prevus: [], url: "" },
  formulaire: {
    tarifs: [{ id: 31, libelle: "Plein tarif" }],
    statuts: [{ cle: "registered", libelle: "Inscrit" }, { cle: "confirmed", libelle: "Confirmé" }],
    genres_paiement: [{ cle: "full", libelle: "Total" }],
    payment_methods: [{ key: "transfer", label: "Virement" }, { key: "cash", label: "Espèces" }, { key: "bancontact", label: "Bancontact" }, { key: "other", label: "Autre" }],
    plan_reminder_days: { before: 7, after: 3 },
    plan_cc_email: "formations@exemple.org",
  },
};

const RECORD: Registration = {
  id: 101,
  session: { id: 4, name: "Cercle jardinage", url: "/app/projects/11/participants/4" },
  outil: { projet: { id: 11, nom: "Cercle jardinage" }, titre: "Participants" },
  writable: true,
  contact: { id: 7, name: "Alice EXEMPLE", first_name: "Alice", last_name: "Exemple", email: "alice@exemple.org", phone: null, region: null, organisations: [], contacts_url: null, can_merge: false },
  fields: { status: "registered", participant_category_id: null, carpooling: "none", departure_postal_code: null, departure_city: null, departure_country: null, photo_consent: false, internal_note_html: "" },
  options: { statuses: [{ value: "registered", label: "Inscrit·e" }], carpoolings: [{ value: "none", label: "Non concerné" }], categories: [{ id: 31, label: "Plein tarif" }] },
  money: { expected_cents: 30000, paid_cents: 0 },
  payments: [],
  pending_payment: null,
  emails: { journal_url: null, can_resend: true, sent: [] },
  answers: { source: "manual", source_label: "Saisie à la main", membership_opt_in: false, newsletter_opt_in: false, terms_accepted_at: null, question: null, answer: null, referral_question: "Comment as-tu connu cette formation ?", referral: null, fields: [], form_empty: true },
};

const WITH_SCHEDULE: RegistrationDetails["echeancier"] = {
  echeances: [
    { id: 1, libelle: "Acompte", montant_cents: 10000, echeance: "2026-11-01", etat: "paid", payee: true, etat_libelle: "Payée", unmarkable: true },
    { id: 2, libelle: "Solde", montant_cents: 20000, echeance: "2026-12-01", etat: "upcoming", payee: false, etat_libelle: "À venir", unmarkable: false },
  ],
  reste_cents: 20000,
  total_cents: 30000,
  retard: null,
};

function stub(page: PageSession = PAGE) {
  const calls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      calls.push(url);
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.endsWith("/my/participant_lists/4")) return ok({ academy_session: page });
      if (url.endsWith("/my/participant_lists/4/registrations/101")) return ok({ registration: RECORD });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return calls;
}

function renderPage(entry: string) {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: [entry] })} />
    </QueryClientProvider>,
  );
}

const openSchedule = (row: HTMLElement, name: string) => {
  fireEvent.click(within(row).getByRole("button", { name: `Plus de gestes pour ${name}` }));
  fireEvent.click(within(row).getByRole("menuitem", { name: "Échéancier" }));
};

describe("Participants d'un projet (ancien outil), liste", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("lit la liste de l'outil, sous le fil du projet, sans ce qui est propre à une session", async () => {
    const calls = stub();
    renderPage("/projects/11/participants/4");
    expect(await screen.findByRole("heading", { level: 1, name: "Participants" })).toBeInTheDocument();
    expect(calls.some((u) => u.endsWith("/api/v1/my/participant_lists/4"))).toBe(true);
    expect(calls.some((u) => u.includes("/my/academy/sessions/"))).toBe(false);

    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Cercle jardinage" })).toHaveAttribute("href", "/projects/11");
    expect(within(ariane).getByText("Participants")).toHaveAttribute("aria-current", "page");

    // Rien de ce qu'une session seule porte : onglets, prix, lien public, e-mails prévus.
    expect(screen.queryByRole("navigation", { name: "Pages de la session" })).not.toBeInTheDocument();
    expect(screen.queryByTestId("prix")).not.toBeInTheDocument();
    expect(screen.queryByTestId("inscription-publique")).not.toBeInTheDocument();
    expect(screen.queryByTestId("emails-auto")).not.toBeInTheDocument();

    // Les chiffres, les lignes, et la fiche de chacune dans l'écran de l'outil.
    expect(screen.getByRole("button", { name: "Toutes 2" })).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByRole("link", { name: "Alice EXEMPLE" })).toHaveAttribute("href", `${RECORD_URL}/101`.slice(4));
  });

  it("offre « Inscrire quelqu'un » et « Encaisser » à qui écrit, et rien à qui lit", async () => {
    stub();
    renderPage("/projects/11/participants/4");
    expect(await screen.findByRole("button", { name: "Inscrire quelqu'un" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Encaisser pour Bruno EXEMPLE" })).toBeInTheDocument();
    cleanup();
    vi.unstubAllGlobals();
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) => {
        const ok = (body: unknown) => Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
        if (url.endsWith("/me")) return ok(ME);
        const tableOfContents = answerEmptyTableOfContents(url);
        if (tableOfContents) return tableOfContents;
        return ok({ academy_session: { ...PAGE, lecture: true, formulaire: null } });
      }),
    );
    renderPage("/projects/11/participants/4");
    expect(await screen.findByRole("heading", { level: 1, name: "Participants" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Inscrire quelqu'un" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Encaisser/ })).not.toBeInTheDocument();
  });

  it("une liste introuvable (autre hub, session Academy, gabarit) le dit", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) => {
        const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
        if (url.endsWith("/me")) return ok(ME);
        const tableOfContents = answerEmptyTableOfContents(url);
        if (tableOfContents) return tableOfContents;
        return ok({ error: { code: "not_found" } }, 404);
      }),
    );
    renderPage("/projects/11/participants/4");
    expect(await screen.findByText("Cette liste est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });

  it("« Inscrire quelqu'un » écrit par le point d'API de la liste", async () => {
    stub();
    const writings: { url: string; corps: unknown }[] = [];
    const base = globalThis.fetch as unknown as Mock<typeof fetch>;
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init?: RequestInit) => {
        if (init?.method && init.method !== "GET") {
          writings.push({ url, corps: JSON.parse(String(init.body)) });
          return Promise.resolve(new Response(JSON.stringify({ participant: { recording_id: 103 } }), { status: 201 }));
        }
        return base(url, init);
      }),
    );
    renderPage("/projects/11/participants/4");
    fireEvent.click(await screen.findByRole("button", { name: "Inscrire quelqu'un" }));
    fireEvent.change(await screen.findByLabelText(/E-mail/), { target: { value: "carla@exemple.org" } });
    fireEvent.click(screen.getByRole("button", { name: "Inscrire" }));
    await waitFor(() => expect(writings).toHaveLength(1));
    expect(writings[0]?.url).toMatch(/\/api\/v1\/participant_lists\/4\/participants$/);
    expect((writings[0]?.corps as { email: string }).email).toBe("carla@exemple.org");
  });
});

const IDENTITY_REFUSAL = "En prise d'identité, tu regardes les paiements sans pouvoir encaisser, rembourser, envoyer un lien, relancer l'acompte ni poser, envoyer ou retirer l'échéancier au nom de la personne.";

// Toute écriture répond 403 `impersonation_refused` (avec ou sans le texte du serveur) ; les lectures passent par `stub()`.
function refuseWritings(message?: string) {
  stub();
  const base = globalThis.fetch as unknown as Mock<typeof fetch>;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (init?.method && init.method !== "GET") {
        return Promise.resolve(new Response(JSON.stringify({ error: { code: "impersonation_refused", ...(message ? { message } : {}) } }), { status: 403 }));
      }
      return base(url, init);
    }),
  );
}

describe("Participants d'un projet (ancien outil), prise d'identité", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("« Encaisser » refusé en prise d'identité : le message du serveur est dit dans l'alerte du geste", async () => {
    refuseWritings(IDENTITY_REFUSAL);
    renderPage("/projects/11/participants/4");
    fireEvent.click(await screen.findByRole("button", { name: "Encaisser pour Bruno EXEMPLE" }));
    fireEvent.click(await screen.findByRole("button", { name: "Enregistrer le paiement" }));
    const collect = await screen.findByTestId("encaisser");
    const alert = await within(collect).findByRole("alert");
    expect(alert).toHaveTextContent(IDENTITY_REFUSAL);
    expect(alert).not.toHaveTextContent("Réessaie");
  });

  it("sans texte du serveur, le refus garde sa phrase en français, jamais « Réessaie dans un instant »", async () => {
    refuseWritings();
    renderPage("/projects/11/participants/4");
    fireEvent.click(await screen.findByRole("button", { name: "Encaisser pour Bruno EXEMPLE" }));
    fireEvent.click(await screen.findByRole("button", { name: "Enregistrer le paiement" }));
    const alert = await within(await screen.findByTestId("encaisser")).findByRole("alert");
    expect(alert).toHaveTextContent(IDENTITY_REFUSAL);
    expect(alert).not.toHaveTextContent("Réessaie");
  });

  it("l'échéancier : envoyer, retirer ou cocher une échéance refusé en prise d'identité dit le refus, sans « réessaie »", async () => {
    const page: PageSession = { ...PAGE, inscriptions: [PAGE.inscriptions[0]!, { ...PAGE.inscriptions[1]!, echeancier: WITH_SCHEDULE }] };
    for (const message of [IDENTITY_REFUSAL, undefined]) {
      refuseWritings(message);
      // `refuseWritings` rejoue `stub()` : on le rebranche sur la page à échéancier.
      const refusal = globalThis.fetch as unknown as Mock<typeof fetch>;
      const reading = stub(page) && (globalThis.fetch as unknown as Mock<typeof fetch>);
      vi.stubGlobal(
        "fetch",
        vi.fn().mockImplementation((url: string, init?: RequestInit) => (init?.method && init.method !== "GET" ? refusal(url, init) : reading(url, init))),
      );
      renderPage("/projects/11/participants/4");
      const bruno = (await screen.findAllByTestId("inscrit"))[1]!;
      openSchedule(bruno, "Bruno EXEMPLE");

      fireEvent.click(within(bruno).getByRole("button", { name: "Envoyer l'échéancier" }));
      await waitFor(() => expect(within(bruno).getByRole("alert")).toHaveTextContent(IDENTITY_REFUSAL));
      expect(within(bruno).getByRole("alert")).not.toHaveTextContent(/réessaie/i);

      fireEvent.click(within(bruno).getByRole("button", { name: /^Annuler le paiement coché de / }));
      await waitFor(() => expect(within(bruno).getByRole("alert")).toHaveTextContent(IDENTITY_REFUSAL));
      expect(within(bruno).getByRole("alert")).not.toHaveTextContent(/réessaie/i);

      fireEvent.click(within(bruno).getByRole("button", { name: "Retirer l'échéancier de Bruno EXEMPLE" }));
      fireEvent.click(within(bruno).getByRole("button", { name: "Retirer l'échéancier" }));
      await waitFor(() => expect(within(bruno).getByRole("alert")).toHaveTextContent(IDENTITY_REFUSAL));
      expect(within(bruno).getByRole("alert")).not.toHaveTextContent(/réessaie/i);
      cleanup();
    }
  });

  it("l'échéancier de l'outil dit « cette liste » quand la lecture seule le refuse, pas « cette session »", async () => {
    const page: PageSession = { ...PAGE, inscriptions: [PAGE.inscriptions[0]!, { ...PAGE.inscriptions[1]!, echeancier: WITH_SCHEDULE }] };
    stub(page);
    const reading = globalThis.fetch as unknown as Mock<typeof fetch>;
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init?: RequestInit) =>
        init?.method && init.method !== "GET" ? Promise.resolve(new Response(JSON.stringify({ error: { code: "read_only_project" } }), { status: 403 })) : reading(url, init),
      ),
    );
    renderPage("/projects/11/participants/4");
    const bruno = (await screen.findAllByTestId("inscrit"))[1]!;
    openSchedule(bruno, "Bruno EXEMPLE");
    fireEvent.click(within(bruno).getByRole("button", { name: "Envoyer l'échéancier" }));
    await waitFor(() => expect(within(bruno).getByRole("alert")).toHaveTextContent("Tu ne fais que lire cette liste"));
  });

  it("sur la fiche, « Créer un lien de paiement » refusé : le refus s'affiche dans la carte du lien", async () => {
    refuseWritings(IDENTITY_REFUSAL);
    renderPage("/projects/11/participants/4/registrations/101");
    fireEvent.click(await screen.findByRole("button", { name: "Créer un lien de paiement" }));
    const card = screen.getByTestId("lien-paiement");
    await waitFor(() => expect(within(card).getByRole("alert")).toHaveTextContent(IDENTITY_REFUSAL));
    expect(within(card).getByRole("alert")).not.toHaveTextContent("Réessaie");
  });
});

describe("Participants d'un projet (ancien outil), fiche d'une inscription", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("lit la fiche par l'API de l'outil, sous le fil du projet et de la liste, avec les mêmes cartes", async () => {
    const calls = stub();
    renderPage("/projects/11/participants/4/registrations/101");
    expect(await screen.findByRole("heading", { level: 1, name: "Alice EXEMPLE" })).toBeInTheDocument();
    expect(calls.some((u) => u.endsWith("/api/v1/my/participant_lists/4/registrations/101"))).toBe(true);

    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Cercle jardinage" })).toHaveAttribute("href", "/projects/11");
    expect(within(ariane).getByRole("link", { name: "Participants" })).toHaveAttribute("href", "/projects/11/participants/4");
    expect(within(ariane).getByText("Alice EXEMPLE")).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("link", { name: "Retour aux inscrit·es" })).toHaveAttribute("href", "/projects/11/participants/4");

    for (const card of ["coordonnees", "inscription", "paiements", "lien-paiement", "emails", "reponses"]) {
      expect(screen.getByTestId(card)).toBeInTheDocument();
    }
    // Un outil n'a pas de journal d'e-mails de session.
    expect(screen.queryByText("Voir ses e-mails dans le journal de la formation")).not.toBeInTheDocument();
  });
});
