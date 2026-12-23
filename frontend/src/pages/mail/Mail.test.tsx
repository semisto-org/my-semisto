import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { QueryClientProvider } from "@tanstack/react-query";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { MailConversation, MailMessage, MailOverview } from "../../api/mail";
import { makeQueryClient, routes } from "../../app/App";
import { dayIn, fileSize, longDate, shortDate } from "./format";
import { pathOf, readPlace } from "./paths";

const wallonie = { id: 3, name: "Wallonie", color: "plum" as const, email_address: "wallonie@exemple.org" };
const camille = { id: 1, name: "Camille Lambert", short_name: "Camille" };
const lucas = { id: 2, name: "Lucas Delvaux", short_name: "Lucas" };

const conversation = (id: number, o: Partial<MailConversation> = {}): MailConversation => ({
  id, subject: `Sujet ${id}`, snippet: "Extrait", status: "to_handle", waiting_until: null, correspondent: { name: `Personne ${id}`, email: `p${id}@exemple.org` },
  mailbox: wallonie, assignee: camille, messages_count: 1, has_attachments: false, at: "2026-12-23T15:42:00Z", unread: false, ...o,
});
const message = (id: number, o: Partial<MailMessage> = {}): MailMessage => ({
  id, outgoing: false, at: "2026-12-23T15:42:00Z", from: { name: "Hélène Marchal", email: "helene@ecole.exemple.org" }, to: [{ name: null, email: wallonie.email_address }], cc: [],
  author: null, excerpt: `Extrait ${id}`, attachments: [], body: { text: `Texte ${id}`, quoted: null }, ...o,
});
const overview = (o: Partial<MailOverview> = {}): MailOverview => ({
  me: 1, counts: { mine: 2, unassigned: 3 }, mailboxes: [{ ...wallonie, status: "active", to_handle: 5, importing: false }], people: [camille, lucas], ...o,
});

type Call = { url: string; method: string; body?: Record<string, unknown> };

function open(path: string, { space = overview(), rows = [conversation(10), conversation(11)], messages = [message(100)], opened = {}, role = "member" }: {
  space?: MailOverview; rows?: MailConversation[]; messages?: MailMessage[]; opened?: Partial<MailConversation>; role?: string;
} = {}) {
  const calls: Call[] = [];
  const json = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
  vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string, init?: RequestInit) => {
    const call: Call = { url: url.replace("/api/v1", ""), method: init?.method ?? "GET", body: init?.body ? JSON.parse(init.body as string) : undefined };
    if (call.url.startsWith("/mail")) calls.push(call);
    const [, id] = /^\/mail\/conversations\/(\d+)$/.exec(call.url) ?? [];
    if (id) return json({ conversation: { ...conversation(Number(id), opened), ...call.body, ...(call.body?.assignee_id === 2 ? { assignee: lucas } : {}) }, messages });
    if (/\/read$/.test(call.url) || call.url === "/mail/sync") return Promise.resolve(new Response(null, { status: 204 }));
    if (call.url.startsWith("/mail/messages/")) return json({ message: message(Number(call.url.split("/")[3]), { body: { text: "Le corps demandé", quoted: null } }) });
    if (call.url.startsWith("/mail/conversations")) return json({ conversations: rows, next: null });
    if (call.url === "/mail") return json({ mail: space });
    if (url.endsWith("/me")) return json({ me: { id: 1, name: camille.name, first_name: "Camille", last_name: "Lambert", email: "camille@exemple.org", kind: "human", grants: ["mail"], active_member: true, current_hub: { id: 1, name: "Hub" }, hubs: [{ id: 1, name: "Hub", role, default: true }] } });
    return json({}, 404);
  }));
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  render(<QueryClientProvider client={makeQueryClient()}><RouterProvider router={router} /></QueryClientProvider>);
  return { calls, router, writes: () => calls.filter((c) => c.method !== "GET" && c.url !== "/mail/sync") };
}

const at = (router: ReturnType<typeof createMemoryRouter>) => router.state.location.pathname + router.state.location.search;

describe("Mail", () => {
  beforeEach(() => {
    vi.stubGlobal("ResizeObserver", class { observe() {} disconnect() {} });
    // jsdom lays nothing out: every element would look hidden, as on a phone.
    Object.defineProperty(HTMLElement.prototype, "offsetParent", { configurable: true, get() { return document.body; } });
  });
  afterEach(() => {
    cleanup();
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

  it("shows an email and marks it read, once", async () => {
    const { writes } = open("/mail/conversations/10", {
      opened: { unread: true },
      messages: [message(100, { body: { text: "Bonjour,\n\nVoir https://exemple.org/plan.", quoted: "Avant" }, cc: [{ name: "Marc", email: "marc@exemple.org" }], attachments: [{ id: 7, filename: "plan.pdf", content_type: "application/pdf", byte_size: 1_200_000, url: "/api/v1/mail/attachments/7" }] })],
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
    expect([1_200_000, 45_300, 12, null].map(fileSize)).toEqual(["1,2 Mo", "45 Ko", "12 octets", ""]);
  });

  it("reads every address it writes", () => {
    for (const [path, status] of [["/mail", "to_handle"], ["/mail/unassigned/conversations/12?status=done", "done"], ["/mail/mailboxes/3/conversations/12", "to_handle"], ["/mail/search/conversations/4?q=a+b", "to_handle"], ["/mail/sent", "to_handle"]] as const) {
      const url = new URL(path, "http://x");
      const place = readPlace(url.pathname.replace(/^\/mail\/?/, ""), url.searchParams);
      expect(place.status).toBe(status);
      expect(pathOf(place.view, place.status, place.conversationId)).toBe(path);
    }
    expect(readPlace("mailboxes/x/conversations/-1", new URLSearchParams("status=nope"))).toEqual({ view: { kind: "mine" }, status: "to_handle", conversationId: null });
  });
});
