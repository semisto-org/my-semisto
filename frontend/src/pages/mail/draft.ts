import type { MailAddress, MailDelivery, MailFile } from "../../api/mail";
import type { FromNova } from "./Nova";

// What someone is writing, kept in the browser: leaving the conversation, or a
// flat battery, loses nothing. One draft per person and conversation, and one
// for a new email. Forgotten after a month.

export type Draft = { to: MailAddress[]; cc: MailAddress[]; body: string; files: MailFile[]; subject?: string; mailboxId?: number; nova?: FromNova };

const KEPT = 30 * 24 * 3600 * 1000;
const keyOf = (me: number, conversationId: number | null) => `my-semisto:mail-draft:${me}:${conversationId ?? "new"}`;

export function readDraft(me: number, conversationId: number | null): Draft | null {
  try {
    const raw = JSON.parse(window.localStorage.getItem(keyOf(me, conversationId)) ?? "null") as (Draft & { at: number }) | null;
    if (!raw || typeof raw.body !== "string" || !Array.isArray(raw.to) || !Array.isArray(raw.cc) || !Array.isArray(raw.files) || Date.now() - raw.at > KEPT) return null;
    return raw;
  } catch {
    return null;
  }
}

export function keepDraft(me: number, conversationId: number | null, draft: Draft | null) {
  try {
    if (draft) window.localStorage.setItem(keyOf(me, conversationId), JSON.stringify({ ...draft, at: Date.now() }));
    else window.localStorage.removeItem(keyOf(me, conversationId));
  } catch {
    // Private browsing or a full storage: the text stays on the screen.
  }
}

/** The comment one is writing, kept in the same way. */
const noteKey = (me: number, conversationId: number) => `my-semisto:mail-comment:${me}:${conversationId}`;

export function readNote(me: number, conversationId: number): string {
  try {
    return window.localStorage.getItem(noteKey(me, conversationId)) ?? "";
  } catch {
    return "";
  }
}

export function keepNote(me: number, conversationId: number, text: string) {
  try {
    if (text.trim()) window.localStorage.setItem(noteKey(me, conversationId), text);
    else window.localStorage.removeItem(noteKey(me, conversationId));
  } catch {
    // Private browsing or a full storage: the text stays on the screen.
  }
}

/** An email taken back, ready to be written again. */
export const draftOf = (d: MailDelivery): Draft => ({ to: d.to, cc: d.cc, body: d.body, files: d.files.filter((f) => f.signed_id), subject: d.subject ?? "", mailboxId: d.mailbox_id });

const EMAIL = /^[^\s@<>,;"]+@[^\s@<>,;"]+\.[^\s@<>,;".]+$/;

/** « Hélène <helene@ecole.exemple.org>, marc@ecole.exemple.org » → who, and what is not an address. */
export function readAddresses(text: string): { found: MailAddress[]; rest: string } {
  const found: MailAddress[] = [];
  const rest: string[] = [];
  for (const piece of text.split(/[,;\n]+/).map((p) => p.trim()).filter(Boolean)) {
    const named = /^"?([^"<]*?)"?\s*<([^>]+)>$/.exec(piece);
    const email = (named?.[2] ?? piece).trim().toLowerCase();
    if (EMAIL.test(email)) found.push({ name: named?.[1]?.trim() || null, email });
    else rest.push(piece);
  }
  return { found, rest: rest.join(", ") };
}
