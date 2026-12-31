import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Registration } from "../../api/academyRegistration";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const RECORD: Registration = {
  id: 101,
  session: { id: 4, name: "Concevoir sa forêt comestible", url: "/app/academy/sessions/4" },
  writable: true,
  contact: {
    id: 7, name: "Nina EXEMPLE", first_name: "Nina", last_name: "Exemple", email: "nina@exemple.org", phone: "0400 00 00 00",
    region: "Namur", organisations: ["Verger partagé"], contacts_url: null, can_merge: false,
  },
  fields: {
    status: "registered", participant_category_id: 30, carpooling: "seeking", departure_postal_code: "5000",
    departure_city: "Namur", departure_country: "Belgique", photo_consent: true, internal_note_html: "<div>À rappeler</div>",
  },
  options: {
    statuses: [
      { value: "registered", label: "Inscrit·e" },
      { value: "confirmed", label: "Confirmé·e" },
    ],
    carpoolings: [
      { value: "none", label: "Non concerné" },
      { value: "seeking", label: "Cherche une place" },
    ],
    categories: [
      { id: 30, label: "Participation" },
      { id: 31, label: "Enfant" },
    ],
  },
  money: { expected_cents: 30000, paid_cents: 15000 },
  payments: [
    { id: 501, amount_cents: 10000, kind: "deposit", kind_label: "Acompte", status: "paid", status_label: "Encaissé", paid_at: "2027-01-02T10:00:00Z", refunded_at: null, stripe: true, refund: "stripe" },
    { id: 502, amount_cents: 5000, kind: "balance", kind_label: "Solde", status: "paid", status_label: "Encaissé", paid_at: "2027-01-03T10:00:00Z", refunded_at: null, stripe: false, refund: "manual" },
  ],
  pending_payment: null,
  emails: {
    journal_url: "/app/academy/sessions/4/emails?participant=101",
    can_resend: true,
    sent: [{ id: 9, kind: "confirmation", label: "Confirmation d'inscription", class_session: null, manual: false, sent_at: "2027-01-01T09:00:00Z" }],
  },
  answers: {
    source: "form", source_label: "Formulaire public", membership_opt_in: true, newsletter_opt_in: false,
    terms_accepted_at: "2027-01-01T08:00:00Z", question: "Ton terrain ?", answer: "Un verger",
    referral_question: "Comment as-tu connu cette formation ?", referral: ["Newsletter Semisto", "Autre : Une affiche"], fields: [{ label: "Régime", value: "Végétarien" }], form_empty: false,
  },
};

type Writing = { url: string; methode: string; body: unknown };
type Answer = [unknown, number];

function stub(answers: Record<string, Answer> = {}, record: Registration = RECORD) {
  const writings: Writing[] = [];
  let state = structuredClone(record);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const path = url.replace(/^\/api\/v1/, "");
      if (init?.method && init.method !== "GET") {
        const body = init.body ? JSON.parse(String(init.body)) : null;
        writings.push({ url: path, methode: init.method, body: body });
        const action = Object.keys(answers).find((k) => path.endsWith(k));
        const [r, s]: Answer = (action && answers[action]) || [{}, 200];
        if (s === 200 && path.endsWith("/refund_payment")) {
          const id = (body as { payment_id: number }).payment_id;
          state = { ...state, payments: state.payments.map((p) => (p.id === id ? { ...p, status: "refunded", status_label: "Remboursé", refund: null } : p)) };
        }
        if (s === 200 && path.endsWith("/cancel")) {
          state = { ...state, pending_payment: null };
        }
        if (s === 200 && path.endsWith("/create_payment")) {
          state = { ...state, pending_payment: { id: 600, amount_cents: 15000, url: "http://www.example.com/pay/tok", cancellable: true } };
        }
        return ok(r, s);
      }
      if (path === "/my/academy/sessions/4/registrations/101") return ok({ registration: state });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { writings };
}

function renderPage(entry = "/academy/sessions/4/registrations/101") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Academy, la fiche d'une inscription", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("reads like v1: coordinates, registration, payments, emails and answers", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Nina EXEMPLE" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Concevoir sa forêt comestible" })).toHaveAttribute("href", "/academy/sessions/4");
    expect(screen.getByLabelText("E-mail")).toHaveValue("nina@exemple.org");
    expect(screen.getByTestId("coord-organisation")).toHaveTextContent("Verger partagé");
    expect(screen.queryByRole("link", { name: "Ouvrir dans Contacts" })).toBeNull();
    expect(screen.getByLabelText("Statut")).toHaveValue("registered");
    expect(screen.getByRole("combobox", { name: "Tarif" })).toHaveValue("Participation");
    expect(screen.getByLabelText("Ville de départ")).toHaveValue("Namur");
    expect(screen.getByRole("checkbox", { name: /Consent à l'usage de sa photo/ })).toBeChecked();
    const payments = screen.getByTestId("paiements");
    expect(payments).toHaveTextContent(/Payé 150.€ sur 300.€/);
    expect(within(payments).getByRole("button", { name: "Rembourser via Stripe" })).toBeInTheDocument();
    expect(within(payments).getByRole("button", { name: "Marquer remboursé" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Créer un lien de paiement" })).toBeInTheDocument();
    expect(within(screen.getByTestId("emails")).getByText("Confirmation d'inscription")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir ses e-mails dans le journal de la formation" })).toHaveAttribute("href", "/academy/sessions/4/emails?participant=101");
    const answers = screen.getByTestId("reponses");
    expect(within(answers).getByText("Formulaire public")).toBeInTheDocument();
    expect(within(answers).getByText("Un verger")).toBeInTheDocument();
    expect(within(answers).getByText("Végétarien")).toBeInTheDocument();
    expect(within(answers).getByTestId("registration-referral")).toHaveTextContent("Newsletter Semisto, Autre : Une affiche");
  });

  it("saves the registration with the tariff recording id and the note", async () => {
    const { writings } = stub();
    renderPage();
    const status = await screen.findByLabelText("Statut");
    fireEvent.change(status, { target: { value: "confirmed" } });
    fireEvent.change(screen.getByLabelText("Ville de départ"), { target: { value: "Liège" } });
    const rate = screen.getByRole("combobox", { name: "Tarif" });
    fireEvent.click(rate);
    fireEvent.click(screen.getByRole("option", { name: "Enfant" }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer l'inscription" }));
    await waitFor(() => expect(screen.getByTestId("fiche-annonce")).toHaveTextContent("Inscription enregistrée."));
    const e = writings.find((x) => x.url === "/participants/101");
    expect(e?.methode).toBe("PATCH");
    expect(e?.body).toMatchObject({ status: "confirmed", departure_city: "Liège", participant_category_id: 31, photo_consent: true, internal_note: "<div>À rappeler</div>" });
  });

  it("a duplicate email is refused on the email field, which takes the focus", async () => {
    stub({ "/participants/101/contact": [{ error: { code: "invalid", messages: ["E-mail est déjà utilisé"], duplicate_contact_id: 8 } }, 422] });
    renderPage();
    const email = await screen.findByLabelText("E-mail");
    fireEvent.change(email, { target: { value: "autre@exemple.org" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer les coordonnées" }));
    await waitFor(() => expect(email).toHaveFocus());
    expect(email).toHaveAttribute("aria-invalid", "true");
    expect(screen.getByRole("alert")).toHaveTextContent("E-mail est déjà utilisé");
    expect(screen.getByTestId("coord-doublon")).toHaveTextContent("Demande la fusion des deux fiches");
  });

  it("refunds through Stripe after an inline confirmation, sending the confirmed amount", async () => {
    const { writings } = stub({ "/participants/101/refund_payment": [{ payment: {}, already_refunded: false }, 200] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Rembourser via Stripe" }));
    const confirmation = screen.getByTestId("confirmer-remboursement");
    expect(confirmation).toHaveTextContent(/Rembourser 100.€ à Nina EXEMPLE \? Le remboursement part chez Stripe/);
    const action = within(confirmation).getByRole("button", { name: "Rembourser 100 €" });
    await waitFor(() => expect(action).toHaveFocus());
    fireEvent.click(action);
    await waitFor(() => expect(screen.getByTestId("fiche-annonce")).toHaveTextContent(/^100.€ remboursé\.$/));
    expect(writings.find((x) => x.url.endsWith("/refund_payment"))?.body).toEqual({ payment_id: 501, amount_cents: 10000, manual: false });
    await waitFocus("heading", { name: "Paiements" });
    expect(within(screen.getByTestId("paiements")).queryByRole("button", { name: "Rembourser via Stripe" })).toBeNull();
  });

  it("a bank payment is marked refunded (manual); cancelling gives the focus back", async () => {
    const { writings } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Marquer remboursé" }));
    fireEvent.click(within(screen.getByTestId("confirmer-remboursement")).getByRole("button", { name: "Annuler" }));
    await waitFocus("button", { name: "Marquer remboursé" });
    expect(writings).toHaveLength(0);

    fireEvent.click(screen.getByRole("button", { name: "Marquer remboursé" }));
    fireEvent.click(within(screen.getByTestId("confirmer-remboursement")).getByRole("button", { name: "Marquer remboursé" }));
    await waitFor(() => expect(writings.find((x) => x.url.endsWith("/refund_payment"))?.body).toEqual({ payment_id: 502, amount_cents: 5000, manual: true }));
  });

  it("a changed amount is refused in an alert that takes the focus", async () => {
    stub({ "/participants/101/refund_payment": [{ error: { code: "amount_changed", amount_cents: 12000 } }, 409] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Rembourser via Stripe" }));
    fireEvent.click(within(screen.getByTestId("confirmer-remboursement")).getByRole("button", { name: "Rembourser 100 €" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Le montant de ce paiement a changé");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("creates the payment link, then focuses it; sends it and resends the confirmation", async () => {
    const { writings } = stub({
      "/participants/101/send_payment_link": [{ sent_to: "nina@exemple.org" }, 200],
      "/participants/101/resend_confirmation": [{ sent_to: "nina@exemple.org" }, 200],
    });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Créer un lien de paiement" }));
    const link = await screen.findByRole("textbox", { name: "Adresse du lien" });
    await waitFor(() => expect(link).toHaveFocus());
    expect(link).toHaveValue("http://www.example.com/pay/tok");

    fireEvent.click(screen.getByRole("button", { name: "Envoyer le lien de paiement" }));
    await waitFor(() => expect(screen.getByTestId("fiche-annonce")).toHaveTextContent("Lien de paiement envoyé à nina@exemple.org."));

    fireEvent.click(screen.getByRole("button", { name: "Renvoyer la confirmation" }));
    const confirmation = screen.getByTestId("confirmer-renvoi");
    expect(confirmation).toHaveTextContent("Nina EXEMPLE (nina@exemple.org)");
    fireEvent.click(within(confirmation).getByRole("button", { name: "Renvoyer la confirmation" }));
    await waitFor(() => expect(screen.getByTestId("fiche-annonce")).toHaveTextContent("Confirmation d'inscription renvoyée à nina@exemple.org."));
    await waitFocus("button", { name: "Renvoyer la confirmation" });
    expect(writings.map((x) => x.url)).toEqual(["/participants/101/create_payment", "/participants/101/send_payment_link", "/participants/101/resend_confirmation"]);
  });

  it("copying twice announces twice; without the clipboard the link is selected", async () => {
    stub({}, { ...RECORD, pending_payment: { id: 600, amount_cents: 15000, url: "http://www.example.com/pay/tok", cancellable: true } });
    const writeText = vi.fn().mockResolvedValue(undefined);
    vi.stubGlobal("navigator", { ...navigator, clipboard: { writeText } });
    renderPage();
    const announcement = await screen.findByTestId("fiche-annonce");
    fireEvent.click(await screen.findByRole("button", { name: "Copier" }));
    await waitFor(() => expect(announcement).toHaveTextContent("Lien copié."));
    fireEvent.click(screen.getByRole("button", { name: "Copier" }));
    await waitFor(() => expect(announcement).toHaveTextContent(/^$/));
    await waitFor(() => expect(announcement).toHaveTextContent("Lien copié."));
    expect(writeText).toHaveBeenCalledTimes(2);

    writeText.mockRejectedValue(new Error("refusé"));
    fireEvent.click(screen.getByRole("button", { name: "Copier" }));
    await waitFor(() => expect(announcement).toHaveTextContent("Le lien est sélectionné : copie-le."));
  });

  it("cancels an open link after an inline confirmation; the focus goes to the card title", async () => {
    const { writings } = stub({}, { ...RECORD, pending_payment: { id: 600, amount_cents: 15000, url: "http://www.example.com/pay/tok", cancellable: true } });
    renderPage();
    const card = await screen.findByTestId("lien-paiement");
    fireEvent.click(within(card).getByRole("button", { name: "Annuler le lien" }));
    const question = within(card).getByRole("group", { name: /Annuler le lien de paiement de 150\s?€ \?/ });
    fireEvent.click(within(question).getByRole("button", { name: "Annuler le lien" }));
    await waitFor(() => expect(writings).toEqual([{ url: "/payments/600/cancel", methode: "POST", body: null }]));
    expect(await within(card).findByText("Aucun paiement en attente.")).toBeInTheDocument();
    await waitFor(() => expect(within(card).getByRole("heading", { name: "Lien de paiement" })).toHaveFocus());
  });

  it("a link carried by an installment is not cancelled here; a second link is refused by name", async () => {
    stub({ "/create_payment": [{ error: { code: "payment_plan_exists" } }, 422] }, { ...RECORD, pending_payment: { id: 600, amount_cents: 15000, url: "http://www.example.com/pay/tok", cancellable: false } });
    renderPage();
    const card = await screen.findByTestId("lien-paiement");
    expect(within(card).queryByRole("button", { name: "Annuler le lien" })).toBeNull();
    cleanup();
    stub({ "/create_payment": [{ error: { code: "pending_payment_exists" } }, 422] });
    renderPage();
    const card2 = await screen.findByTestId("lien-paiement");
    fireEvent.click(within(card2).getByRole("button", { name: "Créer un lien de paiement" }));
    expect(await within(card2).findByRole("alert")).toHaveTextContent("Un lien de paiement est déjà ouvert");
  });

  it("nothing due: the refusal says so", async () => {
    stub({ "/participants/101/create_payment": [{ error: { code: "nothing_due" } }, 422] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Créer un lien de paiement" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Rien à régler : l'inscription est à jour.");
  });

  it("read only: no gesture is offered", async () => {
    stub({}, { ...RECORD, writable: false });
    renderPage();
    await screen.findByRole("heading", { level: 1, name: "Nina EXEMPLE" });
    for (const name of ["Enregistrer les coordonnées", "Enregistrer l'inscription", "Rembourser via Stripe", "Marquer remboursé", "Créer un lien de paiement", "Renvoyer la confirmation"])
      expect(screen.queryByRole("button", { name: name })).toBeNull();
    expect(screen.getByLabelText("E-mail")).toBeDisabled();
  });

  it("an unknown registration says so", async () => {
    stub();
    renderPage("/academy/sessions/4/registrations/999");
    expect(await screen.findByText("Cette inscription est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });

  // 2026-12-22 : « virement ou bug ? » se lit sur la fiche.
  it("says the person chose a bank transfer, and that Stripe gave the IBAN", async () => {
    stub({}, {
      ...RECORD,
      payment_choice: { method: "transfer", method_label: "Virement bancaire", type: "full", type_label: "Totalité" },
      pending_payment: {
        id: 600, amount_cents: 15000, url: "http://www.example.com/pay/tok", cancellable: true,
        stripe: { status: "awaiting_transfer", method: "transfer", method_label: "Virement bancaire",
          instructions: { iban: "BE00000000000000", bic: null, account_holder: null, reference: "REF-EXEMPLE", amount_cents: 15000, hosted_url: null } },
      },
    });
    renderPage();
    expect(await screen.findByTestId("choix-paiement-libelle")).toHaveTextContent("Virement bancaire · Totalité");
    expect(screen.getByTestId("etat-stripe")).toHaveTextContent("Virement validé chez Stripe");
    expect(screen.getByTestId("etat-stripe-reference")).toHaveTextContent("REF-EXEMPLE");
  });

  it("says when the person never reached the Stripe page, so got no IBAN", async () => {
    stub({}, {
      ...RECORD,
      payment_choice: { method: "transfer", method_label: "Virement bancaire", type: "full", type_label: "Totalité" },
      pending_payment: { id: 600, amount_cents: 15000, url: "http://www.example.com/pay/tok", cancellable: true,
        stripe: { status: "none", method: null, method_label: null, instructions: null } },
    });
    renderPage();
    expect(await screen.findByTestId("etat-stripe")).toHaveTextContent("donc pas d'IBAN reçu");
  });
});
