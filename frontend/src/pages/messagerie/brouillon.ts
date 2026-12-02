import type { Lieu } from "../../api/messagerie";
import { assainir, texteDe } from "./riche";

// Le brouillon d'une conversation, partagé avec la v1 (chat_composer_controller.js) :
// même clé que `messaging_draft_key` (par personne et par conversation, sans
// le hub), même valeur `{ html, at }`, oublié après 30 jours. La v1 écrit le
// HTML de Lexxy, l'éditeur v2 le sien : chacun relit celui de l'autre, assaini.

const TRENTE_JOURS = 30 * 24 * 3600 * 1000;

export const cleBrouillon = (userId: number, lieu: Lieu, id: number) =>
  `my-semisto:messaging-draft:${userId}:${lieu === "canal" ? "campfire" : "ping"}:${id}`;

export function lireBrouillon(cle: string, maintenant = Date.now()): string {
  try {
    const garde = JSON.parse(window.localStorage.getItem(cle) ?? "null") as { html?: string; at?: number } | null;
    if (!garde?.html) return "";
    if (maintenant - Number(garde.at ?? 0) > TRENTE_JOURS) {
      window.localStorage.removeItem(cle);
      return "";
    }
    return assainir(garde.html);
  } catch {
    return "";
  }
}

export function ecrireBrouillon(cle: string, html: string) {
  try {
    if (texteDe(html)) window.localStorage.setItem(cle, JSON.stringify({ html, at: Date.now() }));
    else window.localStorage.removeItem(cle);
  } catch {
    // Navigation privée ou stockage plein : le brouillon ne survit pas, rien de plus.
  }
}
