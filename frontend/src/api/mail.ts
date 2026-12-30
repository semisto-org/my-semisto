import { useCallback, useEffect } from "react";
import { keepPreviousData, useInfiniteQuery, useMutation, useQuery, useQueryClient, type QueryClient } from "@tanstack/react-query";
import type { MailboxColor } from "../mail/colors";
import { useSetBookmark } from "./bookmarks";
import { api } from "./client";
import { homeQueryKey } from "./home";

// The Mail space (`MailSpace`, /api/v1/mail): the shared mailboxes of the hub,
// what is mine, what nobody has taken, and one conversation.

export type MailStatus = "to_handle" | "waiting" | "done";
export type MailPerson = { id: number; name: string; short_name: string };
export type MailAddress = { name: string | null; email: string | null };
export type MailboxEntry = {
  id: number;
  name: string;
  color: MailboxColor;
  email_address: string;
  status: "active" | "access_lost" | "disconnected";
  to_handle: number;
  importing: boolean;
  personal: boolean;
};
export type MailOverview = { me: number; counts: { mine: number; unassigned: number; newsletters: number; reviews: number }; mailboxes: MailboxEntry[]; /** One's own, that nobody else sees. */ personal: { can_connect: boolean; mailbox: MailboxEntry | null }; people: (MailPerson & { /** null: they sign with their first name. */ signature: string | null })[]; /** Whom to call in a comment; null when she is not set up. */ nova: MailPerson | null; stopped: MailDelivery[]; /** What I gave a colleague to read, or they gave me. */ reviews: MailReview[]; /** What waits to be read again and sent. */ drafts: MailDraft[]; /** What leaves later, whoever wrote it. */ scheduled: MailDelivery[] };

/** The shared mailboxes, then one's own. */
export const everyMailbox = ({ mailboxes, personal }: MailOverview) => (personal.mailbox ? [...mailboxes, personal.mailbox] : mailboxes);

export type MailConversation = {
  id: number;
  subject: string | null;
  snippet: string | null;
  status: MailStatus;
  waiting_until: string | null;
  /** An answer leaves then. */
  scheduled_at: string | null;
  correspondent: MailAddress;
  mailbox: Pick<MailboxEntry, "id" | "name" | "color" | "email_address" | "personal">;
  assignee: MailPerson | null;
  messages_count: number;
  has_attachments: boolean;
  /** Its emails are on their way to `mailbox`. */
  moving: boolean;
  at: string;
  unread: boolean;
  comments_count: number;
  /** By me. */
  bookmarked: boolean;
  /** The letter it is an issue of. */
  newsletter: number | null;
  /** In the trash. */
  bin: MailBin | null;
};
/** Thrown away in Gmail itself when `by` is null. */
export type MailBin = { as: "trash" | "spam"; at: string; by: MailPerson | null; /** Gmail erases it then. */ erased_at: string };
/** What a colleague wrote under the emails, for the team only. */
export type MailComment = { id: number; body: string; at: string; edited: boolean; mine: boolean; /** She wrote it; `thinking` until her answer comes. */ nova: boolean; thinking: boolean; author: MailPerson | null };
/** The answer Nova prepares, never sent by her. */
export type MailNovaDraft = { id: number; status: "working" | "ready" | "failed"; body: string | null; sources: ("academy" | "exchanges" | "comments" | "templates" | "knowledge")[] };
/** A text the mailbox reuses; `{prénom}` stands for who it goes to. */
export type MailTemplate = { id: number; name: string; body: string };
export type MailAttachment = { id: number; filename: string; content_type: string | null; byte_size: number | null; url: string };
/** A meeting the mailbox is invited to; for a series, its next date. */
export type MailInvitation = {
  id: number;
  title: string | null;
  location: string | null;
  video_url: string | null;
  starts_at: string;
  ends_at: string;
  all_day: boolean;
  repeats: { freq: "daily" | "weekly" | "monthly" | "yearly"; interval: number } | null;
  cancelled: boolean;
  past: boolean;
  organizer: { name: string | null; email: string | null };
  answer: InvitationAnswer | null;
  answered_by: MailPerson | null;
  answerable: boolean;
  /** The event of our own agenda it is about. */
  event_url: string | null;
};
export type InvitationAnswer = "accepted" | "tentative" | "declined";

export type MailBody = { html: string } | { text: string; quoted: string | null };
export type MailMessage = {
  id: number;
  outgoing: boolean;
  at: string;
  from: MailAddress;
  to: MailAddress[];
  cc: MailAddress[];
  /** Hidden from the others. */
  bcc: MailAddress[];
  author: MailPerson | null;
  excerpt: string;
  attachments: MailAttachment[];
  /** What a calendar file in it invites to. */
  invitations?: MailInvitation[];
  body: MailBody | null;
};


/** What an email being written holds; `files` are already on the server. */
export type MailFile = {
  filename: string;
  byte_size: number;
  signed_id: string | null;
  /** Of what the text of an email can show. */
  picture_url?: string | null;
  /** In the editor: it was put in the text, not among the attachments. */
  placed?: true;
};
export type MailDelivery = {
  id: number;
  status: "scheduled" | "queued" | "sending" | "sent" | "held" | "failed" | "cancelled";
  problem: "not_sent" | "unsure" | "access_lost" | "refused" | "original_gone" | null;
  mine: boolean;
  author: MailPerson | null;
  mailbox_id: number;
  conversation_id: number | null;
  /** Where it returns when it is taken back. */
  review: { id: number; turn: number } | null;
  draft: { id: number; version: number } | null;
  /** The email it carries to someone else. */
  forward: { message_id: number; conversation_id: number } | null;
  to: MailAddress[];
  cc: MailAddress[];
  /** Hidden from the others. */
  bcc: MailAddress[];
  subject: string | null;
  body: string;
  then: "done" | "waiting";
  waiting_until: string | null;
  send_at: string;
  files: MailFile[];
};
/** An email a colleague reads before it leaves. `held`: it is one's turn to write in it. */
export type MailReview = {
  id: number;
  status: "asked" | "approved" | "taken_back";
  /** One more each time it changes hands. */
  turn: number;
  held: boolean;
  author: MailPerson | null;
  reviewer: MailPerson | null;
  note: string | null;
  at: string;
  mailbox_id: number;
  /** null: a new email. */
  conversation_id: number | null;
  to: MailAddress[];
  cc: MailAddress[];
  /** Hidden from the others. */
  bcc: MailAddress[];
  subject: string | null;
  body: string;
  /** What it was when the review was asked, null when nothing changed. */
  before: { to: MailAddress[]; cc: MailAddress[]; bcc: MailAddress[]; subject: string | null; body: string; files: string[] } | null;
  files: MailFile[];
};
/** An email left to be read again: by Claude for `author`, or in the mailbox's Gmail. */
export type MailDraft = {
  id: number;
  source: "claude" | "gmail";
  /** One more each time it changes, wherever that is. */
  version: number;
  /** Why it can only be finished in Gmail. */
  gmail_only: "too_large" | null;
  author: MailPerson | null;
  at: string;
  mailbox_id: number;
  /** null: a new email. */
  conversation_id: number | null;
  to: MailAddress[];
  cc: MailAddress[];
  /** Hidden from the others. */
  bcc: MailAddress[];
  subject: string | null;
  body: string;
  files: MailFile[];
};
/** An email carried to someone else, in a conversation of its own. */
export type MailForward = { id: number; message_id: number; conversation_id: number; at: string; author: MailPerson | null; to: MailAddress[]; cc: MailAddress[]; bcc: MailAddress[] };
export type MailTransfer = { id: number; status: "moving" | "done" | "failed"; at: string; author: MailPerson | null; /** null: someone's own mailbox. */ from: string | null; to: string | null };
type Signed = { at: string; by: MailPerson | null };
/** The letter an issue belongs to. */
export type MailNewsletter = {
  id: number;
  name: string;
  issues: number;
  since: string | null;
  received_in: string[];
  filed: Signed;
  /** How each mailbox can leave it; `page`: a person has to open `url`. */
  unsubscribe: { mailbox: string; way: "automatic" | "page"; url: string | null }[];
  unsubscribed: Signed | null;
};
/** What filing a letter would do. `sender`: recognised by that address alone. */
export type MailNewsletterPreview = { name: string; by: "list" | "sender"; sender: string | null; issues: number; mailboxes: { name: string; issues: number }[] };
export type MailPresence = MailPerson & { writing: boolean };

export type MailView = { kind: "mine" | "unassigned" | "sent" | "reviews" | "drafts" } | { kind: "newsletters"; commented?: boolean; newsletterId?: number } | { kind: "bin"; /** What was reported, or caught by Gmail. */ spam?: boolean } | { kind: "mailbox"; mailboxId: number } | ({ kind: "search"; query: string } & MailFilters);

/** Of a search; all of them, and its words, said of one and the same email. Days are both included. */
export type MailFilters = { mailboxId?: number; from?: string; since?: string; through?: string; files?: boolean };

type Page = { conversations: MailConversation[]; next: string | null };
type Opened = {
  conversation: MailConversation;
  messages: MailMessage[];
  reply: { to: MailAddress[]; cc: MailAddress[] };
  presences: MailPresence[];
  deliveries: MailDelivery[];
  comments: MailComment[];
  nova_draft: MailNovaDraft | null;
  review: MailReview | null;
  drafts: MailDraft[];
  transfers: MailTransfer[];
  forwards: MailForward[];
  newsletter: MailNewsletter | null;
  /** Who wrote here and has no contact card. */
  strangers: string[];
  /** What was created from it, and that one may open. */
  tasks: MailTask[];
};

const KEY = "mail";
const conversationKey = (id: number) => [KEY, "conversation", id];

export const useMailOverview = () => useQuery({ queryKey: [KEY, "overview"], queryFn: ({ signal }) => api<{ mail: MailOverview }>("/mail", { signal }).then((r) => r.mail) });

type Search = Extract<MailView, { kind: "search" }>;

/** Words are not needed once there is a filter. */
export const asksSomething = (view: Search) => !!(view.query || view.mailboxId || view.from || view.since || view.through || view.files);

function searchParams({ query, mailboxId, from, since, through, files }: Search) {
  const params = new URLSearchParams();
  if (query) params.set("q", query);
  if (mailboxId) params.set("mailbox_id", String(mailboxId));
  if (from) params.set("from", from);
  if (since) params.set("since", since);
  if (through) params.set("through", through);
  if (files) params.set("files", "1");
  return params;
}

const filtersOf = (params: string) => {
  const others = new URLSearchParams(params);
  others.delete("q");
  return others.toString();
};

export function useMailConversations(view: MailView, status: MailStatus) {
  const params = new URLSearchParams({ view: view.kind, status });
  if (view.kind === "mailbox") params.set("mailbox_id", String(view.mailboxId));
  if (view.kind === "search") searchParams(view).forEach((value, name) => params.set(name, value));
  if (view.kind === "newsletters" && view.commented) params.set("commented", "1");
  if (view.kind === "newsletters" && view.newsletterId) params.set("newsletter_id", String(view.newsletterId));
  if (view.kind === "bin" && view.spam) params.set("spam", "1");
  return useInfiniteQuery({
    queryKey: [KEY, "list", params.toString()],
    // The reviews and the drafts come with the overview.
    enabled: view.kind !== "reviews" && view.kind !== "drafts" && (view.kind !== "search" || asksSomething(view)),
    initialPageParam: null as string | null,
    queryFn: ({ signal, pageParam }) => api<Page>(`/mail/conversations?${params}${pageParam ? `&before=${encodeURIComponent(pageParam)}` : ""}`, { signal }),
    getNextPageParam: (last) => last.next,
    // While someone types, the previous results stay until the new ones come; not
    // those of another filter.
    placeholderData: view.kind === "search" ? (previous, query) => (filtersOf(String(query?.queryKey[2])) === filtersOf(params.toString()) ? previous : undefined) : undefined,
  });
}

// A transfer takes a few seconds, and so does Nova.
const EXPECTED_EVERY = 3_000;
const expected = (o: Opened | undefined) => !!o && (o.conversation.moving || o.nova_draft?.status === "working" || o.comments.some((c) => c.thinking));

export const useMailConversation = (id: number) =>
  useQuery({
    queryKey: conversationKey(id),
    retry: false,
    queryFn: ({ signal }) => api<Opened>(`/mail/conversations/${id}`, { signal }),
    refetchInterval: (q) => (expected(q.state.data) ? EXPECTED_EVERY : false),
  });

// An older email of a long conversation, fetched when someone opens it.
export const useMailMessage = (id: number, enabled: boolean) =>
  useQuery({ queryKey: [KEY, "message", id], enabled, staleTime: Infinity, queryFn: ({ signal }) => api<{ message: MailMessage }>(`/mail/messages/${id}`, { signal }).then((r) => r.message) });

/** The files of an email, copied to leave again with it. */
export const useCopyMailFiles = () => useMutation({ mutationFn: (messageId: number) => api<{ files: MailFile[] }>(`/mail/messages/${messageId}/files`, { method: "POST" }).then((r) => r.files) });

const refreshLists = (client: QueryClient) =>
  Promise.all([client.invalidateQueries({ queryKey: [KEY, "overview"] }), client.invalidateQueries({ queryKey: [KEY, "list"] })]);

export type MailChange = { id: number; status?: MailStatus; waiting_until?: string | null; assignee_id?: number | null };

export function useChangeMailConversation() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ id, ...change }: MailChange) => api<{ conversation: MailConversation }>(`/mail/conversations/${id}`, { method: "PATCH", body: change }).then((r) => r.conversation),
    onSuccess: (conversation) => {
      client.setQueryData<Opened>(conversationKey(conversation.id), (o) => o && { ...o, conversation });
      return refreshLists(client);
    },
  });
}

/** An email leaves to the organizer at once; answering again replaces it. */
export function useAnswerInvitation() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ id, answer }: { id: number; answer: InvitationAnswer }) =>
      api<{ invitation: MailInvitation }>(`/mail/invitations/${id}/answer`, { method: "POST", body: { answer } }).then((r) => r.invitation),
    onSuccess: (invitation) => {
      client.setQueriesData<Opened>({ queryKey: [KEY, "conversation"] }, (o) => o && {
        ...o,
        messages: o.messages.map((m) => (m.invitations?.some((i) => i.id === invitation.id) ? { ...m, invitations: m.invitations.map((i) => (i.id === invitation.id ? invitation : i)) } : m)),
      });
      void client.invalidateQueries({ queryKey: [KEY, "conversation"] });
      void client.invalidateQueries({ queryKey: ["agenda"] });
      return refreshLists(client);
    },
  });
}

/** Into the trash or the spam; `as` null: back in its mailbox. */
export function useBinMail() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ id, as }: { id: number; as: MailBin["as"] | null }) =>
      api<{ conversation: MailConversation }>(`/mail/conversations/${id}/bin`, as ? { method: "POST", body: { as } } : { method: "DELETE" }).then((r) => r.conversation),
    // What the trash knows of it is less than its mailbox shows: it is read again.
    onSuccess: (conversation, { id, as }) => {
      if (as) client.setQueryData<Opened>(conversationKey(id), (o) => o && { ...o, conversation });
      else client.removeQueries({ queryKey: conversationKey(id) });
    },
    onSettled: () => void refreshLists(client),
  });
}

/** `assignee_id` left out: whoever is in charge stays so. */
export function useTransferMail() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ id, ...to }: { id: number; mailbox_id: number; assignee_id?: number | null }) =>
      api<{ conversation: MailConversation }>(`/mail/conversations/${id}/transfer`, { method: "POST", body: to }).then((r) => r.conversation),
    onSettled: () => refreshMail(client),
  });
}

/** The same change on several conversations; `undo_transfer` takes back their last move. */
export type MailBatch = { conversation_ids: number[]; status?: "to_handle" | "done"; assignee_id?: number | null; mailbox_id?: number; undo_transfer?: true; bin?: MailBin["as"]; restore?: true };
type BatchAnswer = { done: number[]; refused: { id: number; code: string }[] };
const BATCH_MAX = 100;

export function useBatchMail() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: async ({ conversation_ids: ids, ...change }: MailBatch) => {
      const answer: BatchAnswer = { done: [], refused: [] };
      for (let i = 0; i < ids.length; i += BATCH_MAX) {
        const part = await api<BatchAnswer>("/mail/batch", { method: "POST", body: { conversation_ids: ids.slice(i, i + BATCH_MAX), ...change } });
        answer.done.push(...part.done);
        answer.refused.push(...part.refused);
      }
      return answer;
    },
    onSettled: () => refreshMail(client),
  });
}

export const useConnectPersonalMailbox = () => useMutation({ mutationFn: () => api<{ url: string }>("/mail/personal-mailbox/authorization", { method: "POST" }).then((r) => r.url) });

export function useRemovePersonalMailbox() {
  const client = useQueryClient();
  return useMutation({ mutationFn: () => api("/mail/personal-mailbox", { method: "DELETE" }), onSuccess: () => refreshMail(client) });
}

/** The letters filed, for the filter. */
export const useMailNewsletters = (enabled: boolean) =>
  useQuery({ queryKey: [KEY, "newsletters"], enabled, queryFn: ({ signal }) => api<{ newsletters: { id: number; name: string; issues: number }[] }>("/mail/newsletters", { signal }).then((r) => r.newsletters) });

export const useMailNewsletterPreview = (conversationId: number) =>
  useQuery({
    queryKey: [KEY, "newsletter-preview", conversationId],
    retry: false,
    gcTime: 0,
    queryFn: ({ signal }) => api<{ newsletter: MailNewsletterPreview }>(`/mail/conversations/${conversationId}/newsletter`, { signal }).then((r) => r.newsletter),
  });

export function useFileNewsletter() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (conversationId: number) => api<{ newsletter: { id: number; name: string; issues: number } }>(`/mail/conversations/${conversationId}/newsletter`, { method: "POST" }).then((r) => r.newsletter),
    onSuccess: () => void refreshMail(client),
  });
}

/** « Ce n'est pas une newsletter ». */
export function useUnfileNewsletter() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<{ restored: number }>(`/mail/newsletters/${id}`, { method: "DELETE" }).then((r) => r.restored),
    onSuccess: () => void refreshMail(client),
  });
}

export function useLeaveNewsletter() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<{ left: string[]; pages: { mailbox: string; url: string }[] }>(`/mail/newsletters/${id}/unsubscribe`, { method: "POST" }),
    onSuccess: () => void refreshMail(client),
  });
}

/** My own bookmark on it; nobody else sees it. */
export function useBookmarkMail(id: number) {
  const client = useQueryClient();
  return useSetBookmark(`/mail/conversations/${id}`, (bookmarked) =>
    client.setQueryData<Opened>(conversationKey(id), (o) => o && { ...o, conversation: { ...o.conversation, bookmarked } }));
}

export function useMailReadMark() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ id, read }: { id: number; read: boolean }) => api(`/mail/conversations/${id}/read`, { method: read ? "PUT" : "DELETE" }),
    onSuccess: (_, { id, read }) => {
      client.setQueryData<Opened>(conversationKey(id), (o) => o && { ...o, conversation: { ...o.conversation, unread: !read } });
      return client.invalidateQueries({ queryKey: [KEY, "list"] });
    },
  });
}

export type NewDelivery = {
  conversation_id?: number;
  seen_message_id?: number;
  review_id?: number;
  draft_id?: number;
  draft_version?: number;
  mailbox_id?: number;
  forward_message_id?: number;
  subject?: string;
  to: MailAddress[];
  cc: MailAddress[];
  /** Hidden from the others. */
  bcc: MailAddress[];
  body: string;
  files: string[];
  then: "done" | "waiting";
  waiting_until?: string | null;
  /** « 2027-01-04T08:00 » in Brussels; without it, now. */
  send_at?: string | null;
};

const refreshMail = (client: QueryClient) => client.invalidateQueries({ queryKey: [KEY], predicate: (q) => q.queryKey[1] !== "message" });

export function useSendMail() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (email: NewDelivery) => api<{ delivery: MailDelivery }>("/mail/deliveries", { method: "POST", body: email }).then((r) => r.delivery),
    // Refused because the conversation moved on: show what is new. Not waited
    // for: the screen first hears that the email left.
    onSettled: () => void refreshMail(client),
  });
}

const reviewKey = (id: number) => [KEY, "review", id];
type OpenedReview = { review: MailReview; comments: MailComment[] };
type Written = Pick<NewDelivery, "to" | "cc" | "bcc" | "subject" | "body" | "files">;

export const useMailReview = (id: number) =>
  useQuery({ queryKey: reviewKey(id), retry: false, queryFn: ({ signal }) => api<OpenedReview>(`/mail/reviews/${id}`, { signal }) });

/** « Faire relire », for an answer or a new email. */
export function useAskReview() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (email: Written & { conversation_id?: number; mailbox_id?: number; reviewer_id: number; note: string; draft_id?: number; draft_version?: number }) => api<OpenedReview>("/mail/reviews", { method: "POST", body: email }),
    onSuccess: (opened) => {
      client.setQueryData(reviewKey(opened.review.id), opened);
      if (opened.review.conversation_id !== null) client.setQueryData<Opened>(conversationKey(opened.review.conversation_id), (o) => o && { ...o, review: opened.review });
    },
    onSettled: () => void refreshMail(client),
  });
}

type ReviewGesture = { gesture: "approve"; email: Written } | { gesture: "ask"; email: Written & { reviewer_id: number; note: string } } | { gesture: "take-back" } | { gesture: "drop" };

export function useReviewGesture({ id, conversation_id }: Pick<MailReview, "id" | "conversation_id">) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: ReviewGesture) => (g.gesture === "drop" ? api<null>(`/mail/reviews/${id}`, { method: "DELETE" }) : api<OpenedReview>(`/mail/reviews/${id}/${g.gesture}`, { method: "POST", body: "email" in g ? g.email : {} })),
    onSuccess: (opened) => {
      if (opened) client.setQueryData(reviewKey(id), opened);
      if (conversation_id !== null) client.setQueryData<Opened>(conversationKey(conversation_id), (o) => o && { ...o, review: opened?.review ?? null });
    },
    onSettled: () => void refreshMail(client),
  });
}

/** Opened: what the bell said about it has been seen. */
export function useReviewSeen() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<{ notifications_read: number }>(`/mail/reviews/${id}/seen`, { method: "PUT" }),
    onSuccess: ({ notifications_read }) => {
      if (notifications_read > 0) void Promise.all([client.invalidateQueries({ queryKey: ["my-notifications"] }), client.invalidateQueries({ queryKey: homeQueryKey })]);
    },
  });
}

/** `version`: the one that is changed. */
export function useSaveMailDraft() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ id, ...draft }: Written & { id: number; version: number; mailbox_id?: number }) => api<{ draft: MailDraft }>(`/mail/drafts/${id}`, { method: "PATCH", body: draft }).then((r) => r.draft),
    onSuccess: (draft) => {
      const put = (drafts: MailDraft[]) => drafts.map((d) => (d.id === draft.id ? draft : d));
      client.setQueryData<MailOverview>([KEY, "overview"], (o) => o && { ...o, drafts: put(o.drafts) });
      if (draft.conversation_id !== null) client.setQueryData<Opened>(conversationKey(draft.conversation_id), (o) => o && { ...o, drafts: put(o.drafts) });
    },
    onError: () => void refreshMail(client),
  });
}

/** Thrown away, or with `restore` there again. */
export function useDropMailDraft() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ id, restore }: { id: number; restore?: true }) => api(`/mail/drafts/${id}${restore ? "/restore" : ""}`, { method: restore ? "POST" : "DELETE" }),
    onSettled: () => refreshMail(client),
  });
}

/** Takes an email back before it leaves, or after it was stopped. */
export function useTakeBackMail() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<{ delivery: MailDelivery }>(`/mail/deliveries/${id}`, { method: "DELETE" }).then((r) => r.delivery),
    onSettled: () => void refreshMail(client),
  });
}

export function useRetryMail() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<{ delivery: MailDelivery }>(`/mail/deliveries/${id}/retry`, { method: "POST" }).then((r) => r.delivery),
    onSettled: () => void refreshMail(client),
  });
}

/** `notes`: what is already in the editor. */
export function useAskNova(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (notes: string) => api<{ nova_draft: MailNovaDraft }>(`/mail/conversations/${id}/nova-draft`, { method: "POST", body: { notes } }).then((r) => r.nova_draft),
    onSuccess: (nova_draft) => client.setQueryData<Opened>(conversationKey(id), (o) => o && { ...o, nova_draft }),
  });
}

export function useDropNovaDraft(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api(`/mail/conversations/${id}/nova-draft`, { method: "DELETE" }),
    onMutate: () => client.setQueryData<Opened>(conversationKey(id), (o) => o && { ...o, nova_draft: null }),
  });
}

const templatesKey = (mailboxId: number) => [KEY, "templates", mailboxId];

export const useMailTemplates = (mailboxId: number) =>
  useQuery({ queryKey: templatesKey(mailboxId), queryFn: ({ signal }) => api<{ templates: MailTemplate[] }>(`/mail/mailboxes/${mailboxId}/templates`, { signal }).then((r) => r.templates) });

/** A new one, or with its `id` a correction. */
export function useSaveMailTemplate(mailboxId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ id, ...template }: { id?: number; name: string; body: string }) =>
      api<{ template: MailTemplate }>(id ? `/mail/templates/${id}` : `/mail/mailboxes/${mailboxId}/templates`, { method: id ? "PATCH" : "POST", body: template }).then((r) => r.template),
    onSuccess: () => void client.invalidateQueries({ queryKey: templatesKey(mailboxId) }),
  });
}

export function useDeleteMailTemplate(mailboxId: number) {
  const client = useQueryClient();
  return useMutation({ mutationFn: (id: number) => api(`/mail/templates/${id}`, { method: "DELETE" }), onSuccess: () => void client.invalidateQueries({ queryKey: templatesKey(mailboxId) }) });
}

/** What I sign with, and where to start from. */
export const useMailSignature = () => useQuery({ queryKey: [KEY, "signature"], queryFn: ({ signal }) => api<{ signature: string | null; suggestion: string }>("/mail/signature", { signal }) });

export function useSaveMailSignature() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: string) => api<{ signature: string | null }>("/mail/signature", { method: "PATCH", body: { body } }).then((r) => r.signature),
    onSuccess: (signature) => {
      client.setQueryData<MailOverview>([KEY, "overview"], (o) => o && { ...o, people: o.people.map((p) => (p.id === o.me ? { ...p, signature } : p)) });
      void client.invalidateQueries({ queryKey: [KEY, "signature"] });
    },
  });
}

/** « Qui m'écrit ». A part the person has no access to is null. */
export type MailCorrespondent = {
  email: string;
  contact: { id: number; name: string; organisation: boolean; emails: string[]; phone: string | null; place: string | null; related: { id: number; name: string }[]; tags: string[] } | null;
  can_create: boolean;
  registrations: { id: number; name: string; url: string; from: string | null; to: string | null; status: string; due_cents: number | null }[] | null;
  projects: { id: number; name: string }[] | null;
  exchanges: { total: number; latest: MailConversation[] };
};
export type MailContactFields = { first_name: string; last_name: string; email: string; organisation: string; phone: string; city: string };
export type MailContactDraft = { [K in keyof MailContactFields]: string | null } & { likely: { id: number; name: string; email: string | null }[] };
/** `place` is null for a reminder, that its author alone sees. */
export type MailTask = { id: number; title: string; done: boolean; url: string; place: string | null; at: string; author: MailPerson | null };
export type MailPlace = { value: string; name: string | null; kind: "mine" | "collective" | "library" | "project" };
export type MailTaskFields = { title: string; place: string; due_on: string; assignee_id: number | null };
type SavedContact = { id: number; name: string };

export const useMailCorrespondent = (email: string, except: number) =>
  useQuery({ queryKey: [KEY, "correspondent", email, except], queryFn: ({ signal }) => api<{ correspondent: MailCorrespondent }>(`/mail/correspondent?${new URLSearchParams({ email, except: String(except) })}`, { signal }).then((r) => r.correspondent) });

export const useMailContactDraft = (messageId: number) =>
  useQuery({ queryKey: [KEY, "contact-draft", messageId], staleTime: Infinity, queryFn: ({ signal }) => api<{ contact_draft: MailContactDraft }>(`/mail/messages/${messageId}/contact-draft`, { signal }).then((r) => r.contact_draft) });

function useSaveMailContact<T>(save: (input: T) => Promise<{ contact: SavedContact }>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (input: T) => save(input).then((r) => r.contact),
    onSuccess: () => {
      for (const queryKey of [[KEY, "conversation"], [KEY, "correspondent"], [KEY, "contact-draft"], ["contacts"]]) void client.invalidateQueries({ queryKey });
    },
  });
}

export const useCreateMailContact = () => useSaveMailContact((fields: MailContactFields) => api("/mail/contacts", { method: "POST", body: fields }));
export const useAddContactEmail = () => useSaveMailContact(({ id, email }: { id: number; email: string }) => api(`/mail/contacts/${id}/emails`, { method: "POST", body: { email } }));

const useSeats = (path: string) =>
  useQuery({ queryKey: [KEY, path], queryFn: ({ signal }) => api<{ places: MailPlace[] }>(`/mail/${path}`, { signal }).then((r) => r.places) });

export const useMailTaskSeats = () => useSeats("task-places");
export const useMailFilingSeats = () => useSeats("filing-places");

/** Who may be given a task there. */
export const useMailTaskPeople = (place: string) =>
  useQuery({ queryKey: [KEY, "task-people", place], enabled: place !== "mine", queryFn: ({ signal }) => api<{ people: { id: number; name: string }[] }>(`/mail/task-people?place=${encodeURIComponent(place)}`, { signal }).then((r) => r.people) });

export function useCreateMailTask(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (fields: MailTaskFields) => api<{ task: MailTask }>(`/mail/conversations/${id}/tasks`, { method: "POST", body: fields }).then((r) => r.task),
    onSuccess: (task) => client.setQueryData<Opened>(conversationKey(id), (o) => o && { ...o, tasks: [...o.tasks.filter((t) => t.id !== task.id), task] }),
  });
}

export const useFileMailAttachment = () =>
  useMutation({ mutationFn: ({ id, place }: { id: number; place: string }) => api(`/mail/attachments/${id}/file`, { method: "POST", body: { place } }) });

/** What a comment speaks of: a conversation, or a new email being read. */
export type Discussed = number | `review-${number}`;
const discussedPath = (place: Discussed) => (typeof place === "number" ? `/mail/conversations/${place}` : `/mail/reviews/${place.slice("review-".length)}`);
const discussedKey = (place: Discussed) => (typeof place === "number" ? conversationKey(place) : reviewKey(Number(place.slice("review-".length))));

// What someone just wrote or removed is there at once; the count on the rows follows.
function useMailCommentGesture<T, R>(place: Discussed, ask: (input: T) => Promise<R>, apply: (comments: MailComment[], input: T, answer: R) => MailComment[]) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ask,
    onSuccess: (answer, input) => {
      client.setQueryData<{ comments: MailComment[] }>(discussedKey(place), (o) => o && { ...o, comments: apply(o.comments, input, answer) });
      // Nova, called in it, has taken her place.
      if (typeof answer === "object" && /@nova\b/i.test((answer as { body?: string } | null)?.body ?? "")) void client.invalidateQueries({ queryKey: discussedKey(place) });
      void client.invalidateQueries({ queryKey: [KEY, "list"] });
    },
  });
}

export const useAddMailComment = (place: Discussed) =>
  useMailCommentGesture(place, (body: string) => api<{ comment: MailComment }>(`${discussedPath(place)}/comments`, { method: "POST", body: { body } }).then((r) => r.comment),
    (comments, _, comment) => [...comments.filter((c) => c.id !== comment.id), comment]);

export const useEditMailComment = (place: Discussed) =>
  useMailCommentGesture(place, ({ comment, body }: { comment: number; body: string }) => api<{ comment: MailComment }>(`/mail/comments/${comment}`, { method: "PATCH", body: { body } }).then((r) => r.comment),
    (comments, _, edited) => comments.map((c) => (c.id === edited.id ? edited : c)));

export const useRemoveMailComment = (place: Discussed) =>
  useMailCommentGesture(place, (comment: number) => api(`/mail/comments/${comment}`, { method: "DELETE" }), (comments, comment) => comments.filter((c) => c.id !== comment));

export const useRefreshMail = () => {
  const client = useQueryClient();
  return useCallback(() => void refreshMail(client), [client]);
};

export const useMailRecipients = (query: string) =>
  useQuery<MailAddress[]>({
    queryKey: [KEY, "recipients", query],
    enabled: query.length >= 2,
    placeholderData: keepPreviousData,
    queryFn: ({ signal }) => api<{ recipients: MailAddress[] }>(`/mail/recipients?q=${encodeURIComponent(query)}`, { signal }).then((r) => r.recipients),
  });

/** Who wrote the emails a search finds, whoever is chosen already. */
export function useMailSenders(view: Search, typed: string) {
  const params = searchParams({ ...view, from: undefined });
  if (typed) params.set("sender", typed);
  return useQuery<MailAddress[]>({
    queryKey: [KEY, "senders", params.toString()],
    placeholderData: keepPreviousData,
    queryFn: ({ signal }) => api<{ senders: MailAddress[] }>(`/mail/senders?${params}`, { signal }).then((r) => r.senders),
  });
}

const PRESENCE_EVERY = 10_000;

// Tells the others who has this conversation open and who is writing, and learns
// the same about them.
export function useMailPresence(id: number, writing: boolean) {
  const client = useQueryClient();
  useEffect(() => {
    const say = () => {
      if (document.visibilityState !== "visible") return;
      void api<{ presences: MailPresence[]; notifications_read: number }>(`/mail/conversations/${id}/presence`, { method: "PUT", body: { writing } })
        .then(({ presences: attendances, notifications_read }) => {
          client.setQueryData<Opened>(conversationKey(id), (o) => o && { ...o, presences: attendances });
          // What the bell said about it has been seen.
          if (notifications_read > 0) void Promise.all([client.invalidateQueries({ queryKey: ["my-notifications"] }), client.invalidateQueries({ queryKey: homeQueryKey })]);
        })
        .catch(() => undefined);
    };
    say();
    const every = window.setInterval(say, PRESENCE_EVERY);
    return () => window.clearInterval(every);
  }, [client, id, writing]);
  useEffect(() => () => void api(`/mail/conversations/${id}/presence`, { method: "DELETE" }).catch(() => undefined), [id]);
}

const NEWS_EVERY = 20_000;
// The time Gmail usually takes to answer the server.
const NEWS_AFTER = 4_000;

// While the space is open and in view, Gmail is asked for news and the screen follows.
export function useMailNews() {
  const client = useQueryClient();
  useEffect(() => {
    let later = 0;
    const ask = () => {
      if (document.visibilityState !== "visible") return;
      void api("/mail/sync", { method: "POST" }).catch(() => undefined);
      window.clearTimeout(later);
      later = window.setTimeout(() => void refreshMail(client), NEWS_AFTER);
    };
    ask();
    const every = window.setInterval(ask, NEWS_EVERY);
    document.addEventListener("visibilitychange", ask);
    return () => {
      window.clearInterval(every);
      window.clearTimeout(later);
      document.removeEventListener("visibilitychange", ask);
    };
  }, [client]);
}
