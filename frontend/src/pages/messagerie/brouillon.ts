import type { Lieu } from "../../api/messagerie";

// Le brouillon d'une conversation, partagé avec la v1 (chat_composer_controller.js) :
// même clé que `messaging_draft_key` (par personne et par conversation, sans
// le hub), même valeur `{ html, at }`, oublié après 30 jours. La v1 écrit du
// HTML (Lexxy) : on le lit en texte ; on écrit le texte échappé, un <p> par ligne.

const TRENTE_JOURS = 30 * 24 * 3600 * 1000;

export const cleBrouillon = (userId: number, lieu: Lieu, id: number) =>
  `my-semisto:messaging-draft:${userId}:${lieu === "canal" ? "campfire" : "ping"}:${id}`;

export function htmlEnTexte(html: string): string {
  const doc = new DOMParser().parseFromString(html, "text/html");
  const lignes: string[] = [];
  const blocs = doc.body.querySelectorAll("p, div, li, h1, h2, h3, blockquote, pre");
  if (blocs.length === 0) return (doc.body.textContent ?? "").trim();
  blocs.forEach((b) => {
    if (b.querySelector("p, div, li")) return;
    b.querySelectorAll("br").forEach((br) => br.replaceWith("\n"));
    lignes.push(b.textContent ?? "");
  });
  return lignes.join("\n").trim();
}

const echapper = (t: string) => t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

export const texteEnHtml = (texte: string) =>
  texte
    .split("\n")
    .map((l) => `<p>${l ? echapper(l) : "<br>"}</p>`)
    .join("");

export function lireBrouillon(cle: string, maintenant = Date.now()): string {
  try {
    const garde = JSON.parse(window.localStorage.getItem(cle) ?? "null") as { html?: string; at?: number } | null;
    if (!garde?.html) return "";
    if (maintenant - Number(garde.at ?? 0) > TRENTE_JOURS) {
      window.localStorage.removeItem(cle);
      return "";
    }
    return htmlEnTexte(garde.html);
  } catch {
    return "";
  }
}

export function ecrireBrouillon(cle: string, texte: string) {
  try {
    if (texte.trim()) window.localStorage.setItem(cle, JSON.stringify({ html: texteEnHtml(texte), at: Date.now() }));
    else window.localStorage.removeItem(cle);
  } catch {
    // Navigation privée ou stockage plein : le brouillon ne survit pas, rien de plus.
  }
}
