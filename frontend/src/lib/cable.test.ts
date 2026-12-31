import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { CableConsumer } from "./cable";

// Une fausse websocket : le test joue le serveur Action Cable.
class FalseWs {
  static CONNECTING = 0;
  static OPEN = 1;
  static CLOSING = 2;
  static CLOSED = 3;
  static all: FalseWs[] = [];
  readyState = FalseWs.CONNECTING;
  sent: Record<string, unknown>[] = [];
  onmessage: ((e: { data: string }) => void) | null = null;
  onclose: (() => void) | null = null;
  onerror: (() => void) | null = null;
  constructor(
    public url: string,
    public protocols: string[],
  ) {
    FalseWs.all.push(this);
  }
  send(s: string) {
    this.sent.push(JSON.parse(s));
  }
  close() {
    if (this.readyState === FalseWs.CLOSED) return;
    this.readyState = FalseWs.CLOSED;
    this.onclose?.();
  }
  server(m: Record<string, unknown>) {
    this.readyState = FalseWs.OPEN;
    this.onmessage?.({ data: JSON.stringify(m) });
  }
}

const ID = { channel: "MessagingChannel", hub_id: 1, location: "canal", id: 40 };
const IDS = JSON.stringify(ID);

let created: CableConsumer[] = [];
const fresh = () => {
  const c = new CableConsumer("ws://exemple.test/cable");
  created.push(c);
  return c;
};

describe("ConsommateurCable (protocole actioncable-v1-json)", () => {
  beforeEach(() => {
    vi.useFakeTimers();
    FalseWs.all = [];
    vi.stubGlobal("WebSocket", FalseWs);
  });
  afterEach(() => {
    for (const c of created) c.destroy();
    created = [];
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it("s'abonne après « welcome », confirme, transmet les messages, et se réabonne après une coupure", () => {
    const c = fresh();
    const received = vi.fn();
    const connected = vi.fn();
    const disconnected = vi.fn();
    c.subscribe(ID, { received: received, connecte: connected, disconnected: disconnected });
    const ws = FalseWs.all[0]!;
    expect(ws.protocols).toEqual(["actioncable-v1-json", "actioncable-unsupported"]);

    ws.server({ type: "welcome" });
    expect(ws.sent).toEqual([{ command: "subscribe", identifier: IDS }]);
    ws.server({ type: "confirm_subscription", identifier: IDS });
    expect(connected).toHaveBeenCalledTimes(1);
    ws.server({ identifier: IDS, message: { type: "colonne" } });
    ws.server({ identifier: "autre", message: { type: "colonne" } });
    expect(received).toHaveBeenCalledTimes(1);
    expect(received).toHaveBeenCalledWith({ type: "colonne" });

    ws.close();
    expect(disconnected).toHaveBeenCalledTimes(1);
    vi.advanceTimersByTime(1_000);
    const ws2 = FalseWs.all[1]!;
    ws2.server({ type: "welcome" });
    expect(ws2.sent).toEqual([{ command: "subscribe", identifier: IDS }]);
    ws2.server({ type: "confirm_subscription", identifier: IDS });
    expect(connected).toHaveBeenCalledTimes(2);
  });

  it("un serveur muet 10 s est tenu pour mort", () => {
    const c = fresh();
    const disconnected = vi.fn();
    c.subscribe(ID, { received: () => {}, disconnected: disconnected });
    const ws = FalseWs.all[0]!;
    ws.server({ type: "welcome" });
    ws.server({ type: "confirm_subscription", identifier: IDS });
    vi.advanceTimersByTime(9_000);
    ws.server({ type: "ping" });
    vi.advanceTimersByTime(9_000);
    expect(disconnected).not.toHaveBeenCalled();
    vi.advanceTimersByTime(1_000);
    expect(disconnected).toHaveBeenCalledTimes(1);
  });

  it("un refus appelle `refuse` et oublie l'abonnement", () => {
    const c = fresh();
    const refuse = vi.fn();
    c.subscribe(ID, { received: () => {}, refuse });
    const ws = FalseWs.all[0]!;
    ws.server({ type: "welcome" });
    ws.server({ type: "reject_subscription", identifier: IDS });
    expect(refuse).toHaveBeenCalledTimes(1);
    ws.close();
    vi.advanceTimersByTime(60_000);
    expect(FalseWs.all).toHaveLength(1);
  });

  it("changer d'abonnement garde la websocket ; la fermer quand plus personne ne l'écoute", () => {
    const c = fresh();
    const a = c.subscribe(ID, { received: () => {} });
    const ws = FalseWs.all[0]!;
    ws.server({ type: "welcome" });
    a.close();
    const b = c.subscribe({ ...ID, id: 41 }, { received: () => {} });
    expect(ws.sent.map((e) => e.command)).toEqual(["subscribe", "unsubscribe", "subscribe"]);
    vi.advanceTimersByTime(2_000);
    expect(ws.readyState).toBe(FalseWs.OPEN);
    b.close();
    vi.advanceTimersByTime(1_000);
    expect(ws.readyState).toBe(FalseWs.CLOSED);
    expect(FalseWs.all).toHaveLength(1);
  });

  it("onglet caché : pas de tentative ; au retour, reconnexion immédiate", () => {
    let visibility: DocumentVisibilityState = "visible";
    Object.defineProperty(document, "visibilityState", { configurable: true, get: () => visibility });
    try {
      const c = fresh();
      c.subscribe(ID, { received: () => {} });
      const ws = FalseWs.all[0]!;
      ws.server({ type: "welcome" });
      visibility = "hidden";
      ws.close();
      vi.advanceTimersByTime(60_000);
      expect(FalseWs.all).toHaveLength(1);
      visibility = "visible";
      document.dispatchEvent(new Event("visibilitychange"));
      expect(FalseWs.all).toHaveLength(2);
    } finally {
      delete (document as { visibilityState?: unknown }).visibilityState;
    }
  });

  it("réseau retrouvé : l'attente espacée est abandonnée, on reconnecte tout de suite, depuis la première attente", () => {
    const c = fresh();
    c.subscribe(ID, { received: () => {} });
    // Cinq échecs : la prochaine tentative est à 30 s.
    for (let i = 0; i < 5; i++) {
      FalseWs.all.at(-1)!.close();
      vi.advanceTimersByTime(30_000);
    }
    const n = FalseWs.all.length;
    FalseWs.all.at(-1)!.close();
    vi.advanceTimersByTime(5_000);
    expect(FalseWs.all).toHaveLength(n);
    window.dispatchEvent(new Event("online"));
    expect(FalseWs.all).toHaveLength(n + 1);
    // `essais` repart de zéro : un nouvel échec attend 1 s, pas 30.
    FalseWs.all.at(-1)!.close();
    vi.advanceTimersByTime(1_000);
    expect(FalseWs.all).toHaveLength(n + 2);
  });

  it("au retour, une websocket ouverte mais muette depuis plus de 10 s est remplacée", () => {
    const c = fresh();
    const disconnected = vi.fn();
    c.subscribe(ID, { received: () => {}, disconnected: disconnected });
    const ws = FalseWs.all[0]!;
    ws.server({ type: "welcome" });
    ws.server({ type: "confirm_subscription", identifier: IDS });
    // L'ordinateur dormait : l'horloge a avancé, les minuteurs non.
    vi.setSystemTime(Date.now() + 60_000);
    document.dispatchEvent(new Event("visibilitychange"));
    expect(disconnected).toHaveBeenCalledTimes(1);
    expect(FalseWs.all).toHaveLength(2);
    expect(ws.readyState).toBe(FalseWs.CLOSED);
  });
});
