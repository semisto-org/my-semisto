import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PageEmails, PageMessage } from "../../api/academyEmails";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const onglet = (cle: string, libelle: string, url: string) => ({ cle, libelle, url, compte: null, solde_cents: null });
const ENTETE: PageEmails["entete"] = {
  session: {
    projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "open", libelle: "Inscriptions ouvertes" }, type: null,
    du: "2027-01-09", au: "2027-01-10", lieu: "Les 4 Sources", animateurs: [], annulee: false, jour_j: null,
  },
  onglets: [onglet("inscrits", "Inscrit·es", "/app/academy/sessions/4"), onglet("emails", "E-mails", "/app/academy/sessions/4/emails")],
  reglages: "/app/academy/sessions/4/reglages",
};

const KINDS = [
  { value: "confirmation", label: "Confirmation d'inscription", short: "Confirmation" },
  { value: "reminder", label: "Rappel de séance", short: "Rappel" },
  { value: "payment_link", label: "Lien de paiement", short: "Paiement" },
];

const PAGE: PageEmails = {
  id: 4,
  entete: ENTETE,
  can_write: true,
  write_url: "/app/academy/sessions/4/messages/new",
  messages: [{ id: 70, subject: "Infos pratiques", status: "sent", status_label: "Envoyé via Gmail", meta: "02/01/2027 à 10:00 · Léa Martin · 2 destinataires, en Cci", url: "/app/academy/sessions/4/messages/70" }],
  catch_ups: [{ registration_id: 103, name: "Cleo EXEMPLE", count: 1, missed: "n'a pas reçu « Infos pratiques »", send_label: "Lui envoyer" }],
  journal: {
    kinds: KINDS.map(({ value, label }) => ({ value, label })),
    participants: [
      { id: 101, name: "Ada EXEMPLE" },
      { id: 102, name: "Bruno EXEMPLE" },
    ],
    rows: [
      { id: 3, sent_at: "2026-09-30T17:42:00+02:00", sent_at_label: "30/09/2026 à 17:42", registration_id: 102, name: "Bruno EXEMPLE", url: "/app/academy/sessions/4/registrations/102", kind: "payment_link", kind_label: "Lien de paiement", seance: null, manual: true },
      { id: 2, sent_at: "2026-09-26T08:00:00+02:00", sent_at_label: "26/09/2026 à 08:00", registration_id: 101, name: "Ada EXEMPLE", url: "/app/academy/sessions/4/registrations/101", kind: "reminder", kind_label: "Rappel de séance", seance: "Week-end 1", manual: false },
      { id: 1, sent_at: "2026-08-01T09:15:00+02:00", sent_at_label: "01/08/2026 à 09:15", registration_id: 101, name: "Ada EXEMPLE", url: "/app/academy/sessions/4/registrations/101", kind: "confirmation", kind_label: "Confirmation d'inscription", seance: null, manual: false },
    ],
  },
  matrix: {
    kinds: KINDS,
    rows: [
      { registration_id: 101, name: "Ada EXEMPLE", url: "/app/academy/sessions/4/registrations/101", cells: [{ sent_at: "x", label: "01/08/2026 à 09:15" }, { sent_at: "x", label: "26/09/2026 à 08:00" }, null] },
      { registration_id: 102, name: "Bruno EXEMPLE", url: "/app/academy/sessions/4/registrations/102", cells: [null, null, { sent_at: "x", label: "30/09/2026 à 17:42" }] },
    ],
  },
  upcoming: {
    type: { name: "Cursus", url: null },
    settings: [
      { kind: "reminder", label: "Rappel de séance", enabled: false, off: "désactivé pour ce type" },
      { kind: "feedback", label: "Demande de retour", enabled: true, off: null },
    ],
    hint: "Le rappel et la relance de solde partent 7 jours avant la séance.",
    sessions: [
      {
        id: 90, label: "Week-end 1, du 3 octobre 2026",
        cells: [
          { kind: "reminder", date: null, label: "désactivé pour ce type" },
          { kind: "balance", date: "2026-09-26", label: "26 sept. 2026" },
          { kind: "feedback", date: "2026-10-05", label: "5 oct. 2026" },
        ],
      },
    ],
  },
};

const MESSAGE: PageMessage = {
  id: 70, entete: ENTETE, emails_url: "/app/academy/sessions/4/emails", can_retry: true,
  subject: "Infos pratiques", status: "failed", status_label: "Échec", by: "Écrit par Léa Martin, le 02/01/2027 à 10:00",
  error: "Le serveur a refusé l'envoi.", from: "Semisto Academy <formations@>", mode: "En Cci", cc: ["fanny@exemple.org"],
  files: [{ name: "plan.pdf", url: "/rails/active_storage/blobs/x/plan.pdf" }],
  body_html: "<p>Prends tes <strong>bottes</strong>.</p><script>alert(1)</script>",
  delivered: [{ name: "Ada EXEMPLE", email: "ada@exemple.org", catch_up: null }, { name: "Cleo EXEMPLE", email: "cleo@exemple.org", catch_up: "en rattrapage, le 5 janvier 2027" }],
  excluded: ["Bruno EXEMPLE"],
};

type Ecriture = { url: string; corps: unknown };

function stub({ page = PAGE, message = MESSAGE, geste = [{ sent_count: 1 }, 200] as [unknown, number] } = {}) {
  const ecritures: Ecriture[] = [];
  let etat = structuredClone(page);
  let msg = structuredClone(message);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const chemin = url.replace(/^\/api\/v1/, "");
      if (init?.method === "POST") {
        ecritures.push({ url: chemin, corps: init.body ? JSON.parse(String(init.body)) : null });
        if (geste[1] < 300) {
          if (chemin.endsWith("/catch_up_messages")) etat = { ...etat, catch_ups: [] };
          if (chemin.endsWith("/retry")) msg = { ...msg, status: "sent", status_label: "Envoyé via l'app", error: null, can_retry: false };
        }
        return ok(geste[0], geste[1]);
      }
      if (chemin === "/my/academy/sessions/4/emails") return ok({ academy_session_emails: etat });
      if (chemin === "/my/academy/sessions/4/messages/70") return ok({ academy_session_message: msg });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { ecritures };
}

function renderPage(entree = "/academy/sessions/4/emails") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Academy, l'onglet E-mails d'une session", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("reads like v1: written emails, catch-ups, journal, matrix, then what will leave", async () => {
    stub();
    renderPage();
    const ecrits = await screen.findByTestId("emails-ecrits");
    expect(within(ecrits).getByRole("link", { name: "Écrire aux participant·es" })).toHaveAttribute("href", "/academy/sessions/4/messages/new");
    expect(within(ecrits).getByRole("link", { name: /Infos pratiques/ })).toHaveAttribute("href", "/academy/sessions/4/messages/70");
    expect(screen.getByTestId("rattrapage")).toHaveTextContent("Cleo EXEMPLE n'a pas reçu « Infos pratiques »");

    const envois = screen.getAllByTestId("envoi");
    expect(envois.map((e) => within(e).getByRole("link").textContent)).toEqual(["Bruno EXEMPLE", "Ada EXEMPLE", "Ada EXEMPLE"]);
    expect(envois[0]).toHaveTextContent("À la main");
    expect(envois[1]).toHaveTextContent("Week-end 1");
    expect(within(envois[0]!).getByRole("link")).toHaveAttribute("href", "/academy/sessions/4/registrations/102");

    // L'en-tête de colonne dit le nom entier ; la forme courte n'est que visuelle.
    expect(within(screen.getByTestId("emails-matrice")).getByRole("columnheader", { name: "Rappel de séance" })).toBeInTheDocument();
    const bruno = screen.getAllByTestId("matrice-ligne")[1]!;
    expect(within(bruno).getAllByText("Pas encore envoyé")).toHaveLength(2);
    expect(within(bruno).getByText("Envoyé le 30/09/2026 à 17:42")).toBeInTheDocument();

    const reglage = screen.getAllByTestId("reglage")[0]!;
    expect(reglage).toHaveAttribute("data-enabled", "false");
    expect(reglage).toHaveTextContent("Rappel de séance, désactivé pour ce type");
    expect(screen.queryByRole("link", { name: "Ouvrir le type d'activité" })).not.toBeInTheDocument();
    expect(screen.getByTestId("a-venir")).toHaveTextContent("5 oct. 2026");
  });

  it("filters the journal through the address, never the matrix; « Tout voir » clears it", async () => {
    stub();
    const router = renderPage("/academy/sessions/4/emails?kind=payment_link");
    await screen.findByTestId("emails-journal");
    expect(screen.getAllByTestId("envoi")).toHaveLength(1);
    expect(screen.getByTestId("journal-affiches")).toHaveTextContent("1 envoi affiché");
    expect(screen.getAllByTestId("matrice-ligne")).toHaveLength(2);

    fireEvent.change(screen.getByRole("combobox", { name: "E-mail" }), { target: { value: "reminder" } });
    await waitFor(() => expect(router.state.location.search).toBe("?kind=reminder"));
    expect(screen.getAllByTestId("envoi")).toHaveLength(1);

    fireEvent.click(screen.getByRole("button", { name: "Tout voir" }));
    await waitFor(() => expect(screen.getAllByTestId("envoi")).toHaveLength(3));
    await waitFor(() => expect(screen.getByRole("combobox", { name: "E-mail" })).toHaveFocus());
    expect(router.state.location.search).toBe("");
    expect(screen.getByTestId("journal-affiches")).toHaveTextContent("3 envois affichés");
  });

  it("an unknown filter value filters nothing", async () => {
    stub();
    renderPage("/academy/sessions/4/emails?kind=nope&participant=999");
    await screen.findByTestId("emails-journal");
    expect(screen.getAllByTestId("envoi")).toHaveLength(3);
    expect(screen.getByTestId("journal-affiches")).toHaveTextContent("3 envois affichés");
  });

  it("the catch-up is sent to that person, announced, and the focus goes to the section title", async () => {
    const { ecritures } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Lui envoyer : Cleo EXEMPLE" }));
    await waitFor(() => expect(screen.getByTestId("emails-annonce")).toHaveTextContent("E-mail renvoyé à Cleo EXEMPLE."));
    await waitFor(() => expect(screen.getByRole("heading", { name: /E-mails écrits aux participant·es/ })).toHaveFocus());
    await waitFor(() => expect(screen.queryByTestId("rattrapages")).not.toBeInTheDocument());
    expect(ecritures).toEqual([{ url: "/participants/103/catch_up_messages", corps: {} }]);
  });

  it("dismissing sends dismiss; a failed send is said in an alert that takes the focus", async () => {
    const { ecritures } = stub({ geste: [{ error: { code: "send_failed" } }, 502] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Ignorer le rattrapage de Cleo EXEMPLE" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Le rattrapage n'est pas parti. Réessaie dans un instant.");
    await waitFor(() => expect(alerte).toHaveFocus());
    expect(ecritures).toEqual([{ url: "/participants/103/catch_up_messages", corps: { dismiss: true } }]);
  });

  it("reading only: no writing, no catch-up gesture", async () => {
    stub({ page: { ...PAGE, can_write: false, write_url: null } });
    renderPage();
    await screen.findByTestId("rattrapage");
    expect(screen.queryByRole("link", { name: "Écrire aux participant·es" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Lui envoyer/ })).not.toBeInTheDocument();
  });

  it("nothing sent yet: an honest empty state, and still what will leave", async () => {
    stub({ page: { ...PAGE, messages: [], catch_ups: [], journal: { ...PAGE.journal, rows: [] } } });
    renderPage();
    expect(await screen.findByTestId("emails-vide")).toHaveTextContent("Aucun e-mail envoyé pour cette formation");
    expect(screen.queryByTestId("emails-matrice")).not.toBeInTheDocument();
    expect(screen.getByTestId("emails-avenir")).toBeInTheDocument();
  });

  it("one written email: headers, a sanitized body, who got it; a failed send is retried", async () => {
    const { ecritures } = stub();
    renderPage("/academy/sessions/4/messages/70");
    expect(await screen.findByRole("heading", { name: "Infos pratiques", level: 2 })).toBeInTheDocument();
    expect(screen.getByTestId("message-entetes")).toHaveTextContent("fanny@exemple.org");
    expect(screen.getByRole("link", { name: "plan.pdf" })).toHaveAttribute("href", "/rails/active_storage/blobs/x/plan.pdf");
    const corps = screen.getByTestId("message-corps");
    expect(corps.querySelector("strong")).toHaveTextContent("bottes");
    expect(corps.querySelector("script")).toBeNull();
    expect(screen.getByTestId("message-recu")).toHaveTextContent("en rattrapage, le 5 janvier 2027");
    expect(screen.getByText("Laissé·es de côté à l'envoi : Bruno EXEMPLE.")).toBeInTheDocument();
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByRole("link", { name: "E-mails" })).toHaveAttribute("href", "/academy/sessions/4/emails");

    fireEvent.click(screen.getByRole("button", { name: "Réessayer l'envoi" }));
    await waitFor(() => expect(screen.getByTestId("message-statut")).toHaveTextContent("Envoyé via l'app"));
    await waitFor(() => expect(screen.getByRole("heading", { name: "Infos pratiques", level: 2 })).toHaveFocus());
    expect(ecritures.map((e) => e.url)).toEqual(["/participant_lists/4/messages/70/retry"]);
  });

  it("an email of another session says so", async () => {
    stub();
    renderPage("/academy/sessions/4/messages/71");
    expect(await screen.findByText("Cet e-mail est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });
});
