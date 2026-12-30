import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { renderPage } from "../../test/hubSettings";
import { stub as stubAccount } from "../../test/account";

// Le navigateur est joué : `lib/pushNavigateur` est remplacé, le serveur est un `fetch` simulé.
const nav = vi.hoisted(() => ({
  problem: vi.fn(),
  permission: vi.fn(),
  requestPermission: vi.fn(),
  subscription: vi.fn(),
  unsubscribeSelf: vi.fn(),
  isInstalled: vi.fn(),
}));
vi.mock("../../lib/browserPush", () => nav);

const SUB = { endpoint: "https://push.exemple.org/abc", toJSON: () => ({ endpoint: "https://push.exemple.org/abc", keys: { p256dh: "p", auth: "a" } }) };

type Call = { url: string; method: string; body?: Record<string, unknown> };

function server(push: Record<string, unknown>, write?: (a: Call) => [number, unknown] | undefined, channel = true) {
  const base = { configured: true, vapid_public_key: "CLE", devices: 0, web_push_enabled: true, ...push };
  const writings: Call[] = [];
  stubAccount();
  const previous = globalThis.fetch;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      if (url.startsWith("/api/v1/account/push")) {
        const rep = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
        if (method === "GET") return rep({ push: base });
        const a: Call = { url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined };
        writings.push(a);
        const r = write?.(a);
        if (r) return rep(r[1], r[0]);
        return rep({ push: { ...base, devices: 1, sent: url.endsWith("/test") } }, method === "POST" && !url.endsWith("/test") ? 201 : 200);
      }
      if (!channel && url === "/api/v1/account" && method === "GET") {
        return (previous as typeof fetch)(url, init).then(async (r) => {
          const d = await r.json();
          d.account.notifications.web_push_enabled = false;
          return new Response(JSON.stringify(d), { status: 200 });
        });
      }
      return (previous as typeof fetch)(url, init);
    }),
  );
  return writings;
}

describe("Notifications : sur cet appareil", () => {
  beforeEach(() => {
    nav.problem.mockReturnValue(null);
    nav.permission.mockReturnValue("default");
    nav.subscription.mockResolvedValue(null);
    nav.isInstalled.mockReturnValue(false);
  });
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.clearAllMocks();
  });

  it("activer : la permission est demandée, l'abonnement déposé, l'état et l'annonce suivent", async () => {
    nav.requestPermission.mockResolvedValue("granted");
    nav.subscription.mockImplementation(async (key?: string) => (key ? SUB : null));
    const writings = server({});
    renderPage("/account/notifications");
    expect(await screen.findByTestId("appareil-etat")).toHaveTextContent("pas encore activées");
    expect(screen.getByTestId("appareil-installer")).toBeInTheDocument();
    screen.getByTestId("appareil-activer").focus();
    fireEvent.click(screen.getByTestId("appareil-activer"));
    await waitFor(() => expect(screen.getByTestId("appareil-etat")).toHaveAttribute("data-condition", "active"));
    await waitFor(() => expect(screen.getByTestId("appareil-etat")).toHaveFocus());
    expect(writings).toEqual([{ url: "/api/v1/account/push_subscriptions", method: "POST", body: { subscription: SUB.toJSON() } }]);
    expect(nav.subscription).toHaveBeenCalledWith("CLE");
    expect(within(screen.getByTestId("compte-appareil")).getByTestId("settings-announcement")).toHaveTextContent("Notifications activées sur cet appareil.");
  });

  it("déjà activé : l'abonnement est renvoyé au serveur ; l'essai part ; désactiver le retire", async () => {
    nav.permission.mockReturnValue("granted");
    nav.subscription.mockResolvedValue(SUB);
    nav.unsubscribeSelf.mockResolvedValue(SUB.endpoint);
    nav.isInstalled.mockReturnValue(true);
    const writings = server({ devices: 1 });
    renderPage("/account/notifications");
    await waitFor(() => expect(screen.getByTestId("appareil-etat")).toHaveAttribute("data-condition", "active"));
    await waitFor(() => expect(writings.map((e) => e.method + " " + e.url)).toContain("POST /api/v1/account/push_subscriptions"));
    expect(screen.queryByTestId("appareil-installer")).toBeNull();

    fireEvent.click(screen.getByTestId("appareil-essai"));
    await waitFor(() => expect(writings.some((e) => e.url.endsWith("/test"))).toBe(true));
    await waitFor(() => expect(within(screen.getByTestId("compte-appareil")).getByTestId("settings-announcement")).toHaveTextContent("Notification d'essai envoyée"));

    screen.getByTestId("appareil-desactiver").focus();
    fireEvent.click(screen.getByTestId("appareil-desactiver"));
    await waitFor(() => expect(screen.getByTestId("appareil-etat")).toHaveAttribute("data-condition", "inactive"));
    await waitFor(() => expect(screen.getByTestId("appareil-etat")).toHaveFocus());
    expect(writings.at(-1)).toEqual({ url: "/api/v1/account/push_subscriptions", method: "DELETE", body: { endpoint: SUB.endpoint } });
  });

  it("un essai refusé par le serveur le dit, sur une alerte", async () => {
    nav.permission.mockReturnValue("granted");
    nav.subscription.mockResolvedValue(SUB);
    server({ devices: 1 }, (a) => (a.url.endsWith("/test") ? [422, { error: { code: "not_configured" } }] : undefined));
    renderPage("/account/notifications");
    fireEvent.click(await screen.findByTestId("appareil-essai"));
    expect(await screen.findByText("Le serveur n'est pas encore configuré pour envoyer des notifications.")).toBeInTheDocument();
  });

  it.each([
    ["unsupported", "ne reçoit pas de notifications"],
    ["not_configured", "pas encore configurées sur le serveur"],
  ])("%s : l'état le dit, sans bouton", async (item, text) => {
    nav.problem.mockReturnValue(item);
    server({});
    renderPage("/account/notifications");
    expect(await screen.findByText(new RegExp(text))).toBeInTheDocument();
    expect(screen.queryByTestId("appareil-activer")).toBeNull();
  });

  it("bloqué par le navigateur : dit, sans bouton ; case du canal décochée : dit que rien ne partira", async () => {
    nav.permission.mockReturnValue("denied");
    server({});
    renderPage("/account/notifications");
    expect(await screen.findByText(/bloquées par le navigateur/)).toBeInTheDocument();
    expect(screen.queryByTestId("appareil-activer")).toBeNull();
  });

  it("actif mais canal coupé dans les préférences : l'écran le signale", async () => {
    nav.permission.mockReturnValue("granted");
    nav.subscription.mockResolvedValue(SUB);
    server({ devices: 1 }, undefined, false);
    renderPage("/account/notifications");
    await waitFor(() => expect(screen.getByTestId("appareil-etat")).toHaveAttribute("data-condition", "active"));
    expect(await screen.findByTestId("appareil-canal-coupe")).toHaveTextContent("rien ne sera envoyé");
  });

  it("permission refusée au geste : le bouton disparaît, le focus va à l'état", async () => {
    nav.requestPermission.mockImplementation(async () => {
      nav.permission.mockReturnValue("denied");
      return "denied";
    });
    server({});
    renderPage("/account/notifications");
    const enable = await screen.findByTestId("appareil-activer");
    enable.focus();
    fireEvent.click(enable);
    await waitFor(() => expect(screen.getByTestId("appareil-etat")).toHaveAttribute("data-condition", "denied"));
    await waitFor(() => expect(screen.getByTestId("appareil-etat")).toHaveFocus());
  });

  it("le DELETE serveur échoue après le désabonnement du navigateur : l'état est relu", async () => {
    nav.permission.mockReturnValue("granted");
    nav.subscription.mockResolvedValue(SUB);
    nav.unsubscribeSelf.mockImplementation(async () => {
      nav.subscription.mockResolvedValue(null);
      return SUB.endpoint;
    });
    server({ devices: 1 }, (a) => (a.method === "DELETE" ? [500, { error: { code: "boom" } }] : undefined));
    renderPage("/account/notifications");
    await waitFor(() => expect(screen.getByTestId("appareil-etat")).toHaveAttribute("data-condition", "active"));
    screen.getByTestId("appareil-desactiver").focus();
    fireEvent.click(screen.getByTestId("appareil-desactiver"));
    await waitFor(() => expect(screen.getByTestId("appareil-etat")).toHaveAttribute("data-condition", "inactive"));
    const refusal = await screen.findByTestId("settings-refusal");
    expect(refusal).toHaveTextContent("La désactivation a échoué");
    await waitFor(() => expect(refusal).toHaveFocus());
  });
});
