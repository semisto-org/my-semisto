// Un client Action Cable minimal (le protocole `actioncable-v1-json`), pour
// ne pas ajouter `@rails/actioncable` à l'app : une websocket vers `/cable`,
// ouverte avec la session de l'écran (le cookie), des abonnements qui se
// rejouent à chaque reconnexion, et une reconnexion qui s'espace.
//
// Les écrans ne parlent qu'à l'interface `Consommateur` : un test lui
// substitue un faux (`remplacerConsommateur`), sans websocket.

export type Rappels = {
  recu: (donnees: unknown) => void;
  // L'abonnement est confirmé par le serveur (à l'ouverture et après chaque reconnexion).
  connecte?: () => void;
  // La websocket est tombée : l'écran repasse au relevé périodique.
  deconnecte?: () => void;
  // Le serveur refuse l'abonnement (conversation illisible, autre hub).
  refuse?: () => void;
};

export type Abonnement = {
  fermer: () => void;
  // Send a channel action (Action Cable `message` command with `action`).
  dire?: (action: string, data?: Record<string, unknown>) => void;
};

export interface Consommateur {
  abonner(identifiant: Record<string, unknown>, rappels: Rappels): Abonnement;
}

type Entree = { identifiant: string; rappels: Rappels; confirme: boolean };

// Action Cable envoie un « ping » toutes les 3 s : sans nouvelles pendant
// 3 pings et demi, la connexion est tenue pour morte.
const MUETTE_APRES = 10_000;
const ATTENTES = [1_000, 2_000, 5_000, 10_000, 30_000];

export class ConsommateurCable implements Consommateur {
  private ws: WebSocket | null = null;
  private entrees = new Set<Entree>();
  private essais = 0;
  private veille: ReturnType<typeof setTimeout> | undefined;
  private relance: ReturnType<typeof setTimeout> | undefined;
  private dernierSigne = 0;
  private extinction: ReturnType<typeof setTimeout> | undefined;

  constructor(private readonly url: string = urlParDefaut()) {
    // Retour au premier plan, ou réseau retrouvé : ne pas attendre la fin de
    // l'attente espacée (jusqu'à 30 s). Une websocket qui se dit ouverte mais
    // ne dit plus rien depuis 10 s (portable en veille) est fermée d'abord.
    if (typeof document !== "undefined") document.addEventListener("visibilitychange", this.reveiller);
    if (typeof window !== "undefined") window.addEventListener("online", this.reveiller);
  }

  // Pour les tests : retirer les écouteurs et fermer.
  detruire() {
    if (typeof document !== "undefined") document.removeEventListener("visibilitychange", this.reveiller);
    if (typeof window !== "undefined") window.removeEventListener("online", this.reveiller);
    this.entrees.clear();
    this.fermer();
  }

  private reveiller = () => {
    if (ongletCache() || this.entrees.size === 0) return;
    const ws = this.ws;
    if (ws && ws.readyState === WebSocket.OPEN) {
      if (Date.now() - this.dernierSigne < MUETTE_APRES) return;
      this.ws = null;
      ws.close();
      for (const e of this.entrees) {
        if (e.confirme) e.rappels.deconnecte?.();
        e.confirme = false;
      }
    } else if (ws && ws.readyState === WebSocket.CONNECTING) {
      return;
    }
    clearTimeout(this.veille);
    clearTimeout(this.relance);
    this.essais = 0;
    this.ouvrir();
  };

  abonner(identifiant: Record<string, unknown>, rappels: Rappels): Abonnement {
    const entree: Entree = { identifiant: JSON.stringify(identifiant), rappels, confirme: false };
    this.entrees.add(entree);
    clearTimeout(this.extinction);
    if (this.ws?.readyState === WebSocket.OPEN) this.envoyer({ command: "subscribe", identifier: entree.identifiant });
    else this.ouvrir();
    return {
      fermer: () => {
        this.entrees.delete(entree);
        if (this.ws?.readyState === WebSocket.OPEN) this.envoyer({ command: "unsubscribe", identifier: entree.identifiant });
        this.eteindreSiPersonne();
      },
      dire: (action, data = {}) => {
        if (this.ws?.readyState !== WebSocket.OPEN) return;
        this.envoyer({
          command: "message",
          identifier: entree.identifiant,
          data: JSON.stringify({ action, ...data }),
        });
      },
    };
  }

  // Changer de conversation ferme un abonnement puis en ouvre un autre : la
  // websocket attend un instant avant de se fermer, pour servir au suivant.
  private eteindreSiPersonne() {
    if (this.entrees.size > 0) return;
    clearTimeout(this.extinction);
    this.extinction = setTimeout(() => {
      if (this.entrees.size === 0) this.fermer();
    }, 1_000);
  }

  private ouvrir() {
    if (this.ws && this.ws.readyState <= WebSocket.OPEN) return;
    clearTimeout(this.relance);
    let ws: WebSocket;
    try {
      ws = new WebSocket(this.url, ["actioncable-v1-json", "actioncable-unsupported"]);
    } catch {
      return this.programmerRelance();
    }
    this.ws = ws;
    ws.onmessage = (e) => this.recevoir(e.data);
    ws.onclose = () => {
      if (this.ws !== ws) return;
      this.ws = null;
      this.perdue();
    };
    ws.onerror = () => ws.close();
  }

  private recevoir(brut: unknown) {
    this.dernierSigne = Date.now();
    this.surveiller();
    let m: { type?: string; identifier?: string; message?: unknown; reconnect?: boolean };
    try {
      m = JSON.parse(String(brut));
    } catch {
      return;
    }
    if (m.type === "welcome") {
      this.essais = 0;
      for (const e of this.entrees) this.envoyer({ command: "subscribe", identifier: e.identifiant });
      return;
    }
    if (m.type === "ping") return;
    if (m.type === "disconnect") {
      this.ws?.close();
      return;
    }
    const cibles = [...this.entrees].filter((e) => e.identifiant === m.identifier);
    for (const e of cibles) {
      if (m.type === "confirm_subscription") {
        e.confirme = true;
        e.rappels.connecte?.();
      } else if (m.type === "reject_subscription") {
        this.entrees.delete(e);
        e.rappels.refuse?.();
        this.eteindreSiPersonne();
      } else if (m.message !== undefined) e.rappels.recu(m.message);
    }
  }

  private perdue() {
    clearTimeout(this.veille);
    for (const e of this.entrees) {
      if (e.confirme) e.rappels.deconnecte?.();
      e.confirme = false;
    }
    if (this.entrees.size > 0) this.programmerRelance();
  }

  private programmerRelance() {
    clearTimeout(this.relance);
    // Onglet caché : pas de tentatives dans le vide ; `reveiller` reprend au retour.
    if (ongletCache()) return;
    const attente = ATTENTES[Math.min(this.essais, ATTENTES.length - 1)]!;
    this.essais += 1;
    clearTimeout(this.relance);
    this.relance = setTimeout(() => this.ouvrir(), attente);
  }

  private surveiller() {
    clearTimeout(this.veille);
    this.veille = setTimeout(() => {
      if (Date.now() - this.dernierSigne >= MUETTE_APRES) this.ws?.close();
    }, MUETTE_APRES);
  }

  private envoyer(commande: Record<string, unknown>) {
    this.ws?.send(JSON.stringify(commande));
  }

  private fermer() {
    clearTimeout(this.extinction);
    clearTimeout(this.veille);
    clearTimeout(this.relance);
    const ws = this.ws;
    this.ws = null;
    ws?.close();
  }
}

const ongletCache = () => typeof document !== "undefined" && document.visibilityState === "hidden";

function urlParDefaut() {
  if (typeof window === "undefined") return "/cable";
  const { protocol, host } = window.location;
  return `${protocol === "https:" ? "wss:" : "ws:"}//${host}/cable`;
}

let courant: Consommateur | null = null;

export function consommateur(): Consommateur | null {
  if (courant) return courant;
  if (typeof WebSocket === "undefined") return null;
  courant = new ConsommateurCable();
  return courant;
}

// Pour les tests : un faux consommateur, ou `null` pour revenir au vrai.
export function remplacerConsommateur(c: Consommateur | null) {
  courant = c;
}
