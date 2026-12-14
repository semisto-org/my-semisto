import * as Y from "yjs";
import { Awareness, applyAwarenessUpdate, encodeAwarenessUpdate, removeAwarenessStates } from "y-protocols/awareness";
import { consommateur, type Abonnement } from "../lib/cable";

// Yjs provider over the app's Action Cable client (CollabDocChannel).
// Port of app/javascript/collab/cable_provider.js — same guarantees:
 // offline queue, contiguous seq for snapshots, delegated HTML seed.

const CHUNK = 0x8000;
const b64 = (u8: Uint8Array) => {
  let s = "";
  for (let i = 0; i < u8.length; i += CHUNK) {
    s += String.fromCharCode.apply(null, Array.from(u8.subarray(i, i + CHUNK)));
  }
  return btoa(s);
};
const unb64 = (s: string) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));

const SNAPSHOT_EVERY = 30;
const AWARENESS_BEAT = 15_000;

type InitMessage = {
  type: "init";
  readonly?: boolean;
  state?: string | null;
  updates?: [number, string, string | null][];
  seq?: number;
  seed?: boolean;
  html?: string | null;
};
type UpdateMessage = { type: "update"; seq: number; payload: string; client?: string | null };
type AwarenessMessage = { type: "awareness"; payload: string; client?: string | null };
type Message = InitMessage | UpdateMessage | AwarenessMessage | { type: string };

export type CollabStatus = "connecting" | "online" | "offline" | "readonly" | "rejected";

export class CableProvider {
  readonly doc: Y.Doc;
  readonly awareness: Awareness;
  readonly client: string;
  applied = 0;
  snapshotAt = 0;
  pending = new Set<number>();
  queue: Uint8Array[] = [];
  ready = false;
  readonly = false;
  everSynced = false;
  onSeed: ((html: string) => void) | null = null;
  onStatus: ((state: CollabStatus) => void) | null = null;

  private subscription: Abonnement | null = null;
  private beat: ReturnType<typeof setInterval> | undefined;
  private snapshotTimer: ReturnType<typeof setTimeout> | undefined;
  private onDocUpdate: (update: Uint8Array, origin: unknown) => void;
  private onAwarenessUpdate: (changes: { added: number[]; updated: number[]; removed: number[] }, origin: unknown) => void;

  constructor(doc: Y.Doc, { subjectType, subjectId }: { subjectType: string; subjectId: number }) {
    this.doc = doc;
    this.awareness = new Awareness(doc);
    this.client = crypto.randomUUID?.() || Math.random().toString(36).slice(2);

    const cable = consommateur();
    this.subscription = cable
      ? cable.abonner(
          { channel: "CollabDocChannel", subject_type: subjectType, subject_id: subjectId },
          {
            recu: (message) => this.received(message as Message),
            refuse: () => this.status("rejected"),
            connecte: () => {
              if (!this.ready) this.status("connecting");
            },
            deconnecte: () => {
              this.ready = false;
              this.status("offline");
            },
          },
        )
      : null;
    if (!cable) this.status("offline");

    this.onDocUpdate = (update, origin) => {
      if (origin === this) return;
      this.send(update);
    };
    this.doc.on("update", this.onDocUpdate);

    this.onAwarenessUpdate = ({ added, updated, removed }, origin) => {
      if (origin === "remote") return;
      const changed = added.concat(updated, removed);
      this.sendAwareness(encodeAwarenessUpdate(this.awareness, changed));
    };
    this.awareness.on("update", this.onAwarenessUpdate);
    this.beat = setInterval(() => {
      if (this.ready) this.sendAwareness(encodeAwarenessUpdate(this.awareness, [ this.doc.clientID ]));
    }, AWARENESS_BEAT);
  }

  destroy() {
    clearInterval(this.beat);
    clearTimeout(this.snapshotTimer);
    removeAwarenessStates(this.awareness, [ this.doc.clientID ], "local");
    this.doc.off("update", this.onDocUpdate);
    this.awareness.off("update", this.onAwarenessUpdate);
    this.subscription?.fermer();
  }

  private status(state: CollabStatus) {
    this.onStatus?.(state);
  }

  private received(message: Message) {
    switch (message.type) {
      case "init": {
        const init = message as InitMessage;
        this.readonly = Boolean(init.readonly);
        this.doc.transact(() => {
          if (init.state) Y.applyUpdate(this.doc, unb64(init.state), this);
          for (const [ , payload ] of init.updates || []) Y.applyUpdate(this.doc, unb64(payload), this);
        }, this);
        this.applied = Number(init.seq || 0);
        this.snapshotAt = this.applied;
        this.pending.clear();
        this.ready = true;
        if (init.seed && init.html) this.onSeed?.(init.html);
        const queued = this.queue.splice(0);
        for (const update of queued) this.send(update);
        if (this.everSynced && queued.length === 0) this.send(Y.encodeStateAsUpdate(this.doc));
        this.everSynced = true;
        this.sendAwareness(encodeAwarenessUpdate(this.awareness, [ this.doc.clientID ]));
        this.status(this.readonly ? "readonly" : "online");
        break;
      }
      case "update": {
        const upd = message as UpdateMessage;
        if (upd.client !== this.client) Y.applyUpdate(this.doc, unb64(upd.payload), this);
        this.track(Number(upd.seq));
        break;
      }
      case "awareness": {
        const aw = message as AwarenessMessage;
        if (aw.client !== this.client) applyAwarenessUpdate(this.awareness, unb64(aw.payload), "remote");
        break;
      }
    }
  }

  private track(seq: number) {
    if (seq === this.applied + 1) {
      this.applied = seq;
      while (this.pending.delete(this.applied + 1)) this.applied += 1;
    } else if (seq > this.applied) {
      this.pending.add(seq);
    }
    if (!this.readonly && this.applied - this.snapshotAt >= SNAPSHOT_EVERY) this.scheduleSnapshot();
  }

  private scheduleSnapshot() {
    clearTimeout(this.snapshotTimer);
    this.snapshotTimer = setTimeout(() => this.snapshot(), 2000);
  }

  private snapshot() {
    if (!this.ready || this.readonly) return;
    const seq = this.applied;
    this.subscription?.dire?.("snapshot", { state: b64(Y.encodeStateAsUpdate(this.doc)), seq });
    this.snapshotAt = seq;
  }

  private send(update: Uint8Array) {
    if (this.readonly) return;
    if (!this.ready) {
      this.queue.push(update);
      return;
    }
    this.subscription?.dire?.("update", { payload: b64(update), client: this.client });
  }

  private sendAwareness(encoded: Uint8Array) {
    if (!this.ready) return;
    this.subscription?.dire?.("awareness", { payload: b64(encoded), client: this.client });
  }
}
