import type { MailStatus, MailView } from "../../api/mail";

// Where one is in the Mail space, all in the address: the view, its status
// (`?status=`), the search (`?q=`, `?mailbox=`) and the open conversation.
//   /mail · /mail/unassigned · /mail/sent · /mail/mailboxes/3 · /mail/search?q=…&mailbox=3
//     (or only filters: &from=helene@…&since=2026-12-01&through=2026-12-24&files=1)
//   · /mail/newsletters?commented=1&newsletter=4
//   · /mail/bin?spam=1
//   · /mail/reviews · /mail/reviews/7 (a new email being read)
//   · /mail/drafts · /mail/drafts/7 (a draft, in its conversation when it answers one)
//   and any of them followed by /conversations/12 (then /forward/345 to carry one of its emails to someone else), or /mail/new to write an email

export type MailPlace = { view: MailView; status: MailStatus; conversationId: number | null; /** The email being carried to someone else. */ forwardId: number | null; /** A new email being read. */ reviewId: number | null; draftId: number | null; writing: boolean };

export const NEW_EMAIL = "/mail/new";

const day = (raw: string | null) => (raw && /^\d{4}-\d{2}-\d{2}$/.test(raw) ? raw : undefined);
const positive = (raw: string | undefined) => (raw && /^[1-9]\d*$/.test(raw) ? Number(raw) : null);

export function readPlace(splat: string, params: URLSearchParams): MailPlace {
  const parts = splat.split("/").filter(Boolean);
  const at = parts.indexOf("conversations");
  const conversationId = at < 0 ? null : positive(parts[at + 1]);
  const forwardId = conversationId !== null && parts[at + 2] === "forward" ? positive(parts[at + 3]) : null;
  const [name, id] = at < 0 ? parts : parts.slice(0, at);
  const raw = params.get("status");
  const status: MailStatus = raw === "waiting" || raw === "done" ? raw : "to_handle";
  const mailboxId = name === "mailboxes" ? positive(id) : null;
  const view: MailView =
    mailboxId !== null ? { kind: "mailbox", mailboxId }
    : name === "search" ? { kind: "search", query: (params.get("q") ?? "").trim(), mailboxId: positive(params.get("mailbox") ?? undefined) ?? undefined, from: params.get("from")?.trim() || undefined, since: day(params.get("since")), through: day(params.get("through")), files: params.get("files") === "1" || undefined }
    : name === "newsletters" ? { kind: "newsletters", commented: params.get("commented") === "1", newsletterId: positive(params.get("newsletter") ?? undefined) ?? undefined }
    : name === "bin" ? { kind: "bin", spam: params.get("spam") === "1" }
    : name === "unassigned" || name === "sent" || name === "reviews" || name === "drafts" ? { kind: name }
    : { kind: "mine" };
  return { view, status, conversationId, forwardId, reviewId: name === "reviews" ? positive(id) : null, draftId: name === "drafts" ? positive(id) : null, writing: name === "new" };
}

/** Whether a view is split by status: only those where someone has work to do. */
export const hasStatus = (view: MailView) => view.kind === "mine" || view.kind === "unassigned" || view.kind === "mailbox";

export function pathOf(view: MailView, status: MailStatus = "to_handle", conversationId: number | null = null, reviewId: number | null = null, forwardId: number | null = null): string {
  const base = view.kind === "mine" ? "/mail" : view.kind === "mailbox" ? `/mail/mailboxes/${view.mailboxId}` : `/mail/${view.kind}`;
  const params = new URLSearchParams();
  if (hasStatus(view) && status !== "to_handle") params.set("status", status);
  if (view.kind === "search") {
    if (view.query) params.set("q", view.query);
    if (view.mailboxId) params.set("mailbox", String(view.mailboxId));
    if (view.from) params.set("from", view.from);
    if (view.since) params.set("since", view.since);
    if (view.through) params.set("through", view.through);
    if (view.files) params.set("files", "1");
  }
  if (view.kind === "newsletters" && view.commented) params.set("commented", "1");
  if (view.kind === "newsletters" && view.newsletterId) params.set("newsletter", String(view.newsletterId));
  if (view.kind === "bin" && view.spam) params.set("spam", "1");
  const query = params.toString();
  return `${base}${reviewId === null ? "" : `/${reviewId}`}${conversationId === null ? "" : `/conversations/${conversationId}${forwardId === null ? "" : `/forward/${forwardId}`}`}${query ? `?${query}` : ""}`;
}

export const draftPath = (id: number) => `/mail/drafts/${id}`;

/** The filters of the newsletters and of the trash aside. */
export const sameView = (a: MailView, b: MailView) => (a.kind === "newsletters" || a.kind === "bin" ? b.kind === a.kind : pathOf(a) === pathOf(b));
