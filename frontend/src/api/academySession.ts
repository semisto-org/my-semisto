import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// La page d'une session Academy, onglet « Inscrit·es »
// (`GET /api/v1/my/academy/sessions/:id`, `:id` = recording de la liste).
// Types écrits d'après l'entrée OpenAPI `/my/academy/sessions/{id}`.

export type OngletSession = { cle: string; libelle: string; url: string; compte: number | null; solde_cents: number | null };

export type EtatPaiement = "settled" | "partial" | "unpaid" | "covered" | "free" | "refund_due" | "activity_cancelled";

export type Echeance = { id: number; libelle: string | null; montant_cents: number; echeance: string | null; payee: boolean; etat: string; etat_libelle: string };

export type Inscription = {
  id: number;
  participant_id: number;
  nom: string;
  fiche: string;
  encaisser_v1: string;
  statut: "registered" | "confirmed" | "waitlist" | "cancelled";
  statut_libelle: string;
  email: string | null;
  telephone: string | null;
  covoiturage: { cle: string; libelle: string; depart: string | null } | null;
  photos: boolean;
  tarif: string | null;
  promo: { code: string; remise_cents: number; avant_cents: number } | null;
  question: string | null;
  reponse: string | null;
  paiement: {
    etat: EtatPaiement;
    libelle: string | null;
    attente_jours: number | null;
    place_liberee: boolean;
    echeance_en_retard: boolean;
    paye_cents: number;
    du_cents: number;
  };
  echeancier: { echeances: Echeance[]; reste_cents: number } | null;
};

export type PageSession = {
  id: number;
  lecture: boolean;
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
  };
  onglets: OngletSession[];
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
  inscriptions: Inscription[];
  a_traiter: Inscription[];
  liste_attente: Inscription[];
  annulees: Inscription[];
  jours_a_traiter: number;
  inscription_publique: { mode: string; mode_libelle: string; lien: string | null; apercu: string | null };
  emails_auto: { prevus: { genre: string; libelle: string; date: string }[]; url: string };
  formulaire: {
    tarifs: { id: number; libelle: string }[];
    statuts: { cle: Inscription["statut"]; libelle: string }[];
    genres_paiement: { cle: string; libelle: string }[];
  } | null;
};

export function usePageSession(id: string | undefined) {
  return useQuery({
    queryKey: ["academy", "session", id],
    queryFn: ({ signal }) => api<{ academy_session: PageSession }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}`, { signal }).then((r) => r.academy_session),
    enabled: !!id && /^\d+$/.test(id),
    retry: false,
  });
}

// ── Les gestes de la page (A2b), par les points d'API qui existent déjà, avec
// leurs gardes : membre du projet qui ÉCRIT (`read_only_project` sinon).
// Chacun relit la page une fois fait.

function useRelire(listeId: number) {
  const client = useQueryClient();
  return () => client.invalidateQueries({ queryKey: ["academy", "session", String(listeId)] });
}

export type NouvelleInscription = { first_name: string; last_name: string; email: string; participant_category_id: number | null; status: string };

// `Participant.register_manually!` : la personne du hub retrouvée par e-mail, ou créée.
export function useInscrire(listeId: number) {
  const relire = useRelire(listeId);
  return useMutation({
    mutationFn: (n: NouvelleInscription) =>
      api<{ participant: { recording_id: number } }>(`/participant_lists/${listeId}/participants`, { method: "POST", body: n }),
    onSuccess: relire,
  });
}

export function useChangerStatut(listeId: number) {
  const relire = useRelire(listeId);
  return useMutation({
    mutationFn: (c: { id: number; status: string }) => api(`/participants/${c.id}`, { method: "PATCH", body: { status: c.status } }),
    onSettled: relire,
  });
}

// « Encaisser » de la v1 : un seul appel. `status: "paid"` fait enregistrer et
// marquer payé côté serveur (`Payment#mark_paid!`) dans la même transaction :
// jamais de paiement en attente laissé derrière par un second appel raté.
export function useEncaisser(listeId: number) {
  const relire = useRelire(listeId);
  return useMutation({
    mutationFn: async (c: { participantId: number; montantCents: number; genre: string; recu: boolean }) => {
      const r = await api<{ payment: { id: number } }>(`/payments`, {
        method: "POST",
        body: { participant_id: c.participantId, amount_cents: c.montantCents, kind: c.genre, status: c.recu ? "paid" : "pending" },
      });
      return r.payment;
    },
    onSettled: relire,
  });
}

// « Relancer l'acompte » de la v1 (#1077) : la relance part tout de suite, une
// fois par jour et par personne (409 `deposit_reminder_already_today`), et
// seulement s'il reste un acompte à réclamer (422 `nothing_to_remind`).
export function useRelancerAcompte(listeId: number) {
  const relire = useRelire(listeId);
  return useMutation({
    mutationFn: (c: { inscriptionId: number }) =>
      api<{ sent_to: string }>(`/participants/${c.inscriptionId}/remind_deposit`, { method: "POST" }),
    onSettled: relire,
  });
}

export function useEcheancePayee(listeId: number) {
  const relire = useRelire(listeId);
  return useMutation({
    mutationFn: (c: { inscriptionId: number; echeanceId: number }) =>
      api(`/participants/${c.inscriptionId}/payment_plan/installments/${c.echeanceId}/mark_paid`, { method: "POST" }),
    onSettled: relire,
  });
}
