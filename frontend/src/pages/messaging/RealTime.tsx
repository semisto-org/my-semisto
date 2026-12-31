import { useQueryClient } from "@tanstack/react-query";
import { useEffect, useRef, useState, useSyncExternalStore } from "react";
import { ApiError } from "../../api/client";
import { messagingKey, setInDirect, type Venue } from "../../api/messaging";
import { consumer } from "../../lib/cable";

// Le temps réel de la Messagerie, sur `MessagingChannel` (Action Cable).
// Le serveur n'envoie que des signaux sans contenu (`MessagingHub::Diffusion`) :
// « un message a bougé ici », « ta colonne a changé », « X écrit ». L'écran
// relit alors ce qu'il montre, avec ses propres droits ; rien de ce qu'il
// affiche ne vient de la websocket.
//
// Tant que l'abonnement est confirmé, le relevé toutes les 10 s s'arrête
// (`setInDirect`) ; il repart dès que la websocket tombe ou que le serveur
// refuse l'abonnement, et s'arrête de nouveau à la reconnexion.

type Signal =
  | { type: "message"; what: "cree" | "modifie" | "retire"; id: number; root_id: number | null; in_flow?: boolean }
  | { type: "colonne" }
  | { type: "map"; id: number }
  | { type: "ecrit"; location: Venue; id: number; who: { id: number; name: string } };

// v1 : l'indicateur « … écrit » reste allumé 6 s après le dernier signal.
export const WRITTEN_DURING = 6_000;

// Qui écrit, par conversation : `canal-40` → personne → échéance.
const typing = new Map<string, Map<number, { name: string; jusqua: number }>>();
const writtenListeners = new Set<() => void>();
const snapshots = new Map<string, string[]>();
let timer: ReturnType<typeof setTimeout> | undefined;

function names(key: string): string[] {
  const currentNow = Date.now();
  const active = [...(typing.get(key)?.values() ?? [])].filter((e) => e.jusqua > currentNow).map((e) => e.name);
  const before = snapshots.get(key);
  if (before && before.length === active.length && before.every((n, i) => n === active[i])) return before;
  snapshots.set(key, active);
  return active;
}

function notify() {
  clearTimeout(timer);
  const currentNow = Date.now();
  let next = Infinity;
  for (const [key, people] of typing) {
    for (const [who, e] of people) {
      if (e.jusqua <= currentNow) people.delete(who);
      else next = Math.min(next, e.jusqua);
    }
    if (people.size === 0) typing.delete(key);
  }
  for (const f of writtenListeners) f();
  if (next < Infinity) timer = setTimeout(notify, next - currentNow);
}

export function noteWriting(venue: Venue, id: number, who: { id: number; name: string }) {
  const key = `${venue}-${id}`;
  const people = typing.get(key) ?? new Map();
  people.set(who.id, { name: who.name, jusqua: Date.now() + WRITTEN_DURING });
  typing.set(key, people);
  notify();
}

// Qui écrit, toutes conversations confondues (le point de l'entrée Messagerie,
// comme le signal de la My Bar en v1). Une personne qui écrit à deux endroits
// n'est comptée qu'une fois.
const EVERYWHERE = "*";
function everywhereNames(): string[] {
  const currentNow = Date.now();
  const active = new Map<number, string>();
  for (const people of typing.values()) for (const [who, e] of people) if (e.jusqua > currentNow) active.set(who, e.name);
  const list = [...active.values()];
  const before = snapshots.get(EVERYWHERE);
  if (before && before.length === list.length && before.every((n, i) => n === list[i])) return before;
  snapshots.set(EVERYWHERE, list);
  return list;
}

export function useWriteEverywhere(): string[] {
  return useSyncExternalStore(
    (f) => {
      writtenListeners.add(f);
      return () => writtenListeners.delete(f);
    },
    everywhereNames,
    everywhereNames,
  );
}

// Les personnes qui écrivent en ce moment dans cette conversation.
export function useTyping(venue: Venue, id: number): string[] {
  const key = `${venue}-${id}`;
  return useSyncExternalStore(
    (f) => {
      writtenListeners.add(f);
      return () => writtenListeners.delete(f);
    },
    () => names(key),
    () => names(key),
  );
}

// « Julie écrit… », « Julie et Malik écrivent… », « Plusieurs personnes écrivent… ».
export function writtenSentence(people: string[]): string {
  if (people.length === 0) return "";
  if (people.length === 1) return `${people[0]} écrit…`;
  if (people.length === 2) return `${people[0]} et ${people[1]} écrivent…`;
  return "Plusieurs personnes écrivent…";
}

// L'annonce au lecteur d'écran, avec retenue : une fois par personne et par
// conversation, puis plus rien pendant 30 s même si elle continue d'écrire.
// La phrase visible, elle, reste à l'écran sans être lue à chaque frappe.
export const REPEAT_AFTER = 30_000;

export function useWrittenAnnouncement(venue: Venue, id: number): string {
  return useAnnouncementOf(useTyping(venue, id));
}

// La même retenue pour le point de l'entrée Messagerie, toutes conversations confondues.
export function useEverywhereWrittenAnnouncement(): string {
  return useAnnouncementOf(useWriteEverywhere());
}

function useAnnouncementOf(people: string[]): string {
  const dites = useRef(new Map<string, number>());
  const [announcement, setAnnouncement] = useState("");
  useEffect(() => {
    const currentNow = Date.now();
    const fresh = people.filter((n) => currentNow - (dites.current.get(n) ?? -Infinity) >= REPEAT_AFTER);
    if (fresh.length === 0) return;
    for (const n of fresh) dites.current.set(n, currentNow);
    // Vider puis remplir : la même phrase, 30 s plus tard, se redit.
    setAnnouncement("");
    const t = window.setTimeout(() => setAnnouncement(fresh.length === 1 ? `${fresh[0]} écrit un message.` : `${fresh.join(" et ")} écrivent un message.`), 50);
    return () => window.clearTimeout(t);
  }, [people]);
  return announcement;
}

// L'abonnement de la Messagerie : la colonne de ce hub, et la conversation
// ouverte s'il y en a une. `hubId` : le hub réel (pas `null`) ; `hubKey` : celui
// des clés de cache (`null` = le hub de la session).
export function useActualTime(hubId: number | null | undefined, hubKey: number | null, open: { location: Venue; id: number } | null) {
  const client = useQueryClient();
  // La conversation que le serveur dit introuvable (404 : quittée, archivée,
  // illisible) : plus d'abonnement à son flux, la colonne seule reste suivie.
  const [lost, setLost] = useState<string | null>(null);
  const openKey = open ? `${open.location}-${open.id}` : null;
  useEffect(() => {
    if (!open) return;
    const key = [...messagingKey(hubKey), "fil", open.location, open.id];
    const see = () => {
      const q = client.getQueryCache().find({ queryKey: key, exact: true });
      if (q?.state.error instanceof ApiError && q.state.error.status === 404) setLost(openKey);
    };
    see();
    return client.getQueryCache().subscribe(see);
  }, [client, hubKey, openKey]); // eslint-disable-line react-hooks/exhaustive-deps
  const followed = open && lost !== openKey ? open : null;
  const venue = followed?.location ?? null;
  const id = followed?.id ?? null;

  useEffect(() => {
    const c = consumer();
    if (!c || !hubId) return;
    const base = messagingKey(hubKey);
    const identifier: Record<string, unknown> = { channel: "MessagingChannel", hub_id: hubId };
    if (venue && id) Object.assign(identifier, { location: venue, id });

    const subscription = c.subscribe(identifier, {
      connecte: () => {
        setInDirect(true);
        // Ce qui a pu arriver pendant la coupure (ou avant l'abonnement).
        void client.invalidateQueries({ queryKey: base });
      },
      disconnected: () => setInDirect(false),
      refuse: () => setInDirect(false),
      received: (data) => {
        const s = data as Signal;
        // Onglet caché : marquer à relire sans relire. Le retour au premier
        // plan relit (TanStack Query, `refetchOnWindowFocus`), et c'est là,
        // sous les yeux, que le fil annonce les nouveaux messages.
        const mark = (key: readonly unknown[]) =>
          void client.invalidateQueries({ queryKey: key, refetchType: document.visibilityState === "hidden" ? "none" : "active" });
        if (s.type === "message" && venue && id) {
          mark([...base, "fil", venue, id]);
          if (s.root_id) mark([...base, "fils"]);
          if (s.what !== "cree") mark([...base, "gardes"]);
        } else if (s.type === "colonne") {
          mark([...base, "sommaire"]);
          mark([...base, "fils"]);
        } else if (s.type === "map") {
          mark([...base, "maps", "list"]);
          mark([...base, "maps", "discussion", s.id]);
        } else if (s.type === "ecrit") {
          noteWriting(s.location, s.id, s.who);
        }
      },
    });
    return () => {
      subscription.close();
      setInDirect(false);
    };
  }, [client, hubId, hubKey, venue, id]);
}

// Pour les tests.
export function forgetWritings() {
  typing.clear();
  snapshots.clear();
  clearTimeout(timer);
}
