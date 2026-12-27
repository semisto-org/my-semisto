import type { MapMessage } from "../../../api/mapRooms";
import type { SpokenPlace } from "./MapOutline";

// What the screen shows of a map's discussion, from what was read of it.

const bySent = (a: MapMessage, b: MapMessage) => a.created_at.localeCompare(b.created_at) || a.id - b.id;
const isRoot = (m: MapMessage) => m.parent_id === null;

/**
 * The latest page joined to what is already on screen: the older pages stay, what
 * was removed over there leaves. `older`: the discussion goes further back than the page.
 */
export function joinPages(known: MapMessage[], fresh: MapMessage[], older: boolean): MapMessage[] {
  const roots = fresh.filter(isRoot).map((m) => m.id);
  const first = roots.length > 0 ? Math.min(...roots) : 0;
  // More came in than a page holds since the last reading: what was there no
  // longer touches it, and the history is read again from the page.
  if (older && !known.some((m) => roots.includes(m.id))) return [...fresh].sort(bySent);
  const kept = known.filter((m) => (m.parent_id ?? m.id) < first);
  return [...kept, ...fresh].sort(bySent);
}

/** One message, just written or changed, put where it belongs. */
export const withMessage = (known: MapMessage[], message: MapMessage) => [...known.filter((m) => m.id !== message.id), message].sort(bySent);

/** A message just deleted: gone, or its place kept above its answers. */
export const withoutMessage = (known: MapMessage[], id: number) =>
  known.some((m) => m.parent_id === id)
    ? known.map((m) => (m.id === id ? { ...m, deleted: true, body: "", voice: null, photo: null, document: null, location: null, elements: [], can_edit: false, can_delete: false } : m))
    : known.filter((m) => m.id !== id);

/** The messages outside the threads, and the answers of each one. */
export function threads(messages: MapMessage[]) {
  const answers = new Map<number, MapMessage[]>();
  for (const m of messages) if (m.parent_id !== null) answers.set(m.parent_id, [...(answers.get(m.parent_id) ?? []), m]);
  return { roots: messages.filter(isRoot), answers };
}

const MAX_PLACES = 9;

/** The last spots pinned in the discussion, numbered in the order they were said. */
export const spokenPlaces = (messages: MapMessage[]): SpokenPlace[] =>
  messages
    .filter((m) => m.location && !m.deleted)
    .slice(-MAX_PLACES)
    .map((m, i) => ({
      messageId: m.id,
      location: m.location!,
      number: i + 1,
      label: m.elements.length === 1 ? m.elements[0]!.name : m.body || `Endroit montré par ${m.author.name ?? "quelqu'un"}`,
    }));
