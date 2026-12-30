import { ApiError } from "../../../api/client";
import { whyNothing } from "./MapRoomList";

const WHY: Record<string, string> = {
  closed: "Ce projet est clos : on n'y écrit plus.",
  not_yours: "Seule la personne qui a écrit ce message peut le changer.",
  cannot_join: "Tu ne peux pas joindre de fichier sur cette carte.",
  thread_gone: "Le message auquel tu réponds vient d'être supprimé.",
  no_guest: "Personne ne lit encore de l'autre côté : invite d'abord le client dans Terranova.",
  too_large: "Le fichier est trop lourd : 50 Mo au plus.",
  too_many: "Beaucoup de messages d'un coup : attends une minute, puis réessaie.",
  being_sent: "Ton message est déjà en route. Attends quelques secondes.",
  not_found: "Ce message n'existe plus dans Terranova, ou tu n'y as pas accès.",
};

/** Why Terranova did not take it, in words. `what`: « Ton message n'est pas parti. » */
export function whyRefused(error: unknown, what: string): string {
  if (!(error instanceof ApiError)) return `${what} Réessaie.`;
  const said = (error.details.error as { message?: string } | undefined)?.message;
  if (error.code === "invalid" && said) return `${what} ${said}`;
  if (error.code === "unknown_member" || error.code === "several_members") return `${what} ${whyNothing(error.code)}`;
  if (error.code === "unreachable") return `${what} Terranova ne répond pas : réessaie dans un instant.`;
  return WHY[error.code] ? `${what} ${WHY[error.code]}` : `${what} Réessaie.`;
}
