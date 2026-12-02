import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { ConsommateurCable } from "./cable";

// Une fausse websocket : le test joue le serveur Action Cable.
class FausseWs {
  static CONNECTING = 0;
  static OPEN = 1;
  static CLOSING = 2;
  static CLOSED = 3;
  static toutes: FausseWs[] = [];
  readyState = FausseWs.CONNECTING;
  envoyes: Record<string, unknown>[] = [];
  onmessage: ((e: { data: string }) => void) | null = null;
  onclose: (() => void) | null = null;
  onerror: (() => void) | null = null;
  constructor(
    public url: string,
    public protocoles: string[],
  ) {
    FausseWs.toutes.push(this);
  }
  send(s: string) {
    this.envoyes.push(JSON.parse(s));
  }
  close() {
    if (this.readyState === FausseWs.CLOSED) return;
    this.readyState = FausseWs.CLOSED;
    this.onclose?.();
  }
  serveur(m: Record<string, unknown>) {
    this.readyState = FausseWs.OPEN;
    this.onmessage?.({ data: JSON.stringify(m) });
  }
}

const ID = { channel: "MessagerieChannel", hub_id: 1, lieu: "canal", id: 40 };
const IDS = JSON.stringify(ID);

let crees: ConsommateurCable[] = [];
const nouveau = () => {
  const c = new ConsommateurCable("ws://exemple.test/cable");
  crees.push(c);
  return c;
};

describe("ConsommateurCable (protocole actioncable-v1-json)", () => {
  beforeEach(() => {
    vi.useFakeTimers();
    FausseWs.toutes = [];
    vi.stubGlobal("WebSocket", FausseWs);
  });
  afterEach(() => {
    for (const c of crees) c.detruire();
    crees = [];
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it("s'abonne après « welcome », confirme, transmet les messages, et se réabonne après une coupure", () => {
    const c = nouveau();
    const recu = vi.fn();
    const connecte = vi.fn();
    const deconnecte = vi.fn();
    c.abonner(ID, { recu, connecte, deconnecte });
    const ws = FausseWs.toutes[0]!;
    expect(ws.protocoles).toEqual(["actioncable-v1-json", "actioncable-unsupported"]);

    ws.serveur({ type: "welcome" });
    expect(ws.envoyes).toEqual([{ command: "subscribe", identifier: IDS }]);
    ws.serveur({ type: "confirm_subscription", identifier: IDS });
    expect(connecte).toHaveBeenCalledTimes(1);
    ws.serveur({ identifier: IDS, message: { type: "colonne" } });
    ws.serveur({ identifier: "autre", message: { type: "colonne" } });
    expect(recu).toHaveBeenCalledTimes(1);
    expect(recu).toHaveBeenCalledWith({ type: "colonne" });

    ws.close();
    expect(deconnecte).toHaveBeenCalledTimes(1);
    vi.advanceTimersByTime(1_000);
    const ws2 = FausseWs.toutes[1]!;
    ws2.serveur({ type: "welcome" });
    expect(ws2.envoyes).toEqual([{ command: "subscribe", identifier: IDS }]);
    ws2.serveur({ type: "confirm_subscription", identifier: IDS });
    expect(connecte).toHaveBeenCalledTimes(2);
  });

  it("un serveur muet 10 s est tenu pour mort", () => {
    const c = nouveau();
    const deconnecte = vi.fn();
    c.abonner(ID, { recu: () => {}, deconnecte });
    const ws = FausseWs.toutes[0]!;
    ws.serveur({ type: "welcome" });
    ws.serveur({ type: "confirm_subscription", identifier: IDS });
    vi.advanceTimersByTime(9_000);
    ws.serveur({ type: "ping" });
    vi.advanceTimersByTime(9_000);
    expect(deconnecte).not.toHaveBeenCalled();
    vi.advanceTimersByTime(1_000);
    expect(deconnecte).toHaveBeenCalledTimes(1);
  });

  it("un refus appelle `refuse` et oublie l'abonnement", () => {
    const c = nouveau();
    const refuse = vi.fn();
    c.abonner(ID, { recu: () => {}, refuse });
    const ws = FausseWs.toutes[0]!;
    ws.serveur({ type: "welcome" });
    ws.serveur({ type: "reject_subscription", identifier: IDS });
    expect(refuse).toHaveBeenCalledTimes(1);
    ws.close();
    vi.advanceTimersByTime(60_000);
    expect(FausseWs.toutes).toHaveLength(1);
  });

  it("changer d'abonnement garde la websocket ; la fermer quand plus personne ne l'écoute", () => {
    const c = nouveau();
    const a = c.abonner(ID, { recu: () => {} });
    const ws = FausseWs.toutes[0]!;
    ws.serveur({ type: "welcome" });
    a.fermer();
    const b = c.abonner({ ...ID, id: 41 }, { recu: () => {} });
    expect(ws.envoyes.map((e) => e.command)).toEqual(["subscribe", "unsubscribe", "subscribe"]);
    vi.advanceTimersByTime(2_000);
    expect(ws.readyState).toBe(FausseWs.OPEN);
    b.fermer();
    vi.advanceTimersByTime(1_000);
    expect(ws.readyState).toBe(FausseWs.CLOSED);
    expect(FausseWs.toutes).toHaveLength(1);
  });

  it("onglet caché : pas de tentative ; au retour, reconnexion immédiate", () => {
    let visibilite: DocumentVisibilityState = "visible";
    Object.defineProperty(document, "visibilityState", { configurable: true, get: () => visibilite });
    try {
      const c = nouveau();
      c.abonner(ID, { recu: () => {} });
      const ws = FausseWs.toutes[0]!;
      ws.serveur({ type: "welcome" });
      visibilite = "hidden";
      ws.close();
      vi.advanceTimersByTime(60_000);
      expect(FausseWs.toutes).toHaveLength(1);
      visibilite = "visible";
      document.dispatchEvent(new Event("visibilitychange"));
      expect(FausseWs.toutes).toHaveLength(2);
    } finally {
      delete (document as { visibilityState?: unknown }).visibilityState;
    }
  });

  it("réseau retrouvé : l'attente espacée est abandonnée, on reconnecte tout de suite, depuis la première attente", () => {
    const c = nouveau();
    c.abonner(ID, { recu: () => {} });
    // Cinq échecs : la prochaine tentative est à 30 s.
    for (let i = 0; i < 5; i++) {
      FausseWs.toutes.at(-1)!.close();
      vi.advanceTimersByTime(30_000);
    }
    const n = FausseWs.toutes.length;
    FausseWs.toutes.at(-1)!.close();
    vi.advanceTimersByTime(5_000);
    expect(FausseWs.toutes).toHaveLength(n);
    window.dispatchEvent(new Event("online"));
    expect(FausseWs.toutes).toHaveLength(n + 1);
    // `essais` repart de zéro : un nouvel échec attend 1 s, pas 30.
    FausseWs.toutes.at(-1)!.close();
    vi.advanceTimersByTime(1_000);
    expect(FausseWs.toutes).toHaveLength(n + 2);
  });

  it("au retour, une websocket ouverte mais muette depuis plus de 10 s est remplacée", () => {
    const c = nouveau();
    const deconnecte = vi.fn();
    c.abonner(ID, { recu: () => {}, deconnecte });
    const ws = FausseWs.toutes[0]!;
    ws.serveur({ type: "welcome" });
    ws.serveur({ type: "confirm_subscription", identifier: IDS });
    // L'ordinateur dormait : l'horloge a avancé, les minuteurs non.
    vi.setSystemTime(Date.now() + 60_000);
    document.dispatchEvent(new Event("visibilitychange"));
    expect(deconnecte).toHaveBeenCalledTimes(1);
    expect(FausseWs.toutes).toHaveLength(2);
    expect(ws.readyState).toBe(FausseWs.CLOSED);
  });
});
