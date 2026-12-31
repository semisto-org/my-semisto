import { useEffect, useRef, useState, type PointerEvent as ReactPointerEvent } from "react";
import type { Event } from "../../api/agenda";
import { useMoveEvent } from "../../api/events";
import { gapInDays, dayOf } from "../../lib/dates";
import { useAnnouncer } from "../../lib/announce";
import { shiftDays, scheduleMove, minutesDuration, targetDays, moveSentence, aim, type Box, type Transaction } from "./move";
import { header, minutesOf } from "./placement";

// Pointer drag on the week grid (mouse and touch). A short press stays a click. Escape, a
// cancelled pointer, or a release outside a day drops nothing. The write is optimistic.

const THRESHOLD_PX = 8;
export const DRAG_TITLE = "Glisser pour déplacer vers un autre jour ou une autre heure";

type Session = {
  event: Event;
  pointerId: number;
  x0: number;
  y0: number;
  active: boolean;
  minOffset: number;
  enteredDay: string;
};

type State = {
  sourceId: number | null;
  preview: Transaction | null;
  invalid: boolean;
  targets: string[];
};

const REST: State = { sourceId: null, preview: null, invalid: false, targets: [] };

export function useDragWeek(days: string[], hStart: number, endHour: number) {
  const move = useMoveEvent();
  const [announcement, announce] = useAnnouncer();
  const [state, setState] = useState<State>(REST);
  const session = useRef<Session | null>(null);
  const remove = useRef<(() => void) | null>(null);
  const blockClick = useRef(false);
  const nodes = useRef(new Map<string, HTMLElement>());
  const registrants = useRef(new Map<string, (el: HTMLDivElement | null) => void>());
  const grid = useRef({ days: days, hStart, hEnd: endHour });
  const inFlight = useRef(false);
  grid.current = { days: days, hStart, hEnd: endHour };
  inFlight.current = move.isPending;

  useEffect(
    () => () => {
      remove.current?.();
      document.documentElement.classList.remove("grille-glisse", "grille-glisse-hors");
    },
    [],
  );

  useEffect(() => {
    const root = document.documentElement;
    const active = state.sourceId != null;
    root.classList.toggle("grille-glisse", active && !state.invalid);
    root.classList.toggle("grille-glisse-hors", active && state.invalid);
    return () => root.classList.remove("grille-glisse", "grille-glisse-hors");
  }, [state.sourceId, state.invalid]);

  const registering = (zone: "heures" | "entete", day: string) => {
    const key = `${zone}|${day}`;
    let fn = registrants.current.get(key);
    if (!fn) {
      fn = (el) => {
        if (el) nodes.current.set(key, el);
        else nodes.current.delete(key);
      };
      registrants.current.set(key, fn);
    }
    return fn;
  };

  const boxes = (): Box[] => {
    const list: Box[] = [];
    for (const [key, el] of nodes.current) {
      const [zone, day] = key.split("|") as ["heures" | "entete", string];
      if (!day) continue;
      const r = el.getBoundingClientRect();
      if (r.width <= 0 || r.height <= 0) continue;
      list.push({ zone, day: day, left: r.left, right: r.right, top: r.top, bottom: r.bottom });
    }
    return list;
  };

  const set = (s: Session, x: number, y: number): { transaction: Transaction | null; invalid: boolean } => {
    const { hStart: start, hEnd: end } = grid.current;
    const aimed = aim(x, y, boxes(), start, end);
    if (!aimed.day) return { transaction: null, invalid: true };
    if (header(s.event)) {
      const delta = gapInDays(aimed.day, s.enteredDay);
      return { transaction: shiftDays(s.event, delta), invalid: false };
    }
    if (aimed.zone === "heures" && aimed.minutes != null) {
      return { transaction: scheduleMove(s.event, aimed.day, aimed.minutes - s.minOffset, true), invalid: false };
    }
    if (aimed.zone === "bande") {
      return { transaction: scheduleMove(s.event, aimed.day, minutesOf(s.event.starts_at), false), invalid: false };
    }
    return { transaction: null, invalid: true };
  };

  // The click is dispatched synchronously after pointerup, before a timeout. Escape happens
  // while the pointer is still down, so the flag has to survive until that later pointerup.
  const blockClickWhoFollows = () => {
    blockClick.current = true;
    window.setTimeout(() => {
      blockClick.current = false;
    }, 0);
  };
  const blockUntilToNextRelease = () => {
    blockClick.current = true;
    const end = () => {
      window.removeEventListener("pointerup", end, true);
      window.removeEventListener("pointercancel", end, true);
      blockClickWhoFollows();
    };
    window.addEventListener("pointerup", end, true);
    window.addEventListener("pointercancel", end, true);
  };

  const finish = (issue: "depose" | "annule" | "silence") => {
    const s = session.current;
    session.current = null;
    remove.current?.();
    remove.current = null;
    setState(REST);
    if (!s?.active) return;
    if (issue === "annule") {
      blockUntilToNextRelease();
      announce("Déplacement annulé.");
      return;
    }
    blockClickWhoFollows();
  };

  const begin = (ev: ReactPointerEvent<HTMLElement>, e: Event) => {
    if (e.can_write !== true || inFlight.current || ev.button !== 0 || session.current) return;
    const { hStart: start, hEnd: end } = grid.current;
    const aimed = aim(ev.clientX, ev.clientY, boxes(), start, end);
    const raw = aimed.minutes != null ? aimed.minutes - minutesOf(e.starts_at) : 0;
    const s: Session = {
      event: e,
      pointerId: ev.pointerId,
      x0: ev.clientX,
      y0: ev.clientY,
      active: false,
      minOffset: Math.min(minutesDuration(e), Math.max(0, raw)),
      enteredDay: aimed.day ?? dayOf(e.starts_at),
    };
    session.current = s;

    const shift = (pe: PointerEvent) => {
      const current = session.current;
      if (!current || pe.pointerId !== current.pointerId) return;
      if (!current.active) {
        if (Math.hypot(pe.clientX - current.x0, pe.clientY - current.y0) < THRESHOLD_PX) return;
        current.active = true;
      }
      const { transaction: transaction, invalid } = set(current, pe.clientX, pe.clientY);
      const week = grid.current.days;
      setState({
        sourceId: current.event.id,
        preview: invalid ? null : transaction,
        invalid,
        targets: transaction && !invalid ? targetDays(transaction, week, header(current.event)) : [],
      });
    };

    const release = (pe: PointerEvent) => {
      const current = session.current;
      if (!current || pe.pointerId !== current.pointerId) return;
      // pointercancel is the last event for that pointer: no click, no later pointerup.
      if (pe.type === "pointercancel") {
        const active = current.active;
        finish(active ? "depose" : "silence");
        if (active) announce("Déplacement annulé.");
        return;
      }
      if (!current.active) {
        finish("silence");
        return;
      }
      const { transaction: transaction, invalid } = set(current, pe.clientX, pe.clientY);
      const title = current.event.title;
      finish("depose");
      if (invalid || !transaction) {
        announce("Déplacement annulé.");
        return;
      }
      if (transaction.unchanged) return;
      announce(moveSentence(title, transaction));
      move.mutate(transaction, {
        onError: () => announce(`Le déplacement de « ${title} » n'a pas abouti. Il est resté à sa place.`),
      });
    };

    const keyboard = (ke: KeyboardEvent) => {
      const current = session.current;
      if (ke.key !== "Escape" || !current) return;
      ke.preventDefault();
      finish(current.active ? "annule" : "silence");
    };

    window.addEventListener("pointermove", shift);
    window.addEventListener("pointerup", release);
    window.addEventListener("pointercancel", release);
    window.addEventListener("keydown", keyboard);
    remove.current = () => {
      window.removeEventListener("pointermove", shift);
      window.removeEventListener("pointerup", release);
      window.removeEventListener("pointercancel", release);
      window.removeEventListener("keydown", keyboard);
    };
  };

  const forbidClick = (ev: { preventDefault(): void }) => {
    if (!blockClick.current) return false;
    blockClick.current = false;
    ev.preventDefault();
    return true;
  };

  return { register: registering, start: begin, forbidClick, announcement: announcement, ...state };
}
