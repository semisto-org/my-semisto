import type { MailAddress } from "../../api/mail";

// `{prénom}`, in a text that is used again and again: the first name of the one
// person it goes to. When it cannot be told, the word leaves without a trace.

export const FIRST_NAME = "{prénom}";
// With the stars that make it bold or italic (`markup.ts`).
const PLACE = /[ \u00a0]?(\*{0,3})\{pr[ée]nom\}(\*{0,3})/gi;

// A school, a town or a service signs its emails too: « Bonjour École, » is worse than « Bonjour, ».
const NOT_SOMEONE = new Set(
  ("admin administration agence amis asbl association atelier ateliers bibliotheque boutique bureau centre cercle club collectif college comite commune compta comptabilite " +
    "conseil contact cooperative cpas direction dr ecole ecoles editions equipe facturation federation ferme fondation groupe info infos institut jardin jardins la le les lycee " +
    "m madame mairie maison mme monsieur mouvement mr newsletter noreply notification notifications office parc pepiniere province region reseau restaurant scouts secretariat service " +
    "services societe srl support syndicat team the universite ville").split(" "),
);
const flat = (word: string) => word.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();
const shouted = (word: string) => word.length > 2 && word === word.toUpperCase();

export function firstNameOf(address: MailAddress | undefined): string | null {
  const name = address?.name?.trim() ?? "";
  // « Marchal, Hélène »
  const [family, given] = name.split(",").map((p) => p.trim());
  const words = (given || family || "").split(/\s+/).filter(Boolean);
  if (/[\d@|/&]/.test(name) || name.split(/[\s,'’]+/).some((w) => NOT_SOMEONE.has(flat(w)))) return null;
  // « MARCHAL Hélène »
  const word = words.find((w) => !shouted(w)) ?? words[0];
  if (!word || !/^\p{Lu}[\p{L}'’-]+$/u.test(word)) return null;
  return shouted(word) ? word.toLowerCase().replace(/(^|-)\p{L}/gu, (l) => l.toUpperCase()) : word;
}

/** Nobody to write to yet: the text keeps the word. */
export function fillIn(text: string, to: MailAddress[]): string {
  if (!to.length) return text;
  const name = to.length === 1 ? firstNameOf(to[0]) : null;
  return text.replace(PLACE, (place: string, open: string, close: string) => (name ? place.replace(/\{.*\}/, name) : open === close ? "" : open + close));
}

/** What someone wrote to one person, ready for the next ones. */
export function emptied(text: string, to: MailAddress[]): string {
  const name = to.length === 1 ? firstNameOf(to[0]) : null;
  if (!name) return text;
  return text.replace(new RegExp(`(?<!\\p{L})${name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}(?!\\p{L})`, "u"), FIRST_NAME);
}
