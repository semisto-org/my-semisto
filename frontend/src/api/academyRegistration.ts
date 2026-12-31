import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// La fiche d'une inscription d'une session Academy (v1 `participants#edit`),
// `GET /my/academy/sessions/:id/registrations/:registrationId`, et ses gestes,
// les mêmes points que la v1 et l'API : PATCH /participants/:id, son contact,
// create_payment, send_payment_link, resend_confirmation, refund_payment.

export type RegistrationPayment = {
  id: number;
  amount_cents: number;
  kind: string;
  kind_label: string;
  status: "pending" | "paid" | "refunded";
  status_label: string;
  paid_at: string | null;
  refunded_at: string | null;
  stripe: boolean;
  refund: "stripe" | "manual" | null;
};

export type RegistrationFields = {
  status: string;
  participant_category_id: number | null;
  carpooling: string;
  departure_postal_code: string | null;
  departure_city: string | null;
  departure_country: string | null;
  photo_consent: boolean;
  internal_note_html: string;
};

export type RegistrationContact = {
  id: number;
  name: string;
  first_name: string | null;
  last_name: string | null;
  email: string | null;
  phone: string | null;
  region: string | null;
  organisations: string[];
  contacts_url: string | null;
  can_merge: boolean;
};

export type StripeStatus = "none" | "open" | "expired" | "awaiting_transfer" | "complete" | "unknown";
export type PendingStripe = {
  status: StripeStatus;
  method: string | null;
  method_label: string | null;
  instructions: { iban: string | null; bic: string | null; account_holder: string | null; reference: string | null; amount_cents: number | null; hosted_url: string | null } | null;
};

export type Registration = {
  id: number;
  session: { id: number; name: string; url: string };
  // Un outil Participants posé sur un projet qui n'est pas une session Academy : son projet et son titre ; null pour une session.
  tool?: { project: { id: number; name: string }; title: string } | null;
  writable: boolean;
  contact: RegistrationContact;
  fields: RegistrationFields;
  options: {
    statuses: { value: string; label: string }[];
    carpoolings: { value: string; label: string }[];
    categories: { id: number; label: string }[];
  };
  money: { expected_cents: number; paid_cents: number };
  payments: RegistrationPayment[];
  // Ce que la personne a choisi au formulaire public ; null pour une inscription saisie à la main.
  payment_choice?: { method: string | null; method_label: string | null; type: string | null; type_label: string | null } | null;
  pending_payment: {
    id: number;
    amount_cents: number;
    url: string;
    cancellable: boolean;
    // Où en est ce paiement chez Stripe (lu à l'ouverture de la fiche).
    stripe?: PendingStripe;
  } | null;
  emails: {
    journal_url: string | null;
    can_resend: boolean;
    sent: { id: number; kind: string; label: string; class_session: string | null; manual: boolean; sent_at: string | null }[];
  };
  answers: {
    source: string;
    source_label: string;
    membership_opt_in: boolean;
    newsletter_opt_in: boolean;
    terms_accepted_at: string | null;
    question: string | null;
    answer: string | null;
    referral_question: string;
    referral: string[] | null;
    fields: { label: string; value: string }[];
    form_empty: boolean;
  };
};

const key = (sessionId: string | number, registrationId: string | number) => ["academy", "registration", String(sessionId), String(registrationId)];

// `outil` : la fiche d'une inscription d'un outil Participants hors session (`/my/participant_lists/:id/registrations/:id`).
export function useRegistration(sessionId: string | undefined, registrationId: string | undefined, tool = false) {
  return useQuery({
    queryKey: key(sessionId ?? "", registrationId ?? ""),
    queryFn: () =>
      api<{ registration: Registration }>(`/my/${tool ? "participant_lists" : "academy/sessions"}/${sessionId}/registrations/${registrationId}`).then((r) => r.registration),
    enabled: Boolean(sessionId && registrationId),
  });
}

// Après un geste : la fiche se relit, et la page de la session (ses compteurs,
// sa ligne) aussi.
function useReread(sessionId: number, registrationId: number) {
  const client = useQueryClient();
  return () =>
    Promise.all([
      client.invalidateQueries({ queryKey: key(sessionId, registrationId) }),
      client.invalidateQueries({ queryKey: ["academy", "session", String(sessionId)] }),
    ]);
}

export type RegistrationUpdate = Omit<RegistrationFields, "internal_note_html"> & { internal_note?: string };

export function useUpdateRegistration(sessionId: number, registrationId: number) {
  const reread = useReread(sessionId, registrationId);
  return useMutation({
    mutationFn: (f: RegistrationUpdate) => api(`/participants/${registrationId}`, { method: "PATCH", body: f }),
    onSuccess: reread,
  });
}

export type ContactUpdate = { first_name: string; last_name: string; email: string; phone: string; region: string };

export function useUpdateContact(sessionId: number, registrationId: number) {
  const reread = useReread(sessionId, registrationId);
  return useMutation({
    mutationFn: (c: ContactUpdate) => api(`/participants/${registrationId}/contact`, { method: "PATCH", body: c }),
    onSuccess: reread,
  });
}

export function useCreatePayment(sessionId: number, registrationId: number) {
  const reread = useReread(sessionId, registrationId);
  return useMutation({
    mutationFn: () => api(`/participants/${registrationId}/create_payment`, { method: "POST" }),
    onSettled: reread,
  });
}

// Annuler le lien encore ouvert (POST /payments/:id/cancel).
export function useCancelPaymentLink(sessionId: number, registrationId: number) {
  const reread = useReread(sessionId, registrationId);
  return useMutation({
    mutationFn: (paymentId: number) => api(`/payments/${paymentId}/cancel`, { method: "POST" }),
    onSettled: reread,
  });
}

export function useSendPaymentLink(sessionId: number, registrationId: number) {
  const reread = useReread(sessionId, registrationId);
  return useMutation({
    mutationFn: () => api<{ sent_to: string }>(`/participants/${registrationId}/send_payment_link`, { method: "POST" }),
    onSettled: reread,
  });
}

export function useResendConfirmation(sessionId: number, registrationId: number) {
  const reread = useReread(sessionId, registrationId);
  return useMutation({
    mutationFn: () => api<{ sent_to: string }>(`/participants/${registrationId}/resend_confirmation`, { method: "POST" }),
    onSettled: reread,
  });
}

// Rembourser : toujours le montant ENTIER du paiement, celui que la personne a
// confirmé (`amount_cents`) ; le serveur refuse en 409 un paiement qui ne le
// porte plus, et répond `already_refunded` à un geste rejoué.
export function useRefundPayment(sessionId: number, registrationId: number) {
  const reread = useReread(sessionId, registrationId);
  return useMutation({
    mutationFn: (r: { paymentId: number; amountCents: number; manual: boolean }) =>
      api<{ payment: RegistrationPayment; already_refunded: boolean }>(`/participants/${registrationId}/refund_payment`, {
        method: "POST",
        body: { payment_id: r.paymentId, amount_cents: r.amountCents, manual: r.manual },
      }),
    onSettled: reread,
  });
}
