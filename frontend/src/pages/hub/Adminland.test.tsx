import { cleanup, screen, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { renderPage, stub } from "../../test/hubSettings";
import type { Adminland as Donnees } from "../../api/hubSettings";

const donnees = (o: Partial<Donnees> = {}): Donnees => ({
  hub: { id: 1, nom: "Semisto Wallonie" },
  navigation: [{ cle: "hub", libelle: "Le hub", entrees: [{ cle: "language", libelle: "Langue", url: "/app/hub/settings/language" }] }],
  members_count: 12,
  projects_count: 1,
  admins: [{ id: 2, display_name: "Camille D." }, { id: 3, display_name: "Noé L." }],
  superadmin: false,
  ...o,
});

function stubAdminland(role: string, d: Donnees | number = donnees()) {
  const { calls } = stub({ role });
  const base = globalThis.fetch as unknown as (url: string, init?: RequestInit) => Promise<Response>;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (url === "/api/v1/my/hub/settings/adminland") {
        calls.push({ url, method: "GET" });
        return Promise.resolve(typeof d === "number" ? new Response("{}", { status: d }) : new Response(JSON.stringify({ hub_adminland: d }), { status: 200 }));
      }
      return base(url, init);
    }),
  );
  return calls;
}

describe("Adminland", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les chiffres du hub, les portes et les administrateurs par nom", async () => {
    stubAdminland("admin");
    renderPage("/hub/settings/adminland");
    expect(await screen.findByRole("heading", { level: 1, name: "Adminland" })).toBeInTheDocument();
    expect(await screen.findByTestId("adminland-chiffres")).toHaveTextContent("12 membres");
    expect(screen.getByTestId("adminland-chiffres")).toHaveTextContent("1 projet");
    expect(screen.getByTestId("adminland-hub-settings-link")).toHaveAttribute("href", "/hub/settings");
    expect(screen.getByTestId("adminland-nova-usage-link")).toHaveAttribute("href", "/hub/settings/nova-usage");
    // La fusion de personnes du hub (droit des admins de hub) s'ouvre dans l'app.
    expect(screen.getByTestId("adminland-people-merge-link")).toHaveAttribute("href", "/hub/settings/people-merges");
    const admins = within(screen.getByTestId("adminland-admins"));
    expect(admins.getByRole("heading", { name: "Administrateurs (2)" })).toBeInTheDocument();
    expect(admins.getAllByTestId("adminland-admin").map((n) => n.textContent)).toEqual(["Camille D.", "Noé L."]);
    expect(admins.getByRole("link", { name: "Gérer les rôles" })).toHaveAttribute("href", "/hub/reglages/personnes");
  });

  it("le réseau des hubs et la prise d'identité ne sont offerts qu'aux superadmins", async () => {
    stubAdminland("admin");
    renderPage("/hub/settings/adminland");
    await screen.findByTestId("adminland-chiffres");
    expect(screen.queryByTestId("adminland-network-link")).not.toBeInTheDocument();
    expect(screen.queryByTestId("adminland-impersonations-link")).not.toBeInTheDocument();
    cleanup();
    stubAdminland("admin", donnees({ superadmin: true }));
    renderPage("/hub/settings/adminland");
    expect(await screen.findByTestId("adminland-network-link")).toHaveAttribute("href", "/network/hubs");
    expect(screen.getByRole("link", { name: /Réseau des hubs/ })).toHaveAttribute("href", "/network/hubs");
    expect(screen.getByTestId("adminland-impersonations-link")).toHaveAttribute("href", "/network/impersonations");
    expect(screen.getByRole("link", { name: /Prendre l'identité/ })).toHaveAttribute("href", "/network/impersonations");
  });

  it("un membre simple : accès réservé, sans requête", async () => {
    const calls = stubAdminland("member");
    renderPage("/hub/settings/adminland");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(calls.some((c) => c.url.includes("/adminland"))).toBe(false);
  });
});
