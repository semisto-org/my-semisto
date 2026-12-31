// Un client Action Cable minimal (le protocole `actioncable-v1-json`), pour
// ne pas ajouter `@rails/actioncable` à l'app : une websocket vers `/cable`,
// ouverte avec la session de l'écran (le cookie), des abonnements qui se
// rejouent à chaque reconnexion, et une reconnexion qui s'espace.
//
// Les écrans ne parlent qu'à l'interface `Consumer` : un test lui
// substitue un faux (`replaceConsumer`), sans websocket.

export type Reminders = {
  received: (data: unknown) => void;
  // L'abonnement est confirmé par le serveur (à l'ouverture et après chaque reconnexion).
  connecte?: () => void;
  // La websocket est tombée : l'écran repasse au relevé périodique.
  disconnected?: () => void;
  // Le serveur refuse l'abonnement (conversation illisible, autre hub).
  refuse?: () => void;
};

export type Subscription = {
  close: () => void;
  // Send a channel action (Action Cable `message` command with `action`).
  say?: (action: string, data?: Record<string, unknown>) => void;
};

export interface Consumer {
  subscribe(identifier: Record<string, unknown>, reminders: Reminders): Subscription;
}

type Entry = { identifier: string; reminders: Reminders; confirmed: boolean };

// Action Cable envoie un « ping » toutes les 3 s : sans nouvelles pendant
// 3 pings et demi, la connexion est tenue pour morte.
const MUTED_AFTER = 10_000;
const WAITINGS = [1_000, 2_000, 5_000, 10_000, 30_000];

export class CableConsumer implements Consumer {
  private ws: WebSocket | null = null;
  private entries = new Set<Entry>();
  private attempts = 0;
  private eve: ReturnType<typeof setTimeout> | undefined;
  private followUp: ReturnType<typeof setTimeout> | undefined;
  private lastSign = 0;
  private turningOff: ReturnType<typeof setTimeout> | undefined;

  constructor(private readonly url: string = urlByDefault()) {
    // Retour au premier plan, ou réseau retrouvé : ne pas attendre la fin de
    // l'attente espacée (jusqu'à 30 s). Une websocket qui se dit ouverte mais
    // ne dit plus rien depuis 10 s (portable en veille) est fermée d'abord.
    if (typeof document !== "undefined") document.addEventListener("visibilitychange", this.wake);
    if (typeof window !== "undefined") window.addEventListener("online", this.wake);
  }

  // Pour les tests : retirer les écouteurs et fermer.
  destroy() {
    if (typeof document !== "undefined") document.removeEventListener("visibilitychange", this.wake);
    if (typeof window !== "undefined") window.removeEventListener("online", this.wake);
    this.entries.clear();
    this.close();
  }

  private wake = () => {
    if (hiddenTab() || this.entries.size === 0) return;
    const ws = this.ws;
    if (ws && ws.readyState === WebSocket.OPEN) {
      if (Date.now() - this.lastSign < MUTED_AFTER) return;
      this.ws = null;
      ws.close();
      for (const e of this.entries) {
        if (e.confirmed) e.reminders.disconnected?.();
        e.confirmed = false;
      }
    } else if (ws && ws.readyState === WebSocket.CONNECTING) {
      return;
    }
    clearTimeout(this.eve);
    clearTimeout(this.followUp);
    this.attempts = 0;
    this.open_action();
  };

  subscribe(identifier: Record<string, unknown>, reminders: Reminders): Subscription {
    const entry: Entry = { identifier: JSON.stringify(identifier), reminders: reminders, confirmed: false };
    this.entries.add(entry);
    clearTimeout(this.turningOff);
    if (this.ws?.readyState === WebSocket.OPEN) this.send_out({ command: "subscribe", identifier: entry.identifier });
    else this.open_action();
    return {
      close: () => {
        this.entries.delete(entry);
        if (this.ws?.readyState === WebSocket.OPEN) this.send_out({ command: "unsubscribe", identifier: entry.identifier });
        this.extinguishIfPerson();
      },
      say: (action, data = {}) => {
        if (this.ws?.readyState !== WebSocket.OPEN) return;
        this.send_out({
          command: "message",
          identifier: entry.identifier,
          data: JSON.stringify({ action, ...data }),
        });
      },
    };
  }

  // Changer de conversation ferme un abonnement puis en ouvre un autre : la
  // websocket attend un instant avant de se fermer, pour servir au suivant.
  private extinguishIfPerson() {
    if (this.entries.size > 0) return;
    clearTimeout(this.turningOff);
    this.turningOff = setTimeout(() => {
      if (this.entries.size === 0) this.close();
    }, 1_000);
  }

  private open_action() {
    if (this.ws && this.ws.readyState <= WebSocket.OPEN) return;
    clearTimeout(this.followUp);
    let ws: WebSocket;
    try {
      ws = new WebSocket(this.url, ["actioncable-v1-json", "actioncable-unsupported"]);
    } catch {
      return this.scheduleFollowUp();
    }
    this.ws = ws;
    ws.onmessage = (e) => this.receive(e.data);
    ws.onclose = () => {
      if (this.ws !== ws) return;
      this.ws = null;
      this.lost();
    };
    ws.onerror = () => ws.close();
  }

  private receive(raw: unknown) {
    this.lastSign = Date.now();
    this.monitor();
    let m: { type?: string; identifier?: string; message?: unknown; reconnect?: boolean };
    try {
      m = JSON.parse(String(raw));
    } catch {
      return;
    }
    if (m.type === "welcome") {
      this.attempts = 0;
      for (const e of this.entries) this.send_out({ command: "subscribe", identifier: e.identifier });
      return;
    }
    if (m.type === "ping") return;
    if (m.type === "disconnect") {
      this.ws?.close();
      return;
    }
    const targets = [...this.entries].filter((e) => e.identifier === m.identifier);
    for (const e of targets) {
      if (m.type === "confirm_subscription") {
        e.confirmed = true;
        e.reminders.connecte?.();
      } else if (m.type === "reject_subscription") {
        this.entries.delete(e);
        e.reminders.refuse?.();
        this.extinguishIfPerson();
      } else if (m.message !== undefined) e.reminders.received(m.message);
    }
  }

  private lost() {
    clearTimeout(this.eve);
    for (const e of this.entries) {
      if (e.confirmed) e.reminders.disconnected?.();
      e.confirmed = false;
    }
    if (this.entries.size > 0) this.scheduleFollowUp();
  }

  private scheduleFollowUp() {
    clearTimeout(this.followUp);
    // Onglet caché : pas de tentatives dans le vide ; `reveiller` reprend au retour.
    if (hiddenTab()) return;
    const waiting = WAITINGS[Math.min(this.attempts, WAITINGS.length - 1)]!;
    this.attempts += 1;
    clearTimeout(this.followUp);
    this.followUp = setTimeout(() => this.open_action(), waiting);
  }

  private monitor() {
    clearTimeout(this.eve);
    this.eve = setTimeout(() => {
      if (Date.now() - this.lastSign >= MUTED_AFTER) this.ws?.close();
    }, MUTED_AFTER);
  }

  private send_out(command: Record<string, unknown>) {
    this.ws?.send(JSON.stringify(command));
  }

  private close() {
    clearTimeout(this.turningOff);
    clearTimeout(this.eve);
    clearTimeout(this.followUp);
    const ws = this.ws;
    this.ws = null;
    ws?.close();
  }
}

const hiddenTab = () => typeof document !== "undefined" && document.visibilityState === "hidden";

function urlByDefault() {
  if (typeof window === "undefined") return "/cable";
  const { protocol, host } = window.location;
  return `${protocol === "https:" ? "wss:" : "ws:"}//${host}/cable`;
}

let current: Consumer | null = null;

export function consumer(): Consumer | null {
  if (current) return current;
  if (typeof WebSocket === "undefined") return null;
  current = new CableConsumer();
  return current;
}

// Pour les tests : un faux consommateur, ou `null` pour revenir au vrai.
export function replaceConsumer(c: Consumer | null) {
  current = c;
}
