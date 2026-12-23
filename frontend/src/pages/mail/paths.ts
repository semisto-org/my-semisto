import type { MailStatus, MailView } from "../../api/mail";

// Where one is in the Mail space, all in the address: the view, its status
// (`?status=`), the search (`?q=`) and the open conversation.
//   /mail · /mail/unassigned · /mail/sent · /mail/mailboxes/3 · /mail/search?q=…
//   and any of them followed by /conversations/12, or /mail/new to write an email

export type MailPlace = { view: MailView; status: MailStatus; conversationId: number | null; writing: boolean };

export const NEW_EMAIL = "/mail/new";

const positive = (raw: string | undefined) => (raw && /^[1-9]\d*$/.test(raw) ? Number(raw) : null);

export function readPlace(splat: string, params: URLSearchParams): MailPlace {
  const parts = splat.split("/").filter(Boolean);
  const at = parts.indexOf("conversations");
  const conversationId = at < 0 ? null : positive(parts[at + 1]);
  const [name, id] = at < 0 ? parts : parts.slice(0, at);
  const raw = params.get("status");
  const status: MailStatus = raw === "waiting" || raw === "done" ? raw : "to_handle";
  const mailboxId = name === "mailboxes" ? positive(id) : null;
  const view: MailView =
    mailboxId !== null ? { kind: "mailbox", mailboxId }
    : name === "search" ? { kind: "search", query: (params.get("q") ?? "").trim() }
    : name === "unassigned" || name === "sent" ? { kind: name }
    : { kind: "mine" };
  return { view, status, conversationId, writing: name === "new" };
}

/** Whether a view is split by status: what was sent and what is searched are not. */
export const hasStatus = (view: MailView) => view.kind !== "sent" && view.kind !== "search";

export function pathOf(view: MailView, status: MailStatus = "to_handle", conversationId: number | null = null): string {
  const base = view.kind === "mine" ? "/mail" : view.kind === "mailbox" ? `/mail/mailboxes/${view.mailboxId}` : `/mail/${view.kind}`;
  const params = new URLSearchParams();
  if (hasStatus(view) && status !== "to_handle") params.set("status", status);
  if (view.kind === "search" && view.query) params.set("q", view.query);
  const query = params.toString();
  return `${base}${conversationId === null ? "" : `/conversations/${conversationId}`}${query ? `?${query}` : ""}`;
}

export const sameView = (a: MailView, b: MailView) => pathOf(a) === pathOf(b);
