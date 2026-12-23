import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { HubMailboxes, Mailbox } from "../../api/mailboxes";
import { renderPage, stub } from "../../test/hubSettings";

const mailbox = (o: Partial<Mailbox> = {}): Mailbox => ({
  id: 1, email_address: "wallonie@exemple.org", name: "Wallonie", color: "plum", status: "active", connected_by: "Léa Martin",
  synced_at: new Date().toISOString(), import: { finished: true, count: 40, total: 40 }, ...o,
});

function stubMailboxes(d: Partial<HubMailboxes>, role = "admin") {
  const { calls } = stub({ role });
  const base = globalThis.fetch as unknown as (url: string, init?: RequestInit) => Promise<Response>;
  const data: HubMailboxes = {
    hub: { id: 1, nom: "Semisto Wallonie" },
    navigation: [{ cle: "connexions", libelle: "Connexions", entrees: [{ cle: "mailboxes", libelle: "Boîtes mail", url: "/app/hub/settings/mailboxes" }] }],
    available: true, colors: ["plum", "lime"], mailboxes: [], people: [], ...d,
  };
  const answer = (body: unknown) => Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (!url.includes("mailboxes")) return base(url, init);
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body ? JSON.parse(init.body as string) : undefined } as (typeof calls)[number]);
      if (method === "GET") return answer({ hub_mailboxes: data });
      if (url.endsWith("/authorization")) return answer({ url: "https://accounts.google.com/x" });
      return method === "DELETE" ? Promise.resolve(new Response(null, { status: 204 })) : answer({ mailbox: data.mailboxes[0] });
    }),
  );
  return calls as { url: string; method: string; body?: unknown }[];
}

const writes = (calls: { url: string; method: string; body?: unknown }[]) => calls.filter((c) => c.method !== "GET");

describe("Boîtes mail", () => {
  const assign = vi.fn();
  beforeEach(() => {
    assign.mockReset();
    vi.stubGlobal("location", { ...window.location, assign });
  });
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("connects the first mailbox by going to Google", async () => {
    stubMailboxes({});
    renderPage("/hub/settings/mailboxes");
    expect(await screen.findByText(/Aucune boîte pour l'instant/)).toBeInTheDocument();
    fireEvent.click(screen.getByTestId("connect-mailbox"));
    await waitFor(() => expect(assign).toHaveBeenCalledWith("https://accounts.google.com/x"));
  });

  it("asks to confirm the address Google recognised, with a name and a colour", async () => {
    const calls = stubMailboxes({ mailboxes: [mailbox({ status: "pending" })] });
    renderPage("/hub/settings/mailboxes?confirm=1");
    const card = within(await screen.findByTestId("pending-mailbox"));
    expect(card.getByRole("heading", { name: "Connecter wallonie@exemple.org ?" })).toHaveFocus();
    fireEvent.change(card.getByLabelText("Nom dans My Semisto"), { target: { value: "" } });
    fireEvent.click(card.getByRole("button", { name: "Oui, connecter cette boîte" }));
    expect(card.getByText("Donne un nom à la boîte.")).toBeInTheDocument();
    expect(writes(calls)).toHaveLength(0);

    fireEvent.change(card.getByLabelText("Nom dans My Semisto"), { target: { value: "Hub Wallonie" } });
    fireEvent.click(card.getByRole("radio", { name: "Vert tendre" }));
    fireEvent.click(card.getByRole("button", { name: "Oui, connecter cette boîte" }));
    await waitFor(() => expect(writes(calls)).toEqual([{ url: "/api/v1/hub_settings/mailboxes/1/confirm", method: "POST", body: { name: "Hub Wallonie", color: "lime" } }]));
  });

  it("says how the import goes, and what to do with a lost mailbox", async () => {
    const calls = stubMailboxes({
      mailboxes: [mailbox({ import: { finished: false, count: 1200, total: 4800 } }), mailbox({ id: 2, name: "Academy", status: "access_lost" })],
      people: [{ id: 3, name: "Nour Haddad" }],
    });
    renderPage("/hub/settings/mailboxes");
    expect(await screen.findByRole("progressbar")).toHaveAttribute("aria-valuenow", "25");
    expect(screen.getByTestId("mail-people")).toHaveTextContent("Nour Haddad");
    fireEvent.click(screen.getByRole("button", { name: "Reconnecter Academy" }));
    await waitFor(() => expect(writes(calls)[0]).toMatchObject({ body: { mailbox_id: 2 } }));
  });

  it("disconnects after a question, and only then offers to erase", async () => {
    const calls = stubMailboxes({ mailboxes: [mailbox(), mailbox({ id: 2, name: "Ancienne", status: "disconnected" })] });
    renderPage("/hub/settings/mailboxes");
    expect(await screen.findByRole("button", { name: "Déconnecter Wallonie" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Supprimer Wallonie" })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Supprimer Ancienne" }));
    expect(writes(calls)).toHaveLength(0);
    fireEvent.click(within(screen.getByRole("alertdialog")).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(writes(calls)).toMatchObject([{ url: "/api/v1/hub_settings/mailboxes/2", method: "DELETE" }]));
  });

  it("puts Google's refusal into words, once", async () => {
    stubMailboxes({});
    renderPage("/hub/settings/mailboxes?refused=other_hub");
    expect(await screen.findByText("Cette boîte est déjà connectée dans un autre hub.")).toBeInTheDocument();
  });

  it("without Google on the server, says what is missing instead of a dead button", async () => {
    stubMailboxes({ available: false });
    renderPage("/hub/settings/mailboxes");
    expect(await screen.findByTestId("mailboxes-unavailable")).toBeInTheDocument();
    expect(screen.queryByTestId("connect-mailbox")).not.toBeInTheDocument();
  });
});
