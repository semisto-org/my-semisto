import { createContext } from "react";
import { ApiError } from "../../api/client";
import type { PageSession } from "../../api/academySession";

// What the page of a session (`Session`) shares with the lines of its
// registrations list (`RegistrationRow`): the gestures and the server refusals.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
export const pastille = "inline-flex items-center rounded-full px-2.5 py-0.5 text-xs font-semibold ring-1 ring-inset";

export const jourCourt = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T00:00:00Z`));

// Où remettre le focus après un geste : le bouton « Inscrire quelqu'un », ou une
// ligne (son nom, son bouton d'enregistrement, sa prochaine échéance).
export type Cible = "inscrire" | { inscription: number; quoi?: "encaisser" | "echeance" | "plan" | "nouvelle" };

// Les gestes, pour les lignes : absents (null) pour qui ne fait que lire.
// `viser(cible, avant)` pose le focus une fois la page relue (`avant` = la page
// d'avant le geste) ; sans `avant`, tout de suite.
export type Gestes = {
  listeId: number;
  page: PageSession;
  formulaire: NonNullable<PageSession["formulaire"]>;
  annoncer: (message: string) => void;
  viser: (cible: Cible, avant?: PageSession, depuis?: Element | null) => void;
};
export const GestesContexte = createContext<Gestes | null>(null);

// Le message d'un refus de l'API, en français. Les codes nommés d'abord.
// `outil` : dans l'outil Participants d'un projet on parle de la liste, pas de la session.
export function messageErreur(e: unknown, outil = false): string {
  if (e instanceof ApiError) {
    if (e.code === "impersonation_refused") {
      const m = (e.details.error as { message?: string } | undefined)?.message;
      return m || "En prise d'identité, tu regardes les paiements sans pouvoir encaisser, rembourser, envoyer un lien, relancer l'acompte ni poser, envoyer ou retirer l'échéancier au nom de la personne.";
    }
    if (e.code === "participant_already_registered") return `Cette personne est déjà inscrite à ${outil ? "la liste" : "la session"}.`;
    if (e.code === "read_only_project") return `Tu ne fais que lire ${outil ? "cette liste" : "cette session"} : ce geste ne t'est pas ouvert.`;
    if (e.code === "already_paid") return "Cette échéance est déjà payée.";
    if (e.code === "nothing_to_remind") return "Rien à relancer : l'acompte est reçu, ou il n'y a pas d'adresse e-mail.";
    if (e.code === "deposit_reminder_already_today") return "Une relance est déjà partie aujourd'hui pour cette inscription.";
    if (e.code === "pending_payment_exists") return "Un lien de paiement est déjà ouvert : annule-le avant d'en créer un autre.";
    if (e.code === "payment_plan_exists") return "Cette inscription a un échéancier : chaque échéance a déjà son lien de paiement.";
    if (e.code === "transfer_in_flight") return "La personne a déjà lancé un virement par ce lien : les fonds peuvent encore arriver, le lien reste ouvert.";
    if (e.code === "stripe_unreachable") return "Stripe ne répond pas : le lien n'a pas été annulé. Réessaie dans un instant.";
    if (e.code === "installment_payment") return "Ce lien porte une échéance : gère-le depuis l'échéancier.";
    if (e.code === "not_pending") return "Ce lien n'est plus en attente : il a déjà été payé ou annulé.";
    if (e.code === "checkout_in_progress") return "La personne vient d'ouvrir ce lien pour payer : il n'a pas été annulé. Réessaie dans un instant.";
    if (e.status === 404) return "Cette inscription est introuvable, ou tu n'y as pas accès.";
    const messages = (e.details.error as { messages?: string[] } | undefined)?.messages;
    if (messages?.length) return messages.join(" ");
  }
  return "Le geste n'a pas abouti. Réessaie dans un instant.";
}
