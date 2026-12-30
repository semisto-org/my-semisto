import type { Discussed, MailAddress, MailDelivery, MailDraft, MailFile, MailReview } from "../../api/mail";
import type { FromNova } from "./Nova";
import { leaving, opened } from "./pictures";

// What someone is writing, kept in the browser: leaving the conversation, or a
// flat battery, loses nothing. One draft per person and conversation, one for a
// new email, and one per turn of an email being read. The drafts the server
// keeps (`Drafts.tsx`) pass here until they have reached it. Forgotten after a month.

export type Draft = { to: MailAddress[]; cc: MailAddress[]; bcc: MailAddress[]; body: string; files: MailFile[]; subject?: string; mailboxId?: number; nova?: FromNova; /** The files of the email it carries have joined it. */ carried?: boolean };

const KEPT = 30 * 24 * 3600 * 1000;
/** What is written: an answer in a conversation, a new email, an email being read, or one that carries another. */
export type DraftKey = number | null | `review-${number}.${number}` | `draft-${number}.${number}` | `forward-${number}`;
export const reviewDraftKey = ({ id, turn }: Pick<MailReview, "id" | "turn">): DraftKey => `review-${id}.${turn}`;
export const keptDraftKey = ({ id, version }: Pick<MailDraft, "id" | "version">): DraftKey => `draft-${id}.${version}`;
export const forwardDraftKey = (messageId: number): DraftKey => `forward-${messageId}`;
/** Where an email taken back is written again. */
export const keyOfDelivery = (d: MailDelivery): DraftKey => (d.review ? reviewDraftKey(d.review) : d.forward ? forwardDraftKey(d.forward.message_id) : d.conversation_id);

const keyOf = (me: number, written: DraftKey) => `my-semisto:mail-draft:${me}:${written ?? "new"}`;

export function readDraft(me: number, written: DraftKey): Draft | null {
  try {
    const raw = JSON.parse(window.localStorage.getItem(keyOf(me, written)) ?? "null") as (Draft & { at: number }) | null;
    if (!raw || typeof raw.body !== "string" || !Array.isArray(raw.to) || !Array.isArray(raw.cc) || !Array.isArray(raw.files) || Date.now() - raw.at > KEPT) return null;
    // Those kept before hidden recipients existed.
    return opened({ ...raw, bcc: Array.isArray(raw.bcc) ? raw.bcc : [] });
  } catch {
    return null;
  }
}

export function keepDraft(me: number, written: DraftKey, draft: Draft | null) {
  try {
    if (draft) window.localStorage.setItem(keyOf(me, written), JSON.stringify({ ...draft, at: Date.now() }));
    else window.localStorage.removeItem(keyOf(me, written));
  } catch {
    // Private browsing or a full storage: the text stays on the screen.
  }
}

/** The comment one is writing, kept in the same way. */
const noteKey = (me: number, place: Discussed) => `my-semisto:mail-comment:${me}:${place}`;

export function readNote(me: number, place: Discussed): string {
  try {
    return window.localStorage.getItem(noteKey(me, place)) ?? "";
  } catch {
    return "";
  }
}

export function keepNote(me: number, place: Discussed, text: string) {
  try {
    if (text.trim()) window.localStorage.setItem(noteKey(me, place), text);
    else window.localStorage.removeItem(noteKey(me, place));
  } catch {
    // Private browsing or a full storage: the text stays on the screen.
  }
}

/** An email taken back, ready to be written again. */
export const draftOf = (d: MailDelivery): Draft => opened({ to: d.to, cc: d.cc, bcc: d.bcc, body: d.body, files: d.files.filter((f) => f.signed_id), subject: d.subject ?? "", mailboxId: d.mailbox_id, ...(d.forward && { carried: true }) });

/** An email being read, as its last writer left it. */
export const draftOfReview = (r: MailReview): Draft => opened({ to: r.to, cc: r.cc, bcc: r.bcc, body: r.body, files: r.files.filter((f) => f.signed_id), subject: r.subject ?? "", mailboxId: r.mailbox_id });

/** A draft of the server. */
export const draftOfKept = (d: MailDraft): Draft => opened({ to: d.to, cc: d.cc, bcc: d.bcc, body: d.body, files: d.files.filter((f) => f.signed_id), subject: d.subject ?? "", mailboxId: d.mailbox_id });

export const sameEmail = (a: Draft, b: Draft) => {
  const part = (d: Draft) => JSON.stringify([d.to.map((p) => p.email), d.cc.map((p) => p.email), d.bcc.map((p) => p.email), d.subject, d.body, d.mailboxId, leaving(d).map((f) => f.filename + f.byte_size)]);
  return part(a) === part(b);
};

const EMAIL = /^[^\s@<>,;"]+@[^\s@<>,;"]+\.[^\s@<>,;".]+$/;

/** « Hélène <helene@ecole.exemple.org>, marc@ecole.exemple.org » → who, and what is not an address. */
export function readAddresses(text: string): { found: MailAddress[]; rest: string } {
  const found: MailAddress[] = [];
  const rest: string[] = [];
  for (const record of text.split(/[,;\n]+/).map((p) => p.trim()).filter(Boolean)) {
    const named = /^"?([^"<]*?)"?\s*<([^>]+)>$/.exec(record);
    const email = (named?.[2] ?? record).trim().toLowerCase();
    if (EMAIL.test(email)) found.push({ name: named?.[1]?.trim() || null, email });
    else rest.push(record);
  }
  return { found, rest: rest.join(", ") };
}
