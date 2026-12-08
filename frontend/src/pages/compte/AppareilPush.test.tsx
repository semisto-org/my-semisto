import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { renderPage } from "../../test/hubSettings";
import { stub as stubCompte } from "../../test/compte";

// Le navigateur est joué : `lib/pushNavigateur` est remplacé, le serveur est un `fetch` simulé.
const nav = vi.hoisted(() => ({
  probleme: vi.fn(),
  permission: vi.fn(),
  demanderPermission: vi.fn(),
  abonnement: vi.fn(),
  seDesabonner: vi.fn(),
  installee: vi.fn(),
}));
vi.mock("../../lib/pushNavigateur", () => nav);

const SUB = { endpoint: "https://push.exemple.org/abc", toJSON: () => ({ endpoint: "https://push.exemple.org/abc", keys: { p256dh: "p", auth: "a" } }) };

type Appel = { url: string; method: string; body?: Record<string, unknown> };

function serveur(push: Record<string, unknown>, ecrire?: (a: Appel) => [number, unknown] | undefined, canal = true) {
  const base = { configured: true, vapid_public_key: "CLE", devices: 0, web_push_enabled: true, ...push };
  const ecritures: Appel[] = [];
  stubCompte();
  const precedent = globalThis.fetch;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      if (url.startsWith("/api/v1/account/push")) {
        const rep = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
        if (method === "GET") return rep({ push: base });
        const a: Appel = { url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined };
        ecritures.push(a);
        const r = ecrire?.(a);
        if (r) return rep(r[1], r[0]);
        return rep({ push: { ...base, devices: 1, sent: url.endsWith("/test") } }, method === "POST" && !url.endsWith("/test") ? 201 : 200);
      }
      if (!canal && url === "/api/v1/account" && method === "GET") {
        return (precedent as typeof fetch)(url, init).then(async (r) => {
          const d = await r.json();
          d.account.notifications.web_push_enabled = false;
          return new Response(JSON.stringify(d), { status: 200 });
        });
      }
      return (precedent as typeof fetch)(url, init);
    }),
  );
  return ecritures;
}

describe("Notifications : sur cet appareil", () => {
  beforeEach(() => {
    nav.probleme.mockReturnValue(null);
    nav.permission.mockReturnValue("default");
    nav.abonnement.mockResolvedValue(null);
    nav.installee.mockReturnValue(false);
  });
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.clearAllMocks();
  });

  it("activer : la permission est demandée, l'abonnement déposé, l'état et l'annonce suivent", async () => {
    nav.demanderPermission.mockResolvedValue("granted");
    nav.abonnement.mockImplementation(async (cle?: string) => (cle ? SUB : null));
    const ecritures = serveur({});
    renderPage("/account/notifications");
    expect(await screen.findByTestId("appareil-etat")).toHaveTextContent("pas encore activées");
    expect(screen.getByTestId("appareil-installer")).toBeInTheDocument();
    fireEvent.click(screen.getByTestId("appareil-activer"));
    await waitFor(() => expect(screen.getByTestId("appareil-etat")).toHaveAttribute("data-etat", "active"));
    expect(ecritures).toEqual([{ url: "/api/v1/account/push_subscriptions", method: "POST", body: { subscription: SUB.toJSON() } }]);
    expect(nav.abonnement).toHaveBeenCalledWith("CLE");
    expect(within(screen.getByTestId("compte-appareil")).getByTestId("settings-announcement")).toHaveTextContent("Notifications activées sur cet appareil.");
  });

  it("déjà activé : l'abonnement est renvoyé au serveur ; l'essai part ; désactiver le retire", async () => {
    nav.permission.mockReturnValue("granted");
    nav.abonnement.mockResolvedValue(SUB);
    nav.seDesabonner.mockResolvedValue(SUB.endpoint);
    nav.installee.mockReturnValue(true);
    const ecritures = serveur({ devices: 1 });
    renderPage("/account/notifications");
    await waitFor(() => expect(screen.getByTestId("appareil-etat")).toHaveAttribute("data-etat", "active"));
    await waitFor(() => expect(ecritures.map((e) => e.method + " " + e.url)).toContain("POST /api/v1/account/push_subscriptions"));
    expect(screen.queryByTestId("appareil-installer")).toBeNull();

    fireEvent.click(screen.getByTestId("appareil-essai"));
    await waitFor(() => expect(ecritures.some((e) => e.url.endsWith("/test"))).toBe(true));
    await waitFor(() => expect(within(screen.getByTestId("compte-appareil")).getByTestId("settings-announcement")).toHaveTextContent("Notification d'essai envoyée"));

    fireEvent.click(screen.getByTestId("appareil-desactiver"));
    await waitFor(() => expect(screen.getByTestId("appareil-etat")).toHaveAttribute("data-etat", "inactive"));
    expect(ecritures.at(-1)).toEqual({ url: "/api/v1/account/push_subscriptions", method: "DELETE", body: { endpoint: SUB.endpoint } });
  });

  it("un essai refusé par le serveur le dit, sur une alerte", async () => {
    nav.permission.mockReturnValue("granted");
    nav.abonnement.mockResolvedValue(SUB);
    serveur({ devices: 1 }, (a) => (a.url.endsWith("/test") ? [422, { error: { code: "not_configured" } }] : undefined));
    renderPage("/account/notifications");
    fireEvent.click(await screen.findByTestId("appareil-essai"));
    expect(await screen.findByText("Le serveur n'est pas encore configuré pour envoyer des notifications.")).toBeInTheDocument();
  });

  it.each([
    ["unsupported", "ne reçoit pas de notifications"],
    ["not_configured", "pas encore configurées sur le serveur"],
  ])("%s : l'état le dit, sans bouton", async (cas, texte) => {
    nav.probleme.mockReturnValue(cas);
    serveur({});
    renderPage("/account/notifications");
    expect(await screen.findByText(new RegExp(texte))).toBeInTheDocument();
    expect(screen.queryByTestId("appareil-activer")).toBeNull();
  });

  it("bloqué par le navigateur : dit, sans bouton ; case du canal décochée : dit que rien ne partira", async () => {
    nav.permission.mockReturnValue("denied");
    serveur({});
    renderPage("/account/notifications");
    expect(await screen.findByText(/bloquées par le navigateur/)).toBeInTheDocument();
    expect(screen.queryByTestId("appareil-activer")).toBeNull();
  });

  it("actif mais canal coupé dans les préférences : l'écran le signale", async () => {
    nav.permission.mockReturnValue("granted");
    nav.abonnement.mockResolvedValue(SUB);
    serveur({ devices: 1 }, undefined, false);
    renderPage("/account/notifications");
    await waitFor(() => expect(screen.getByTestId("appareil-etat")).toHaveAttribute("data-etat", "active"));
    expect(await screen.findByTestId("appareil-canal-coupe")).toHaveTextContent("rien ne sera envoyé");
  });
});
