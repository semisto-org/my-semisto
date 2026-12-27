import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { HubTerranova } from "../../api/hubTerranova";
import { renderPage, stub } from "../../test/hubSettings";

const LINK = { team: "Semisto Demo", state: "active", connected_by: "Léa Martin", connected_at: new Date().toISOString() } as const;

function stubTerranova(link: HubTerranova["link"], refusal?: { status: number; code: string }) {
  stub({ role: "admin" });
  const base = globalThis.fetch as unknown as (url: string, init?: RequestInit) => Promise<Response>;
  const writes: { method: string; body?: unknown }[] = [];
  const data: HubTerranova = {
    hub: { id: 1, nom: "Semisto Wallonie" },
    navigation: [{ cle: "connexions", libelle: "Connexions", entrees: [{ cle: "terranova", libelle: "Terranova", url: "/app/hub/settings/terranova" }] }],
    link,
  };
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (!url.includes("terranova")) return base(url, init);
      const method = init?.method ?? "GET";
      if (method === "GET") return Promise.resolve(new Response(JSON.stringify({ hub_terranova: data }), { status: 200 }));
      writes.push({ method, body: init?.body ? JSON.parse(init.body as string) : undefined });
      if (refusal) return Promise.resolve(new Response(JSON.stringify({ error: { code: refusal.code } }), { status: refusal.status }));
      data.link = method === "DELETE" ? null : { ...LINK };
      return Promise.resolve(method === "DELETE" ? new Response(null, { status: 204 }) : new Response("{}", { status: 201 }));
    }),
  );
  return writes;
}

describe("Réglages du hub, Terranova", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("links the team with the key pasted from Terranova", async () => {
    const writes = stubTerranova(null);
    renderPage("/hub/settings/terranova");
    const card = within(await screen.findByTestId("terranova-connect"));
    const send = card.getByRole("button", { name: "Relier l'équipe" });
    fireEvent.click(send);
    expect(card.getByText("Colle la clé avant de relier l'équipe.")).toBeInTheDocument();
    expect(writes).toHaveLength(0);
    fireEvent.change(card.getByLabelText("Clé de l'équipe"), { target: { value: " thl_exemple " } });
    fireEvent.click(send);
    expect(await screen.findByRole("heading", { name: "Semisto Demo" })).toBeInTheDocument();
    expect(writes).toEqual([{ method: "POST", body: { key: "thl_exemple" } }]);
    expect(screen.getByText(/L'équipe est reliée/)).toBeInTheDocument();
  });

  it("says why a key is refused, in the field", async () => {
    stubTerranova(null, { status: 422, code: "invalid_key" });
    renderPage("/hub/settings/terranova");
    const field = await screen.findByLabelText("Clé de l'équipe");
    fireEvent.change(field, { target: { value: "thl_faux" } });
    fireEvent.click(screen.getByRole("button", { name: "Relier l'équipe" }));
    expect(await screen.findByText(/Terranova ne reconnaît pas cette clé/)).toBeInTheDocument();
    expect(field).toHaveFocus();
  });

  it("cuts the link after a question", async () => {
    const writes = stubTerranova({ ...LINK });
    renderPage("/hub/settings/terranova");
    fireEvent.click(await screen.findByRole("button", { name: "Couper le lien" }));
    const dialog = within(await screen.findByRole("alertdialog", { name: "Couper le lien avec « Semisto Demo » ?" }));
    expect(writes).toHaveLength(0);
    fireEvent.click(dialog.getByRole("button", { name: "Couper le lien" }));
    await waitFor(() => expect(writes).toEqual([{ method: "DELETE", body: undefined }]));
    expect(await screen.findByTestId("terranova-connect")).toBeInTheDocument();
  });

  it("asks for a new key when Terranova refuses the one it has", async () => {
    stubTerranova({ ...LINK, state: "refused" });
    renderPage("/hub/settings/terranova");
    expect(await screen.findByText("Clé refusée")).toBeInTheDocument();
    expect(screen.getByLabelText("Clé de l'équipe")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Changer la clé" })).toBeNull();
  });
});
