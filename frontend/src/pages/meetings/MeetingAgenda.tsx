import { useEffect, useRef, useState, type DragEvent, type FormEvent, type ReactNode } from "react";
import { ApiError } from "../../api/client";
import {
  useAddPoint,
  useCoverPoint,
  useEditPoint,
  useFinishPoint,
  useMoveToPoint,
  useRemovePoint,
  useReorderPoints,
  useStartMeeting,
  type AgendaPoint,
  type MeetingPage,
  type PointFields,
} from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { AideContextuelle } from "../../ui/AideContextuelle";
import { Avatar } from "../../ui/Avatar";
import { Button } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { bouton, focus } from "../academy/CadreAcademy";
import { EtatVide, titreSection, useRefocus, type Feedback } from "./Common";
import { PointClock } from "./MeetingClock";
import { PointNote } from "./PointNote";

// The agenda of a meeting, after the v1 `agenda_items/_section` layout: header
// with duration total, « + Ajouter » as a compact create button beside the
// title, and « Démarrer la réunion » next to it when the meeting can start.
// Each row with cover circle, planned start time, title, owner, duration pill,
// then Notes / Modifier. Organizers reorder by dragging the grip; ArrowUp and
// ArrowDown on that grip do the same move. Everyone else reads the list.

const lienOutil = `inline-flex min-h-11 items-center gap-1.5 rounded-lg px-1.5 text-xs font-medium text-prune hover:bg-survol-liste ${focus}`;
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focus}`;
const etiquette = "flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce";
const petitDanger = `inline-flex min-h-11 items-center justify-center rounded-full border-2 border-alerte bg-white px-3 text-sm font-bold text-alerte ${focus}`;
const pastilleDuree = "shrink-0 rounded-full border px-2.5 py-0.5 text-xs font-medium tabular-nums";

const heureFmt = new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: "Europe/Brussels" });

function formatMinutes(total: number): string {
  const h = Math.floor(total / 60);
  const m = total % 60;
  if (h === 0) return `${total} min`;
  return m === 0 ? `${h} h` : `${h} h ${String(m).padStart(2, "0")}`;
}

function prenom(name: string): string {
  return name.trim().split(/\s+/)[0] ?? name;
}

/** Planned start of each line: meeting start + cumulative durations (v1 `agenda_start_times`). */
function debutsPrevus(startsAt: string | null | undefined, points: AgendaPoint[]): Map<number, Date> {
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

function totalLabel(points: AgendaPoint[], eventMinutes: number | null | undefined): string | null {
  const total = points.reduce((s, p) => s + (p.duration_minutes ?? 0), 0);
  if (total <= 0 && points.every((p) => p.duration_minutes == null)) return null;
  const pause = points.filter((p) => p.kind === "pause").reduce((s, p) => s + (p.duration_minutes ?? 0), 0);
  const accord = total >= 60 ? Math.floor(total / 60) : total;
  let out = `${formatMinutes(total)} prévue${accord > 1 ? "s" : ""}`;
  if (pause > 0) out += ` (dont ${formatMinutes(pause)} de pause)`;
  if (eventMinutes && eventMinutes > 0) out += ` · sur ${formatMinutes(eventMinutes)}`;
  return out;
}

function motionOk(): boolean {
  return typeof window.matchMedia !== "function" || !window.matchMedia("(prefers-reduced-motion: reduce)").matches;
}

function nomPoignee(title: string): string {
  return `Réordonner « ${title} », flèche haut ou bas`;
}

// Grip for HTML5 drag. It is also the keyboard reorder control: ArrowUp and
// ArrowDown swap the line with its neighbour, same order payload as a drop.
function Poignee({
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
  onKeyMove: (sens: -1 | 1) => void;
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
      aria-label={nomPoignee(title)}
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

function Crayon() {
  return (
    <svg className="h-3.5 w-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M12 20h9M16.5 3.5a2.121 2.121 0 0 1 3 3L7 19l-4 1 1-4Z" />
    </svg>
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
  /** While running, notes live in the right column — don't open the inline editor. */
  notesInSidebar?: boolean;
  onOpenNoteSidebar?: (pointId: number) => void;
}) {
  const titre = useRef<HTMLHeadingElement>(null);
  const refocus = useRefocus();
  const start = useStartMeeting(m.id);
  const organise = m.can_organize;
  const demarrerDispo = organise && m.meeting_mode && !m.cancelled && m.status === "upcoming";
  const points = m.agenda;
  const n = points.filter((p) => p.kind === "point").length;
  const covered = points.filter((p) => p.state === "covered").length;
  const [edition, setEdition] = useState<number | null>(null);
  const [suppression, setSuppression] = useState<number | null>(null);
  const [ajout, setAjout] = useState(false);
  const [note, setNote] = useState<number | null>(null);
  const enCours = organise && m.status === "running" && !m.cancelled;
  const debuts = debutsPrevus(m.starts_at, points);
  const total = totalLabel(points, m.planned_minutes ?? null);

  const reorder = useReorderPoints(m.id);
  const cover = useCoverPoint(m.id);
  const remove = useRemovePoint(m.id);
  const passer = useMoveToPoint(m.id);
  const terminer = useFinishPoint(m.id);
  const occupe = reorder.isPending || cover.isPending || remove.isPending || passer.isPending || terminer.isPending;
  // HTML5 DnD from the grip (v1 agenda-reorder): ref for drop logic, state for visuals.
  const glisse = useRef<number | null>(null);
  const fantome = useRef<HTMLElement | null>(null);
  const [glisseId, setGlisseId] = useState<number | null>(null);
  const [insertion, setInsertion] = useState<{ id: number; avant: boolean } | null>(null);

  useEffect(
    () => () => {
      document.documentElement.classList.remove("agenda-grabbing");
      fantome.current?.remove();
      fantome.current = null;
    },
    [],
  );

  const allerAuPoint = (p: AgendaPoint) => {
    if (occupe) return;
    passer.mutate(p.id, {
      onSuccess: () => {
        feedback.announce(`On passe à « ${p.title} ».`);
        refocus(`${p.id}-finish`);
      },
      onError: feedback.fail,
    });
  };

  const finirLePoint = (p: AgendaPoint) => {
    if (occupe) return;
    terminer.mutate(undefined, {
      onSuccess: () => {
        feedback.announce(`« ${p.title} » est terminé.`);
        titre.current?.focus();
      },
      onError: feedback.fail,
    });
  };

  const deplacer = (p: AgendaPoint, sens: -1 | 1) => {
    const i = points.findIndex((x) => x.id === p.id);
    const j = i + sens;
    if (occupe || j < 0 || j >= points.length) return;
    const ids = points.map((x) => x.id);
    [ids[i], ids[j]] = [ids[j]!, ids[i]!];
    reorder.mutate(ids, {
      onSuccess: () => {
        feedback.announce(`« ${p.title} » ${sens < 0 ? "monte" : "descend"} en position ${j + 1} sur ${points.length}.`);
        refocus(`${p.id}-grip`);
      },
      onError: feedback.fail,
    });
  };

  const nettoyerFantome = () => {
    fantome.current?.remove();
    fantome.current = null;
  };

  const debutGlisse = (e: DragEvent, id: number) => {
    if (occupe) {
      e.preventDefault();
      return;
    }
    glisse.current = id;
    setGlisseId(id);
    setInsertion(null);
    e.dataTransfer.effectAllowed = "move";
    e.dataTransfer.setData("text/plain", String(id));
    document.documentElement.classList.add("agenda-grabbing");

    const ligne = (e.currentTarget as HTMLElement).closest<HTMLElement>("[data-agenda-id]");
    if (ligne && typeof e.dataTransfer.setDragImage === "function") {
      const clone = ligne.cloneNode(true) as HTMLElement;
      clone.removeAttribute("data-agenda-id");
      clone.classList.add("agenda-drag-ghost");
      if (!motionOk()) clone.classList.add("agenda-drag-ghost--calme");
      clone.style.width = `${ligne.offsetWidth}px`;
      clone.style.position = "absolute";
      clone.style.top = "-9999px";
      clone.style.left = "0";
      clone.setAttribute("aria-hidden", "true");
      document.body.appendChild(clone);
      fantome.current = clone;
      const rect = ligne.getBoundingClientRect();
      e.dataTransfer.setDragImage(clone, Math.max(0, e.clientX - rect.left), Math.max(0, e.clientY - rect.top));
      // Keep the ghost in the DOM until the browser has snapped the drag image.
      requestAnimationFrame(() => {
        requestAnimationFrame(nettoyerFantome);
      });
    }
  };

  const finGlisse = () => {
    glisse.current = null;
    setGlisseId(null);
    setInsertion(null);
    document.documentElement.classList.remove("agenda-grabbing");
    nettoyerFantome();
  };

  const viserLigne = (e: DragEvent, cibleId: number) => {
    if (glisse.current == null || glisse.current === cibleId) {
      setInsertion(null);
      return;
    }
    e.preventDefault();
    e.dataTransfer.dropEffect = "move";
    const rect = (e.currentTarget as HTMLElement).getBoundingClientRect();
    // Empty rect (jsdom) → insert before, matching the classic drop-on-row test.
    const avant = rect.height <= 0 || e.clientY < rect.top + rect.height / 2;
    setInsertion((prev) => (prev?.id === cibleId && prev.avant === avant ? prev : { id: cibleId, avant }));
  };

  const deposerSur = (cibleId: number, avant = true) => {
    const fromId = glisse.current;
    finGlisse();
    if (fromId == null || occupe) return;
    const ids = points.map((x) => x.id);
    const de = ids.indexOf(fromId);
    const cible = ids.indexOf(cibleId);
    if (de < 0 || cible < 0) return;
    let vers = avant ? cible : cible + 1;
    if (de < vers) vers -= 1;
    if (de === vers) return;
    ids.splice(vers, 0, ...ids.splice(de, 1));
    const p = points.find((x) => x.id === fromId);
    if (!p) return;
    reorder.mutate(ids, {
      onSuccess: () => feedback.announce(`« ${p.title} » déplacé en position ${vers + 1} sur ${points.length}.`),
      onError: feedback.fail,
    });
  };

  const basculer = (p: AgendaPoint) => {
    if (occupe) return;
    const traite = p.state !== "covered";
    cover.mutate(
      { pointId: p.id, covered: traite },
      {
        onSuccess: () => {
          feedback.announce(traite ? `« ${p.title} » est traité.` : `« ${p.title} » est de nouveau à traiter.`);
          refocus(`${p.id}-cover`);
        },
        onError: feedback.fail,
      },
    );
  };

  const supprimer = (p: AgendaPoint) => {
    if (occupe) return;
    remove.mutate(p.id, {
      onSuccess: () => {
        setSuppression(null);
        setEdition(null);
        feedback.announce(`« ${p.title} » est retiré de l'ordre du jour.`);
        titre.current?.focus();
      },
      onError: feedback.fail,
    });
  };

  return (
    <section aria-labelledby="meeting-agenda" className="flex flex-col" data-testid="agenda-section">
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-2">
        <h2 id="meeting-agenda" ref={titre} tabIndex={-1} className={`${titreSection} outline-none`}>
          Ordre du jour
        </h2>
        <div className="flex flex-wrap items-center justify-end gap-2">
          {n > 0 && covered > 0 && (
            <span className={`text-xs ${covered === n ? "font-medium text-ton-succes" : "text-texte-discret"}`}>
              {`${covered}/${n} ${n > 1 ? "points traités" : "point traité"}`}
            </span>
          )}
          {total && (
            <span
              className={`inline-flex items-center gap-1.5 rounded-full px-2.5 py-0.5 text-xs font-medium ${m.planned_minutes && points.reduce((s, p) => s + (p.duration_minutes ?? 0), 0) > m.planned_minutes ? "bg-tuile-ble text-ton-attention" : "bg-encre/6 text-encre-douce"}`}
              data-testid="agenda-total"
            >
              <Icon name="heures" size={14} />
              <span className="sr-only">Durée totale :</span>
              {total}
            </span>
          )}
          {m.status !== "running" && (
            <AideContextuelle label="À propos de l'ordre du jour">
              L'ordre du jour est aux mains des organisateurs : il se met à jour en direct chez tout le monde. Un sujet à proposer ? Juste en dessous, « Propositions ».
            </AideContextuelle>
          )}
          {(organise && !ajout) || demarrerDispo ? (
            <div className="flex flex-wrap items-center gap-2" data-testid="agenda-actions">
              {organise && !ajout && (
                <Button
                  variant="create"
                  enTete
                  onClick={() => setAjout(true)}
                  data-focus="add-point"
                  data-testid="agenda-add-toggle"
                >
                  Ajouter un point ou une pause
                </Button>
              )}
              {demarrerDispo && (
                <button
                  type="button"
                  data-focus="meeting-start-primary"
                  data-testid="meeting-start-primary"
                  aria-disabled={start.isPending || undefined}
                  onClick={() => {
                    if (start.isPending) return;
                    start.mutate(undefined, {
                      onSuccess: () => {
                        feedback.announce("La réunion a démarré.");
                        feedback.focus("meeting-end-primary");
                      },
                      onError: feedback.fail,
                    });
                  }}
                  className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-bold text-white hover:bg-encre-douce aria-disabled:cursor-wait aria-disabled:opacity-70 ${focus}`}
                >
                  {start.isPending ? "Démarrage…" : "Démarrer la réunion"}
                </button>
              )}
            </div>
          ) : null}
        </div>
      </div>

      {organise && ajout && (
        <div className="mt-3 rounded-xl bg-fond-vide px-4 py-3">
          <PointForm
            m={m}
            feedback={feedback}
            onDone={(t) => {
              if (t) {
                feedback.announce(`« ${t} » ajouté en fin d'ordre du jour.`);
                return;
              }
              setAjout(false);
              refocus("add-point");
            }}
          />
        </div>
      )}

      {points.length === 0 ? (
        <div className="mt-2">
          <EtatVide>{organise ? "Pas encore d'ordre du jour. Ajoute un point ou une pause." : "Pas encore d'ordre du jour."}</EtatVide>
        </div>
      ) : (
        <ol className="m-0 mt-3 flex list-none flex-col p-0" data-testid="meeting-agenda">
          {points.map((p) => {
            const horloge = p.state === "current" && p.current_since && m.status === "running";
            const debut = debuts.get(p.id);
            const traite = p.state === "covered";
            const courant = p.state === "current" && m.status === "running";
            if (edition === p.id)
              return (
                <li key={p.id} className="min-w-0 border-b border-encre/8 px-2 py-3">
                  <PointForm
                    m={m}
                    point={p}
                    feedback={feedback}
                    onDone={(t) => {
                      setEdition(null);
                      if (t) feedback.announce(`« ${t} » est enregistré.`);
                      refocus(`${p.id}-edit`);
                    }}
                    onAskRemove={() => {
                      setSuppression(p.id);
                      refocus(`${p.id}-remove-yes`);
                    }}
                  />
                  {suppression === p.id && (
                    <div
                      role="group"
                      aria-labelledby={`point-${p.id}-remove-q`}
                      className="mt-3 flex flex-wrap items-center gap-2"
                      data-testid="point-remove-confirm"
                      onKeyDown={(e) => {
                        if (e.key === "Escape") {
                          e.preventDefault();
                          setSuppression(null);
                          refocus(`${p.id}-remove`);
                        }
                      }}
                    >
                      <span id={`point-${p.id}-remove-q`} className="text-sm font-bold text-encre">
                        Supprimer cette ligne de l'ordre du jour ?
                      </span>
                      <button type="button" data-focus={`${p.id}-remove-yes`} aria-disabled={occupe || undefined} onClick={() => supprimer(p)} className={petitDanger}>
                        Oui, supprimer <span className="sr-only">« {p.title} »</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          setSuppression(null);
                          refocus(`${p.id}-remove`);
                        }}
                        className={`${bouton} border border-encre/14 bg-white text-encre-douce`}
                      >
                        Non
                      </button>
                    </div>
                  )}
                </li>
              );

            const rail =
              organise || p.kind === "pause" || (p.kind === "point" && traite);
            const source = glisseId === p.id;
            const vise =
              organise && insertion != null && insertion.id === p.id && glisseId != null && glisseId !== p.id;
            return (
              <li
                key={p.id}
                className={`group/agenda agenda-ligne relative min-w-0 border-b border-encre/8 ${p.kind === "pause" ? "bg-fond-vide/80" : ""} ${courant ? "bg-tuile-pousse/40" : ""} ${source ? "agenda-ligne-source" : ""} ${vise ? "agenda-ligne-cible" : ""} ${organise && glisseId != null && !source ? "agenda-ligne-ouverte" : ""}`}
                data-testid={p.kind === "pause" ? "agenda-pause" : "agenda-point"}
                data-agenda-id={p.id}
                data-insertion={vise ? (insertion.avant ? "avant" : "apres") : undefined}
                onDragOver={organise ? (e) => viserLigne(e, p.id) : undefined}
                onDragLeave={
                  organise
                    ? (e) => {
                        const next = e.relatedTarget as Node | null;
                        if (next && (e.currentTarget as HTMLElement).contains(next)) return;
                        setInsertion((prev) => (prev?.id === p.id ? null : prev));
                      }
                    : undefined
                }
                onDrop={
                  organise
                    ? (e) => {
                        e.preventDefault();
                        const avant = insertion?.id === p.id ? insertion.avant : true;
                        deposerSur(p.id, avant);
                      }
                    : undefined
                }
              >
                {vise && (
                  <span
                    className={`agenda-insertion pointer-events-none absolute right-2 left-2 z-10 ${insertion.avant ? "top-0 -translate-y-1/2" : "bottom-0 translate-y-1/2"}`}
                    data-testid="agenda-drop-placeholder"
                    aria-hidden="true"
                  />
                )}
                <div className={`flex items-start gap-1 px-1 py-2 ${source ? "" : "motion-safe:transition-[background-color,box-shadow,transform] motion-safe:duration-150"}`}>
                  {rail && (
                    <div className="flex shrink-0 items-center self-start">
                      {organise && (
                        <Poignee
                          title={p.title}
                          focusName={`${p.id}-grip`}
                          disabled={occupe}
                          grabbing={glisseId != null}
                          onDragStart={(e) => debutGlisse(e, p.id)}
                          onDragEnd={finGlisse}
                          onKeyMove={(sens) => deplacer(p, sens)}
                        />
                      )}
                      {p.kind === "point" && organise && (
                        <button
                          type="button"
                          data-focus={`${p.id}-cover`}
                          aria-pressed={traite}
                          aria-disabled={occupe || undefined}
                          aria-label={traite ? `Marquer à traiter « ${p.title} »` : `Marquer traité « ${p.title} »`}
                          title={traite ? "Marquer à traiter" : "Marquer traité"}
                          onClick={() => basculer(p)}
                          className={`flex h-11 w-11 shrink-0 items-center justify-center rounded-full ${traite ? "text-ton-succes" : "text-encre/28 hover:text-ton-succes"} ${focus}`}
                          data-testid="agenda-item-cover"
                        >
                          {traite ? (
                            <svg className="h-[17px] w-[17px]" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
                              <circle cx="12" cy="12" r="10" />
                              <path d="M8 12.4l2.6 2.6L16 9.6" fill="none" stroke="white" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
                            </svg>
                          ) : (
                            <svg className="h-[17px] w-[17px]" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.6" aria-hidden="true">
                              <circle cx="12" cy="12" r="9" />
                            </svg>
                          )}
                        </button>
                      )}
                      {p.kind === "point" && !organise && traite && (
                        <span className="flex h-11 w-11 shrink-0 items-center justify-center text-ton-succes" aria-hidden="true">
                          <svg className="h-[17px] w-[17px]" viewBox="0 0 24 24" fill="currentColor">
                            <circle cx="12" cy="12" r="10" />
                            <path d="M8 12.4l2.6 2.6L16 9.6" fill="none" stroke="white" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
                          </svg>
                        </span>
                      )}
                      {p.kind === "pause" && (
                        <span className="flex h-11 w-11 shrink-0 items-center justify-center text-texte-discret" aria-hidden="true">
                          <svg className="h-[17px] w-[17px]" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                            <path d="M17 9h1a3 3 0 0 1 0 6h-1" />
                            <path d="M3 9h14v5a4 4 0 0 1-4 4H7a4 4 0 0 1-4-4z" />
                            <path d="M7 4v2M11 4v2" />
                          </svg>
                        </span>
                      )}
                    </div>
                  )}

                  <div className="flex min-w-0 flex-1 flex-col gap-0.5 pt-1.5">
                    <div className="flex flex-wrap items-center gap-x-2.5 gap-y-1">
                      {debut && (
                        <time dateTime={debut.toISOString()} className={`shrink-0 text-xs font-medium tabular-nums ${traite ? "text-texte-discret" : "text-encre-douce"}`} data-testid="agenda-item-start">
                          {heureFmt.format(debut)}
                        </time>
                      )}
                      <h3
                        className={`m-0 min-w-0 flex-1 break-words text-sm leading-snug ${
                          p.kind === "pause"
                            ? "italic text-encre-douce"
                            : courant
                              ? "font-bold text-encre"
                              : traite
                                ? "font-bold text-texte-discret line-through"
                                : "font-bold text-encre"
                        }`}
                      >
                        {p.title}
                      </h3>
                      {p.kind === "point" && p.owner && (
                        <span className="flex shrink-0 items-center gap-1.5 text-xs text-encre-douce" data-testid="agenda-item-owner">
                          <Avatar name={p.owner} size={20} />
                          {prenom(p.owner)}
                        </span>
                      )}
                      {enCours && !courant && (
                        <button type="button" data-focus={`${p.id}-current`} aria-disabled={occupe || undefined} onClick={() => allerAuPoint(p)} className={`${lienOutil} shrink-0 border-2 border-prune px-2.5 py-0.5`} aria-label={`Passer à ce point « ${p.title} »`}>
                          <svg className="h-3.5 w-3.5" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
                            <path d="M8 5.5v13a1 1 0 0 0 1.5.86l11-6.5a1 1 0 0 0 0-1.72l-11-6.5A1 1 0 0 0 8 5.5Z" />
                          </svg>
                        </button>
                      )}
                      {horloge ? (
                        <span className="shrink-0">
                          <PointClock since={p.current_since!} planned={p.duration_minutes} />
                        </span>
                      ) : (
                        p.duration_minutes != null && (
                          <span
                            className={`${pastilleDuree} ${p.kind === "pause" ? "border-dashed" : ""} ${traite ? "border-encre/10 text-texte-discret" : "border-encre/14 text-encre-douce"}`}
                            data-testid="agenda-item-duration"
                          >
                            {formatMinutes(p.duration_minutes)}
                          </span>
                        )
                      )}
                    </div>

                    {(p.can_note || organise) && (
                      <div className="flex flex-wrap items-center gap-x-1 gap-y-0.5" data-testid="agenda-item-tools">
                        {p.can_note && note !== p.id && (
                          <button
                            type="button"
                            data-focus={`${p.id}-note`}
                            onClick={() => {
                              if (notesInSidebar && onOpenNoteSidebar) {
                                onOpenNoteSidebar(p.id);
                                return;
                              }
                              setNote(p.id);
                            }}
                            className={`${lienOutil} ${p.note_html ? "text-ton-succes" : "text-texte-discret hover:text-prune"}`}
                            data-testid={p.note_html ? "agenda-item-has-notes" : "agenda-item-notes"}
                            aria-label={p.note_html ? `Modifier la note du point « ${p.title} »` : `Écrire la note du point « ${p.title} »`}
                          >
                            <Icon name="notes" size={15} />
                            <span aria-hidden="true">Notes du point</span>
                          </button>
                        )}
                        {organise && (
                          <button type="button" data-focus={`${p.id}-edit`} onClick={() => setEdition(p.id)} className={lienOutil} data-testid="agenda-item-edit" aria-label={`Modifier « ${p.title} »`}>
                            <Crayon />
                            <span aria-hidden="true">Modifier</span>
                          </button>
                        )}
                      </div>
                    )}

                    {p.description_html && (
                      <div className="text-xs text-encre-douce">
                        <RichText html={p.description_html} level={4} />
                      </div>
                    )}

                    {note === p.id && !notesInSidebar && (
                      <div className="pt-0.5">
                        <PointNote
                          m={m}
                          point={p}
                          feedback={feedback}
                          onClose={() => {
                            setNote(null);
                            refocus(`${p.id}-note`);
                          }}
                        />
                      </div>
                    )}
                    {enCours && courant && (
                      <div className="flex flex-wrap items-center gap-2 pt-1">
                        <button
                          type="button"
                          data-focus={`${p.id}-finish`}
                          aria-disabled={occupe || undefined}
                          onClick={() => finirLePoint(p)}
                          className={`inline-flex min-h-11 items-center gap-1.5 rounded-full border-2 border-prune bg-white px-4 text-sm font-bold text-prune hover:bg-survol-liste ${focus}`}
                        >
                          Terminer ce point <span aria-hidden="true">→</span>
                          <span className="sr-only"> « {p.title} »</span>
                        </button>
                      </div>
                    )}
                  </div>
                </div>
              </li>
            );
          })}
        </ol>
      )}

    </section>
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
  const ajouter = useAddPoint(m.id);
  const modifier = useEditPoint(m.id);
  const enCours = ajouter.isPending || modifier.isPending;
  const [kind, setKind] = useState<PointFields["kind"]>(point?.kind ?? "point");
  const [title, setTitle] = useState(point?.kind === "pause" && point.title === "Pause" ? "" : (point?.title ?? ""));
  const [owner, setOwner] = useState(point?.owner_id ? String(point.owner_id) : "");
  const [duration, setDuration] = useState(point?.duration_minutes ? String(point.duration_minutes) : "");
  const [errors, setErrors] = useState<{ e: Errors; n: number }>({ e: {}, n: 0 });
  const champTitre = useRef<HTMLInputElement>(null);
  const champDuree = useRef<HTMLInputElement>(null);
  const ident = point ? `point-${point.id}` : "point-nouveau";

  useEffect(() => champTitre.current?.focus(), []);
  useEffect(() => {
    if (errors.e.title) champTitre.current?.focus();
    else if (errors.e.duration) champDuree.current?.focus();
  }, [errors]);

  const envoyer = (ev: FormEvent) => {
    ev.preventDefault();
    if (enCours) return;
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
    const champs: PointFields = { kind, title: t, owner_id: kind === "point" && owner ? Number(owner) : null, duration_minutes: d ? Number(d) : null };
    const fini = () => {
      const libelle = t || "Pause";
      if (!point) {
        setTitle("");
        setDuration("");
        setOwner("");
        champTitre.current?.focus();
      }
      onDone(libelle);
    };
    const echec = (x: unknown) => {
      if (x instanceof ApiError && x.code === "invalid") setErrors((y) => ({ e: { title: "Ce point n'a pas pu être enregistré : vérifie le titre, la durée et le porteur." }, n: y.n + 1 }));
      else feedback.fail(x);
    };
    if (point) modifier.mutate({ pointId: point.id, ...champs }, { onSuccess: fini, onError: echec });
    else ajouter.mutate(champs, { onSuccess: fini, onError: echec });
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
      onSubmit={envoyer}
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
      <div className={`${etiquette} col-span-full`}>
        <label htmlFor={`${ident}-title`}>{kind === "point" ? "Titre du point" : "Titre de la pause (optionnel)"}</label>
        <input id={`${ident}-title`} ref={champTitre} value={title} onChange={(e) => setTitle(e.target.value)} maxLength={500} autoComplete="off" className={champ} {...err("title")} />
        {message("title")}
      </div>
      {kind === "point" && (
        <div className={etiquette}>
          <span aria-hidden="true">Porteur (optionnel)</span>
          <ListeCherchable
            etiquette="Porteur (optionnel)"
            options={[{ valeur: "", libelle: "Personne" }, ...m.owner_options.map((o) => ({ valeur: String(o.id), libelle: o.name }))]}
            valeur={owner}
            onChoisir={setOwner}
            testId="point-owner"
          />
        </div>
      )}
      <div className={etiquette}>
        <label htmlFor={`${ident}-duration`}>Durée (min)</label>
        <input id={`${ident}-duration`} ref={champDuree} inputMode="numeric" value={duration} onChange={(e) => setDuration(e.target.value)} autoComplete="off" className={champ} {...err("duration")} />
        {message("duration")}
      </div>
      <div className="col-span-full flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={enCours || undefined} className={`${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {enCours ? "Enregistrement…" : point ? "Enregistrer" : "Ajouter"}
        </button>
        <button type="button" onClick={() => onDone(null)} className={`${bouton} border border-encre/14 bg-white text-encre-douce`}>
          {point ? "Annuler" : "Fermer"}
        </button>
        {point && onAskRemove && (
          <button type="button" data-focus={`${point.id}-remove`} onClick={onAskRemove} className={`${bouton} border-2 border-alerte bg-white text-alerte`}>
            Supprimer <span className="sr-only">« {point.title} »</span>
          </button>
        )}
      </div>
    </form>
  );
}
