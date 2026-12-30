import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// La page d'une session Academy, onglet « Inscrit·es »
// (`GET /api/v1/my/academy/sessions/:id`, `:id` = recording de la liste).
// Types écrits d'après l'entrée OpenAPI `/my/academy/sessions/{id}`.

export type SessionTab = { cle: string; libelle: string; url: string; compte: number | null; solde_cents: number | null };

export type PaymentState = "settled" | "partial" | "unpaid" | "covered" | "free" | "refund_due" | "activity_cancelled";

export type PaymentMethodKey = "bancontact" | "card" | "transfer" | "sepa_debit" | "cash" | "gift_voucher" | "online" | "other";

export type DueDate = {
  id: number;
  libelle: string | null;
  montant_cents: number;
  echeance: string | null;
  payee: boolean;
  etat: string;
  etat_libelle: string;
  // Ticked paid by hand (not through Stripe): it can be unticked.
  unmarkable: boolean;
  // Échéancier choisi par la personne : où en est le prélèvement automatique.
  prelevement?: { etat: "processing" | "failed" | "succeeded"; libelle: string; motif: string | null } | null;
};

export type RegistrationDetails = {
  id: number;
  participant_id: number;
  nom: string;
  fiche: string;
  statut: "registered" | "confirmed" | "waitlist" | "cancelled";
  statut_libelle: string;
  email: string | null;
  telephone: string | null;
  covoiturage: { cle: string; libelle: string; depart: string | null } | null;
  photos: boolean;
  // Said no on the public form (someone registered by hand was never asked).
  photo_refused?: boolean;
  tarif: string | null;
  promo: { code: string; remise_cents: number; avant_cents: number } | null;
  question: string | null;
  reponse: string | null;
  paiement: {
    etat: PaymentState;
    libelle: string | null;
    attente_jours: number | null;
    place_liberee: boolean;
    echeance_en_retard: boolean;
    paye_cents: number;
    du_cents: number;
    // Le lien de paiement encore ouvert hors échéancier : à annuler quand
    // l'argent arrive autrement, sinon la personne peut payer deux fois.
    lien_ouvert: { id: number; montant_cents: number } | null;
    // How the last payment came in; while nothing is received, the method chosen
    // on the public form (`received_on` is then null). Null when nobody knows.
    method?: { key: PaymentMethodKey; label: string; received_on: string | null } | null;
    // Encaissé au-delà du dû (un lien annulé payé quand même) : à rembourser.
    trop_percu_cents: number;
  };
  echeancier: { echeances: DueDate[]; reste_cents: number; total_cents: number;
    retard: ScheduleDelay | null;
    self_service?: boolean;
    prelevement_auto?: { moyen: string | null } | null;
  } | null;
};

// Où en est le retard d'un échéancier : montant en retard, depuis quand, relances parties et prochaine.
export type ScheduleDelay = {
  en_retard_cents: number;
  echeances: number;
  depuis: string;
  jours: number;
  relances: number;
  derniere_relance: string | null;
  prochaine_relance: string | null;
  relance_coupee: boolean;
};

export type PageSession = {
  id: number;
  lecture: boolean;
  // Un outil Participants posé sur un projet qui n'est pas une session Academy : son projet et son titre.
  // Null pour une session ; ce qui est propre à une session (parcours, onglets, prix, lien public) est alors neutre.
  outil?: { projet: { id: number; nom: string }; titre: string } | null;
  session: {
    projet_id: number;
    nom: string;
    parcours: { cle: string; libelle: string };
    type: { id: number; nom: string; couleur: string | null; url: string } | null;
    du: string | null;
    au: string | null;
    lieu: string | null;
    animateurs: string[];
    annulee: boolean;
    jour_j: string | null;
    // Les canaux de la Messagerie du projet de la session ([] si je ne peux pas les lire).
    salons?: { nom: string; url: string }[];
  };
  onglets: SessionTab[];
  reglages: string | null;
  places: { prises: number; capacite: number | null; libres: number | null; en_attente_acompte: number };
  prix: { base_cents: number | null; acompte_cents: number | null; tva: number | null; autres_tarifs: number; packs: number; modifier: string | null };
  resume: {
    inscriptions: number;
    confirmees: number;
    a_confirmer: number;
    liste_attente: number;
    encaisse_cents: number;
    attendu_cents: number;
    reste_cents: number;
    reste_partiel: number;
    reste_sans_paiement: number;
  };
  inscriptions: RegistrationDetails[];
  a_traiter: RegistrationDetails[];
  liste_attente: RegistrationDetails[];
  annulees: RegistrationDetails[];
  jours_a_traiter: number;
  inscription_publique: {
    mode: "" | "open" | "invite" | "closed" | "past";
    mode_libelle: string;
    lien: string | null;
    apercu: string | null;
  };
  emails_auto: { prevus: { genre: string; libelle: string; date: string }[]; url: string };
  formulaire: {
    tarifs: { id: number; libelle: string }[];
    statuts: { cle: RegistrationDetails["statut"]; libelle: string }[];
    genres_paiement: { cle: string; libelle: string }[];
    // How a payment recorded by hand can have come in.
    payment_methods: { key: PaymentMethodKey; label: string }[];
    plan_reminder_days: { before: number; after: number };
    plan_cc_email: string;
  } | null;
};

// `outil` : la liste d'un outil Participants hors session (`/my/participant_lists/:id`), même forme, même clé de cache
// (l'id est celui du recording de la liste) : les gestes relisent la page de la même façon.
export function usePageSession(id: string | undefined, tool = false) {
  return useQuery({
    queryKey: ["academy", "session", id],
    queryFn: ({ signal }) =>
      api<{ academy_session: PageSession }>(`/my/${tool ? "participant_lists" : "academy/sessions"}/${encodeURIComponent(id ?? "")}`, { signal }).then((r) => r.academy_session),
    enabled: !!id && /^\d+$/.test(id),
    retry: false,
  });
}

// ── Les gestes de la page (A2b), par les points d'API qui existent déjà, avec
// leurs gardes : membre du projet qui ÉCRIT (`read_only_project` sinon).
// Chacun relit la page une fois fait.

function useReread(listId: number) {
  const client = useQueryClient();
  return () => client.invalidateQueries({ queryKey: ["academy", "session", String(listId)] });
}

export type NewRegistration = { first_name: string; last_name: string; email: string; participant_category_id: number | null; status: string };

// `Participant.register_manually!` : la personne du hub retrouvée par e-mail, ou créée.
export function useRegister(listId: number) {
  const reread = useReread(listId);
  return useMutation({
    mutationFn: (n: NewRegistration) =>
      api<{ participant: { recording_id: number } }>(`/participant_lists/${listId}/participants`, { method: "POST", body: n }),
    onSuccess: reread,
  });
}

export function useChangeStatus(listId: number) {
  const reread = useReread(listId);
  return useMutation({
    mutationFn: (c: { id: number; status: string }) => api(`/participants/${c.id}`, { method: "PATCH", body: { status: c.status } }),
    onSettled: reread,
  });
}

// « Encaisser » de la v1 : un seul appel. `status: "paid"` fait enregistrer et
// marquer payé côté serveur (`Payment#mark_paid!`) dans la même transaction :
// jamais de paiement en attente laissé derrière par un second appel raté.
export function useCollect(listId: number) {
  const reread = useReread(listId);
  return useMutation({
    mutationFn: async (c: { participantId: number; montantCents: number; genre: string; methode: PaymentMethodKey }) => {
      const r = await api<{ payment: { id: number } }>(`/payments`, {
        method: "POST",
        body: { participant_id: c.participantId, amount_cents: c.montantCents, kind: c.genre, status: "paid", payment_method: c.methode },
      });
      return r.payment;
    },
    onSettled: reread,
  });
}

// Annuler un lien de paiement encore ouvert (POST /payments/:id/cancel) : sa
// page publique et Stripe le refusent ensuite.
export function useCancelLink(listId: number) {
  const reread = useReread(listId);
  return useMutation({
    mutationFn: (paymentId: number) => api(`/payments/${paymentId}/cancel`, { method: "POST" }),
    onSettled: reread,
  });
}

// « Relancer l'acompte » de la v1 (#1077) : la relance part tout de suite, une
// fois par jour et par personne (409 `deposit_reminder_already_today`), et
// seulement s'il reste un acompte à réclamer (422 `nothing_to_remind`).
export function useRemindDeposit(listId: number) {
  const reread = useReread(listId);
  return useMutation({
    mutationFn: (c: { inscriptionId: number }) =>
      api<{ sent_to: string }>(`/participants/${c.inscriptionId}/remind_deposit`, { method: "POST" }),
    onSettled: reread,
  });
}

export function usePaidDueDate(listId: number) {
  const reread = useReread(listId);
  return useMutation({
    mutationFn: (c: { inscriptionId: number; echeanceId: number }) =>
      api(`/participants/${c.inscriptionId}/payment_plan/installments/${c.echeanceId}/mark_paid`, { method: "POST" }),
    onSettled: reread,
  });
}

// The payment plan of a registration (`PaymentPlan.define!`, `#deliver_to_participant!`,
// `#remove!`, `PaymentInstallment#unmark_paid!`), the same API the v1 row uses.
// Each row is sent as typed, blank ones included: a refusal names its row by
// its index (`field: "installments.<i>.amount|due_on"`).
export type PaymentPlanRow = { amount_cents?: number; amount_euros?: ""; due_on: string; label: string };

export function useSavePaymentPlan(listId: number) {
  const reread = useReread(listId);
  return useMutation({
    mutationFn: (c: { registrationId: number; installments: PaymentPlanRow[] }) =>
      api(`/participants/${c.registrationId}/payment_plan`, { method: "POST", body: { installments: c.installments } }),
    onSuccess: reread,
  });
}

export function useDeliverPaymentPlan(listId: number) {
  const reread = useReread(listId);
  return useMutation({
    mutationFn: (c: { registrationId: number }) => api<{ sent_to: string }>(`/participants/${c.registrationId}/payment_plan/deliver`, { method: "POST" }),
    onSettled: reread,
  });
}

export function useRemovePaymentPlan(listId: number) {
  const reread = useReread(listId);
  return useMutation({
    mutationFn: (c: { registrationId: number }) => api(`/participants/${c.registrationId}/payment_plan`, { method: "DELETE" }),
    onSettled: reread,
  });
}

export function useUnmarkInstallment(listId: number) {
  const reread = useReread(listId);
  return useMutation({
    mutationFn: (c: { registrationId: number; installmentId: number }) =>
      api(`/participants/${c.registrationId}/payment_plan/installments/${c.installmentId}/unmark_paid`, { method: "POST" }),
    onSettled: reread,
  });
}

// Weekly Academy 2026-12-16 : le parcours d'inscription d'une session
// (`GET /api/v1/my/academy/sessions/:id/funnel`) : visiteurs de sa page
// semisto.org et de son formulaire (Plausible), inscriptions (My Semisto), sources.
export type RegistrationJourney = {
  configured: boolean;
  since: string;
  form_tracked_since: string;
  registrations: { total: number; online: number };
  page: { url: string; paths: string[]; found_by: "link" | "type"; visitors: number | null } | null;
  form: { visitors: number } | null;
  sources: { name: string; visitors: number; registrations: number }[];
  error: "unavailable" | null;
};

export function useRegistrationJourney(id: string | undefined) {
  return useQuery({
    queryKey: ["academy", "session", id, "funnel"],
    queryFn: ({ signal }) => api<RegistrationJourney>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/funnel`, { signal }),
    enabled: !!id && /^\d+$/.test(id),
    retry: false,
    staleTime: 5 * 60 * 1000,
  });
}
