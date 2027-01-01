import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { QueryClientProvider } from "@tanstack/react-query";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { MailBin, MailComment, MailContactDraft, MailConversation, MailCorrespondent, MailDelivery, MailDraft, MailForward, MailInvitation, MailMessage, MailNewsletter, MailNovaDraft, MailOverview, MailPerson, MailPresence, MailReview, MailTask, MailTemplate, MailTransfer } from "../../api/mail";
import { makeQueryClient, routes } from "../../app/App";
import { compare } from "./diff";
import { readAddresses, readDraft, readNote } from "./draft";
import { emptied, fillIn, firstNameOf } from "./firstName";
import { dayIn, fileSize, leavingTime, longDate, shortDate } from "./format";
import { repeatsOf, whenOf } from "./Invitation";
import { mornings } from "./Later";
import { withoutPictures } from "./markup";
import { pathOf, readPlace } from "./paths";
import { attachments, freed, freeName, leaving, opened as openedEmail } from "./pictures";
import { bodyOf, paste, write } from "./testing";

vi.mock("../../api/directUpload", async (all) => ({ ...(await all<object>()), sendFile: vi.fn((file: File) => (file.name.startsWith("lost") ? Promise.reject(new Error("lost")) : Promise.resolve(`signed-${file.name}`))) }));

const wallonie = { id: 3, name: "Wallonie", color: "plum" as const, email_address: "wallonie@exemple.org", personal: false };
const academy = { id: 4, name: "Academy", color: "red" as const, email_address: "formations@exemple.org", personal: false };
const mine = { id: 9, name: "Ma boîte", color: "plum" as const, email_address: "camille@exemple.org", personal: true };
const camille = { id: 1, name: "Camille Lambert", short_name: "Camille" };
const lucas = { id: 2, name: "Lucas Delvaux", short_name: "Lucas" };

const conversation = (id: number, o: Partial<MailConversation> = {}): MailConversation => ({
  id, subject: `Sujet ${id}`, snippet: "Extrait", status: "to_handle", waiting_until: null, scheduled_at: null, correspondent: { name: `Personne ${id}`, email: `p${id}@exemple.org` },
  mailbox: wallonie, assignee: camille, messages_count: 1, has_attachments: false, at: "2026-12-23T15:42:00Z", moving: false, unread: false, comments_count: 0, bookmarked: false, newsletter: null, bin: null, ...o,
});
const message = (id: number, o: Partial<MailMessage> = {}): MailMessage => ({
  id, outgoing: false, at: "2026-12-23T15:42:00Z", from: { name: "Hélène Marchal", email: "helene@ecole.exemple.org" }, to: [{ name: null, email: wallonie.email_address }], cc: [], bcc: [],
  author: null, excerpt: `Extrait ${id}`, attachments: [], body: { text: `Texte ${id}`, quoted: null }, ...o,
});
const unsigned = (p: MailPerson) => ({ ...p, signature: null });
const overview = (o: Partial<MailOverview> = {}): MailOverview => ({
  me: 1, counts: { mine: 2, unassigned: 3, newsletters: 0, reviews: 0 }, mailboxes: [{ ...wallonie, status: "active", to_handle: 5, importing: false }], personal: { can_connect: false, mailbox: null }, people: [unsigned(camille), unsigned(lucas)], nova: null, stopped: [], scheduled: [], reviews: [], drafts: [], ...o,
});

const delivery = (o: Partial<MailDelivery> = {}): MailDelivery => ({
  id: 900, mailbox_id: 3, conversation_id: 10, review: null, draft: null, forward: null, author: camille, mine: true, status: "queued", problem: null, then: "done", waiting_until: null,
  send_at: "2026-12-23T15:42:10Z", to: [{ name: "Personne 10", email: "p10@exemple.org" }], cc: [], bcc: [], subject: "Re: Sujet 10", body: "Bonjour\n\nCamille", files: [], ...o,
});

const comment = (id: number, o: Partial<MailComment> = {}): MailComment => ({ id, body: `Commentaire ${id}`, at: "2026-12-23T16:00:00Z", edited: false, mine: false, nova: false, thinking: false, author: lucas, ...o });

const letter = (o: Partial<MailNewsletter> = {}): MailNewsletter => ({
  id: 70, name: "Réseau des haies vives", issues: 8, since: "2026-01-12T08:00:00Z", received_in: ["Wallonie", "Academy"], filed: { at: "2026-12-23T16:00:00Z", by: camille },
  unsubscribe: [{ mailbox: "Wallonie", way: "automatic", url: null }, { mailbox: "Academy", way: "page", url: "https://lettres.exemple.org/adieu" }], unsubscribed: null, ...o,
});

const review = (o: Partial<MailReview> = {}): MailReview => ({
  id: 7, status: "asked", turn: 1, held: true, author: lucas, reviewer: camille, note: "Le ton te va ?", at: "2026-12-23T16:00:00Z", mailbox_id: 3, conversation_id: null,
  to: [{ name: "Odile Garnier", email: "odile@exemple.org" }], cc: [], bcc: [], subject: "Visite du verger", body: "Bonjour Odile,\n\nOn passe mardi.\n\nLucas", before: null, files: [], ...o,
});

const kept = (o: Partial<MailDraft> = {}): MailDraft => ({
  id: 12, source: "claude", version: 1, gmail_only: null, author: camille, at: "2026-12-24T09:00:00Z", mailbox_id: 3, conversation_id: null,
  to: [{ name: "Odile Garnier", email: "odile@exemple.org" }], cc: [], bcc: [], subject: "Visite du verger", body: "Bonjour Odile,\n\nOn passe mardi.\n\nCamille", files: [], ...o,
});

const binned = (o: Partial<MailBin> = {}): MailBin => ({ as: "trash", at: "2026-12-23T16:00:00Z", by: camille, erased_at: "2027-01-22T16:00:00Z", ...o });

type Call = { url: string; method: string; body?: Record<string, unknown> };

const invitation = (o: Partial<MailInvitation> = {}): MailInvitation => ({
  id: 5, title: "Visite de la cour", location: "École des Tilleuls", video_url: null, starts_at: "2027-01-06T09:00:00Z", ends_at: "2027-01-06T10:30:00Z", all_day: false, repeats: null, cancelled: false, past: false,
  organizer: { name: "Hélène Marchal", email: "helene@ecole.exemple.org" }, answer: null, answered_by: null, answerable: true, event_url: null, ...o,
});

function open(path: string, { space = overview(), rows = [conversation(10), conversation(11)], messages = [message(100)], opened = {}, role = "member", deliveries = [], presences: presences = [], comments = [], transfers = [], forwards = [], gone = [], newsletter = null, nova = null, templates = [], strangers = [], tasks = [], person, likely = [], reviewed = null, conflict, refusal, refusedFile }: {
  space?: MailOverview; rows?: MailConversation[]; messages?: MailMessage[]; opened?: Partial<MailConversation>; role?: string; deliveries?: MailDelivery[]; presences?: MailPresence[]; comments?: MailComment[]; transfers?: MailTransfer[]; forwards?: MailForward[]; gone?: number[]; newsletter?: MailNewsletter | null; nova?: MailNovaDraft | null; templates?: MailTemplate[]; strangers?: string[]; tasks?: MailTask[]; person?: Partial<MailCorrespondent>; likely?: MailContactDraft["likely"]; reviewed?: MailReview | null; /** What a colleague made of the draft meanwhile. */ conflict?: MailDraft; refusal?: string; refusedFile?: number;
} = {}) {
  const calls: Call[] = [];
  let prepared = nova;
  let read = reviewed;
  let dropped: MailDraft[] = [];
  const json = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
  vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string, init?: RequestInit) => {
    const call: Call = { url: url.replace("/api/v1", ""), method: init?.method ?? "GET", body: init?.body ? JSON.parse(init.body as string) : undefined };
    if (call.url.startsWith("/mail")) calls.push(call);
    const [, id] = /^\/mail\/conversations\/(\d+)$/.exec(call.url) ?? [];
    if (id) return json({ conversation: { ...conversation(Number(id), opened), ...call.body, ...(call.body?.assignee_id === 2 ? { assignee: lucas } : {}) }, messages, reply: { to: [{ name: "Personne 10", email: "p10@exemple.org" }], cc: [] }, deliveries, presences: presences, comments, transfers, forwards, newsletter, nova_draft: prepared, review: read, drafts: space.drafts.filter((d) => d.conversation_id === Number(id)), strangers, tasks });
    if (/^\/mail\/conversations\/\d+\/newsletter$/.test(call.url)) {
      if (refusal) return json({ error: { code: refusal } }, 422);
      return json({ newsletter: call.method === "POST" ? { id: 70, name: letter().name, issues: 8 } : { name: letter().name, by: "list", sender: "lettre@haies.exemple.org", issues: 8, mailboxes: [{ name: "Wallonie", issues: 6 }, { name: "Academy", issues: 2 }] } });
    }
    if (/\/nova-draft$/.test(call.url)) {
      if (refusal) return json({ error: { code: refusal } }, 503);
      if (call.method === "DELETE") { prepared = null; return Promise.resolve(new Response(null, { status: 204 })); }
      prepared = { id: 41, status: "ready", body: "Bonjour Hélène,\n\nVoici.\n\nÀ bientôt,", sources: ["academy"] };
      return json({ nova_draft: { id: 41, status: "working", body: null, sources: [] } }, 202);
    }
    if (call.url === "/mail/personal-mailbox/authorization") return new Promise(() => {});
    if (call.url === "/mail/personal-mailbox") return Promise.resolve(new Response(null, { status: 204 }));
    if (call.url === "/mail/signature") {
      if (call.method === "GET") return json({ signature: null, suggestion: "**Camille Lambert**\n0470 00 00 00" });
      return json({ signature: call.body?.body || null });
    }
    if (call.url === "/mail/newsletters") return json({ newsletters: [{ id: 70, name: letter().name, issues: 8 }, { id: 71, name: "Permaculture sans frontières", issues: 3 }] });
    if (call.url === "/mail/newsletters/70/unsubscribe") return json({ left: ["Wallonie"], pages: [{ mailbox: "Academy", url: "https://lettres.exemple.org/adieu" }] });
    if (call.url === "/mail/newsletters/70") return json({ restored: 8 });
    if (/\/templates(\/\d+)?$/.test(call.url)) {
      if (call.method === "GET") return json({ templates });
      if (call.method === "DELETE") { templates = []; return Promise.resolve(new Response(null, { status: 204 })); }
      return json({ template: { id: 61, ...call.body } }, 201);
    }
    if (call.url.startsWith("/mail/senders")) return json({ senders: [{ name: "Hélène Marchal", email: "helene@ecole.exemple.org" }] });
    if (call.url === "/mail/batch") return json({ done: (call.body?.conversation_ids as number[]).filter((i) => !gone.includes(i)), refused: gone.map((i) => ({ id: i, code: "being_answered" })) });
    if (call.url === "/mail/invitations/5/answer") {
      if (refusal) return json({ error: { code: refusal } }, 502);
      const answered = invitation({ answer: call.body?.answer as "accepted", answered_by: camille });
      messages = messages.map((m) => ({ ...m, invitations: [answered] }));
      return json({ invitation: answered });
    }
    if (/\/bookmark$/.test(call.url)) return refusal ? json({ error: { code: refusal } }, 403) : json({ bookmarked: call.method === "POST" });
    if (/\/bin$/.test(call.url)) return refusal ? json({ error: { code: refusal } }, 422) : json({ conversation: conversation(10, { bin: call.method === "POST" ? { ...binned(), as: call.body?.as as "trash" } : null }) });
    if (/\/transfer$/.test(call.url)) return refusal ? json({ error: { code: refusal } }, 409) : json({ conversation: conversation(10, { moving: true, mailbox: academy, assignee: call.body?.assignee_id === 2 ? lucas : camille }) });
    const [, step] = /^\/mail\/reviews(?:\/7(\/ask|\/approve|\/take-back|\/seen)?)?$/.exec(call.url) ?? [];
    if (call.url.startsWith("/mail/reviews") && !call.url.endsWith("/comments")) {
      if (step === "/seen") return json({ notifications_read: 1 });
      if (call.method === "DELETE") return Promise.resolve(new Response(null, { status: 204 }));
      if (refusal) return json({ error: { code: refusal } }, refusal === "not_found" ? 404 : 409);
      const { reviewer_id, ...email } = (call.body ?? {}) as { reviewer_id?: number };
      if (call.url === "/mail/reviews") read = review({ ...email, held: false, author: camille, reviewer: reviewer_id === 2 ? lucas : camille });
      if (step === "/approve") read = review({ ...read, ...email, status: "approved", turn: 2, held: false });
      if (step === "/take-back") read = review({ ...read, status: "taken_back", turn: 2, held: true });
      return json({ review: read, comments });
    }
    if (call.url.startsWith("/mail/drafts/")) {
      const change = (o: Partial<MailDraft> | null) => { space = { ...space, drafts: o ? space.drafts.map((d) => ({ ...d, ...o })) : [] }; };
      if (call.method === "DELETE") { dropped = space.drafts; change(null); return Promise.resolve(new Response(null, { status: 204 })); }
      if (call.url.endsWith("/restore")) { space = { ...space, drafts: dropped }; return json({ draft: dropped[0] }); }
      if (conflict && conflict.version !== call.body?.version) { change(conflict); return json({ error: { code: "draft_changed" } }, 409); }
      const { files: _files, version, ...email } = call.body as { files: string[]; version: number };
      change({ ...email, version: version + 1 });
      return json({ draft: space.drafts[0] });
    }
    if (/\/comments$/.test(call.url)) return refusal ? json({ error: { code: refusal } }, 403) : json({ comment: comment(501, { mine: true, author: camille, body: call.body?.body as string }) }, 201);
    if (/^\/mail\/comments\/\d+$/.test(call.url)) return call.method === "DELETE" ? Promise.resolve(new Response(null, { status: 204 })) : json({ comment: comment(500, { mine: true, author: camille, edited: true, body: call.body?.body as string }) });
    if (call.url === "/mail/deliveries") return refusal ? json({ error: { code: refusal } }, 422) : json({ delivery: delivery({ conversation_id: (call.body?.conversation_id as number) ?? null, body: call.body?.body as string, then: call.body?.then as "done", ...(call.body?.forward_message_id ? { forward: { message_id: call.body.forward_message_id as number, conversation_id: 10 } } : {}), ...(call.body?.send_at ? { status: "scheduled", send_at: `${call.body.send_at as string}:00+01:00` } : {}) }) }, 201);
    if (/^\/mail\/deliveries\/\d+$/.test(call.url)) return json({ delivery: delivery({ status: "cancelled", body: "Bonjour repris", ...(calls.some((c) => c.body?.forward_message_id) ? { conversation_id: null, forward: { message_id: 100, conversation_id: 10 }, files: [{ filename: "plan.pdf", byte_size: 1200, signed_id: "copy-1" }] } : {}) }) });
    if (/\/presence$/.test(call.url)) return Promise.resolve(new Response(null, { status: 204 }));
    if (call.url.startsWith("/mail/recipients")) return json({ recipients: [{ name: "Odile Garnier", email: "odile@exemple.org" }] });
    if (/\/read$/.test(call.url) || call.url === "/mail/sync") return Promise.resolve(new Response(null, { status: 204 }));
    if (call.url.startsWith("/mail/correspondent?")) return json({ correspondent: { email: "p10@exemple.org", contact: null, can_create: true, registrations: null, projects: null, exchanges: { total: 0, latest: [] }, ...person } });
    if (/\/contact-draft$/.test(call.url)) return json({ contact_draft: { email: "p10@exemple.org", first_name: "Hélène", last_name: "Marchal", organisation: "École des Tilleuls", phone: null, city: "Namur", likely } });
    if (/^\/mail\/contacts(\/\d+\/emails)?$/.test(call.url)) return refusal ? json({ error: { code: refusal } }, 422) : json({ contact: { id: 20, name: "Hélène Marchal" } }, 201);
    if (call.url === "/mail/task-places") return json({ places: [{ value: "mine", name: null, kind: "mine" }, { value: "list:30", name: "Accueil", kind: "collective" }, { value: "project:8", name: "Cour des Tilleuls", kind: "project" }] });
    if (call.url.startsWith("/mail/task-people?")) return json({ people: [{ id: 1, name: camille.name }, { id: 2, name: lucas.name }] });
    if (/\/tasks$/.test(call.url)) return refusal ? json({ error: { code: refusal } }, 422) : json({ task: { id: 80, title: call.body?.title, done: false, url: "/app/projects/8/todos/800", place: "Cour des Tilleuls", at: "2026-12-23T17:00:00Z", author: camille } }, 201);
    if (call.url === "/mail/filing-places") return json({ places: [{ value: "folder:40", name: null, kind: "library" }, { value: "folder:41", name: "Plans", kind: "library" }, { value: "project:8", name: "Cour des Tilleuls", kind: "project" }] });
    if (/\/file$/.test(call.url)) return call.url.includes(`/${refusedFile}/`) ? json({ error: { code: "attachment_gone" } }, 404) : json({ file: { id: 900, title: "plan.pdf" } }, 201);
    if (/^\/mail\/messages\/\d+\/files$/.test(call.url)) return refusal ? json({ error: { code: refusal } }, 502) : json({ files: [{ filename: "plan.pdf", byte_size: 1200, signed_id: "copy-1" }, { filename: "budget.xlsx", byte_size: 900, signed_id: "copy-2" }] }, 201);
    if (call.url.startsWith("/mail/messages/")) return json({ message: message(Number(call.url.split("/")[3]), {
      attachments: messages.find((m) => m.id === Number(call.url.split("/")[3]))?.attachments ?? [], body: { text: "Le corps demandé", quoted: null } }) });
    if (call.url.startsWith("/mail/conversations")) return json({ conversations: rows, next: null });
    if (call.url === "/mail") return json({ mail: space });
    if (url.endsWith("/me")) return json({ me: { id: 1, name: camille.name, first_name: "Camille", last_name: "Lambert", email: "camille@exemple.org", kind: "human", grants: ["mail"], active_member: true, current_hub: { id: 1, name: "Hub" }, hubs: [{ id: 1, name: "Hub", role, default: true }] } });
    return json({}, 404);
  }));
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  render(<QueryClientProvider client={makeQueryClient()}><RouterProvider router={router} /></QueryClientProvider>);
  return { calls, router, writes: () => calls.filter((c) => c.method !== "GET" && c.url !== "/mail/sync" && !c.url.endsWith("/presence")) };
}

const NOVA = { id: 99, name: "Nova", short_name: "Nova" };

const at = (router: ReturnType<typeof createMemoryRouter>) => router.state.location.pathname + router.state.location.search;

// The dates of the samples are read from December 2026: a later year changes what the screen writes.
beforeEach(() => {
  vi.setSystemTime(new Date("2026-12-28T10:00:00+01:00"));
});
afterEach(() => {
  vi.useRealTimers();
});

describe("Mail", () => {
  beforeEach(() => {
    Element.prototype.scrollIntoView = () => undefined;
    vi.stubGlobal("ResizeObserver", class { observe() {} disconnect() {} });
    // jsdom lays nothing out: every element would look hidden, as on a phone.
    Object.defineProperty(HTMLElement.prototype, "offsetParent", { configurable: true, get() { return document.body; } });
  });
  afterEach(() => {
    cleanup();
    window.localStorage.clear();
    vi.unstubAllGlobals();
  });

  it("lists what is mine, with the mailboxes and what waits in each", async () => {
    const { calls } = open("/mail", { rows: [conversation(10, { unread: true }), conversation(11)] });
    const list = within(await screen.findByRole("region", { name: "À moi" }));
    expect(await list.findByRole("link", { name: /Personne 10/ })).toHaveAttribute("href", "/mail/conversations/10");
    expect(list.getAllByRole("img", { name: "Non lu" })).toHaveLength(1);
    expect(calls.some((c) => c.url === "/mail/conversations?view=mine&status=to_handle")).toBe(true);
    const nav = within(screen.getByRole("navigation", { name: "Boîtes mail" }));
    expect(nav.getAllByRole("link", { name: /^À attribuer ?3 ?à traiter$/ })[0]).toHaveAttribute("href", "/mail/unassigned");
    expect(nav.getAllByRole("link", { name: /^Wallonie ?5 ?à traiter$/ })[0]).toHaveAttribute("href", "/mail/mailboxes/3");
    expect(calls.some((c) => c.url === "/mail/sync" && c.method === "POST")).toBe(true);
  });

  describe("drafts", () => {
    const field = () => screen.findByRole("textbox", { name: "Ton message" });
    const patches = (writes: () => Call[]) => writes().filter((c) => c.method === "PATCH");

    it("lists what Claude prepared for me before what lies in the shared mailboxes", async () => {
      open("/mail/drafts", { space: overview({ drafts: [kept(), kept({ id: 13, source: "gmail", author: null, subject: "Devis", conversation_id: 10 })] }) });
      expect(await screen.findByRole("region", { name: "Pour toi" })).toHaveTextContent(/À Odile Garnier.*Visite du verger.*Bonjour Odile, On passe mardi.*Claude/);
      expect(within(screen.getByRole("region", { name: "Boîtes partagées" })).getByRole("link")).toHaveAttribute("href", "/mail/drafts/13");
      expect(screen.getAllByRole("link", { name: /^Brouillons ?2 ?à relire$/ })[0]).toHaveAttribute("href", "/mail/drafts");
    });

    it("saves what one corrects, then sends that version", async () => {
      vi.useFakeTimers({ shouldAdvanceTime: true });
      const { writes, router } = open("/mail/drafts/12", { space: overview({ drafts: [kept()] }) });
      const text = await field();
      expect(bodyOf(text)).toBe("Bonjour Odile,\n\nOn passe mardi.\n\nCamille");
      expect(screen.getByText("Claude a préparé ce brouillon pour toi")).toBeInTheDocument();
      write(text, "Bonjour Odile,\n\nOn passe jeudi.");
      await act(() => vi.advanceTimersByTimeAsync(1500));
      expect(await screen.findByText("Enregistré")).toBeInTheDocument();
      expect(patches(writes)).toHaveLength(1);
      expect(patches(writes)[0]).toMatchObject({ url: "/mail/drafts/12", body: { version: 1, body: "Bonjour Odile,\n\nOn passe jeudi.", subject: "Visite du verger" } });
      // Not saved yet when one sends it: it is first.
      write(text, "Bonjour Odile,\n\nOn passe vendredi.");
      fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
      await waitFor(() => expect(writes().at(-1)).toMatchObject({ url: "/mail/deliveries", body: { draft_id: 12, draft_version: 3, body: "Bonjour Odile,\n\nOn passe vendredi.", mailbox_id: 3 } }));
      await waitFor(() => expect(at(router)).toBe("/mail/drafts"));
      vi.useRealTimers();
    });

    it("throws one away, and brings it back", async () => {
      const { writes, router } = open("/mail/drafts/12", { space: overview({ drafts: [kept()] }) });
      await field();
      fireEvent.click(screen.getByRole("button", { name: "Supprimer" }));
      expect(await screen.findByText("Brouillon supprimé")).toBeInTheDocument();
      expect(at(router)).toBe("/mail/drafts");
      expect(await screen.findByText("Aucun brouillon.")).toBeInTheDocument();
      fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
      expect(await screen.findByRole("region", { name: "Pour toi" })).toBeInTheDocument();
      expect(writes().map((c) => [c.method, c.url])).toEqual([["DELETE", "/mail/drafts/12"], ["POST", "/mail/drafts/12/restore"]]);
    });

    it("asks which text stays when it changed elsewhere meanwhile", async () => {
      vi.useFakeTimers({ shouldAdvanceTime: true });
      const { writes } = open("/mail/drafts/12", { space: overview({ drafts: [kept()] }), conflict: kept({ version: 2, body: "Écrit ailleurs" }) });
      const text = await field();
      write(text, "Écrit ici");
      await act(() => vi.advanceTimersByTimeAsync(1500));
      expect(await screen.findByText("Ce brouillon a changé ailleurs pendant que tu écrivais.")).toBeInTheDocument();
      expect(bodyOf(text)).toBe("Écrit ici");
      fireEvent.click(screen.getByRole("button", { name: "Garder la mienne" }));
      await waitFor(() => expect(patches(writes).at(-1)!.body).toMatchObject({ version: 2, body: "Écrit ici" }));
      expect(screen.queryByText(/a changé ailleurs/)).toBeNull();
      vi.useRealTimers();
    });

    it("opens an answer in its conversation, from the list or from there", async () => {
      open("/mail/drafts/12", { space: overview({ drafts: [kept({ conversation_id: 10, subject: "Re: Sujet 10" })] }) });
      expect(bodyOf(await field())).toContain("On passe mardi.");
      expect(screen.getByRole("heading", { name: "Sujet 10" })).toBeInTheDocument();
      cleanup();
      const { writes } = open("/mail/conversations/10", { space: overview({ drafts: [kept({ conversation_id: 10 })] }) });
      const card = within(await screen.findByRole("article", { name: "Claude a préparé ce brouillon pour toi" }));
      expect(screen.queryByRole("textbox", { name: "Ton message" })).toBeNull();
      fireEvent.click(card.getByRole("button", { name: "Relire et modifier" }));
      await field();
      expect(screen.queryByRole("article", { name: "Claude a préparé ce brouillon pour toi" })).toBeNull();
      fireEvent.click(screen.getByRole("button", { name: "Envoyer et traiter" }));
      await waitFor(() => expect(writes().at(-1)!.body).toMatchObject({ draft_id: 12, draft_version: 1, conversation_id: 10, seen_message_id: 100 }));
    });

    it("leaves to Gmail what cannot be finished here", async () => {
      open("/mail/drafts/12", { space: overview({ drafts: [kept({ source: "gmail", author: null, gmail_only: "too_large" })] }) });
      expect(await screen.findByText("Ses fichiers dépassent 18 Mo : termine-le dans Gmail.")).toBeInTheDocument();
      expect(screen.getByRole("link", { name: "Ouvrir Gmail" })).toHaveAttribute("href", "https://mail.google.com/mail/?authuser=wallonie%40exemple.org#drafts");
      expect(screen.queryByRole("textbox", { name: "Ton message" })).toBeNull();
    });
  });

  it("lets Nova prepare an answer, from one's notes, to read again", async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const { writes } = open("/mail/conversations/10", { space: overview({ nova: NOVA }) });
    fireEvent.click((await screen.findAllByRole("button", { name: /^Répondre/ }))[0]!);
    const text = screen.getByRole("textbox", { name: "Ton message" });
    write(text, "dire oui");
    fireEvent.click(screen.getByRole("button", { name: "Rédiger avec Nova" }));
    expect(await screen.findByText("Nova prépare un brouillon…")).toBeInTheDocument();
    expect(writes().at(-1)).toMatchObject({ url: "/mail/conversations/10/nova-draft", method: "POST", body: { notes: "dire oui" } });
    await act(() => vi.advanceTimersByTimeAsync(3500));
    await waitFor(() => expect(bodyOf(text)).toBe("Bonjour Hélène,\n\nVoici.\n\nÀ bientôt,\nCamille"));
    expect(screen.getByText(/à relire/)).toHaveTextContent("Brouillon de Nova, à relire. Source : agenda de l'Academy");
    expect(readDraft(1, 10)?.nova).toEqual({ id: 41, sources: ["academy"] });
    fireEvent.click(screen.getByRole("button", { name: "Effacer" }));
    expect(bodyOf(text)).toBe("\n\nCamille");
    await waitFor(() => expect(writes().at(-1)).toMatchObject({ url: "/mail/conversations/10/nova-draft", method: "DELETE" }));
    expect(await screen.findByRole("button", { name: "Rédiger avec Nova" })).toBeInTheDocument();
    vi.useRealTimers();
  });

  it("never replaces what one is writing with Nova's draft without asking", async () => {
    window.localStorage.setItem("my-semisto:mail-draft:1:10", JSON.stringify({ to: [], cc: [], bcc: [], files: [], body: "Mon texte", at: Date.now() }));
    open("/mail/conversations/10", { space: overview({ nova: NOVA }), nova: { id: 40, status: "ready", body: "Le sien", sources: [] } });
    const text = await screen.findByRole("textbox", { name: "Ton message" });
    expect(bodyOf(text)).toBe("Mon texte");
    fireEvent.click(screen.getByRole("button", { name: "Remplacer mon texte" }));
    expect(bodyOf(text)).toBe("Le sien\nCamille");
  });

  it("reuses a text of the mailbox, with the first name filled in", async () => {
    window.localStorage.setItem("my-semisto:mail-draft:1:10", JSON.stringify({ to: [{ name: "Hélène Marchal", email: "helene@ecole.exemple.org" }], cc: [], bcc: [], files: [], body: "\n\nCamille", at: Date.now() }));
    open("/mail/conversations/10", { templates: [{ id: 60, name: "Tarifs", body: "Voici nos tarifs." }, { id: 61, name: "Visite de terrain", body: "Bonjour {prénom},\n\nPassons te voir." }] });
    const text = await screen.findByRole("textbox", { name: "Ton message" });
    fireEvent.click(screen.getAllByRole("button", { name: "Réponses types" })[1]!);
    const search = await screen.findByRole("textbox", { name: "Chercher une réponse type" });
    fireEvent.change(search, { target: { value: "téRRain" } });
    expect(screen.queryByRole("button", { name: /^Tarifs/ })).toBeNull();
    fireEvent.keyDown(search, { key: "Enter" });
    expect(bodyOf(text)).toBe("Bonjour Hélène,\n\nPassons te voir.\n\nCamille");
    expect(text).toHaveFocus();
    const caret = document.getSelection()!;
    expect([caret.anchorNode!.textContent, caret.anchorOffset]).toEqual(["Passons te voir.", "Passons te voir.".length]);
  });

  it("keeps what one has just written for the next time, without the name nor the signature", async () => {
    window.localStorage.setItem("my-semisto:mail-draft:1:10", JSON.stringify({ to: [{ name: "Hélène Marchal", email: "helene@ecole.exemple.org" }], cc: [], bcc: [], files: [], body: "Bonjour Hélène,\n\nVoici.\n\nCamille", at: Date.now() }));
    const { writes } = open("/mail/conversations/10");
    await screen.findByRole("textbox", { name: "Ton message" });
    fireEvent.click(screen.getAllByRole("button", { name: "Réponses types" })[1]!);
    fireEvent.click(await screen.findByRole("button", { name: "Garder mon texte comme réponse type" }));
    const sheet = within(screen.getByRole("dialog", { name: "Nouvelle réponse type" }));
    expect(bodyOf(sheet.getByRole("textbox", { name: "Texte" }))).toBe("Bonjour {prénom},\n\nVoici.");
    fireEvent.click(sheet.getByRole("button", { name: "Enregistrer" }));
    expect(sheet.getByText("Donne-lui un nom.")).toBeInTheDocument();
    fireEvent.change(sheet.getByRole("textbox", { name: "Nom" }), { target: { value: "Réponse" } });
    fireEvent.click(sheet.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByText("Réponse type enregistrée")).toBeInTheDocument();
    expect(writes().at(-1)).toMatchObject({ url: "/mail/mailboxes/3/templates", method: "POST", body: { name: "Réponse", body: "Bonjour {prénom},\n\nVoici." } });
    expect(screen.queryByRole("dialog", { name: "Nouvelle réponse type" })).toBeNull();
  });

  it("signs with the first name until a signature is written, from what is known", async () => {
    const { writes } = open("/mail/conversations/10");
    fireEvent.click((await screen.findAllByRole("button", { name: /^Répondre/ }))[0]!);
    const text = await screen.findByRole("textbox", { name: "Ton message" });
    expect(bodyOf(text)).toBe("\n\nCamille");
    fireEvent.click(screen.getByRole("button", { name: "Compléter ma signature" }));
    const sheet = within(screen.getByRole("dialog", { name: "Ma signature" }));
    expect(bodyOf(await sheet.findByRole("textbox", { name: "Texte de la signature" }))).toBe("Camille Lambert\n0470 00 00 00");
    fireEvent.click(sheet.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.queryByRole("dialog", { name: "Ma signature" })).toBeNull());
    expect(writes().at(-1)).toMatchObject({ url: "/mail/signature", method: "PATCH", body: { body: "**Camille Lambert**\n0470 00 00 00" } });
    expect(bodyOf(text)).toBe("\n\nCamille Lambert\n0470 00 00 00");
    expect(await screen.findByRole("button", { name: "Modifier ma signature" })).toBeInTheDocument();
    // Nothing was written: there is no draft, and nothing to send.
    await waitFor(() => expect(window.localStorage.getItem("my-semisto:mail-draft:1:10")).toBeNull());
    fireEvent.click(screen.getByRole("button", { name: "Envoyer et traiter" }));
    expect(screen.getByText("Écris ton message d'abord.")).toBeInTheDocument();
  });

  const PLAN: MailMessage["attachments"] = [{ id: 1, filename: "plan.pdf", content_type: "application/pdf", byte_size: 1200, url: "/x" }, { id: 2, filename: "budget.xlsx", content_type: null, byte_size: 900, url: "/y" }];

  it("carries an email to someone else, with its files, and comes back to it when taken back", async () => {
    const { router, writes } = open("/mail/mailboxes/3/conversations/10", { opened: { subject: "RE: Fwd: La cour" }, messages: [message(100, { attachments: PLAN })] });
    fireEvent.click((await screen.findAllByRole("button", { name: "Faire suivre l'email de Hélène Marchal" }))[0]!);
    expect(router.state.location.pathname).toBe("/mail/mailboxes/3/conversations/10/forward/100");
    expect(await screen.findByRole("textbox", { name: "Objet" })).toHaveValue("Fwd: La cour");
    expect(within(screen.getByRole("region", { name: "Email transféré" })).getByText("Le corps demandé")).toBeInTheDocument();
    fireEvent.click(await screen.findByRole("button", { name: "Retirer budget.xlsx" }));
    const to = screen.getByRole("combobox", { name: "À" });
    fireEvent.change(to, { target: { value: "odile@exemple.org" } });
    fireEvent.keyDown(to, { key: "Enter" });
    // The original speaks for itself.
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    await screen.findByText("Email envoyé");
    expect(writes().at(-1)).toMatchObject({ url: "/mail/deliveries", body: { forward_message_id: 100, subject: "Fwd: La cour", to: [{ email: "odile@exemple.org" }], body: "\n\nCamille", files: ["copy-1"] } });
    expect(writes().at(-1)!.body).not.toHaveProperty("conversation_id");
    expect(router.state.location.pathname).toBe("/mail/mailboxes/3/conversations/10");
    fireEvent.click(screen.getByRole("button", { name: /^Annuler/ }));
    await waitFor(() => expect(bodyOf(screen.getByRole("textbox", { name: "Ton message" }))).toBe("Bonjour repris"));
    expect(router.state.location.pathname).toBe("/mail/mailboxes/3/conversations/10/forward/100");
    // The files are not copied a second time, nor those one took out.
    expect(screen.getByRole("button", { name: "Retirer plan.pdf" })).toBeInTheDocument();
    expect(writes().filter((c) => c.url.endsWith("/files"))).toHaveLength(1);
  });

  it("waits for the files of the email it carries, and asks again when they did not follow", async () => {
    const { writes } = open("/mail/conversations/10/forward/100", { messages: [message(100, { attachments: PLAN })], refusal: "gmail_unavailable" });
    expect(await screen.findByText(/n'ont pas suivi/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    fireEvent.click(screen.getByRole("button", { name: "Réessayer" }));
    await waitFor(() => expect(writes().map((c) => c.url)).toEqual(["/mail/messages/100/files", "/mail/messages/100/files"]));
  });

  it("says in the thread to whom an email was carried", async () => {
    open("/mail/conversations/10", { forwards: [{ id: 300, message_id: 100, conversation_id: 44, at: "2026-12-23T16:00:00Z", author: lucas, to: [{ name: "Odile Garnier", email: "odile@exemple.org" }], cc: [], bcc: [] }] });
    const line = await screen.findByText(/a fait suivre cet email à Odile Garnier/);
    expect(line).toHaveTextContent("Lucas a fait suivre");
    expect(screen.getByRole("link", { name: "Voir l'envoi" })).toHaveAttribute("href", "/mail/sent/conversations/44");
  });

  it("puts a reused text above a whole signature, lists included", async () => {
    const signature = "**Camille Lambert**\n- 0470 00 00 00\n- Semisto";
    open("/mail/conversations/10", { space: overview({ people: [{ ...camille, signature }, unsigned(lucas)] }), templates: [{ id: 60, name: "Tarifs", body: "Bonjour,\n\nVoici nos tarifs." }] });
    fireEvent.click((await screen.findAllByRole("button", { name: /^Répondre/ }))[0]!);
    const text = await screen.findByRole("textbox", { name: "Ton message" });
    fireEvent.click(screen.getAllByRole("button", { name: "Réponses types" })[1]!);
    fireEvent.click(await screen.findByRole("button", { name: /^Tarifs/ }));
    await waitFor(() => expect(JSON.parse(window.localStorage.getItem("my-semisto:mail-draft:1:10")!)).toMatchObject({ body: `Bonjour,\n\nVoici nos tarifs.\n\n${signature}` }));
    expect(text).toHaveFocus();
  });

  it("corrects a reused text, or takes it away after asking", async () => {
    const { writes } = open("/mail/conversations/10", { templates: [{ id: 60, name: "Tarifs", body: "Voici nos tarifs." }] });
    fireEvent.click((await screen.findAllByRole("button", { name: /^Répondre/ }))[0]!);
    fireEvent.click(screen.getAllByRole("button", { name: "Réponses types" })[1]!);
    fireEvent.click(await screen.findByRole("button", { name: "Modifier Tarifs" }));
    fireEvent.click(screen.getByRole("button", { name: "Supprimer" }));
    fireEvent.click(within(screen.getByRole("alertdialog", { name: "Supprimer cette réponse type ?" })).getByRole("button", { name: "Supprimer" }));
    expect(await screen.findByText("Réponse type supprimée")).toBeInTheDocument();
    expect(writes().at(-1)).toMatchObject({ url: "/mail/templates/60", method: "DELETE" });
  });

  it("says when Nova could not, and offers to try again", async () => {
    open("/mail/conversations/10", { space: overview({ nova: NOVA }), refusal: "nova_unavailable" });
    fireEvent.click((await screen.findAllByRole("button", { name: /^Répondre/ }))[0]!);
    fireEvent.click(screen.getByRole("button", { name: "Rédiger avec Nova" }));
    expect(await screen.findByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });

  it("calls Nova in a comment, who takes her place while she looks", async () => {
    open("/mail/conversations/10", {
      space: overview({ nova: NOVA }), nova: { id: 40, status: "ready", body: "Le sien", sources: [] },
      comments: [comment(500, { body: "@Nova résume", mine: true, author: camille }), comment(501, { nova: true, thinking: true, author: NOVA, body: "…" }), comment(502, { nova: true, author: NOVA, body: "Voilà." })],
    });
    expect(await screen.findByText("@Nova")).toHaveClass("bg-tuile-lavande");
    expect(screen.getByText("Je regarde…")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Supprimer" })).toBeInTheDocument();
    expect(screen.getAllByRole("button", { name: "Relire le brouillon de Nova" }).length).toBeGreaterThan(0);
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    fireEvent.change(screen.getByRole("combobox", { name: "Ton commentaire" }), { target: { value: "@no" } });
    expect(await screen.findByRole("option", { name: "Nova" })).toBeInTheDocument();
  });

  it("shows what the team said, after the email it follows, and its count on the row", async () => {
    open("/mail/conversations/10", {
      rows: [conversation(10, { comments_count: 2 })],
      opened: { correspondent: { name: "Hélène Marchal", email: "helene@ecole.exemple.org" } },
      messages: [message(100), message(101, { at: "2026-12-23T17:00:00Z" })],
      comments: [comment(500, { body: "@Camille tu réponds ?" }), comment(502, { at: "2026-12-23T17:30:00Z", body: "Voir https://exemple.org" })],
    });
    const blocks = await screen.findAllByRole("region", { name: "Commentaires de l'équipe" });
    expect(blocks).toHaveLength(2);
    expect(blocks[0]).toHaveTextContent("Entre nous, Hélène ne voit pas ce commentaire");
    expect(within(blocks[0]!).getByText("@Camille")).toHaveClass("bg-tuile-lavande");
    expect(blocks[0]!.compareDocumentPosition(screen.getByText("Texte 101")) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(within(blocks[1]!).getByRole("link", { name: "https://exemple.org" })).toBeInTheDocument();
    expect(within(blocks[0]!).queryByRole("button", { name: "Modifier ou supprimer" })).toBeNull();
    expect(screen.getByRole("link", { name: /Personne 10.*2 commentaires/s })).toBeInTheDocument();
  });

  const boxes = overview({ mailboxes: [{ ...wallonie, status: "active", to_handle: 5, importing: false }, { ...academy, status: "active", to_handle: 0, importing: false }, { ...academy, id: 5, name: "Ancienne", status: "disconnected", to_handle: 0, importing: false }] });

  it("moves a conversation to another mailbox and its new person, then opens the next one", async () => {
    const { router, writes } = open("/mail/mailboxes/3/conversations/10", { space: boxes });
    fireEvent.click((await screen.findAllByRole("button", { name: "Transférer" }))[0]!);
    const panel = within(screen.getByRole("dialog", { name: "Transférer" }));
    expect(panel.getByText(/Personne ne voit rien\./)).toBeInTheDocument();
    expect(within(panel.getByRole("listbox", { name: "Boîtes" })).getAllByRole("option")).toHaveLength(1);
    fireEvent.click(panel.getByRole("button", { name: "Attribuer à : Camille Lambert" }));
    fireEvent.click(await panel.findByRole("option", { name: /Lucas Delvaux/ }));
    fireEvent.click(panel.getByRole("button", { name: "Transférer" }));
    await waitFor(() => expect(at(router)).toBe("/mail/mailboxes/3/conversations/11"));
    expect(writes().find((c) => c.url.endsWith("/transfer"))).toMatchObject({ url: "/mail/conversations/10/transfer", method: "POST", body: { mailbox_id: 4, assignee_id: 2 } });
    expect(await screen.findByText("Conversation transférée vers Academy")).toBeInTheDocument();
  });

  it("keeps the person in charge unless told otherwise, and says why a transfer is refused", async () => {
    const { router, writes } = open("/mail/conversations/10", { space: boxes, refusal: "being_answered" });
    fireEvent.click((await screen.findAllByRole("button", { name: "Transférer" }))[0]!);
    fireEvent.keyDown(screen.getByRole("combobox", { name: "Chercher une boîte" }), { key: "Enter" });
    expect(await screen.findByText(/Une réponse est en train de partir/)).toBeInTheDocument();
    expect(writes().find((c) => c.url.endsWith("/transfer"))?.body).toEqual({ mailbox_id: 4 });
    expect(at(router)).toBe("/mail/conversations/10");
  });

  it("a transfer is taken back, and the conversation returns to who had it", async () => {
    const { writes } = open("/mail/conversations/10", { space: boxes });
    fireEvent.click((await screen.findAllByRole("button", { name: "Transférer" }))[0]!);
    const panel = within(screen.getByRole("dialog", { name: "Transférer" }));
    fireEvent.click(panel.getByRole("button", { name: "Attribuer à : Camille Lambert" }));
    fireEvent.click(await panel.findByRole("option", { name: "Ne plus l'attribuer" }));
    fireEvent.click(panel.getByRole("button", { name: "Transférer" }));
    fireEvent.click(await screen.findByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(writes().at(-1)).toMatchObject({ url: "/mail/batch", body: { conversation_ids: [10], undo_transfer: true, assignee_id: 1 } }));
  });

  it("files a newsletter with the issues already received, then opens the conversation that follows", async () => {
    const { writes, router } = open("/mail/conversations/10");
    fireEvent.click(await screen.findByRole("button", { name: "Ranger dans les newsletters" }));
    expect(await screen.findByRole("heading", { name: "Ranger «\u00a0Réseau des haies vives\u00a0» dans les newsletters ?" })).toBeInTheDocument();
    expect(await screen.findByText("6 dans Wallonie et 2 dans Academy, dont celui-ci.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Ranger" }));
    await waitFor(() => expect(at(router)).toBe("/mail/conversations/11"));
    expect(writes().filter((c) => c.url.endsWith("/newsletter"))).toHaveLength(1);
    fireEvent.click(await screen.findByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(writes().at(-1)).toMatchObject({ url: "/mail/newsletters/70", method: "DELETE" }));
  });

  it("says why an email cannot be filed among the newsletters", async () => {
    open("/mail/conversations/10", { refusal: "ours" });
    fireEvent.click(await screen.findByRole("button", { name: "Ranger dans les newsletters" }));
    expect(await screen.findByText(/ce n'est pas une newsletter/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Ranger" })).not.toBeInTheDocument();
  });

  it("lists the newsletters, with their own filters and nothing to assign", async () => {
    const { calls, router } = open("/mail/newsletters", { rows: [conversation(10, { newsletter: 70, comments_count: 3 })] });
    expect(await screen.findByText("3 commentaires")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Sélectionner" })).not.toBeInTheDocument();
    expect(screen.queryByRole("navigation", { name: "Statut" })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("link", { name: "Commentées" }));
    await waitFor(() => expect(calls.some((c) => c.url.includes("commented=1"))).toBe(true));
    fireEvent.click(screen.getByRole("button", { name: "Expéditeur" }));
    fireEvent.click(await screen.findByRole("option", { name: /Permaculture sans frontières/ }));
    await waitFor(() => expect(calls.some((c) => c.url.includes("newsletter_id=71") && c.url.includes("commented=1"))).toBe(true));
    expect(at(router)).toContain("/mail/newsletters");
  });

  it("an issue is read, commented, and nobody has to deal with it", async () => {
    const { writes } = open("/mail/newsletters/conversations/10", { opened: { newsletter: 70 }, newsletter: letter(), comments: [comment(500)] });
    expect(await screen.findByText("Commentaire 500")).toBeInTheDocument();
    expect(screen.getByText(/reçue dans Wallonie et Academy/)).toBeInTheDocument();
    expect(screen.getByText("8 numéros reçus depuis janvier")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Traité" })).not.toBeInTheDocument();
    fireEvent.change(screen.getByRole("combobox", { name: "Ajouter une idée" }), { target: { value: "Pour notre prochaine lettre" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(writes().at(-1)).toMatchObject({ url: "/mail/conversations/10/comments", body: { body: "Pour notre prochaine lettre" } }));
  });

  it("leaves a mailing list where it can, and gives the page where it cannot", async () => {
    const { writes } = open("/mail/newsletters/conversations/10", { opened: { newsletter: 70 }, newsletter: letter() });
    fireEvent.click(await screen.findByRole("button", { name: "Désabonner Semisto" }));
    expect(screen.getByRole("link", { name: "Ouvrir la page pour Academy" })).toHaveAttribute("href", "https://lettres.exemple.org/adieu");
    expect(writes().some((c) => c.url.includes("unsubscribe"))).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Désabonner" }));
    await waitFor(() => expect(writes().at(-1)).toMatchObject({ url: "/mail/newsletters/70/unsubscribe", method: "POST" }));
    expect(await screen.findByText("C'est demandé.")).toBeInTheDocument();
  });

  it("puts a newsletter back in the mailboxes", async () => {
    const { writes, router } = open("/mail/newsletters/conversations/10", { opened: { newsletter: 70 }, newsletter: letter() });
    fireEvent.click(await screen.findByRole("button", { name: "Ce n'est pas une newsletter" }));
    fireEvent.click(await screen.findByRole("button", { name: "Remettre" }));
    await waitFor(() => expect(writes().at(-1)).toMatchObject({ url: "/mail/newsletters/70", method: "DELETE" }));
    await waitFor(() => expect(at(router)).toBe("/mail/newsletters"));
  });

  describe("an invitation", () => {
    const invited = (o: Partial<MailInvitation> = {}) => ({ messages: [message(100, { invitations: [invitation(o)] })] });
    const card = () => screen.findByRole("region", { name: "Invitation : Visite de la cour" });

    it("says when and where, and answers the organizer", async () => {
      const { writes } = open("/mail/conversations/10", invited());
      const there = within(await card());
      expect(there.getByText("mercredi 6 janvier 2027, 10:00 à 11:30")).toBeInTheDocument();
      expect(there.getByText("École des Tilleuls")).toBeInTheDocument();
      expect(there.getByText("Organisé par Hélène Marchal")).toBeInTheDocument();
      expect(there.queryByRole("link", { name: "Voir dans l'agenda" })).toBeNull();
      fireEvent.click(there.getByRole("button", { name: "Oui" }));
      expect(await there.findByText("Tu as accepté. Hélène Marchal reçoit la réponse par email.")).toBeInTheDocument();
      expect(writes()).toContainEqual({ url: "/mail/invitations/5/answer", method: "POST", body: { answer: "accepted" } });
      expect(there.getByRole("button", { name: "Oui" })).toHaveAttribute("aria-pressed", "true");
      expect(there.getByRole("link", { name: "Voir dans l'agenda" })).toHaveAttribute("href", "/agenda?date=2027-01-06");
    });

    it("says what a colleague answered, how it repeats, and opens the video call", async () => {
      open("/mail/conversations/10", invited({ answer: "tentative", answered_by: lucas, repeats: { freq: "weekly", interval: 2 }, video_url: "https://visio.exemple.org/cour" }));
      const there = within(await card());
      expect(there.getByText("Lucas a répondu peut-être.")).toBeInTheDocument();
      expect(there.getByText(", toutes les 2 semaines")).toBeInTheDocument();
      expect(there.getByRole("link", { name: "Rejoindre la visio" })).toHaveAttribute("href", "https://visio.exemple.org/cour");
    });

    it("offers no answer once called off, and says when the answer did not leave", async () => {
      open("/mail/conversations/10", invited({ cancelled: true, answerable: false, answer: "accepted", answered_by: camille }));
      const there = within(await card());
      expect(there.getByText("Annulé")).toBeInTheDocument();
      expect(there.queryByRole("button")).toBeNull();
      expect(there.queryByRole("link")).toBeNull();
      cleanup();
      open("/mail/conversations/10", { ...invited(), refusal: "not_sent" });
      fireEvent.click(within(await card()).getByRole("button", { name: "Non" }));
      expect(await screen.findByText("La réponse n'est pas partie. Réessaie dans un instant.")).toBeInTheDocument();
      expect(within(await card()).getByRole("button", { name: "Non" })).toHaveAttribute("aria-pressed", "false");
    });
  });

  describe("the trash", () => {
    it("throws a conversation away, opens the next one, and takes it back", async () => {
      const { calls } = open("/mail/conversations/10");
      fireEvent.click(await screen.findByRole("button", { name: "Supprimer la conversation" }));
      expect(await screen.findByText("Conversation supprimée")).toBeInTheDocument();
      expect(calls).toContainEqual({ url: "/mail/conversations/10/bin", method: "POST", body: { as: "trash" } });
      fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
      await waitFor(() => expect(calls).toContainEqual({ url: "/mail/conversations/10/bin", method: "DELETE", body: undefined }));
    });

    it("puts a bookmark and takes it off, from the button and from the menu of a phone", async () => {
      const { calls } = open("/mail/conversations/10");
      const button = await screen.findByRole("button", { name: "Signet" });
      expect(button).toHaveAttribute("aria-pressed", "false");
      fireEvent.click(button);
      expect(await screen.findByText("Conversation dans tes signets")).toBeInTheDocument();
      await waitFor(() => expect(screen.getByRole("button", { name: "Signet" })).toHaveAttribute("aria-pressed", "true"));
      fireEvent.click(screen.getAllByRole("button", { name: "Autres actions" })[0]!);
      fireEvent.click(await screen.findByRole("button", { name: "Retirer le signet" }));
      expect(await screen.findByText("Signet retiré")).toBeInTheDocument();
      await waitFor(() => expect(screen.getByRole("button", { name: "Signet" })).toHaveAttribute("aria-pressed", "false"));
      expect(calls.filter((c) => c.url === "/mail/conversations/10/bookmark").map((c) => c.method)).toEqual(["POST", "DELETE"]);
    });

    it("says when the bookmark was not kept; an issue of a newsletter has one too", async () => {
      open("/mail/newsletters/conversations/10", { opened: { newsletter: 70 }, newsletter: letter(), refusal: "impersonation_refused" });
      fireEvent.click(await screen.findByRole("button", { name: "Signet" }));
      expect(await screen.findByText("Le signet n'a pas pu être enregistré. Réessaie.")).toBeInTheDocument();
      expect(screen.getByRole("button", { name: "Signet" })).toHaveAttribute("aria-pressed", "false");
    });

    it("reports a spam, and says why it could not", async () => {
      const { calls } = open("/mail/conversations/10", { refusal: "email_scheduled" });
      fireEvent.click((await screen.findAllByRole("button", { name: "Autres actions" }))[0]!);
      fireEvent.click(await screen.findByRole("button", { name: "Signaler comme spam" }));
      expect(await screen.findByText(/Un email est programmé/)).toBeInTheDocument();
      expect(calls.find((c) => c.url.endsWith("/bin"))?.body).toEqual({ as: "spam" });
    });

    it("lists what was deleted, by whom, and the spam apart", async () => {
      const { calls } = open("/mail/bin", { rows: [conversation(10, { bin: binned() }), conversation(11, { bin: binned({ by: null }) })] });
      expect(await screen.findByText("Par Camille, 23 déc.")).toBeInTheDocument();
      expect(screen.getByText("Dans Gmail, 23 déc.")).toBeInTheDocument();
      expect(screen.queryByRole("navigation", { name: "Statut" })).toBeNull();
      fireEvent.click(screen.getByRole("link", { name: "Spam" }));
      await waitFor(() => expect(calls.some((c) => c.url.includes("view=bin") && c.url.includes("spam=1"))).toBe(true));
    });

    it("a deleted conversation is only read, and put back", async () => {
      const { calls } = open("/mail/bin/conversations/10", { rows: [conversation(10, { bin: binned() })], opened: { bin: binned() }, comments: [comment(500, { mine: true })] });
      expect(await screen.findByText("Texte 100")).toBeInTheDocument();
      expect(screen.getByText(/Supprimée par Camille le 23 décembre\. Gmail l'efface le 22 janvier/)).toBeInTheDocument();
      for (const name of ["Répondre", "Traité", "Modifier"]) expect(screen.queryByRole("button", { name })).toBeNull();
      fireEvent.click(screen.getByRole("button", { name: "Remettre dans la boîte" }));
      expect(await screen.findByText("Conversation remise dans Wallonie")).toBeInTheDocument();
      expect(calls).toContainEqual({ url: "/mail/conversations/10/bin", method: "DELETE", body: undefined });
    });

    it("the links of a spam lead nowhere", async () => {
      open("/mail/bin/conversations/10?spam=1", { opened: { bin: binned({ as: "spam", by: null }) }, messages: [message(100, { body: { text: "Clique https://piege.exemple.org", quoted: null } })] });
      expect(await screen.findByText(/Prise pour un spam par Gmail/)).toBeInTheDocument();
      expect(screen.getByText("Clique https://piege.exemple.org")).toBeInTheDocument();
      expect(screen.queryByRole("link", { name: /piege/ })).toBeNull();
    });

    it("throws several away, and has them back", async () => {
      const { calls } = open("/mail");
      fireEvent.click((await screen.findAllByRole("button", { name: "Sélectionner" }))[0]!);
      for (const row of screen.getAllByRole("checkbox")) fireEvent.click(row);
      fireEvent.click(screen.getAllByRole("button", { name: "Supprimer" })[0]!);
      expect(await screen.findByText("2 conversations supprimées")).toBeInTheDocument();
      fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
      await waitFor(() => expect(calls.filter((c) => c.url === "/mail/batch").map((c) => c.body)).toEqual([{ conversation_ids: [10, 11], bin: "trash" }, { conversation_ids: [10, 11], restore: true }]));
    });
  });

  it("ticks several conversations and does the same to all", async () => {
    const { writes, router } = open("/mail", { space: boxes, rows: [10, 11, 12, 13].map((i) => conversation(i)), gone: [12] });
    await screen.findByRole("link", { name: /Personne 10/ });
    fireEvent.click(screen.getAllByRole("button", { name: "Sélectionner" })[0]!);
    fireEvent.click(screen.getByRole("checkbox", { name: /Personne 10/ }));
    fireEvent.click(screen.getByRole("checkbox", { name: /Personne 12/ }), { shiftKey: true });
    expect(screen.getByRole("heading", { name: "3 conversations sélectionnées" })).toBeInTheDocument();
    expect(screen.getByText("Tout ce que tu fais ici s'applique aux trois.")).toBeInTheDocument();
    expect(at(router)).toBe("/mail");
    fireEvent.click(screen.getByRole("button", { name: "Traité" }));
    expect(await screen.findByText("2 conversations traitées. Une n'a pas pu l'être.")).toBeInTheDocument();
    expect(writes().at(-1)).toMatchObject({ url: "/mail/batch", body: { conversation_ids: [10, 11, 12], status: "done" } });
    expect(screen.queryByRole("checkbox")).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(writes().at(-1)?.body).toEqual({ conversation_ids: [10, 11], status: "to_handle" }));
  });

  it("gives and moves those ticked together; another view empties the selection", async () => {
    const { writes, router } = open("/mail", { space: boxes });
    await screen.findByRole("link", { name: /Personne 10/ });
    const select = () => {
      fireEvent.click(screen.getAllByRole("button", { name: "Sélectionner" })[0]!);
      fireEvent.click(screen.getByRole("button", { name: "Tout cocher" }));
    };
    select();
    fireEvent.click(screen.getAllByRole("button", { name: "Attribuer" })[0]!);
    fireEvent.click(await screen.findByRole("option", { name: /Lucas Delvaux/ }));
    expect(await screen.findByText("2 conversations attribuées à Lucas")).toBeInTheDocument();
    expect(writes().at(-1)?.body).toEqual({ conversation_ids: [10, 11], assignee_id: 2 });
    select();
    fireEvent.click(screen.getAllByRole("button", { name: "Transférer" })[0]!);
    fireEvent.keyDown(screen.getByRole("combobox", { name: "Chercher une boîte" }), { key: "Enter" });
    expect(await screen.findByText("2 conversations transférées vers Academy")).toBeInTheDocument();
    expect(writes().at(-1)?.body).toEqual({ conversation_ids: [10, 11], mailbox_id: 4 });
    select();
    await act(() => router.navigate("/mail/unassigned"));
    expect(screen.queryByRole("checkbox")).toBeNull();
  });

  it("puts a conversation down on a mailbox with the mouse", async () => {
    vi.stubGlobal("matchMedia", (query: string) => ({ matches: true, media: query, addEventListener() {}, removeEventListener() {} }));
    const { writes } = open("/mail", { space: boxes });
    const row = (await screen.findByRole("link", { name: /Personne 11/ })).closest("li")!;
    const dataTransfer = { setData: vi.fn(), setDragImage: vi.fn(), effectAllowed: "", dropEffect: "" };
    fireEvent.dragStart(row, { dataTransfer });
    expect(dataTransfer.setDragImage).toHaveBeenCalled();
    const [academyBox] = screen.getAllByRole("link", { name: "Academy" });
    const [own] = screen.getAllByRole("link", { name: /^Wallonie/ });
    expect(fireEvent.dragOver(own!, { dataTransfer })).toBe(true);
    expect(fireEvent.dragOver(academyBox!, { dataTransfer })).toBe(false);
    fireEvent.drop(academyBox!, { dataTransfer });
    await waitFor(() => expect(writes().at(-1)).toMatchObject({ url: "/mail/batch", body: { conversation_ids: [11], mailbox_id: 4 } }));
  });

  it("tells who moved a conversation; while it travels, one comments but does not answer", async () => {
    const line = { author: camille, from: "Wallonie", to: "Academy", at: "2026-12-23T16:00:00Z" };
    open("/mail/conversations/10", { space: boxes, opened: { mailbox: academy, moving: true }, transfers: [{ id: 1, status: "failed", ...line }, { id: 2, status: "done", ...line }, { id: 3, status: "moving", ...line }] });
    expect(await screen.findByText(/^Transférée par Camille depuis Wallonie/)).toBeInTheDocument();
    expect(screen.getByText("Le transfert vers Academy n'a pas marché : la conversation est restée dans Wallonie.")).toBeInTheDocument();
    expect(screen.getByText(/^Transfert vers Academy en cours/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Répondre/ })).toBeNull();
    expect(screen.queryByRole("button", { name: "Transférer" })).toBeNull();
    expect(screen.getByRole("button", { name: "Commenter" })).toBeInTheDocument();
  });

  it("comments for the team, calling a colleague by the first letters", async () => {
    const { writes } = open("/mail/conversations/10");
    fireEvent.click(await screen.findByRole("button", { name: "Commenter" }));
    const field = screen.getByRole<HTMLTextAreaElement>("combobox", { name: "Ton commentaire" });
    fireEvent.change(field, { target: { value: "Bonjour @lu" } });
    expect(await screen.findByRole("option", { name: /Lucas Delvaux/ })).toBeInTheDocument();
    fireEvent.keyDown(field, { key: "Enter" });
    expect(field).toHaveValue("Bonjour @Lucas ");
    fireEvent.change(field, { target: { value: "Bonjour @Lucas tu regardes ?" } });
    fireEvent.click(within(screen.getByRole("region", { name: "Commenter" })).getAllByRole("button", { name: "Commenter" }).at(-1)!);
    await waitFor(() => expect(screen.queryByRole("region", { name: "Commenter" })).toBeNull());
    expect(writes().at(-1)).toMatchObject({ url: "/mail/conversations/10/comments", method: "POST", body: { body: "Bonjour @Lucas tu regardes ?" } });
    expect(screen.getByRole("region", { name: "Commentaires de l'équipe" })).toHaveTextContent("tu regardes ?");
    expect(readNote(1, 10)).toBe("");
  });

  it("a comment not sent keeps its text, and is there when one comes back", async () => {
    open("/mail/conversations/10", { refusal: "impersonation_refused" });
    fireEvent.click(await screen.findByRole("button", { name: "Commenter" }));
    const field = screen.getByRole("combobox", { name: "Ton commentaire" });
    fireEvent.change(field, { target: { value: "À voir" } });
    fireEvent.keyDown(field, { key: "Enter", metaKey: true });
    expect(await screen.findByRole("alert")).toHaveTextContent("au nom de quelqu'un d'autre");
    cleanup();
    open("/mail/conversations/10");
    expect(await screen.findByRole("combobox", { name: "Ton commentaire" })).toHaveValue("À voir");
  });

  it("corrects and removes one's own comment", async () => {
    const { writes } = open("/mail/conversations/10", { comments: [comment(500, { mine: true, author: camille })] });
    fireEvent.click(await screen.findByRole("button", { name: "Modifier ou supprimer" }));
    fireEvent.click(screen.getByRole("button", { name: "Modifier" }));
    fireEvent.change(screen.getByRole("combobox", { name: "Modifier ton commentaire" }), { target: { value: "Corrigé" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByText(/modifié/)).toBeInTheDocument();
    expect(screen.getByText("Corrigé")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Modifier ou supprimer" }));
    fireEvent.click(screen.getByRole("button", { name: "Supprimer" }));
    fireEvent.click(within(screen.getByRole("group", { name: "Supprimer ce commentaire ?" })).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(screen.queryByRole("region", { name: "Commentaires de l'équipe" })).toBeNull());
    expect(writes().slice(-2).map((c) => [c.method, c.url])).toEqual([["PATCH", "/mail/comments/500"], ["DELETE", "/mail/comments/500"]]);
  });

  it("a disconnected mailbox can still be commented", async () => {
    open("/mail/conversations/10", { space: overview({ mailboxes: [{ ...wallonie, status: "disconnected", to_handle: 0, importing: false }] }) });
    expect(await screen.findByRole("button", { name: "Commenter" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Répondre/ })).toBeNull();
  });

  it("a mailbox says its address", async () => {
    open("/mail/mailboxes/3");
    expect(await screen.findByText(wallonie.email_address)).toBeInTheDocument();
  });

  it("shows an email and marks it read, once", async () => {
    const { writes } = open("/mail/conversations/10", {
      opened: { unread: true },
      messages: [message(100, { body: { text: "Bonjour,\n\nVoir https://exemple.org/plan.", quoted: "Avant" }, cc: [{ name: "Marc", email: "marc@exemple.org" }], bcc: [], attachments: [{ id: 7, filename: "plan.pdf", content_type: "application/pdf", byte_size: 1_200_000, url: "/api/v1/mail/attachments/7" }] })],
    });
    const pane = within(await screen.findByRole("region", { name: "Conversation" }));
    expect(await pane.findByRole("heading", { name: "Sujet 10" })).toBeInTheDocument();
    expect(pane.getByRole("link", { name: "https://exemple.org/plan" })).toHaveAttribute("rel", "noopener noreferrer");
    expect(pane.getByText("Cc Marc")).toBeInTheDocument();
    expect(pane.getByRole("link", { name: /plan\.pdf ?1,2 Mo/ })).toHaveAttribute("href", "/api/v1/mail/attachments/7");
    await waitFor(() => expect(writes()).toEqual([{ url: "/mail/conversations/10/read", method: "PUT", body: undefined }]));
  });

  it("shows a formatted email in a frame where nothing can run", async () => {
    open("/mail/conversations/10", { messages: [message(100, { body: { html: "<!DOCTYPE html><html><head></head><body><p>Bonjour</p></body></html>" } })] });
    const frame = await screen.findByTitle("Email de Hélène Marchal");
    expect(frame.getAttribute("sandbox")).toBe("allow-same-origin allow-popups allow-popups-to-escape-sandbox");
    expect(frame.getAttribute("srcdoc")).toContain("<p>Bonjour</p>");
  });

  it("opens an older email when asked", async () => {
    open("/mail/conversations/10", { messages: [message(100, { body: null }), message(101)] });
    fireEvent.click(await screen.findByRole("button", { name: /Extrait 100/ }));
    expect(await screen.findByText("Le corps demandé")).toBeInTheDocument();
  });

  it("gives it to someone, found by typing", async () => {
    const { writes } = open("/mail/conversations/10", { opened: { assignee: null } });
    fireEvent.click(await screen.findByRole("button", { name: "Attribuer" }));
    expect(screen.getAllByRole("option").map((o) => o.textContent)).toEqual(["CLJe m'en occupe", "LDLucas Delvaux"]);
    const field = screen.getByRole("combobox", { name: "Chercher une personne" });
    fireEvent.change(field, { target: { value: "luc" } });
    fireEvent.keyDown(field, { key: "Enter" });
    await waitFor(() => expect(writes()).toEqual([{ url: "/mail/conversations/10", method: "PATCH", body: { assignee_id: 2 } }]));
    expect(await screen.findByRole("button", { name: "Attribuée à Lucas" })).toBeInTheDocument();
  });

  it("« Traité » opens the next one, and can be undone", async () => {
    const { writes, router } = open("/mail/conversations/10");
    await screen.findByRole("link", { name: /Personne 11/ });
    fireEvent.click(await screen.findByRole("button", { name: "Traité" }));
    await waitFor(() => expect(at(router)).toBe("/mail/conversations/11"));
    expect(writes()[0]).toEqual({ url: "/mail/conversations/10", method: "PATCH", body: { status: "done" } });
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(writes().at(-1)).toEqual({ url: "/mail/conversations/10", method: "PATCH", body: { status: "to_handle" } }));
  });

  it("« En attente » until a day, or without a reminder", async () => {
    const { writes } = open("/mail/sent/conversations/10");
    fireEvent.click((await screen.findAllByRole("button", { name: "En attente" }))[0]!);
    fireEvent.click(screen.getByRole("button", { name: /^Dans 3 jours/ }));
    await waitFor(() => expect(writes()).toEqual([{ url: "/mail/conversations/10", method: "PATCH", body: { status: "waiting", waiting_until: dayIn(3) } }]));
  });

  it("marked unread, one leaves it", async () => {
    const { writes, router } = open("/mail/unassigned/conversations/10");
    await screen.findByRole("heading", { name: "Sujet 10" });
    fireEvent.click(screen.getAllByRole("button", { name: "Autres actions" })[0]!);
    fireEvent.click(screen.getByRole("button", { name: "Marquer comme non lue" }));
    await waitFor(() => expect(writes()).toEqual([{ url: "/mail/conversations/10/read", method: "DELETE", body: undefined }]));
    expect(at(router)).toBe("/mail/unassigned");
  });

  it("searches everywhere", async () => {
    const { calls, router } = open("/mail");
    await screen.findByRole("link", { name: /Personne 10/ });
    fireEvent.change(screen.getAllByRole("searchbox", { name: "Chercher un email" }).at(-1)!, { target: { value: "forêt comestible" } });
    await waitFor(() => expect(calls.some((c) => c.url.startsWith("/mail/conversations?view=search") && c.url.includes("q=for%C3%AAt+comestible"))).toBe(true));
    expect(router.state.location.pathname).toBe("/mail/search");
  });

  it("keeps the results of one mailbox, whatever is searched next", async () => {
    const { calls, router } = open("/mail/search?q=plan", { space: overview({ mailboxes: [wallonie, academy].map((m) => ({ ...m, status: "active", to_handle: 0, importing: false })) }) });
    fireEvent.click(await screen.findByRole("button", { name: "Toutes les boîtes" }));
    fireEvent.click(screen.getByRole("option", { name: "Academy" }));
    await waitFor(() => expect(calls.some((c) => c.url.includes("q=plan&mailbox_id=4"))).toBe(true));
    expect(at(router)).toBe("/mail/search?q=plan&mailbox=4");
    fireEvent.change(screen.getAllByRole("searchbox", { name: "Chercher un email" }).at(-1)!, { target: { value: "devis" } });
    await waitFor(() => expect(at(router)).toBe("/mail/search?q=devis&mailbox=4"));
    fireEvent.click(screen.getByRole("button", { name: "Boîte : Academy" }));
    fireEvent.click(screen.getByRole("option", { name: "Toutes les boîtes" }));
    expect(at(router)).toBe("/mail/search?q=devis");
  });

  it("narrows a search to someone, some days, a file, without a word", async () => {
    const { calls, router } = open("/mail");
    fireEvent.click((await screen.findAllByRole("link", { name: "Filtrer les emails" })).at(-1)!);
    expect(at(router)).toBe("/mail/search");
    expect(await screen.findByText("Écris un mot, ou choisis un filtre.")).toBeInTheDocument();
    expect(calls.some((c) => c.url.includes("view=search"))).toBe(false);

    fireEvent.click(screen.getByRole("link", { name: "Avec pièce jointe" }));
    await waitFor(() => expect(calls.some((c) => c.url.includes("view=search") && c.url.includes("files=1"))).toBe(true));
    fireEvent.click(screen.getByRole("button", { name: "Expéditeur" }));
    fireEvent.change(screen.getByRole("combobox", { name: "Nom ou adresse" }), { target: { value: "hél" } });
    await waitFor(() => expect(calls.some((c) => c.url.startsWith("/mail/senders?files=1&sender=h"))).toBe(true));
    fireEvent.click(await screen.findByRole("option", { name: /Hélène Marchal/ }));
    expect(at(router)).toBe("/mail/search?from=helene%40ecole.exemple.org&files=1");

    fireEvent.click(screen.getByRole("button", { name: "Date" }));
    fireEvent.change(screen.getByLabelText("Du"), { target: { value: "2025-03-03" } });
    fireEvent.change(screen.getByLabelText("Au"), { target: { value: "2025-03-12" } });
    fireEvent.click(screen.getByRole("button", { name: "Appliquer" }));
    expect(at(router)).toBe("/mail/search?from=helene%40ecole.exemple.org&since=2025-03-03&through=2025-03-12&files=1");
    fireEvent.click(screen.getByRole("button", { name: "Date : Du 3 au 12 mars 2025" }));
    fireEvent.click(screen.getByRole("button", { name: "Toutes les dates" }));

    // The words come and go, the filters stay.
    const field = screen.getAllByRole("searchbox", { name: "Chercher un email" }).at(-1)!;
    fireEvent.change(field, { target: { value: "plan" } });
    await waitFor(() => expect(at(router)).toBe("/mail/search?q=plan&from=helene%40ecole.exemple.org&files=1"));
    fireEvent.change(field, { target: { value: "" } });
    await waitFor(() => expect(at(router)).toBe("/mail/search?from=helene%40ecole.exemple.org&files=1"));
  });

  describe("formatting", () => {
    const press = (name: string) => fireEvent.click(screen.getByRole("button", { name }));
    const editor = async (body: string) => {
      window.localStorage.setItem("my-semisto:mail-draft:1:10", JSON.stringify({ to: [{ name: "Hélène Marchal", email: "helene@ecole.exemple.org" }], cc: [], bcc: [], files: [], body, at: Date.now() }));
      const opened = open("/mail/conversations/10", { templates: [{ id: 60, name: "Bottes", body: "Prends :\n- des **bottes**\n- un pull" }] });
      return { ...opened, text: await screen.findByRole("textbox", { name: "Ton message" }) };
    };
    const kept = () => readDraft(1, 10)?.body;
    const all = (text: Element) => fireEvent.keyDown(text, { key: "a", ctrlKey: true });

    it("bold and italic, with the buttons or the keyboard, and back", async () => {
      const { text, writes } = await editor("À mardi 2*3");
      all(text);
      press("Gras");
      expect(text.querySelector("strong")).toHaveTextContent("À mardi 2*3");
      expect(screen.getByRole("button", { name: "Gras" })).toHaveAttribute("aria-pressed", "true");
      expect(kept()).toBe("**À mardi 2\\*3**");
      fireEvent.keyDown(text, { key: "i", ctrlKey: true });
      expect(kept()).toBe("***À mardi 2\\*3***");
      press("Gras");
      expect(kept()).toBe("*À mardi 2\\*3*");
      fireEvent.keyDown(text, { key: "z", ctrlKey: true });
      expect(kept()).toBe("***À mardi 2\\*3***");
      fireEvent.click(screen.getByRole("button", { name: "Envoyer et traiter" }));
      await waitFor(() => expect(writes().at(-1)).toMatchObject({ url: "/mail/deliveries", body: { body: "***À mardi 2\\*3***" } }));
    });

    it("lists: made of lines, changed for the other kind, one level further, undone", async () => {
      const { text } = await editor("un\ndeux");
      all(text);
      press("Liste à puces");
      expect(within(text).getAllByRole("listitem").map((li) => li.textContent)).toEqual(["un", "deux"]);
      expect(kept()).toBe("- un\n- deux");
      press("Liste numérotée");
      expect(kept()).toBe("1. un\n2. deux");
      expect(screen.getByRole("button", { name: "Liste numérotée" })).toHaveAttribute("aria-pressed", "true");
      press("Liste numérotée");
      expect(kept()).toBe("un\ndeux");
    });

    it("opens a formatted draft without touching it, and Tab moves an item", async () => {
      const { text } = await editor("Voici **tout** :\n\n- un\n- deux");
      expect(kept()).toBe("Voici **tout** :\n\n- un\n- deux");
      expect(text.querySelector("strong")).toHaveTextContent("tout");
      fireEvent.keyDown(text, { key: "Tab" });
      expect(kept()).toBe("Voici **tout** :\n\n- un\n   - deux");
      fireEvent.keyDown(text, { key: "Tab", shiftKey: true });
      fireEvent.keyDown(text, { key: "Enter" });
      fireEvent.keyDown(text, { key: "Enter" });
      expect(kept()).toBe("Voici **tout** :\n\n- un\n- deux\n");
    });

    it("pastes what it can keep: bold, lists, links", async () => {
      const { text } = await editor("ici");
      write(text, "", `<p style="color:red">Le <b>plan</b> est <a href="https://exemple.org/plan">là</a></p><ul><li>un</li><li>deux</li></ul>`);
      expect(kept()).toBe("Le **plan** est [là](https://exemple.org/plan)\n- un\n- deux");
      write(text, "Bonjour,\n\n1. un\n2. **deux**");
      expect(kept()).toBe("Bonjour,\n\n1. un\n2. **deux**");
      paste(text, " et trois");
      expect(kept()).toBe("Bonjour,\n\n1. un\n2. **deux** et trois");
    });

    it("a link: on the chosen words, changed, taken away", async () => {
      const { text } = await editor("le plan");
      all(text);
      fireEvent.keyDown(text, { key: "k", ctrlKey: true });
      const field = () => screen.getByRole("textbox", { name: "Adresse" });
      expect(field()).toHaveFocus();
      expect(screen.getByRole("textbox", { name: "Texte affiché" })).toHaveValue("le plan");
      fireEvent.change(field(), { target: { value: "le plan" } });
      press("Ajouter");
      expect(screen.getByText("Cette adresse n'est pas valable.")).toBeInTheDocument();
      fireEvent.change(field(), { target: { value: "exemple.org/plan" } });
      fireEvent.keyDown(field(), { key: "Enter" });
      expect(kept()).toBe("[le plan](https://exemple.org/plan)");
      expect(text).toHaveFocus();

      press("Modifier le lien");
      expect(field()).toHaveValue("https://exemple.org/plan");
      fireEvent.change(screen.getByRole("textbox", { name: "Texte affiché" }), { target: { value: "le nouveau plan" } });
      press("Enregistrer");
      expect(kept()).toBe("[le nouveau plan](https://exemple.org/plan)");
      press("Modifier le lien");
      press("Retirer le lien");
      expect(kept()).toBe("le nouveau plan");
    });

    it("each icon says what it does, once the pointer stays on it", async () => {
      await editor("le plan");
      fireEvent.pointerOver(screen.getByRole("button", { name: "Liste à puces" }));
      expect(await screen.findByTestId("hint")).toHaveTextContent(/^Liste à puces \(/);
      const files = screen.getAllByRole("button", { name: "Joindre un fichier" })[0]!;
      fireEvent.pointerOver(files);
      await waitFor(() => expect(screen.getByTestId("hint")).toHaveTextContent("Joindre un fichier"));
      fireEvent.keyDown(files, { key: "Escape" });
      expect(screen.queryByTestId("hint")).toBeNull();
      // Its name is already on it.
      fireEvent.pointerOver(screen.getByRole("button", { name: "Envoyer et attendre" }));
      await new Promise((done) => setTimeout(done, 250));
      expect(screen.queryByTestId("hint")).toBeNull();
    });

    it("an address pasted on a word makes it a link; on its own it stays as it is", async () => {
      const { text } = await editor("le plan");
      all(text);
      paste(text, "https://exemple.org/plan");
      expect(kept()).toBe("[le plan](https://exemple.org/plan)");
      write(text, "ici : ");
      paste(text, "https://exemple.org/plan", `<a href="https://exemple.org/plan">https://exemple.org/plan</a>`);
      expect(kept()).toBe("ici : https://exemple.org/plan");
    });

    describe("pictures and files", () => {
      const file = (name: string, type = "image/png") => new File(["bytes"], name, { type });
      const images = (text: Element) => [...text.querySelectorAll<HTMLImageElement>(".mail-picture img")].map((i) => i.alt);
      const drag = (...files: File[]) => {
        const dataTransfer = { types: ["Files"], files, items: files.map((f) => ({ kind: "file", type: f.type })) };
        fireEvent.dragOver(document.body, { dataTransfer });
        return (zone: string) => fireEvent.drop(screen.getByRole("group", { name: zone }), { dataTransfer });
      };
      beforeEach(() => {
        Object.assign(URL, { createObjectURL: (f: File) => `blob:${f.name}`, revokeObjectURL: () => {} });
        // jsdom loads no picture.
        vi.stubGlobal("Image", class { naturalWidth = 1400; onload = () => {}; onerror = () => {}; set src(url: string) { setTimeout(() => (url.includes("broken") ? this.onerror() : this.onload())); } });
      });
      afterEach(() => vi.unstubAllGlobals());

      it("a pasted picture goes in the text, above the signature, and leaves with the email", async () => {
        const { text, writes } = await editor("Voici\n\nCamille");
        paste(text, "", "", [file("image.png")]);
        await waitFor(() => expect(images(text)).toEqual(["image.png"]));
        paste(text, "", "", [file("image.png")]);
        await waitFor(() => expect(images(text)).toEqual(["image.png", "image-2.png"]));
        await waitFor(() => expect(readDraft(1, 10)?.files.map((f) => f.signed_id)).toEqual(["signed-image.png", "signed-image-2.png"]));
        expect(kept()).toContain("![image.png](attached 600)\n![image-2.png](attached 600)");
        expect(kept()).toMatch(/Camille$/);
        expect(screen.queryByRole("list", { name: "Fichiers joints" })).toBeNull();

        press("Retirer image.png");
        expect(images(text)).toEqual(["image-2.png"]);
        fireEvent.click(screen.getByRole("button", { name: "Envoyer et traiter" }));
        await waitFor(() => expect(writes().at(-1)).toMatchObject({ url: "/mail/deliveries", body: { files: ["signed-image-2.png"] } }));
      });

      it("dropped, one says where a picture goes; other files are attached", async () => {
        const { text } = await editor("Voici\n\nCamille");
        drag(file("verger.jpg", "image/jpeg"), file("plan.pdf", "application/pdf"))("Dans le texte");
        await waitFor(() => expect(images(text)).toEqual(["verger.jpg"]));
        const list = await screen.findByRole("list", { name: "Fichiers joints" });
        await waitFor(() => expect(within(list).getAllByRole("listitem").map((li) => li.textContent)).toEqual(["plan.pdf5 octets"]));
        expect(screen.queryByTestId("mail-drop")).toBeNull();

        drag(file("photo.jpg", "image/jpeg"))("En pièce jointe");
        await waitFor(() => expect(within(list).getByText("photo.jpg")).toBeInTheDocument());
        expect(images(text)).toEqual(["verger.jpg"]);
        drag(file("devis.pdf", "application/pdf"));
        expect(screen.queryByRole("group", { name: "Dans le texte" })).toBeNull();
      });

      it("a picture that cannot be read is attached, one that did not arrive leaves the text", async () => {
        const { text } = await editor("Voici\n\nCamille");
        paste(text, "", "", [file("broken.png")]);
        expect(await screen.findByRole("button", { name: "Retirer broken.png" })).toBeInTheDocument();
        paste(text, "", "", [file("lost.png")]);
        expect(await screen.findByText("Un fichier n'est pas passé. Réessaie.")).toBeInTheDocument();
        expect(images(text)).toEqual([]);
        expect(kept()).not.toContain("attached");
      });

      it("a spreadsheet pastes its text, not its picture", async () => {
        const { text } = await editor("ici");
        write(text, "A\tB");
        paste(text, "un tableau", "", [file("image.png")]);
        expect(kept()).toContain("un tableau");
        expect(images(text)).toEqual([]);
      });

      it("tells the pictures of the text from the attachments", () => {
        const picture = (filename: string) => ({ filename, byte_size: 1, signed_id: filename, picture_url: `/${filename}` });
        const email = openedEmail({ body: "Voici ![a.png](attached 20)\n![gone.png](attached)\nfin", files: [picture("a.png"), picture("b.png")] });
        expect(email.body).toBe("Voici ![a.png](attached 20)\nfin");
        expect(attachments(email).map((f) => f.filename)).toEqual(["b.png"]);
        const without = { ...email, body: withoutPictures(email.body) };
        expect(without.body).toBe("Voici \nfin");
        expect(leaving(without).map((f) => f.filename)).toEqual(["b.png"]);
        expect(freed(email, "Autre texte").map((f) => [f.filename, f.placed])).toEqual([["a.png", undefined], ["b.png", undefined]]);
        expect(freeName("photo: été?.png", (n) => n === "photo- été-.png")).toBe("photo- été--2.png");
      });
    });

    it("a reused text comes with its lists, above the signature or after what is written", async () => {
      const reuse = async () => {
        fireEvent.click(screen.getAllByRole("button", { name: "Réponses types" })[1]!);
        const found = await screen.findByRole("button", { name: /^Bottes/ });
        expect(found).toHaveTextContent("Prends : • des bottes • un pull");
        fireEvent.click(found);
      };
      await editor("\n\nCamille");
      await reuse();
      expect(kept()).toBe("Prends :\n- des **bottes**\n- un pull\n\nCamille");
      cleanup();
      await editor("Bonjour Hélène,\n\nCamille");
      await reuse();
      expect(kept()).toBe("Bonjour Hélène,\n\nPrends :\n- des **bottes**\n- un pull\n\nCamille");
    });
  });

  describe("writing", () => {
    const answer = async (text: string) => {
      fireEvent.click((await screen.findAllByRole("button", { name: /^Répondre/ }))[0]!);
      const field = screen.getByRole("textbox", { name: "Ton message" });
      expect(bodyOf(field)).toBe("\n\nCamille");
      write(field, text);
    };
    const posted = (calls: Call[]) => calls.find((c) => c.url === "/mail/deliveries")?.body;

    it("hides from the others who is in « Cci »", async () => {
      const { calls } = open("/mail/conversations/10");
      await answer("Bonjour\n\nCamille");
      fireEvent.click(screen.getByRole("button", { name: "À Personne 10" }));
      fireEvent.click(screen.getByRole("button", { name: "Cci" }));
      const hidden = screen.getByRole("combobox", { name: "Cci" });
      expect(hidden).toHaveFocus();
      fireEvent.change(hidden, { target: { value: "odile@exemple.org, marc@exemple.org," } });
      expect(readDraft(1, 10)?.bcc.map((p) => p.email)).toEqual(["odile@exemple.org", "marc@exemple.org"]);
      fireEvent.click(screen.getByRole("button", { name: "Envoyer et traiter" }));
      await screen.findByText("Email envoyé");
      expect(posted(calls)).toMatchObject({ to: [{ email: "p10@exemple.org" }], cc: [], bcc: [{ email: "odile@exemple.org" }, { email: "marc@exemple.org" }] });
    });

    it("answers, moves on to the next one, and can take it back", async () => {
      const { calls, router } = open("/mail/conversations/10");
      await answer("Bonjour\n\nCamille");
      expect(readDraft(1, 10)?.body).toBe("Bonjour\n\nCamille");
      fireEvent.click(screen.getByRole("button", { name: "Envoyer et traiter" }));
      await screen.findByText("Email envoyé");
      expect(posted(calls)).toEqual({ conversation_id: 10, seen_message_id: 100, to: [{ name: "Personne 10", email: "p10@exemple.org" }], cc: [], bcc: [], body: "Bonjour\n\nCamille", files: [], then: "done", waiting_until: null });
      expect(at(router)).toBe("/mail/conversations/11");
      expect(readDraft(1, 10)).toBeNull();
      expect(within(screen.getByTestId("mail-list")).queryByRole("link", { name: /Personne 10/ })).toBeNull();

      fireEvent.click(screen.getByRole("button", { name: /^Annuler/ }));
      await waitFor(() => expect(at(router)).toBe("/mail/conversations/10"));
      expect(bodyOf(await screen.findByRole("textbox", { name: "Ton message" }))).toBe("Bonjour repris");
      expect(calls.some((c) => c.url === "/mail/deliveries/900" && c.method === "DELETE")).toBe(true);
    });

    it("sends and waits, with a reminder", async () => {
      const { calls } = open("/mail/conversations/10");
      await answer("Bonjour");
      fireEvent.click(screen.getByRole("button", { name: "Envoyer et attendre" }));
      fireEvent.click(screen.getByRole("button", { name: /^Dans 3 jours/ }));
      await waitFor(() => expect(posted(calls)).toMatchObject({ then: "waiting", waiting_until: dayIn(3) }));
    });

    it("says why it did not leave, and keeps the text", async () => {
      open("/mail/conversations/10", { refusal: "newer_message" });
      await answer("Bonjour");
      fireEvent.click(screen.getByRole("button", { name: "Envoyer et traiter" }));
      expect(await screen.findByText("Un nouveau message vient d'arriver. Lis-le avant d'envoyer.")).toBeInTheDocument();
      expect(bodyOf(screen.getByRole("textbox", { name: "Ton message" }))).toBe("Bonjour");
    });

    it("does not send an empty answer, and finds a draft again", async () => {
      const { calls } = open("/mail/conversations/10");
      fireEvent.click((await screen.findAllByRole("button", { name: /^Répondre/ }))[0]!);
      fireEvent.click(screen.getByRole("button", { name: "Envoyer et traiter" }));
      expect(screen.getByText("Écris ton message d'abord.")).toBeInTheDocument();
      expect(posted(calls)).toBeUndefined();
      write(screen.getByRole("textbox", { name: "Ton message" }), "Commencé");
      fireEvent.click(screen.getByRole("button", { name: "Fermer" }));
      fireEvent.click(screen.getAllByRole("button", { name: "Reprendre ton brouillon" })[0]!);
      expect(bodyOf(screen.getByRole("textbox", { name: "Ton message" }))).toBe("Commencé");
    });

    it("writes a new email to someone we know", async () => {
      const { calls, router } = open("/mail/new");
      fireEvent.change(await screen.findByRole("combobox", { name: "À" }), { target: { value: "odi" } });
      fireEvent.click(await screen.findByRole("option", { name: /Odile Garnier/ }));
      fireEvent.change(screen.getByRole("textbox", { name: "Objet" }), { target: { value: "Greffons" } });
      write(screen.getByRole("textbox", { name: "Ton message" }), "Bonjour Odile");
      fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
      await waitFor(() => expect(posted(calls)).toMatchObject({ mailbox_id: 3, subject: "Greffons", to: [{ name: "Odile Garnier", email: "odile@exemple.org" }], body: "Bonjour Odile" }));
      await waitFor(() => expect(at(router)).toBe("/mail"));
    });

    it("shows who else is there, and an email that was stopped", async () => {
      const { calls } = open("/mail/conversations/10", { presences: [{ ...lucas, writing: true }], deliveries: [delivery({ status: "held" })] });
      expect(await screen.findByText("Lucas écrit une réponse")).toBeInTheDocument();
      expect(screen.getByText("Pas encore parti : un nouveau message est arrivé entre-temps.")).toBeInTheDocument();
      fireEvent.click(screen.getByRole("button", { name: "Envoyer quand même" }));
      await waitFor(() => expect(calls.some((c) => c.url === "/mail/deliveries/900/retry" && c.method === "POST")).toBe(true));
    });

    it("keeps the text open while a colleague's answer leaves", async () => {
      open("/mail/conversations/10", { deliveries: [delivery({ mine: false, author: lucas })] });
      expect(await screen.findByText("L'email de Lucas part…")).toBeInTheDocument();
      expect(screen.queryByRole("button", { name: /^Répondre/ })).toBeNull();
      cleanup();
      window.localStorage.setItem("my-semisto:mail-draft:1:10", JSON.stringify({ to: [], cc: [], bcc: [], body: "Commencé", files: [], at: Date.now() }));
      open("/mail/conversations/10", { deliveries: [delivery({ mine: false, author: lucas })] });
      expect(bodyOf(await screen.findByRole("textbox", { name: "Ton message" }))).toBe("Commencé");
    });

    it("shows a new email that did not leave above the list", async () => {
      open("/mail", { space: overview({ stopped: [delivery({ conversation_id: null, status: "failed", problem: "unsure", subject: "Greffons" })] }) });
      const card = within(await screen.findByRole("region", { name: "Email arrêté" }));
      expect(card.getByText("Gmail n'a pas confirmé l'envoi. Vérifie dans Gmail avant de réessayer.")).toBeInTheDocument();
      expect(card.getByRole("button", { name: "Reprendre le texte" })).toBeInTheDocument();
    });

    it("reads pasted addresses", () => {
      expect(readAddresses("Hélène <Helene@ecole.exemple.org>, marc@exemple.org; pas une adresse")).toEqual({
        found: [{ name: "Hélène", email: "helene@ecole.exemple.org" }, { name: null, email: "marc@exemple.org" }], rest: "pas une adresse",
      });
    });
  });

  const withMine = (o: Partial<MailOverview["mailboxes"][number]> = {}) => overview({
    mailboxes: [{ ...wallonie, status: "active", to_handle: 5, importing: false }, { ...academy, status: "active", to_handle: 1, importing: false }],
    personal: { can_connect: true, mailbox: { ...mine, status: "active", to_handle: 2, importing: false, ...o } },
  });

  it("one's own mailbox: connected after a word on who sees it", async () => {
    const { calls } = open("/mail", { space: overview({ personal: { can_connect: true, mailbox: null } }) });
    fireEvent.click((await screen.findAllByRole("button", { name: "Connecter ma boîte" }))[0]!);
    const question = screen.getByRole("alertdialog", { name: "Connecter ta boîte personnelle ?" });
    expect(question).toHaveTextContent("pas même les admins");
    expect(calls.some((c) => c.url === "/mail/personal-mailbox/authorization")).toBe(false);
    fireEvent.click(within(question).getByRole("button", { name: "Continuer avec Google" }));
    await waitFor(() => expect(calls.some((c) => c.method === "POST" && c.url === "/mail/personal-mailbox/authorization")).toBe(true));
  });

  it("back from Google, says what happened once", async () => {
    open("/mail?refused=shared", { space: withMine() });
    expect(await screen.findByText(/C'est une boîte partagée de l'équipe/)).toBeInTheDocument();
    cleanup();
    open("/mail/mailboxes/9?connected=1", { space: withMine() });
    expect(await screen.findByText("Ta boîte est connectée")).toBeInTheDocument();
    expect(await screen.findByRole("heading", { name: "Ma boîte" })).toBeInTheDocument();
  });

  it("in one's own mailbox, nobody to give an email to nor to comment with; it can be shared", async () => {
    const { calls } = open("/mail/mailboxes/9/conversations/10", { space: withMine(), rows: [conversation(10, { mailbox: mine, assignee: null })], opened: { mailbox: mine, assignee: null } });
    const pane = await screen.findByRole("region", { name: "Conversation" });
    expect(await within(pane).findByRole("button", { name: /Répondre à/ })).toBeInTheDocument();
    for (const name of [/Attribuer/, "Commenter", /newsletters/]) expect(within(pane).queryByRole("button", { name })).toBeNull();
    fireEvent.click(within(pane).getAllByRole("button", { name: "Transférer" })[0]!);
    expect(within(pane).getByText(/Toute l'équipe pourra le lire/)).toBeInTheDocument();
    expect(within(pane).getAllByRole("option").map((o) => o.textContent)).toEqual(["Walloniewallonie@exemple.org", "Academyformations@exemple.org"]);
    fireEvent.click(within(within(pane).getByRole("dialog", { name: "Transférer" })).getByRole("button", { name: "Transférer" }));
    await waitFor(() => expect(calls.find((c) => /\/transfer$/.test(c.url))?.body).toEqual({ mailbox_id: 3 }));
  });

  it("an email someone shared does not say which mailbox it was in", async () => {
    open("/mail/mailboxes/3/conversations/10", { transfers: [{ id: 1, status: "done", at: "2026-12-23T16:00:00Z", author: lucas, from: null, to: "Wallonie" }] });
    expect(await screen.findByText(/Transférée par Lucas depuis sa boîte personnelle/)).toBeInTheDocument();
  });

  it("one's own mailbox is taken away, or connected again, by its owner", async () => {
    const { calls } = open("/mail/mailboxes/9", { space: withMine({ status: "access_lost" }) });
    expect(await screen.findByRole("button", { name: "Reconnecter" })).toBeInTheDocument();
    expect(screen.queryByText(/Un admin du hub/)).toBeNull();
    fireEvent.click(screen.getAllByRole("button", { name: "Réglages de ma boîte" })[0]!);
    fireEvent.click(screen.getByRole("button", { name: "Déconnecter ma boîte" }));
    const question = screen.getByRole("alertdialog", { name: "Déconnecter ta boîte ?" });
    expect(question).toHaveTextContent("Rien ne change dans Gmail");
    fireEvent.click(within(question).getByRole("button", { name: "Déconnecter" }));
    await waitFor(() => expect(calls.some((c) => c.method === "DELETE" && c.url === "/mail/personal-mailbox")).toBe(true));
    expect(await screen.findByText("Ta boîte est déconnectée")).toBeInTheDocument();
  });

  it("leaves later: the conversation goes, the hour is said, and one can change one's mind", async () => {
    const { writes, router } = open("/mail/conversations/10");
    fireEvent.click((await screen.findAllByRole("button", { name: /^Répondre/ }))[0]!);
    write(screen.getByRole("textbox", { name: "Ton message" }), "Bonjour Hélène");
    fireEvent.click(screen.getAllByRole("button", { name: "Envoyer plus tard" })[0]!);
    fireEvent.click(await screen.findByRole("button", { name: "Choisir le moment" }));
    fireEvent.change(screen.getByLabelText("Jour"), { target: { value: "2020-01-01" } });
    fireEvent.click(screen.getByRole("button", { name: "Programmer" }));
    expect(screen.getByText("Choisis un moment à venir.")).toBeInTheDocument();
    fireEvent.change(screen.getByLabelText("Jour"), { target: { value: dayIn(1) } });
    fireEvent.change(screen.getByLabelText("Heure"), { target: { value: "09:30" } });
    fireEvent.click(screen.getByRole("button", { name: "Programmer" }));
    expect(await screen.findByText(/^Email programmé, il part demain à /)).toBeInTheDocument();
    expect(writes().at(-1)).toMatchObject({ url: "/mail/deliveries", body: { then: "done", send_at: `${dayIn(1)}T09:30` } });
    expect(at(router)).toBe("/mail/conversations/11");
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(at(router)).toBe("/mail/conversations/10"));
  });

  it("shows what leaves later, in its conversation and among what was sent", async () => {
    const later = delivery({ status: "scheduled", send_at: `${dayIn(1)}T08:00:00+01:00` });
    const { writes } = open("/mail/conversations/10", { deliveries: [later] });
    const email = within(await screen.findByRole("article", { name: "Email de Camille Lambert, programmé" }));
    expect(email.getByText(/^Part demain à .*, sauf si Personne écrit avant\.$/)).toBeInTheDocument();
    fireEvent.click(email.getByRole("button", { name: "Envoyer maintenant" }));
    await waitFor(() => expect(writes().at(-1)).toMatchObject({ url: "/mail/deliveries/900/retry", method: "POST" }));
    cleanup();
    open("/mail/sent", { space: overview({ scheduled: [later, delivery({ id: 901, status: "scheduled", mine: false, author: lucas, conversation_id: null, subject: "Bienvenue", send_at: later.send_at })] }) });
    const list = within(await screen.findByRole("region", { name: "Programmés" }));
    expect(list.getByRole("link", { name: "Re: Sujet 10" })).toHaveAttribute("href", "/mail/sent/conversations/10");
    expect(list.getByText("Bienvenue")).toBeInTheDocument();
    expect(list.getAllByRole("button", { name: "Modifier" })).toHaveLength(1);
  });

  it("adds a stranger to the contacts, filled with their signature", async () => {
    const { writes } = open("/mail/conversations/10", { strangers: ["helene@ecole.exemple.org"] });
    fireEvent.click(await screen.findByRole("button", { name: "Créer le contact" }));
    const drawer = await screen.findByRole("dialog", { name: "Nouveau contact" });
    const first = await within(drawer).findByLabelText("Prénom");
    expect(first).toHaveValue("Hélène");
    expect(within(drawer).queryByText("C'est peut-être la même personne")).not.toBeInTheDocument();
    fireEvent.change(within(drawer).getByLabelText("Téléphone"), { target: { value: "0470 12 34 56" } });
    // What was corrected is not lost by a stray key.
    fireEvent.click(within(drawer).getByRole("button", { name: "Annuler" }));
    fireEvent.click(within(await screen.findByRole("alertdialog")).getByRole("button", { name: "Annuler" }));
    fireEvent.click(within(drawer).getByRole("button", { name: "Créer le contact" }));
    expect(await screen.findByText("Hélène Marchal est dans les contacts")).toBeInTheDocument();
    expect(writes().at(-1)).toMatchObject({ url: "/mail/contacts", method: "POST", body: { first_name: "Hélène", last_name: "Marchal", email: "p10@exemple.org", organisation: "École des Tilleuls", phone: "0470 12 34 56", city: "Namur" } });
    expect(screen.queryByRole("dialog", { name: "Nouveau contact" })).not.toBeInTheDocument();
  });

  it("adds the address to the card that looks like them, or says why not", async () => {
    const { writes } = open("/mail/conversations/10", { strangers: ["helene@ecole.exemple.org"], likely: [{ id: 20, name: "Hélène Marchal", email: "h.marchal@exemple.org" }], refusal: "email_taken" });
    fireEvent.click(await screen.findByRole("button", { name: "Créer le contact" }));
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter l'adresse à sa fiche" }));
    expect(await screen.findByText("Cette adresse est déjà sur une autre fiche.")).toBeInTheDocument();
    expect(writes().at(-1)).toMatchObject({ url: "/mail/contacts/20/emails", body: { email: "p10@exemple.org" } });
  });

  it("says who writes: their card, their registrations, their projects, their other conversations", async () => {
    open("/mail/conversations/10", {
      person: {
        can_create: false,
        contact: { id: 20, name: "Hélène Marchal", organisation: false, emails: ["helene@ecole.exemple.org", "h.marchal@exemple.org"], phone: "0470 12 34 56", place: "Namur", related: [{ id: 21, name: "École des Tilleuls" }], tags: [] },
        registrations: [{ id: 5, name: "Tailler un fruitier", url: "/app/academy/sessions/5", from: "2027-03-06", to: "2027-03-07", status: "Inscrite", due_cents: 6000 }],
        projects: [{ id: 8, name: "Cour des Tilleuls" }],
        exchanges: { total: 1, latest: [conversation(44, { subject: "Visite" })] },
      },
    });
    expect(screen.queryByRole("button", { name: "Créer le contact" })).not.toBeInTheDocument();
    fireEvent.click(await screen.findByRole("button", { name: message(100).from.name! }));
    const drawer = await screen.findByRole("dialog", { name: "Hélène Marchal" });
    expect(await within(drawer).findByRole("link", { name: "Ouvrir sa fiche" })).toHaveAttribute("href", "/contacts/20");
    expect(within(drawer).getByText("h.marchal@exemple.org")).toBeInTheDocument();
    expect(within(drawer).getByRole("link", { name: /Tailler un fruitier/ })).toHaveTextContent("Reste 60,00 €");
    expect(within(drawer).getByRole("link", { name: "Cour des Tilleuls" })).toHaveAttribute("href", "/projects/8");
    fireEvent.click(within(drawer).getByRole("link", { name: /Visite/ }));
    await waitFor(() => expect(screen.queryByRole("dialog", { name: "Hélène Marchal" })).not.toBeInTheDocument());
  });

  const pick = async (scope: ReturnType<typeof within>, field: string, option: string) => {
    fireEvent.click(await scope.findByRole("combobox", { name: field }));
    fireEvent.click(await scope.findByRole("option", { name: option }));
  };

  it("makes a task of an email, for someone, in a project, and shows it in the thread", async () => {
    const { writes } = open("/mail/conversations/10");
    fireEvent.click((await screen.findAllByRole("button", { name: "Autres actions" }))[0]!);
    fireEvent.click(await screen.findByRole("button", { name: "Créer une tâche" }));
    const drawer = within(await screen.findByRole("dialog", { name: "Nouvelle tâche" }));
    const title = await drawer.findByRole("textbox", { name: "Tâche" });
    expect(title).toHaveValue("Sujet 10");
    expect(drawer.queryByRole("combobox", { name: "Pour qui" })).not.toBeInTheDocument();
    fireEvent.change(title, { target: { value: "" } });
    fireEvent.click(drawer.getByRole("button", { name: "Créer la tâche" }));
    expect(drawer.getByText("Écris ce qu'il y a à faire.")).toBeInTheDocument();
    fireEvent.change(title, { target: { value: "Rappeler l'école" } });
    await pick(drawer, "Où", "Cour des Tilleuls");
    expect(await drawer.findByRole("combobox", { name: "Pour qui" })).toHaveValue(camille.name);
    await pick(drawer, "Pour qui", lucas.name);
    fireEvent.change(drawer.getByLabelText("Échéance"), { target: { value: "2027-01-15" } });
    fireEvent.click(drawer.getByRole("button", { name: "Créer la tâche" }));
    expect(await screen.findByRole("link", { name: "Rappeler l'école" })).toHaveAttribute("href", "/projects/8/todos/800");
    expect(writes().at(-1)).toMatchObject({ url: "/mail/conversations/10/tasks", body: { title: "Rappeler l'école", place: "project:8", due_on: "2027-01-15", assignee_id: 2 } });
    expect(screen.queryByRole("dialog", { name: "Nouvelle tâche" })).not.toBeInTheDocument();
  });

  it("says in the thread who made a task, and that it is done", async () => {
    open("/mail/conversations/10", { tasks: [{ id: 81, title: "Envoyer le plan", done: true, url: "/app/my/tasks", place: null, at: "2026-12-23T17:00:00Z", author: camille }] });
    const line = (await screen.findByRole("link", { name: "Envoyer le plan" })).closest("p")!;
    expect(line).toHaveTextContent(/^Tu as créé la tâche Envoyer le plan dans tes tâches, .*Elle est faite\.$/);
  });

  it("files the attachments, and only those still to do after a refusal", async () => {
    const files = [{ id: 71, filename: "plan.pdf", content_type: "application/pdf", byte_size: 1200, url: "/a/71" }, { id: 72, filename: "photo.jpg", content_type: "image/jpeg", byte_size: 1200, url: "/a/72" }];
    const { writes } = open("/mail/conversations/10", { messages: [message(100, { attachments: files })], refusedFile: 72 });
    expect(await screen.findByRole("button", { name: "Ranger plan.pdf" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Tout ranger" }));
    const drawer = within(await screen.findByRole("dialog", { name: "Ranger 2 fichiers" }));
    fireEvent.click(await drawer.findByRole("button", { name: "Ranger" }));
    expect(drawer.getByText("Choisis où le ranger.")).toBeInTheDocument();
    await pick(drawer, "Où", "Plans");
    fireEvent.click(drawer.getByRole("button", { name: "Ranger" }));
    expect(await drawer.findByRole("alert")).toHaveTextContent("photo.jpg n'est plus dans Gmail.");
    const asked = () => writes().filter((c) => c.url.endsWith("/file")).map((c) => c.url);
    expect(asked()).toEqual(["/mail/attachments/71/file", "/mail/attachments/72/file"]);
    fireEvent.click(drawer.getByRole("button", { name: "Ranger" }));
    await waitFor(() => expect(asked()).toHaveLength(3));
    expect(asked().at(-1)).toBe("/mail/attachments/72/file");
  });

  describe("an email a colleague reads before it leaves", () => {
    const written = () => screen.findByRole("textbox", { name: "Ton message" });

    it("is given to someone, with a word, and shows as being read", async () => {
      const { writes } = open("/mail/conversations/10");
      fireEvent.click((await screen.findAllByRole("button", { name: /^Répondre/ }))[0]!);
      write(await written(), "On passe mardi.\n\nCamille");
      fireEvent.click(screen.getByRole("button", { name: "Faire relire" }));
      fireEvent.change(screen.getByRole("textbox", { name: "Un mot pour Lucas" }), { target: { value: " Le ton te va ? " } });
      fireEvent.click(screen.getByRole("button", { name: "Demander la relecture" }));
      expect(await screen.findByRole("article", { name: "Lucas relit ta réponse" })).toHaveTextContent("On passe mardi.");
      expect(writes().find((c) => c.url === "/mail/reviews")!.body).toEqual({ conversation_id: 10, reviewer_id: 2, note: "Le ton te va ?", to: [{ name: "Personne 10", email: "p10@exemple.org" }], cc: [], bcc: [], subject: "", body: "On passe mardi.\n\nCamille", files: [] });
      expect(readDraft(1, 10)).toBeNull();
      // Its author waits, or takes it back.
      expect(screen.queryByRole("button", { name: /^Répondre/ })).toBeNull();
      fireEvent.click(screen.getByRole("button", { name: "Reprendre le texte" }));
      expect(bodyOf(await written())).toBe("On passe mardi.\n\nCamille");
    });

    it("asks who reads it when several can, and remembers the last one", async () => {
      const odile = { id: 5, name: "Odile Garnier", short_name: "Odile" };
      open("/mail/conversations/10", { space: overview({ people: [camille, lucas, odile].map(unsigned) }) });
      fireEvent.click((await screen.findAllByRole("button", { name: /^Répondre/ }))[0]!);
      write(await written(), "Oui.\n\nCamille");
      fireEvent.click(screen.getByRole("button", { name: "Faire relire" }));
      expect(screen.queryByText("Camille Lambert")).toBeNull();
      fireEvent.click(screen.getByText("Odile Garnier"));
      fireEvent.click(screen.getByRole("button", { name: "Demander la relecture" }));
      await screen.findByRole("article", { name: /relit ta réponse/ });
      expect(window.localStorage.getItem("my-semisto:mail-reviewer:1")).toBe("5");
    });

    it("the reviewer corrects a new email and says it is good", async () => {
      const { writes } = open("/mail/reviews/7", { reviewed: review(), space: overview({ reviews: [review()], counts: { mine: 0, unassigned: 0, newsletters: 0, reviews: 1 } }) });
      const list = within(await screen.findByRole("region", { name: "Relectures" }));
      expect(list.getByRole("link", { name: /Visite du verger/ })).toHaveTextContent("Lucas attend ta relecture");
      const text = await written();
      expect(screen.getByRole("textbox", { name: "Objet" })).toHaveValue("Visite du verger");
      expect(screen.getByRole("region", { name: "Relire" })).toHaveTextContent("Lucas te demande de relire cet email.« Le ton te va ? »");
      expect(screen.queryByRole("button", { name: "Faire relire" })).toBeNull();
      write(text, bodyOf(text).replace("mardi", "jeudi"));
      fireEvent.click(screen.getByRole("button", { name: "C'est bon" }));
      expect(await screen.findByRole("article", { name: "Relu, Lucas peut l'envoyer" })).toBeInTheDocument();
      expect(writes().find((c) => c.url === "/mail/reviews/7/approve")!.body).toMatchObject({ body: "Bonjour Odile,\n\nOn passe jeudi.\n\nLucas", subject: "Visite du verger" });
      expect(writes().some((c) => c.url === "/mail/reviews/7/seen")).toBe(true);
    });

    it("the reviewer may send it, from the conversation it answers", async () => {
      const { writes } = open("/mail/conversations/10", { reviewed: review({ conversation_id: 10, subject: "Re: Sujet 10" }) });
      await written();
      fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
      await waitFor(() => expect(writes().find((c) => c.url === "/mail/deliveries")!.body).toMatchObject({ review_id: 7, conversation_id: 10, seen_message_id: 100, then: "done" }));
    });

    it("its author sees what was corrected, and sends it or gives it up", async () => {
      const read = review({ status: "approved", turn: 2, author: camille, reviewer: lucas, body: "Bonjour Odile,\n\nOn passe jeudi.\n\nCamille", before: { to: review().to, cc: [], bcc: [], subject: "Visite du verger", body: "Bonjour Odile,\n\nOn passe mardi.\n\nCamille", files: [] } });
      const { writes, router } = open("/mail/reviews/7", { reviewed: read, space: overview({ reviews: [read] }) });
      await written();
      fireEvent.click(screen.getByRole("button", { name: "Voir les corrections" }));
      const changes = screen.getByRole("group", { name: "Corrections" });
      expect(changes.querySelector("del")).toHaveTextContent("mardi.");
      expect(changes.querySelector("ins")).toHaveTextContent("jeudi.");
      fireEvent.click(screen.getByRole("button", { name: "Revenir au texte" }));
      expect(bodyOf(await written())).toContain("jeudi");
      fireEvent.click(screen.getByRole("button", { name: "Abandonner" }));
      fireEvent.click(screen.getByRole("button", { name: "Supprimer" }));
      await waitFor(() => expect(at(router)).toBe("/mail/reviews"));
      expect(writes().some((c) => c.url === "/mail/reviews/7" && c.method === "DELETE")).toBe(true);
    });

    it("says why it is no longer one's turn, or that it is over", async () => {
      open("/mail/reviews/7", { reviewed: review(), refusal: "not_found" });
      expect(await screen.findByText("Cet email n'est plus en relecture.")).toBeInTheDocument();
    });

    it("is not offered in one's own mailbox", async () => {
      open("/mail/conversations/10", { space: overview({ personal: { can_connect: true, mailbox: { ...mine, status: "active", to_handle: 1, importing: false } } }), opened: { mailbox: mine } });
      fireEvent.click((await screen.findAllByRole("button", { name: /^Répondre/ }))[0]!);
      expect(screen.queryByRole("button", { name: "Faire relire" })).toBeNull();
    });
  });

  it("without a mailbox, an admin is taken to the settings", async () => {
    open("/mail", { space: overview({ mailboxes: [] }), role: "admin" });
    expect(await screen.findByRole("link", { name: "Connecter une boîte" })).toHaveAttribute("href", "/hub/settings/mailboxes");
  });
});

describe("Mail, dates, sizes and addresses", () => {
  const now = new Date("2026-12-23T18:00:00Z");
  it("says when, as briefly as it can", () => {
    expect(["2026-12-23T15:42:00Z", "2026-12-22T22:30:00Z", "2026-12-12T09:00:00Z", "2024-03-12T09:00:00Z"].map((d) => shortDate(d, now))).toEqual(["16:42", "Hier", "12 déc.", "12/03/2024"]);
    expect(["2026-12-23T15:42:00Z", "2026-12-12T09:00:00Z", "2024-03-12T09:00:00Z"].map((d) => longDate(d, now))).toEqual(["aujourd'hui, 16:42", "12 décembre, 10:00", "12 mars 2024, 10:00"]);
    expect(dayIn(10, now)).toBe("2027-01-02");
    expect(["2026-12-23T20:00:00Z", "2026-12-24T07:00:00Z", "2027-01-04T07:00:00Z"].map((d) => leavingTime(d, now))).toEqual(["aujourd'hui à 21:00", "demain à 08:00", "lun. 4 janv. à 08:00"]);
    expect([now, new Date("2026-12-27T12:00:00Z"), new Date("2026-12-28T12:00:00Z")].map((d) => mornings(d).map(([, day]) => day))).toEqual([["2026-12-24", "2026-12-28"], ["2026-12-28"], ["2026-12-29", "2027-01-04"]]);
    expect([1_200_000, 45_300, 12, null].map(fileSize)).toEqual(["1,2 Mo", "45 Ko", "12 octets", ""]);
  });

  it("greets a person by their first name, and nobody else", () => {
    const named = (name: string | null) => firstNameOf({ name, email: "x@exemple.org" });
    expect(["Hélène Marchal", "MARCHAL Hélène", "Marchal, Hélène", "Jean-Luc Roy", "HELENE MARCHAL", "Odile"].map(named)).toEqual(["Hélène", "Hélène", "Hélène", "Jean-Luc", "Helene", "Odile"]);
    expect(["École du Vieux Tilleul", "Commune de Valmont", "La Ferme", "info", "helene@exemple.org", "", null].map(named)).toEqual([null, null, null, null, null, null, null]);
    const [helene, marc] = [{ name: "Hélène Marchal", email: "h@exemple.org" }, { name: "Marc", email: "m@exemple.org" }];
    expect(fillIn("Bonjour {prénom}, {Prenom} !", [helene])).toBe("Bonjour Hélène, Hélène !");
    expect(fillIn("Bonjour {prénom},", [helene, marc])).toBe("Bonjour,");
    expect(fillIn("Bonjour {prénom},", [])).toBe("Bonjour {prénom},");
    expect(emptied("Bonjour Marc, Marcel arrive.", [marc])).toBe("Bonjour {prénom}, Marcel arrive.");
  });

  it("tells word by word what changed", () => {
    const told = (a: string, b: string) => compare(a, b).map((p) => (p.kind === "same" ? p.text : p.kind === "added" ? `[+${p.text}]` : `[-${p.text}]`)).join("");
    expect(told("On passe mardi matin.", "On passe jeudi matin.")).toBe("On passe [-mardi][+jeudi] matin.");
    expect(told("un deux trois quatre", "un cinq six quatre")).toBe("un [-deux trois][+cinq six] quatre");
    expect(told("Bonjour", "Bonjour Odile")).toBe("Bonjour[+ Odile]");
    expect(told("même texte", "même texte")).toBe("même texte");
    expect(told("", "nouveau")).toBe("[+nouveau]");
  });

  it("reads every address it writes", () => {
    for (const [path, status] of [["/mail", "to_handle"], ["/mail/unassigned/conversations/12?status=done", "done"], ["/mail/mailboxes/3/conversations/12", "to_handle"], ["/mail/search/conversations/4?q=a+b", "to_handle"], ["/mail/sent", "to_handle"], ["/mail/reviews/7", "to_handle"], ["/mail/reviews/conversations/12", "to_handle"], ["/mail/drafts", "to_handle"], ["/mail/mailboxes/3/conversations/12/forward/345?status=done", "done"]] as const) {
      const url = new URL(path, "http://x");
      const place = readPlace(url.pathname.replace(/^\/mail\/?/, ""), url.searchParams);
      expect(place.status).toBe(status);
      expect(pathOf(place.view, place.status, place.conversationId, place.reviewId, place.forwardId)).toBe(path);
    }
    expect(readPlace("mailboxes/x/conversations/-1", new URLSearchParams("status=nope"))).toEqual({ view: { kind: "mine" }, status: "to_handle", conversationId: null, forwardId: null, reviewId: null, draftId: null, writing: false });
    expect(readPlace("drafts/7", new URLSearchParams())).toMatchObject({ view: { kind: "drafts" }, draftId: 7 });
  });
});

describe("The dates of an invitation", () => {
  const when = (starts_at: string, ends_at: string, all_day = false) => whenOf({ starts_at, ends_at, all_day });

  it("says the hours, the whole day, several days", () => {
    expect(when("2027-01-06T09:00:00Z", "2027-01-06T10:30:00Z")).toBe("mercredi 6 janvier 2027, 10:00 à 11:30");
    expect(when("2027-01-05T23:00:00Z", "2027-01-06T22:59:59Z", true)).toBe("mercredi 6 janvier 2027, toute la journée");
    expect(when("2027-01-05T23:00:00Z", "2027-01-07T22:59:59Z", true)).toBe("du mercredi 6 janvier 2027 au jeudi 7 janvier 2027");
  });

  it("says how it repeats", () => {
    expect(repeatsOf({ freq: "weekly", interval: 1 })).toBe("chaque semaine");
    expect(repeatsOf({ freq: "weekly", interval: 2 })).toBe("toutes les 2 semaines");
    expect(repeatsOf({ freq: "yearly", interval: 3 })).toBe("tous les 3 ans");
  });
});
