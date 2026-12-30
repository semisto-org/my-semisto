import type { Venue } from "../../api/messaging";
import { sanitize, textOf } from "./rich";

// Le brouillon d'une conversation, partagé avec la v1 (chat_composer_controller.js) :
// même clé que `messaging_draft_key` (par personne et par conversation, sans
// le hub), même valeur `{ html, at }`, oublié après 30 jours. La v1 écrit le
// HTML de Lexxy, l'éditeur v2 le sien : chacun relit celui de l'autre, assaini.

const THIRTY_DAYS = 30 * 24 * 3600 * 1000;

export const draftKey = (userId: number, venue: Venue, id: number) =>
  `my-semisto:messaging-draft:${userId}:${venue === "canal" ? "campfire" : "ping"}:${id}`;

export function readDraft(key: string, currentNow = Date.now()): string {
  try {
    const guard = JSON.parse(window.localStorage.getItem(key) ?? "null") as { html?: string; at?: number } | null;
    if (!guard?.html) return "";
    if (currentNow - Number(guard.at ?? 0) > THIRTY_DAYS) {
      window.localStorage.removeItem(key);
      return "";
    }
    return sanitize(guard.html);
  } catch {
    return "";
  }
}

export function writeDraft(key: string, html: string) {
  try {
    if (textOf(html)) window.localStorage.setItem(key, JSON.stringify({ html, at: Date.now() }));
    else window.localStorage.removeItem(key);
  } catch {
    // Navigation privée ou stockage plein : le brouillon ne survit pas, rien de plus.
  }
}
