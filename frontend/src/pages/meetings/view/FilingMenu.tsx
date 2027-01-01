import { useEffect, useLayoutEffect, useRef, useState, type CSSProperties, type FormEvent } from "react";
import { createPortal } from "react-dom";
import { useCreateCollectiveList, useFileTask, type MeetingAction, type MeetingPage } from "../../../api/meetings";
import { listDate } from "../../../lib/dates";
import { focus } from "../../academy/AcademyLayout";
import { refusal, type Feedback } from "../Common";
import type { Destination } from "../taskLists";

const COLLECTIVE = "Tâches";
const ACTIVITIES = "Activités Academy";
const withoutAccents = (t: string) => t.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();

export function FileIcon({ size = 15 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M9 6h11M9 12h11M9 18h11M4 6h.01M4 12h.01M4 18h.01" />
    </svg>
  );
}

// The searchable « Ranger » popover of a task row (drawer and closing screen).
// Only the Academy activities (one list each, Michael 2027-01-01) and the lists of
// the collective's « Tâches » (Michael, 2026-12-18: never a project), and « + Nouvelle liste… » creates one there and files the task at
// once. It moves the task
// born with the action, or, when none was born (a project without to-dos),
// creates it there. Escape or a click outside closes it.
export function FileMenu({ m, a, feedback, onEnd }: { m: MeetingPage; a: MeetingAction; feedback: Feedback; onEnd: () => void }) {
  const file = useFileTask(m.id);
  const create = useCreateCollectiveList();
  const [searched, setSearched] = useState("");
  const [fresh, setNew] = useState<string | null>(null);
  const box = useRef<HTMLDivElement>(null);
  const q = withoutAccents(searched.trim());
  const collective = (m.task_targets?.collective_lists ?? []).filter((l) => withoutAccents(l.title).includes(q));
  const activities = (m.task_targets?.activities ?? []).filter((x) => withoutAccents(x.name).includes(q));
  const todosetId = m.task_targets?.collective_todoset_id ?? null;
  const inProgress = file.isPending || create.isPending;

  // The popover floats above the page (the drawer and the closing screen
  // scroll and would cut it): under its row, or above it when the window has
  // no room below, right-aligned on the row, its list as tall as the room.
  const anchor = useRef<HTMLSpanElement>(null);
  const [place, setPlace] = useState<{ style: CSSProperties; list: number } | null>(null);
  // Inside a modal <dialog> (the closing screen), the popover stays in its top layer.
  const [host, setHost] = useState<HTMLElement | null>(null);
  useLayoutEffect(() => {
    setHost(anchor.current?.closest("dialog") ?? document.body);
  }, []);
  useLayoutEffect(() => {
    const set = () => {
      const rectRow = anchor.current?.parentElement?.getBoundingClientRect();
      if (!rectRow) return;
      const margin = 8;
      const below = window.innerHeight - rectRow.bottom - margin;
      const above = rectRow.top - margin;
      const atBottom = below >= 360 || below >= above;
      const right = Math.max(margin, window.innerWidth - rectRow.right + 8);
      const style: CSSProperties = atBottom ? { top: rectRow.bottom + 4, right } : { bottom: window.innerHeight - rectRow.top + 4, right };
      setPlace({ style, list: Math.max(120, Math.min(256, (atBottom ? below : above) - 140)) });
    };
    set();
    window.addEventListener("resize", set);
    window.addEventListener("scroll", set, true);
    return () => {
      window.removeEventListener("resize", set);
      window.removeEventListener("scroll", set, true);
    };
  }, []);

  useEffect(() => {
    const outside = (e: PointerEvent) => {
      if (box.current && !box.current.contains(e.target as Node)) onEnd();
    };
    document.addEventListener("pointerdown", outside);
    return () => document.removeEventListener("pointerdown", outside);
  }, [onEnd]);

  const choose = (place: Destination, label: string) =>
    file.mutate(
      a.todo
        ? { kind: "move", actionId: a.id, ...place }
        : { kind: "promote", actionId: a.id, ...place, assignee_id: a.assignee_ids[0] ?? null, due_on: null },
      {
        onSuccess: () => {
          onEnd();
          feedback.announce(`« ${a.body} » est rangée dans ${label}.`);
        },
        onError: (e) => feedback.announce(refusal(e)),
      },
    );

  const createAndFile = (e: FormEvent) => {
    e.preventDefault();
    const title = (fresh ?? "").trim();
    if (!title || todosetId === null || inProgress) return;
    create.mutate(
      { todosetId, title: title },
      { onSuccess: (id) => choose({ todolist_recording_id: id }, `${COLLECTIVE} · ${title}`), onError: (err) => feedback.announce(refusal(err)) },
    );
  };

  const row = `flex w-full items-center rounded-lg px-2.5 text-left hover:bg-survol-liste disabled:opacity-60 ${focus}`;
  const nothing = collective.length === 0 && activities.length === 0;
  const heading = "m-0 px-2.5 pt-2 pb-1 text-xs font-bold text-texte-discret";

  const menu = (
    <div ref={box} role="dialog" aria-label={`Ranger « ${a.body} »`} style={place?.style} className={`fixed z-[70] w-80 max-w-[calc(100vw-1rem)] rounded-2xl border border-encre/10 bg-white p-2.5 text-left shadow-modal ${place ? "" : "invisible"}`} data-testid="focus-file-menu">
      <p className="m-0 px-1 pt-0.5 pb-2 text-xs font-black uppercase tracking-[0.08em] text-texte-discret">Ranger dans une liste</p>
      <input
        autoFocus
        value={searched}
        onChange={(e) => setSearched(e.target.value)}
        onKeyDown={(e) => e.key === "Escape" && (e.stopPropagation(), onEnd())}
        aria-label="Chercher une liste"
        className={`mb-1.5 h-[38px] w-full rounded-[10px] border-[1.5px] border-encre/16 px-3 text-sm ${focus}`}
      />
      <div className="overflow-y-auto" style={{ maxHeight: place?.list ?? 256 }}>
        {activities.length > 0 && (
          <>
            <p className={heading}>{ACTIVITIES}</p>
            <ul className="m-0 list-none p-0" aria-label={ACTIVITIES} data-testid="file-activities">
              {activities.map((x) => (
                <li key={x.id}>
                  <button type="button" disabled={inProgress} onClick={() => choose({ project_id: x.id }, `la liste de ${x.name}`)} className={`${row} min-h-9 gap-2 py-1.5`}>
                    <span className="min-w-0 flex-1 truncate text-sm font-bold text-encre">{x.name}</span>
                    {x.from && <span className="shrink-0 text-xs text-texte-discret">{listDate(x.from)}</span>}
                  </button>
                </li>
              ))}
            </ul>
          </>
        )}
        {collective.length > 0 && activities.length > 0 && <p className={heading}>Listes de Tâches</p>}
        {collective.length > 0 && (
          <ul className="m-0 list-none p-0" aria-label={COLLECTIVE} data-testid="file-collective">
            {collective.map((l) => (
              <li key={l.id}>
                <button type="button" disabled={inProgress} onClick={() => choose({ todolist_recording_id: l.id }, `${COLLECTIVE} · ${l.title}`)} className={`${row} h-9`}>
                  <span className="min-w-0 truncate text-sm font-bold text-encre">{l.title}</span>
                </button>
              </li>
            ))}
          </ul>
        )}
        {nothing && <p className="m-0 px-2.5 py-2 text-sm text-texte-discret">Aucune liste ne correspond.</p>}
      </div>
      {todosetId !== null &&
        (fresh === null ? (
          <button
            type="button"
            onClick={() => setNew(searched.trim())}
            className={`mt-1 flex h-9 w-full items-center rounded-none border-0 border-t border-encre/8 bg-transparent px-2.5 text-left text-sm font-bold text-prune hover:bg-survol-liste ${focus}`}
          >
            + Nouvelle liste…
          </button>
        ) : (
          <form onSubmit={createAndFile} className="mt-1 flex gap-1.5 border-t border-encre/8 pt-2" aria-label="Nouvelle liste">
            <input
              autoFocus
              value={fresh}
              onChange={(e) => setNew(e.target.value)}
              onKeyDown={(e) => e.key === "Escape" && (e.stopPropagation(), setNew(null))}
              aria-label="Nom de la nouvelle liste"
              className={`h-9 min-w-0 flex-1 rounded-[10px] border-[1.5px] border-encre/16 px-2.5 text-sm ${focus}`}
            />
            <button type="submit" disabled={!fresh.trim() || inProgress} className={`h-9 shrink-0 rounded-full bg-vert-action px-3.5 text-sm font-bold text-white disabled:opacity-50 ${focus}`}>
              Créer et ranger
            </button>
          </form>
        ))}
    </div>
  );

  return (
    <>
      <span ref={anchor} hidden />
      {host && createPortal(menu, host)}
    </>
  );
}
