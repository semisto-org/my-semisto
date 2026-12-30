import { useEffect, useId, useRef, useState, type CSSProperties, type DragEvent, type FormEvent, type ReactNode } from "react";
import { ApiError } from "../../api/client";
import { Link } from "react-router";
import {
  useAddAction,
  useAddPoint,
  useCoverPoint,
  useEditPoint,
  useFinishPoint,
  useMoveToPoint,
  usePostponePoint,
  useRemovePoint,
  useReorderPoints,
  type AgendaPoint,
  type MeetingPage,
  type PointFields,
} from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { ContextualHelp } from "../../ui/ContextualHelp";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { SearchableList } from "../../ui/SearchableList";
import { button as buttonClass, focus } from "../academy/AcademyLayout";
import { EmptyState, sectionTitle as sectionTitleClass, useRefocus, type Feedback } from "./Common";
import { PointTimer } from "./MeetingClock";
import { PointNote } from "./PointNote";
import { DocumentEditor } from "../messaging/RichEditor";
import { currentNow } from "../../lib/clock";

// The agenda of a meeting (mock-up « Ordre du jour d'un événement », 2026-12-16).
// Before: one line per point in fixed columns (cover, planned start, title,
// owner, duration), tools on hover, the description behind « Détails », a time
// budget bar and a quick add on one line at the top. Running: covered points
// folded in one line, the current point in a card with its chrono and
// « Terminer ce point », then « À suivre » with « Passer à ce point » on hover.
// Organizers reorder by dragging the grip; ArrowUp and ArrowDown on that grip
// do the same move. Everyone else reads the list.

const toolLinkClass = `inline-flex min-h-11 items-center gap-1.5 rounded-full px-3 text-sm font-bold text-prune hover:bg-tuile-lavande md:min-h-10 ${focus}`;
const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focus}`;
const labelClass = "flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce";
const smallDangerClass = `inline-flex min-h-11 items-center justify-center rounded-full border-2 border-alerte bg-white px-3 text-sm font-bold text-alerte ${focus}`;
const iconClass = `inline-flex h-9 w-9 shrink-0 items-center justify-center rounded-lg text-texte-discret hover:bg-tuile-lavande hover:text-prune ${focus}`;

const fmtHour = new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: "Europe/Brussels" });

function formatMinutes(total: number): string {
  const h = Math.floor(total / 60);
  const m = total % 60;
  if (h === 0) return `${total} min`;
  return m === 0 ? `${h} h` : `${h} h ${String(m).padStart(2, "0")}`;
}

function firstName(name: string): string {
  return name.trim().split(/\s+/)[0] ?? name;
}

/** Planned start of each line: meeting start + cumulative durations (v1 `agenda_start_times`). */
function plannedStarts(startsAt: string | null | undefined, points: AgendaPoint[]): Map<number, Date> {
  const out = new Map<number, Date>();
  if (!startsAt) return out;
  let cursor: Date | null = new Date(startsAt);
  for (const p of points) {
    if (!cursor || Number.isNaN(cursor.getTime())) break;
    out.set(p.id, cursor);
    cursor = p.duration_minutes != null ? new Date(cursor.getTime() + p.duration_minutes * 60_000) : null;
  }
  return out;
}

function motionOk(): boolean {
  return typeof window.matchMedia !== "function" || !window.matchMedia("(prefers-reduced-motion: reduce)").matches;
}

function handleName(title: string): string {
  return `Réordonner « ${title} », flèche haut ou bas`;
}

// Grip for HTML5 drag. It is also the keyboard reorder control: ArrowUp and
// ArrowDown swap the line with its neighbour, same order payload as a drop.
function Handle({
  title,
  focusName,
  disabled,
  grabbing,
  onDragStart,
  onDragEnd,
  onKeyMove,
}: {
  title: string;
  focusName: string;
  disabled?: boolean;
  grabbing?: boolean;
  onDragStart: (e: DragEvent) => void;
  onDragEnd: () => void;
  onKeyMove: (direction: -1 | 1) => void;
}) {
  return (
    <span
      role="button"
      tabIndex={disabled ? -1 : 0}
      draggable={!disabled}
      data-focus={focusName}
      onDragStart={disabled ? undefined : onDragStart}
      onDragEnd={disabled ? undefined : onDragEnd}
      onKeyDown={(e) => {
        if (disabled || e.altKey || e.metaKey || e.ctrlKey || e.shiftKey) return;
        if (e.key !== "ArrowUp" && e.key !== "ArrowDown") return;
        e.preventDefault();
        onKeyMove(e.key === "ArrowUp" ? -1 : 1);
      }}
      className={`flex h-11 w-8 shrink-0 touch-none items-center justify-center rounded-lg text-encre/30 select-none ${focus} ${grabbing ? "cursor-grabbing" : "cursor-grab active:cursor-grabbing"} ${disabled ? "pointer-events-none opacity-40" : ""}`}
      aria-disabled={disabled || undefined}
      aria-keyshortcuts="ArrowUp ArrowDown"
      aria-label={handleName(title)}
      title="Glisser pour réordonner"
      data-testid="agenda-drag-handle"
    >
      <svg className="h-3.5 w-3.5" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
        <circle cx="9" cy="5" r="1.5" />
        <circle cx="15" cy="5" r="1.5" />
        <circle cx="9" cy="12" r="1.5" />
        <circle cx="15" cy="12" r="1.5" />
        <circle cx="9" cy="19" r="1.5" />
        <circle cx="15" cy="19" r="1.5" />
      </svg>
    </span>
  );
}

function Pencil() {
  return (
    <svg className="h-3.5 w-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M12 20h9M16.5 3.5a2.121 2.121 0 0 1 3 3L7 19l-4 1 1-4Z" />
    </svg>
  );
}

function useNow(active: boolean): number {
  const [now, setNow] = useState(() => currentNow());
  useEffect(() => {
    if (!active) return;
    setNow(currentNow());
    const timer = window.setInterval(() => setNow(currentNow()), 30000);
    return () => window.clearInterval(timer);
  }, [active]);
  return now;
}

const HATCHING = "repeating-linear-gradient(135deg, var(--color-loam-300) 0 3px, var(--color-loam-100) 3px 6px)";

/** The time budget: one segment per line with a duration, pauses hatched, against the event's length. */
function TimeBar({
  points,
  plannedMinutes,
  inDirect,
}: {
  points: AgendaPoint[];
  plannedMinutes: number | null;
  inDirect: boolean;
}) {
  const total = points.reduce((s, p) => s + (p.duration_minutes ?? 0), 0);
  const pause = points.filter((p) => p.kind === "pause").reduce((s, p) => s + (p.duration_minutes ?? 0), 0);
  const extent = Math.max(total, plannedMinutes ?? 0);
  if (total <= 0 || extent <= 0) return null;
  const remainder = plannedMinutes ? plannedMinutes - total : null;
  const agreement = total >= 60 ? Math.floor(total / 60) : total;
  return (
    <div className="mt-4" data-testid="agenda-budget">
      {!inDirect && (
        <div className="mb-2 flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1 text-[13px]">
          <p className="m-0 text-encre-douce" data-testid="agenda-total">
            <strong className="font-black text-encre">{`${formatMinutes(total)} prévue${agreement > 1 ? "s" : ""}`}</strong>
            {plannedMinutes ? ` sur ${formatMinutes(plannedMinutes)}` : ""}
            {pause > 0 && <span className="text-texte-discret">{` · dont ${formatMinutes(pause)} de pause`}</span>}
          </p>
          {remainder != null && (
            <p className={`m-0 font-bold ${remainder >= 0 ? "text-ton-succes" : "text-alerte"}`} data-testid="agenda-marge">
              {remainder >= 0 ? `${formatMinutes(remainder)} de marge` : `${formatMinutes(-remainder)} de trop`}
            </p>
          )}
        </div>
      )}
      <div className="relative">
        <div className="flex h-2 gap-0.5 overflow-hidden rounded-full bg-encre/[0.07]" aria-hidden="true">
          {points
            .filter((p) => (p.duration_minutes ?? 0) > 0)
            .map((p) => {
              const color =
                p.kind === "pause"
                  ? undefined
                  : p.state === "covered"
                    ? "var(--color-vert-action)"
                    : inDirect && p.state === "current"
                      ? "var(--color-prune)"
                      : inDirect
                        ? "var(--color-data-prevu)"
                        : "var(--color-piste-switch)";
              return (
                <span
                  key={p.id}
                  title={`${p.title} · ${formatMinutes(p.duration_minutes ?? 0)}`}
                  className="block h-full shrink-0"
                  style={{ width: `${((p.duration_minutes ?? 0) / extent) * 100}%`, background: color ?? HATCHING }}
                />
              );
            })}
        </div>
      </div>
    </div>
  );
}

export function MeetingAgenda({
  m,
  feedback,
  notesInSidebar = false,
  onOpenNoteSidebar,
}: {
  m: MeetingPage;
  feedback: Feedback;
  /** While running, notes live in the right column, don't open the inline editor. */
  notesInSidebar?: boolean;
  onOpenNoteSidebar?: (pointId: number) => void;
}) {
  const title = useRef<HTMLHeadingElement>(null);
  const refocus = useRefocus();
  const organized = m.can_organize;
  const points = m.agenda;
  const n = points.filter((p) => p.kind === "point").length;
  const covered = points.filter((p) => p.state === "covered").length;
  const [editing, setEditing] = useState<number | null>(null);
  const [deletion, setDeletion] = useState<number | null>(null);
  const [openAddition, setOpenAddition] = useState(false);
  const [note, setNote] = useState<number | null>(null);
  const [details, setDetails] = useState<Set<number>>(() => new Set());
  const [openProcessed, setOpenProcessed] = useState(false);
  const inDirect = m.status === "running" && !m.cancelled;
  const inProgress = organized && inDirect;
  // Once the meeting has ended, an unfinished point can become a task or go to the next meeting.
  const after = m.meeting_mode && m.status === "ended" && !m.cancelled;
  const starts = plannedStarts(m.starts_at, points);
  const withHours = starts.size > 0;
  const now = useNow(inDirect);
  // Before the meeting the quick add is always there; once it has run, behind a button.
  const permanentAddition = organized && !inDirect && m.status !== "ended";
  const addition = organized && (permanentAddition || openAddition);

  const reorder = useReorderPoints(m.id);
  const cover = useCoverPoint(m.id);
  const remove = useRemovePoint(m.id);
  const pass = useMoveToPoint(m.id);
  const finish = useFinishPoint(m.id);
  const busy = reorder.isPending || cover.isPending || remove.isPending || pass.isPending || finish.isPending;
  // HTML5 DnD from the grip (v1 agenda-reorder): ref for drop logic, state for visuals.
  const dragged = useRef<number | null>(null);
  const ghost = useRef<HTMLElement | null>(null);
  const [draggedId, setDraggedId] = useState<number | null>(null);
  const [insertion, setInsertion] = useState<{ id: number; avant: boolean } | null>(null);

  useEffect(
    () => () => {
      document.documentElement.classList.remove("agenda-grabbing");
      ghost.current?.remove();
      ghost.current = null;
    },
    [],
  );

  const goToPoint = (p: AgendaPoint) => {
    if (busy) return;
    pass.mutate(p.id, {
      onSuccess: () => {
        feedback.announce(`On passe à « ${p.title} ».`);
        refocus(`${p.id}-finish`);
      },
      onError: feedback.fail,
    });
  };

  const finishPoint = (p: AgendaPoint) => {
    if (busy) return;
    finish.mutate(undefined, {
      onSuccess: () => {
        feedback.announce(`« ${p.title} » est terminé.`);
        title.current?.focus();
      },
      onError: feedback.fail,
    });
  };

  const move = (p: AgendaPoint, direction: -1 | 1) => {
    const i = points.findIndex((x) => x.id === p.id);
    const j = i + direction;
    if (busy || j < 0 || j >= points.length) return;
    const ids = points.map((x) => x.id);
    [ids[i], ids[j]] = [ids[j]!, ids[i]!];
    reorder.mutate(ids, {
      onSuccess: () => {
        feedback.announce(`« ${p.title} » ${direction < 0 ? "monte" : "descend"} en position ${j + 1} sur ${points.length}.`);
        refocus(`${p.id}-grip`);
      },
      onError: feedback.fail,
    });
  };

  const cleanGhost = () => {
    ghost.current?.remove();
    ghost.current = null;
  };

  const draggedStart = (e: DragEvent, id: number) => {
    if (busy) {
      e.preventDefault();
      return;
    }
    dragged.current = id;
    setDraggedId(id);
    setInsertion(null);
    e.dataTransfer.effectAllowed = "move";
    e.dataTransfer.setData("text/plain", String(id));
    document.documentElement.classList.add("agenda-grabbing");

    const row = (e.currentTarget as HTMLElement).closest<HTMLElement>("[data-agenda-id]");
    if (row && typeof e.dataTransfer.setDragImage === "function") {
      const clone = row.cloneNode(true) as HTMLElement;
      clone.removeAttribute("data-agenda-id");
      clone.classList.add("agenda-drag-ghost");
      if (!motionOk()) clone.classList.add("agenda-drag-ghost--calme");
      clone.style.width = `${row.offsetWidth}px`;
      clone.style.position = "absolute";
      clone.style.top = "-9999px";
      clone.style.left = "0";
      clone.setAttribute("aria-hidden", "true");
      document.body.appendChild(clone);
      ghost.current = clone;
      const rect = row.getBoundingClientRect();
      e.dataTransfer.setDragImage(clone, Math.max(0, e.clientX - rect.left), Math.max(0, e.clientY - rect.top));
      // Keep the ghost in the DOM until the browser has snapped the drag image.
      requestAnimationFrame(() => {
        requestAnimationFrame(cleanGhost);
      });
    }
  };

  const draggedEnd = () => {
    dragged.current = null;
    setDraggedId(null);
    setInsertion(null);
    document.documentElement.classList.remove("agenda-grabbing");
    cleanGhost();
  };

  const aimRow = (e: DragEvent, targetId: number) => {
    if (dragged.current == null || dragged.current === targetId) {
      setInsertion(null);
      return;
    }
    e.preventDefault();
    e.dataTransfer.dropEffect = "move";
    const rect = (e.currentTarget as HTMLElement).getBoundingClientRect();
    // Empty rect (jsdom) → insert before, matching the classic drop-on-row test.
    const before = rect.height <= 0 || e.clientY < rect.top + rect.height / 2;
    setInsertion((prev) => (prev?.id === targetId && prev.avant === before ? prev : { id: targetId, avant: before }));
  };

  const dropOn = (targetId: number, before = true) => {
    const fromId = dragged.current;
    draggedEnd();
    if (fromId == null || busy) return;
    const ids = points.map((x) => x.id);
    const de = ids.indexOf(fromId);
    const target = ids.indexOf(targetId);
    if (de < 0 || target < 0) return;
    let to = before ? target : target + 1;
    if (de < to) to -= 1;
    if (de === to) return;
    ids.splice(to, 0, ...ids.splice(de, 1));
    const p = points.find((x) => x.id === fromId);
    if (!p) return;
    reorder.mutate(ids, {
      onSuccess: () => feedback.announce(`« ${p.title} » déplacé en position ${to + 1} sur ${points.length}.`),
      onError: feedback.fail,
    });
  };

  const toggle = (p: AgendaPoint) => {
    if (busy) return;
    const processed = p.state !== "covered";
    cover.mutate(
      { pointId: p.id, covered: processed },
      {
        onSuccess: () => {
          feedback.announce(processed ? `« ${p.title} » est traité.` : `« ${p.title} » est de nouveau à traiter.`);
          refocus(`${p.id}-cover`);
        },
        onError: feedback.fail,
      },
    );
  };

  const destroy = (p: AgendaPoint) => {
    if (busy) return;
    remove.mutate(p.id, {
      onSuccess: () => {
        setDeletion(null);
        setEditing(null);
        feedback.announce(`« ${p.title} » est retiré de l'ordre du jour.`);
        title.current?.focus();
      },
      onError: feedback.fail,
    });
  };

  const openNote = (p: AgendaPoint) => {
    if (notesInSidebar && onOpenNoteSidebar) {
      onOpenNoteSidebar(p.id);
      return;
    }
    setNote(p.id);
  };

  const toggleDetails = (id: number) =>
    setDetails((prev) => {
      const next = new Set(prev);
      if (next.has(id)) next.delete(id);
      else next.add(id);
      return next;
    });

  // Fixed column widths, so every line of a list lines up and the description
  // panel starts under the title. Tools: notes + edit, plus « Passer » live.
  const toolWidth = inProgress ? 0 : organized ? 72 : points.some((p) => p.can_note) ? 36 : 0;
  const removal = 4 + (organized ? 36 : 0) + 40 + (withHours ? 52 : 0);
  const mobileRemoval = 4 + (organized ? 40 : 0) + 40;

  const noteButton = (p: AgendaPoint, visible: boolean) =>
    p.can_note && note !== p.id ? (
      <button
        type="button"
        data-focus={`${p.id}-note`}
        onClick={() => openNote(p)}
        className={`${visible ? toolLinkClass : iconClass} ${p.note_html ? "text-ton-succes" : ""}`}
        data-testid={p.note_html ? "agenda-item-has-notes" : "agenda-item-notes"}
        aria-label={p.note_html ? `Modifier la note du point « ${p.title} »` : `Écrire la note du point « ${p.title} »`}
        title={visible ? undefined : p.note_html ? "Note du point" : "Écrire la note du point"}
      >
        <Icon name="notes" size={visible ? 15 : 16} />
        {visible && <span aria-hidden="true">Notes du point</span>}
      </button>
    ) : null;

  const editButton = (p: AgendaPoint, visible: boolean) =>
    organized ? (
      <button
        type="button"
        data-focus={`${p.id}-edit`}
        onClick={() => setEditing(p.id)}
        className={visible ? toolLinkClass : iconClass}
        data-testid="agenda-item-edit"
        aria-label={`Modifier « ${p.title} »`}
        title={visible ? undefined : "Modifier"}
      >
        <Pencil />
        {visible && <span aria-hidden="true">Modifier</span>}
      </button>
    ) : null;

  const holder = (p: AgendaPoint, className = "") =>
    p.kind === "point" && p.owner ? (
      <span className={`flex min-w-0 items-center gap-1.5 text-[13px] text-encre-douce ${className}`} data-testid="agenda-item-owner">
        <Avatar name={p.owner} size={22} />
        <span className="truncate">{firstName(p.owner)}</span>
      </span>
    ) : null;

  const editingForm = (p: AgendaPoint) => (
    <li key={p.id} className="min-w-0 border-t border-encre/8 px-2 py-3 first:border-t-0">
      <PointForm
        m={m}
        point={p}
        feedback={feedback}
        onDone={(t) => {
          setEditing(null);
          if (t) feedback.announce(`« ${t} » est enregistré.`);
          refocus(`${p.id}-edit`);
        }}
        onAskRemove={() => {
          setDeletion(p.id);
          refocus(`${p.id}-remove-yes`);
        }}
      />
      {deletion === p.id && (
        <div
          role="group"
          aria-labelledby={`point-${p.id}-remove-q`}
          className="mt-3 flex flex-wrap items-center gap-2"
          data-testid="point-remove-confirm"
          onKeyDown={(e) => {
            if (e.key === "Escape") {
              e.preventDefault();
              setDeletion(null);
              refocus(`${p.id}-remove`);
            }
          }}
        >
          <span id={`point-${p.id}-remove-q`} className="text-sm font-bold text-encre">
            Supprimer cette ligne de l'ordre du jour ?
          </span>
          <button type="button" data-focus={`${p.id}-remove-yes`} aria-disabled={busy || undefined} onClick={() => destroy(p)} className={smallDangerClass}>
            Oui, supprimer <span className="sr-only">« {p.title} »</span>
          </button>
          <button
            type="button"
            onClick={() => {
              setDeletion(null);
              refocus(`${p.id}-remove`);
            }}
            className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}
          >
            Non
          </button>
        </div>
      )}
    </li>
  );

  const row = (p: AgendaPoint) => {
    if (editing === p.id) return editingForm(p);
    const start = starts.get(p.id);
    const processed = p.state === "covered";
    const pause = p.kind === "pause";
    const source = draggedId === p.id;
    const aimed = organized && insertion != null && insertion.id === p.id && draggedId != null && draggedId !== p.id;
    const open = details.has(p.id);
    return (
      <li
        key={p.id}
        className={`group/agenda agenda-ligne relative min-w-0 border-t border-encre/8 first:border-t-0 ${source ? "agenda-ligne-source" : ""} ${aimed ? "agenda-ligne-cible" : ""} ${organized && draggedId != null && !source ? "agenda-ligne-ouverte" : ""}`}
        data-testid={pause ? "agenda-pause" : "agenda-point"}
        data-agenda-id={p.id}
        data-state={p.state}
        data-insertion={aimed ? (insertion.avant ? "avant" : "apres") : undefined}
        onDragOver={organized ? (e) => aimRow(e, p.id) : undefined}
        onDragLeave={
          organized
            ? (e) => {
                const next = e.relatedTarget as Node | null;
                if (next && (e.currentTarget as HTMLElement).contains(next)) return;
                setInsertion((prev) => (prev?.id === p.id ? null : prev));
              }
            : undefined
        }
        onDrop={
          organized
            ? (e) => {
                e.preventDefault();
                const before = insertion?.id === p.id ? insertion.avant : true;
                dropOn(p.id, before);
              }
            : undefined
        }
      >
        {aimed && (
          <span
            className={`agenda-insertion pointer-events-none absolute right-2 left-2 z-10 ${insertion.avant ? "top-0 -translate-y-1/2" : "bottom-0 translate-y-1/2"}`}
            data-testid="agenda-drop-placeholder"
            aria-hidden="true"
          />
        )}
        <div
          className={`relative grid grid-cols-[auto_auto_auto_auto_minmax(0,1fr)_auto] items-center gap-x-1 rounded-[10px] px-1 sm:flex sm:gap-1 ${pause ? "min-h-11 bg-fond-vide" : "min-h-[52px] py-1"} group-hover/agenda:bg-survol-liste focus-within:bg-survol-liste ${source ? "" : "motion-safe:transition-colors motion-safe:duration-150"}`}
        >
          {organized && (
            <span className="row-span-2 self-center max-sm:col-start-1 max-sm:row-start-1">
            <Handle
              title={p.title}
              focusName={`${p.id}-grip`}
              disabled={busy}
              grabbing={draggedId != null}
              onDragStart={(e) => draggedStart(e, p.id)}
              onDragEnd={draggedEnd}
              onKeyMove={(direction) => move(p, direction)}
            />
            </span>
          )}
          <span className="row-span-2 flex w-9 shrink-0 justify-center self-center max-sm:col-start-2 max-sm:row-start-1">
            {pause ? (
              <span className="flex h-11 items-center text-texte-discret" aria-hidden="true">
                <svg className="h-[17px] w-[17px]" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                  <path d="M17 9h1a3 3 0 0 1 0 6h-1" />
                  <path d="M3 9h14v5a4 4 0 0 1-4 4H7a4 4 0 0 1-4-4z" />
                  <path d="M7 4v2M11 4v2" />
                </svg>
              </span>
            ) : organized ? (
              <button
                type="button"
                data-focus={`${p.id}-cover`}
                aria-pressed={processed}
                aria-disabled={busy || undefined}
                aria-label={processed ? `Marquer à traiter « ${p.title} »` : `Marquer traité « ${p.title} »`}
                title={processed ? "Marquer à traiter" : "Marquer traité"}
                onClick={() => toggle(p)}
                className={`flex h-11 w-9 items-center justify-center rounded-full ${processed ? "text-vert-action" : "text-encre/30 hover:text-vert-action"} ${focus}`}
                data-testid="agenda-item-cover"
              >
                <Checkmark full={processed} />
              </button>
            ) : (
              <span className={`flex h-11 items-center ${processed ? "text-vert-action" : "text-encre/25"}`} aria-hidden="true">
                <Checkmark full={processed} />
              </span>
            )}
          </span>
          {withHours && (
            <span className="shrink-0 max-sm:col-start-3 max-sm:row-start-2 max-sm:pr-2 sm:w-12">
              {start && (
                <time dateTime={start.toISOString()} className={`text-[13px] tabular-nums ${processed ? "text-texte-discret" : "text-encre-douce"}`} data-testid="agenda-item-start">
                  {fmtHour.format(start)}
                </time>
              )}
            </span>
          )}
          <div className="flex min-w-0 flex-1 flex-col gap-0.5 py-1.5 pr-2 max-sm:col-span-4 max-sm:col-start-3 max-sm:row-start-1 max-sm:pb-0.5">
            <div className="flex min-w-0 flex-wrap items-center gap-x-2 gap-y-1">
              <h3
                className={`m-0 min-w-0 break-words leading-snug ${pause ? "text-sm font-normal text-encre-douce" : `text-[15px] font-bold ${processed ? "text-texte-discret" : "text-encre"}`}`}
              >
                {p.title}
              </h3>
              {p.description_html && (
                <button
                  type="button"
                  aria-expanded={open}
                  onClick={() => toggleDetails(p.id)}
                  aria-label={`Détails de « ${p.title} »`}
                  className={`inline-flex h-6 shrink-0 items-center gap-0.5 rounded-full bg-survol-liste pr-1.5 pl-2 text-xs font-bold text-prune hover:bg-tuile-lavande ${focus}`}
                  data-testid="agenda-item-details"
                >
                  Détails
                  <Chevron ouvert={open} />
                </button>
              )}
              {p.note_html && (
                <span className="inline-flex shrink-0 text-ton-succes" title="Ce point a une note">
                  <Icon name="notes" size={15} />
                  <span className="sr-only">Ce point a une note.</span>
                </span>
              )}
            </div>
          </div>
          <span className="flex min-w-0 shrink-0 max-sm:col-start-5 max-sm:row-start-2 max-sm:pl-2 sm:w-[7.5rem]">{holder(p)}</span>
          <span className="shrink-0 max-sm:col-start-4 max-sm:row-start-2 sm:w-14 sm:text-right">
            {p.duration_minutes != null && (
              <span className={`text-[13px] tabular-nums ${processed ? "text-texte-discret" : "text-encre-douce"}`} data-testid="agenda-item-duration">
                {formatMinutes(p.duration_minutes)}
              </span>
            )}
          </span>
          {(toolWidth > 0 || inProgress) && (
            <span
              className={`flex shrink-0 items-center justify-end gap-0.5 max-sm:col-start-6 max-sm:row-start-2 max-sm:-my-1.5 max-sm:justify-self-end sm:w-(--outils) md:opacity-0 md:group-focus-within/agenda:opacity-100 md:group-hover/agenda:opacity-100 ${inProgress ? "md:pointer-events-none md:absolute md:inset-y-0 md:right-0 md:rounded-r-[10px] md:bg-linear-to-l md:from-survol-liste md:from-75% md:pr-1 md:pl-10 md:group-focus-within/agenda:pointer-events-auto md:group-hover/agenda:pointer-events-auto" : ""}`}
              style={{ "--outils": inProgress ? "auto" : `${toolWidth}px` } as CSSProperties}
              data-testid="agenda-item-tools"
            >
              {inProgress && (
                <button
                  type="button"
                  data-focus={`${p.id}-current`}
                  aria-disabled={busy || undefined}
                  onClick={() => goToPoint(p)}
                  className={`mr-1 inline-flex h-8 shrink-0 items-center justify-center gap-1.5 rounded-full border border-prune bg-white text-[13px] max-sm:w-8 sm:px-3 font-bold text-prune hover:bg-survol-liste ${focus}`}
                  aria-label={`Passer à ce point « ${p.title} »`}
                >
                  <svg className="h-2.5 w-2.5" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
                    <path d="M7 4.5v15a1 1 0 0 0 1.5.86l12.5-7.5a1 1 0 0 0 0-1.72L8.5 3.64A1 1 0 0 0 7 4.5Z" />
                  </svg>
                  <span className="max-sm:hidden" aria-hidden="true">Passer à ce point</span>
                </button>
              )}
              {noteButton(p, false)}
              {editButton(p, false)}
            </span>
          )}
        </div>
        {after && !pause && !processed && (
          <Continuations m={m} p={p} feedback={feedback} style={{ "--retrait": `${removal}px`, "--retrait-m": `${mobileRemoval}px` } as CSSProperties} />
        )}
        {(open || (note === p.id && !notesInSidebar)) && (
          <div className="mb-3 ml-(--retrait-m) flex flex-col gap-2 sm:mr-(--outils) sm:ml-(--retrait)" style={{ "--retrait": `${removal}px`, "--retrait-m": `${mobileRemoval}px`, "--outils": `${toolWidth}px` } as CSSProperties}>
            {open && p.description_html && (
              <div className="rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce" data-testid="agenda-item-description">
                <RichText html={p.description_html} level={4} />
              </div>
            )}
            {note === p.id && !notesInSidebar && (
              <PointNote
                m={m}
                point={p}
                feedback={feedback}
                onClose={() => {
                  setNote(null);
                  refocus(`${p.id}-note`);
                }}
              />
            )}
          </div>
        )}
      </li>
    );
  };

  const current = inDirect ? points.find((p) => p.state === "current") : undefined;
  const processedItems = inDirect ? points.filter((p) => p.state === "covered") : [];
  const toFollow = inDirect ? points.filter((p) => p.state !== "covered" && p !== current) : points;

  // Where the meeting stands against the plan: the « now » mark on the bar,
  // and ahead / behind from when the current point started vs its planned start.
  let landmark: { position: number; libelle: string; debut: string; fin: string } | null = null;
  if (inDirect && m.starts_at) {
    const start = new Date(m.starts_at).getTime();
    const total = points.reduce((s, p) => s + (p.duration_minutes ?? 0), 0);
    const extent = Math.max(total, m.planned_minutes ?? 0) * 60000;
    if (extent > 0 && !Number.isNaN(start)) {
      const position = Math.min(100, Math.max(0, ((now - start) / extent) * 100));
      let pace = "";
      const planned = current ? starts.get(current.id) : undefined;
      if (current?.current_since && planned) {
        const gap = Math.round((new Date(current.current_since).getTime() - planned.getTime()) / 60000);
        pace = gap > 1 ? `${formatMinutes(gap)} de retard` : gap < -1 ? `${formatMinutes(-gap)} d'avance` : "à l'heure";
      }
      landmark = {
        position,
        libelle: pace ? `${fmtHour.format(new Date(now))} · ${pace}` : fmtHour.format(new Date(now)),
        debut: fmtHour.format(new Date(start)),
        fin: fmtHour.format(new Date(start + extent)),
      };
    }
  }

  const counter =
    n > 0 && (covered > 0 || inDirect) ? (
      <span className={`text-[13px] ${covered === n ? "font-bold text-ton-succes" : "text-encre-douce"}`} data-testid="agenda-covered-count">
        <strong className="font-black">{covered}</strong> sur {n} {n > 1 ? "points traités" : "point traité"}
      </span>
    ) : null;

  const additionForm = addition ? (
    <QuickAddition
      m={m}
      feedback={feedback}
      onClose={
        permanentAddition
          ? undefined
          : () => {
              setOpenAddition(false);
              refocus("add-point");
            }
      }
    />
  ) : null;

  return (
    <section aria-labelledby="meeting-agenda" className="flex flex-col" data-testid="agenda-section">
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-2">
        <div className="flex items-center gap-3">
          <h2 id="meeting-agenda" ref={title} tabIndex={-1} className={`${sectionTitleClass} outline-none`}>
            Ordre du jour
          </h2>
          {inDirect && (
            <span className="inline-flex items-center gap-1.5 rounded-full bg-tuile-pousse px-2.5 py-0.5 text-xs font-bold text-ton-succes">
              <span className="h-[7px] w-[7px] rounded-full bg-vert-action" aria-hidden="true" />
              En cours
            </span>
          )}
        </div>
        <div className="flex flex-wrap items-center justify-end gap-2">
          {counter}
          {!inDirect && (
            <ContextualHelp label="À propos de l'ordre du jour">
              L'ordre du jour est aux mains des organisateurs : il se met à jour en direct chez tout le monde. Un sujet à proposer ? Juste en dessous, « Propositions ».
            </ContextualHelp>
          )}
        </div>
      </div>

      <TimeBar points={points} plannedMinutes={m.planned_minutes ?? null} inDirect={inDirect} />
      {landmark && (
        <div className="relative mt-1.5 h-4 text-xs text-texte-discret tabular-nums" aria-hidden="true">
          <span className="absolute -top-[18px] h-4 w-0.5 -translate-x-1/2 rounded-full bg-encre" style={{ left: `${landmark.position}%` }} />
          {landmark.position > 16 && <span className="absolute left-0">{landmark.debut}</span>}
          {landmark.position < 84 && <span className="absolute right-0">{landmark.fin}</span>}
          <span
            className="absolute font-bold whitespace-nowrap text-encre"
            style={{ left: `${landmark.position}%`, transform: `translateX(${landmark.position > 84 ? "-100%" : landmark.position < 16 ? "0" : "-50%"})` }}
            data-testid="agenda-now"
          >
            {landmark.libelle}
          </span>
        </div>
      )}

      {permanentAddition && <div className="mt-4">{additionForm}</div>}

      {points.length === 0 ? (
        <div className="mt-2">
          <EmptyState>{organized ? "Pas encore d'ordre du jour. Ajoute un point ou une pause." : "Pas encore d'ordre du jour."}</EmptyState>
        </div>
      ) : (
        <div className="mt-3 flex flex-col" data-testid="meeting-agenda">
          {processedItems.length > 0 && (
            <>
              <button
                type="button"
                aria-expanded={openProcessed}
                onClick={() => setOpenProcessed((v) => !v)}
                className={`mt-1 flex min-h-11 w-full items-center gap-2.5 rounded-xl bg-fond-vide px-3.5 text-left text-sm text-encre-douce hover:bg-survol-liste ${focus}`}
                data-testid="agenda-done-toggle"
              >
                <span className="shrink-0 text-vert-action">
                  <Checkmark full />
                </span>
                <span className="min-w-0 flex-1 truncate">
                  <strong className="text-encre">{`${processedItems.length} ${processedItems.length > 1 ? "points traités" : "point traité"}`}</strong>
                  {" "}
                  <span className="text-texte-discret">{`· ${processedItems.map((p) => p.title).join(", ")}`}</span>
                </span>
                <Chevron ouvert={openProcessed} />
              </button>
              {openProcessed && <ol className="m-0 mt-1 flex list-none flex-col p-0">{processedItems.map(row)}</ol>}
            </>
          )}

          {current && (editing === current.id ? (
            <ol className="m-0 mt-3 list-none p-0">{editingForm(current)}</ol>
          ) : (
            <article
              className="mt-3 rounded-2xl border-2 border-prune px-5 pt-4 pb-3"
              data-testid={current.kind === "pause" ? "agenda-pause" : "agenda-point"}
              data-agenda-id={current.id}
              data-state="current"
              aria-labelledby={`agenda-courant-${current.id}`}
            >
              <div className="flex flex-wrap items-start gap-x-6 gap-y-3">
                <div className="min-w-0 flex-1 max-sm:basis-full">
                  <p className="m-0 text-xs font-bold tracking-[0.06em] text-prune uppercase">{current.kind === "pause" ? "Pause en cours" : "Point en cours"}</p>
                  <h3 id={`agenda-courant-${current.id}`} className="m-0 mt-1.5 text-[1.3rem] leading-tight font-black break-words text-encre">
                    {current.title}
                  </h3>
                  <div className="mt-2.5 flex flex-wrap items-center gap-x-2 gap-y-1 text-[13px] text-encre-douce">
                    {current.kind === "point" && current.owner && (
                      <span className="flex items-center gap-1.5" data-testid="agenda-item-owner">
                        <Avatar name={current.owner} size={22} />
                        Porté par {firstName(current.owner)}
                      </span>
                    )}
                    {current.kind === "point" && current.owner && starts.get(current.id) && <span className="text-filet-champ" aria-hidden="true">·</span>}
                    {starts.get(current.id) && <span className="whitespace-nowrap text-texte-discret">prévu à {fmtHour.format(starts.get(current.id)!)}</span>}
                  </div>
                </div>
                {current.current_since ? (
                  <PointTimer since={current.current_since} planned={current.duration_minutes} />
                ) : (
                  current.duration_minutes != null && (
                    <span className="text-[13px] text-encre-douce tabular-nums" data-testid="agenda-item-duration">
                      {formatMinutes(current.duration_minutes)}
                    </span>
                  )
                )}
              </div>
              {current.description_html && (
                <div className="mt-3.5 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce" data-testid="agenda-item-description">
                  <RichText html={current.description_html} level={4} />
                </div>
              )}
              {note === current.id && !notesInSidebar && (
                <div className="mt-3">
                  <PointNote
                    m={m}
                    point={current}
                    feedback={feedback}
                    onClose={() => {
                      setNote(null);
                      refocus(`${current.id}-note`);
                    }}
                  />
                </div>
              )}
              <div className="mt-3 flex flex-wrap items-center justify-between gap-2">
                <div className="-ml-1.5 flex flex-wrap items-center gap-1" data-testid="agenda-item-tools">
                  {noteButton(current, true)}
                  {editButton(current, true)}
                </div>
                {inProgress && (
                  <button
                    type="button"
                    data-focus={`${current.id}-finish`}
                    aria-disabled={busy || undefined}
                    onClick={() => finishPoint(current)}
                    className={`inline-flex min-h-11 items-center gap-2 rounded-full bg-prune px-5 text-[15px] font-bold text-white hover:bg-prune/90 md:min-h-[42px] ${focus}`}
                  >
                    Terminer ce point
                    <span className="sr-only"> « {current.title} »</span>
                    <svg className="h-4 w-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                      <path d="M5 12h14M13 6l6 6-6 6" />
                    </svg>
                  </button>
                )}
              </div>
            </article>
          ))}

          {inDirect && toFollow.length > 0 && (
            <p className="m-0 mt-5 mb-1 text-xs font-bold tracking-[0.06em] text-texte-discret uppercase">{current ? "À suivre" : "À traiter"}</p>
          )}
          {toFollow.length > 0 && <ol className="m-0 flex list-none flex-col p-0">{toFollow.map(row)}</ol>}
        </div>
      )}

      {organized && !permanentAddition && (
        <div className="mt-3">
          {openAddition ? (
            additionForm
          ) : (
            <div data-testid="agenda-actions">
              <button
                type="button"
                onClick={() => setOpenAddition(true)}
                data-focus="add-point"
                data-testid="agenda-add-toggle"
                className={`inline-flex min-h-11 items-center gap-1.5 rounded-lg px-2 text-sm font-bold text-vert-action hover:bg-survol-liste md:min-h-9 ${focus}`}
              >
                <svg className="h-4 w-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" aria-hidden="true"><path d="M12 5v14M5 12h14" /></svg>
                Ajouter un point ou une pause
              </button>
            </div>
          )}
        </div>
      )}
    </section>
  );
}

function Checkmark({ full = false }: { full?: boolean }) {
  return full ? (
    <svg className="h-[18px] w-[18px]" viewBox="0 0 24 24" aria-hidden="true">
      <circle cx="12" cy="12" r="10" fill="currentColor" />
      <path d="M8 12.4l2.6 2.6L16 9.6" fill="none" stroke="white" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  ) : (
    <svg className="h-[18px] w-[18px]" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.6" aria-hidden="true">
      <circle cx="12" cy="12" r="9" />
    </svg>
  );
}

function Chevron({ ouvert: open }: { ouvert: boolean }) {
  return (
    <svg
      className={`h-3 w-3 shrink-0 motion-safe:transition-transform ${open ? "rotate-180" : ""}`}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2.6"
      strokeLinecap="round"
      aria-hidden="true"
    >
      <path d="m6 9 6 6 6-6" />
    </svg>
  );
}

type AdditionErrors = Partial<Record<"title" | "duration", string>>;

// The quick add, after the mock-up: one line, title first, Entrée adds at the
// end and keeps the focus for the next one. Nature, duration and owner sit on
// the same line. Escape empties it (or closes it once the meeting has run).
// What follows an unfinished point once the meeting has ended (Weekly Academy,
// Michael 2026-12-16): make it a task of the meeting (to file and edit in
// « Tâches à ranger »), or postpone it to the next meeting of the type, where
// it lands as a proposal for that meeting's organizers.
function Continuations({ m, p, feedback, style }: { m: MeetingPage; p: AgendaPoint; feedback: Feedback; style: CSSProperties }) {
  const task = useAddAction(m.id);
  const postpone = usePostponePoint(m.id);
  const busy = task.isPending || postpone.isPending;
  const alreadyTask = m.actions.some((a) => a.body.trim() === p.title.trim());
  const canPostpone = m.can_organize && !p.postponed_to;
  const canTask = m.can_write && !alreadyTask;
  if (!p.postponed_to && !alreadyTask && !canPostpone && !canTask) return null;

  const inTask = () => {
    if (busy) return;
    feedback.clear();
    task.mutate(
      { body: p.title, assignee_ids: p.owner_id ? [p.owner_id] : [] },
      { onSuccess: () => feedback.announce(`« ${p.title} » est dans les tâches à ranger.`), onError: feedback.fail },
    );
  };
  const toNext = () => {
    if (busy) return;
    feedback.clear();
    postpone.mutate(p.id, {
      onSuccess: () => feedback.announce(`« ${p.title} » est proposé à la prochaine réunion.`),
      onError: (x: unknown) => {
        if (x instanceof ApiError && x.code === "no_next_meeting")
          feedback.refuse(
            (x.details.error as { message?: string } | undefined)?.message ?? "Aucune prochaine réunion du même type n'est planifiée : planifie-la d'abord pour y reporter ce point.",
          );
        else feedback.fail(x);
      },
    });
  };
  const action = `inline-flex min-h-11 items-center gap-1.5 rounded-full px-2.5 text-[13px] font-bold text-prune hover:bg-survol-liste aria-disabled:opacity-60 md:min-h-8 ${focus}`;
  return (
    <div className="-mt-1 mb-2 ml-(--retrait-m) flex flex-wrap items-center gap-x-1 gap-y-1 sm:ml-(--retrait)" style={style} data-testid="agenda-item-follow-up">
      {p.postponed_to ? (
        <span className="inline-flex items-center gap-1.5 px-2.5 text-[13px] font-bold text-ton-succes" data-testid="agenda-item-postponed">
          Reporté au{" "}
          {p.postponed_to.url ? (
            <Link to={p.postponed_to.url.replace(/^\/app/, "")} className={`underline ${focus}`}>
              {p.postponed_to.date}
            </Link>
          ) : (
            p.postponed_to.date
          )}
        </span>
      ) : (
        canPostpone && (
          <button type="button" aria-disabled={busy || undefined} onClick={toNext} className={action} aria-label={`Reporter à la prochaine : « ${p.title} »`}>
            <span aria-hidden="true">→</span> Reporter<span className="hidden sm:inline"> à la prochaine</span>
          </button>
        )
      )}
      {alreadyTask ? (
        <span className="inline-flex items-center px-2.5 text-[13px] font-bold text-ton-succes" data-testid="agenda-item-tasked">
          Dans les tâches
        </span>
      ) : (
        canTask && (
          <button type="button" aria-disabled={busy || undefined} onClick={inTask} className={action} aria-label={`En faire une tâche : « ${p.title} »`}>
            <span aria-hidden="true">+</span> <span className="sm:hidden">Créer une tâche</span><span className="hidden sm:inline">En faire une tâche</span>
          </button>
        )
      )}
    </div>
  );
}

// The editor's HTML, or "" when nothing is written (an empty editor still yields a paragraph).
function richText(html: string): string {
  const div = document.createElement("div");
  div.innerHTML = html;
  const full = (div.textContent ?? "").trim() !== "" || div.querySelector("img, li, table") !== null;
  return full ? html : "";
}

export function QuickAddition({ m, feedback, onClose }: { m: MeetingPage; feedback: Feedback; onClose?: () => void }) {
  const add = useAddPoint(m.id);
  const [kind, setKind] = useState<PointFields["kind"]>("point");
  const [title, setTitle] = useState("");
  const [owner, setOwner] = useState("");
  const [duration, setDuration] = useState("");
  const [errors, setErrors] = useState<{ e: AdditionErrors; n: number }>({ e: {}, n: 0 });
  // The description is optional and written in the rich editor; a new key empties it after each add.
  const description = useRef("");
  const [versionDescription, setVersionDescription] = useState(0);
  const titleField = useRef<HTMLInputElement>(null);
  const durationField = useRef<HTMLInputElement>(null);
  const idDescription = useId();

  useEffect(() => {
    if (onClose) titleField.current?.focus();
    // Only when it opens on demand; the permanent one waits for the person.
  }, []);
  useEffect(() => {
    if (errors.e.title) titleField.current?.focus();
    else if (errors.e.duration) durationField.current?.focus();
  }, [errors]);

  const empty = () => {
    setTitle("");
    setDuration("");
    setOwner("");
    description.current = "";
    setVersionDescription((v) => v + 1);
    setErrors((x) => ({ e: {}, n: x.n }));
  };

  const send = (ev: FormEvent) => {
    ev.preventDefault();
    if (add.isPending) return;
    const e: AdditionErrors = {};
    const t = title.trim();
    if (kind === "point" && !t) e.title = "Donne un titre au point.";
    const d = duration.trim();
    if (d && (!/^\d+$/.test(d) || Number(d) <= 0)) e.duration = "La durée se compte en minutes entières.";
    if (Object.keys(e).length) {
      setErrors((x) => ({ e, n: x.n + 1 }));
      return;
    }
    setErrors((x) => ({ e: {}, n: x.n }));
    const desc = kind === "point" ? richText(description.current) : "";
    const fields: PointFields = { kind, title: t, owner_id: kind === "point" && owner ? Number(owner) : null, duration_minutes: d ? Number(d) : null, ...(desc ? { description: desc } : {}) };
    add.mutate(fields, {
      onSuccess: () => {
        empty();
        titleField.current?.focus();
        feedback.announce(`« ${t || "Pause"} » ajouté en fin d'ordre du jour.`);
      },
      onError: (x: unknown) => {
        if (x instanceof ApiError && x.code === "invalid") setErrors((y) => ({ e: { title: "Ce point n'a pas pu être enregistré : vérifie le titre, la durée et le porteur." }, n: y.n + 1 }));
        else feedback.fail(x);
      },
    });
  };

  const err = (k: keyof AdditionErrors): Record<string, unknown> => (errors.e[k] ? { "aria-invalid": true, "aria-describedby": `point-nouveau-${k}-erreur` } : {});
  const kindValue = (k: PointFields["kind"], label: string) => (
    <button
      type="button"
      aria-pressed={kind === k}
      onClick={() => setKind(k)}
      className={`h-9 rounded-md px-3 text-[13px] ${kind === k ? "bg-white font-bold text-encre shadow-[0_1px_2px_rgba(43,40,64,.14)]" : "text-texte-discret hover:text-encre"} ${focus}`}
    >
      {label}
    </button>
  );

  return (
    <form
      noValidate
      onSubmit={send}
      onKeyDown={(e) => {
        if (e.key === "Escape" && (e.target as HTMLElement).getAttribute("aria-expanded") !== "true") {
          e.preventDefault();
          if (onClose) onClose();
          else empty();
        }
      }}
      aria-label="Ajouter un point ou une pause"
      data-testid="point-add-form"
    >
      <div
        className={`flex flex-wrap items-center gap-2 rounded-xl border bg-white py-1.5 pr-1.5 pl-3.5 focus-within:border-prune ${errors.e.title || errors.e.duration ? "border-alerte" : "border-piste-switch"}`}
      >
        <span className="text-vert-action" aria-hidden="true">
          <svg className="h-[18px] w-[18px]" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" aria-hidden="true"><path d="M12 5v14M5 12h14" /></svg>
        </span>
        <input
          ref={titleField}
          value={title}
          onChange={(e) => setTitle(e.target.value)}
          maxLength={500}
          autoComplete="off"
          aria-label={kind === "point" ? "Titre du point" : "Titre de la pause (optionnel)"}
          placeholder={kind === "point" ? "Ajouter un point, puis Entrée" : "Une pause, un titre si tu veux, puis Entrée"}
          className="h-10 min-w-[8rem] flex-1 border-0 max-sm:min-w-[calc(100%-2.5rem)] bg-transparent text-[15px] text-encre outline-none placeholder:text-texte-discret"
          {...err("title")}
        />
        <div role="group" aria-label="Nature" className="flex rounded-lg bg-survol-liste p-0.5">
          {kindValue("point", "Point")}
          {kindValue("pause", "Pause")}
        </div>
        <span className="flex h-10 items-center gap-1 rounded-lg border border-piste-switch px-2 focus-within:border-prune">
          <input
            ref={durationField}
            inputMode="numeric"
            value={duration}
            onChange={(e) => setDuration(e.target.value)}
            autoComplete="off"
            aria-label="Durée (min)"
            placeholder="Durée"
            className="w-11 border-0 bg-transparent text-right text-[13px] text-encre tabular-nums outline-none placeholder:text-texte-discret"
            {...err("duration")}
          />
          <span className="text-[13px] text-texte-discret" aria-hidden="true">
            min
          </span>
        </span>
        {kind === "point" && (
          <SearchableList
            etiquette="Porteur (optionnel)"
            options={[{ valeur: "", libelle: "Sans porteur" }, ...m.owner_options.map((o) => ({ valeur: String(o.id), libelle: o.name }))]}
            valeur={owner}
            onChoose={setOwner}
            testId="point-owner"
            compact
            className="w-40"
          />
        )}
      </div>
      {kind === "point" && (
        <div className="mt-2 flex flex-col gap-1" data-testid="point-add-description">
          <span id={`${idDescription}-libelle`} className="text-[13px] font-bold text-encre-douce">
            Description <span className="font-normal text-texte-discret">(optionnel)</span>
          </span>
          <DocumentEditor
            key={versionDescription}
            id={`${idDescription}-editeur`}
            label="Description du point"
            labelledBy={`${idDescription}-libelle`}
            placeholder="De quoi on va parler, ce qu'on attend du point…"
            initial=""
            hauteur="min-h-16"
            onChange={(html) => (description.current = html)}
          />
        </div>
      )}
      <div className="mt-2.5 flex flex-wrap items-center justify-end gap-2">
        {onClose && (
          <button type="button" onClick={onClose} className={`inline-flex h-10 items-center rounded-lg px-3 text-[13px] text-texte-discret hover:bg-survol-liste ${focus}`}>
            Fermer
          </button>
        )}
        <button
          type="submit"
          aria-disabled={add.isPending || undefined}
          className={`inline-flex h-10 items-center rounded-lg bg-vert-action px-4 text-[13px] font-bold text-white hover:bg-vert-action-fort aria-disabled:cursor-wait aria-disabled:opacity-70 ${focus}`}
        >
          {add.isPending ? "Ajout…" : kind === "point" ? "Ajouter le point" : "Ajouter la pause"}
        </button>
      </div>
      {(errors.e.title || errors.e.duration) && (
        <p key={errors.n} className="m-0 mt-1.5 flex flex-col text-sm font-bold text-alerte">
          {errors.e.title && (
            <span id="point-nouveau-title-erreur" role="alert">
              {errors.e.title}
            </span>
          )}
          {errors.e.duration && (
            <span id="point-nouveau-duration-erreur" role="alert">
              {errors.e.duration}
            </span>
          )}
        </p>
      )}
    </form>
  );
}

type Errors = Partial<Record<"title" | "duration", string>>;

function PointForm({
  m,
  point,
  feedback,
  onDone,
  onAskRemove,
}: {
  m: MeetingPage;
  point?: AgendaPoint;
  feedback: Feedback;
  onDone: (title: string | null) => void;
  onAskRemove?: () => void;
}) {
  const add = useAddPoint(m.id);
  const edit = useEditPoint(m.id);
  const inProgress = add.isPending || edit.isPending;
  const [kind, setKind] = useState<PointFields["kind"]>(point?.kind ?? "point");
  const [title, setTitle] = useState(point?.kind === "pause" && point.title === "Pause" ? "" : (point?.title ?? ""));
  const [owner, setOwner] = useState(point?.owner_id ? String(point.owner_id) : "");
  const [duration, setDuration] = useState(point?.duration_minutes ? String(point.duration_minutes) : "");
  const description = useRef(point?.description_html ?? "");
  const [versionDescription, setVersionDescription] = useState(0);
  const [errors, setErrors] = useState<{ e: Errors; n: number }>({ e: {}, n: 0 });
  const titleField = useRef<HTMLInputElement>(null);
  const durationField = useRef<HTMLInputElement>(null);
  const ident = point ? `point-${point.id}` : "point-nouveau";

  useEffect(() => titleField.current?.focus(), []);
  useEffect(() => {
    if (errors.e.title) titleField.current?.focus();
    else if (errors.e.duration) durationField.current?.focus();
  }, [errors]);

  const send = (ev: FormEvent) => {
    ev.preventDefault();
    if (inProgress) return;
    const e: Errors = {};
    const t = title.trim();
    if (kind === "point" && !t) e.title = "Donne un titre au point.";
    const d = duration.trim();
    if (d && !/^\d+$/.test(d)) e.duration = "La durée se compte en minutes entières.";
    else if (d && Number(d) <= 0) e.duration = "La durée se compte en minutes entières.";
    if (Object.keys(e).length) {
      setErrors((x) => ({ e, n: x.n + 1 }));
      return;
    }
    setErrors((x) => ({ e: {}, n: x.n }));
    const desc = kind === "point" ? richText(description.current) : "";
    // Editing sends the description even when emptied, so clearing it sticks; a pause never carries one.
    const fields: PointFields = {
      kind,
      title: t,
      owner_id: kind === "point" && owner ? Number(owner) : null,
      duration_minutes: d ? Number(d) : null,
      ...(kind === "point" && (point || desc) ? { description: desc } : {}),
    };
    const finished = () => {
      const label = t || "Pause";
      if (!point) {
        setTitle("");
        setDuration("");
        setOwner("");
        description.current = "";
        setVersionDescription((v) => v + 1);
        titleField.current?.focus();
      }
      onDone(label);
    };
    const failure = (x: unknown) => {
      if (x instanceof ApiError && x.code === "invalid") setErrors((y) => ({ e: { title: "Ce point n'a pas pu être enregistré : vérifie le titre, la durée et le porteur." }, n: y.n + 1 }));
      else feedback.fail(x);
    };
    if (point) edit.mutate({ pointId: point.id, ...fields }, { onSuccess: finished, onError: failure });
    else add.mutate(fields, { onSuccess: finished, onError: failure });
  };

  const err = (k: keyof Errors): Record<string, unknown> => (errors.e[k] ? { "aria-invalid": true, "aria-describedby": `${ident}-${k}-erreur` } : {});
  const message = (k: keyof Errors): ReactNode =>
    errors.e[k] ? (
      <span key={errors.n} id={`${ident}-${k}-erreur`} role="alert" className="text-sm font-bold text-alerte">
        {errors.e[k]}
      </span>
    ) : null;

  return (
    <form
      noValidate
      onSubmit={send}
      onKeyDown={(e) => {
        if (e.key === "Escape" && (e.target as HTMLElement).getAttribute("aria-expanded") !== "true") {
          e.preventDefault();
          onDone(null);
        }
      }}
      aria-label={point ? `Modifier « ${point.title} »` : "Ajouter un point ou une pause"}
      className="grid grid-cols-1 gap-3 sm:grid-cols-2"
      data-testid={point ? "point-edit-form" : "point-add-form"}
    >
      <fieldset className="col-span-full m-0 flex min-w-0 flex-wrap items-center gap-x-4 border-0 p-0">
        <legend className="mb-1 p-0 text-sm font-bold text-encre-douce">Nature</legend>
        {(["point", "pause"] as const).map((k) => (
          <label key={k} className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
            <input type="radio" name={`${ident}-kind`} value={k} checked={kind === k} onChange={() => setKind(k)} className={`h-5 w-5 accent-prune ${focus}`} />
            {k === "point" ? "Point" : "Pause"}
          </label>
        ))}
      </fieldset>
      <div className={`${labelClass} col-span-full`}>
        <label htmlFor={`${ident}-title`}>{kind === "point" ? "Titre du point" : "Titre de la pause (optionnel)"}</label>
        <input id={`${ident}-title`} ref={titleField} value={title} onChange={(e) => setTitle(e.target.value)} maxLength={500} autoComplete="off" className={fieldClass} {...err("title")} />
        {message("title")}
      </div>
      {kind === "point" && (
        <div className={labelClass}>
          <span aria-hidden="true">Porteur (optionnel)</span>
          <SearchableList
            etiquette="Porteur (optionnel)"
            options={[{ valeur: "", libelle: "Personne" }, ...m.owner_options.map((o) => ({ valeur: String(o.id), libelle: o.name }))]}
            valeur={owner}
            onChoose={setOwner}
            testId="point-owner"
          />
        </div>
      )}
      <div className={labelClass}>
        <label htmlFor={`${ident}-duration`}>Durée (min)</label>
        <input id={`${ident}-duration`} ref={durationField} inputMode="numeric" value={duration} onChange={(e) => setDuration(e.target.value)} autoComplete="off" className={fieldClass} {...err("duration")} />
        {message("duration")}
      </div>
      {kind === "point" && (
        <div className={`${labelClass} col-span-full`} data-testid="point-description-field">
          <span id={`${ident}-description-libelle`}>Description (optionnel)</span>
          <DocumentEditor
            key={versionDescription}
            id={`${ident}-description`}
            label="Description du point"
            labelledBy={`${ident}-description-libelle`}
            placeholder="De quoi on va parler, ce qu'on attend du point…"
            initial={description.current}
            hauteur="min-h-20"
            onChange={(html) => (description.current = html)}
          />
        </div>
      )}
      <div className="col-span-full flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={inProgress || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {inProgress ? "Enregistrement…" : point ? "Enregistrer" : "Ajouter"}
        </button>
        <button type="button" onClick={() => onDone(null)} className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}>
          {point ? "Annuler" : "Fermer"}
        </button>
        {point && onAskRemove && (
          <button type="button" data-focus={`${point.id}-remove`} onClick={onAskRemove} className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}>
            Supprimer <span className="sr-only">« {point.title} »</span>
          </button>
        )}
      </div>
    </form>
  );
}
