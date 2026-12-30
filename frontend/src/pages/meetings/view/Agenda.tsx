import { ScreenIcon } from "./Slides";
import { useId, useState, type DragEvent } from "react";
import type { AgendaPoint, MeetingPage } from "../../../api/meetings";
import { Modal } from "../../../ui/Modal";
import { Button } from "../../../ui/Button";
import { focus } from "../../academy/AcademyLayout";
import type { Feedback } from "../Common";
import { QuickAddition } from "../MeetingAgenda";
import { MeetingLastTime } from "../MeetingLastTime";
import { MeetingTriage, tasksToSort } from "../MeetingTriage";
import { MeetingProposals } from "../MeetingProposals";
import { useNow } from "./Timer";
import { budget, move, duration, plannedEnd, hour, firstName, finished } from "./calculations";

// La colonne de gauche : l'ordre du jour de la réunion EN COURS. Les points
// traités et les pauses confirmées tombent dans une zone repliée en haut
// (« Terminés · 2 points, 1 pause ») : la liste remonte petit à petit jusqu'à
// être vide. Les organisateurs réordonnent ce qui reste à venir au glisser.
// Au pied : ajouter un point, les propositions en attente, la dernière fois.

const HATCHING = "repeating-linear-gradient(45deg,#d9d6e4 0 3px,#efeae0 3px 6px)";
const YOUR_SEGMENT = { fait: "#3d7d42", courant: "#e8b93a", avenir: "#d9d6e4", pause: HATCHING } as const;

export function Agenda({
  m,
  agenda,
  nums,
  vu: seen,
  onSee,
  onMove,
  feedback,
}: {
  m: MeetingPage;
  agenda: AgendaPoint[];
  nums: Map<number, number>;
  vu: number | null;
  onSee: (p: AgendaPoint) => void;
  onMove: (ids: number[]) => void;
  feedback: Feedback;
}) {
  const now = useNow(30_000);
  const [folded, setFolded] = useState(true);
  const [dragged, setDragged] = useState<number | null>(null);
  const [hover, setHover] = useState<number | null>(null);
  const [placed, set] = useState<{ id: number; n: number } | null>(null);
  const [modal, setModal] = useState<"ajout" | "propositions" | "tri" | "passe" | null>(null);
  const finishedId = useId();
  const organized = m.can_organize;

  const done = agenda.filter(finished);
  const remaining = agenda.filter((p) => !finished(p));
  const segments = budget(agenda);
  const forecast = plannedEnd(m, now);
  const toSort = tasksToSort(m);
  const proposals = m.proposals?.items.filter((i) => !i.refused).length ?? 0;

  // La zone « Terminés » sautille quand un point y tombe.
  const [jump, setJump] = useState(0);
  const [before, setBefore] = useState(done.length);
  if (before !== done.length) {
    if (done.length > before) setJump((n) => n + 1);
    setBefore(done.length);
  }

  const drop = (target: AgendaPoint) => {
    const source = dragged;
    setDragged(null);
    setHover(null);
    if (source == null || source === target.id) return;
    const ids = agenda.map((p) => p.id);
    const fresh = move(ids, ids.indexOf(source), ids.indexOf(target.id));
    onMove(fresh);
    set((x) => ({ id: source, n: (x?.n ?? 0) + 1 }));
    const p = agenda.find((x) => x.id === source);
    feedback.announce(`« ${p?.title || "Pause"} » déplacé.`);
  };

  // Au clavier : Alt + flèche monte ou descend la ligne parmi celles à venir.
  const toKeyboard = (p: AgendaPoint, direction: -1 | 1) => {
    const upcoming = agenda.filter((x) => x.state === "pending" || x.state === "pause");
    const i = upcoming.findIndex((x) => x.id === p.id);
    const neighbour = upcoming[i + direction];
    if (i < 0 || !neighbour) return;
    const ids = agenda.map((x) => x.id);
    onMove(move(ids, ids.indexOf(p.id), ids.indexOf(neighbour.id)));
    feedback.announce(`« ${p.title || "Pause"} » ${direction < 0 ? "monte" : "descend"} d'un cran.`);
  };

  return (
    <nav aria-label="Ordre du jour" className="px-3.5 pt-5 pb-28 lg:pr-3.5 lg:pl-[18px]" data-testid="focus-agenda">
      <div className="flex items-baseline justify-between px-2">
        <h2 className="m-0 text-xs font-black uppercase tracking-[0.1em] text-texte-discret">Ordre du jour</h2>
      </div>
      {segments.length > 0 && (
        <div className="mx-2 mt-3 mb-1 flex h-1.5 gap-[3px]" aria-hidden="true" data-testid="focus-budget">
          {segments.map((s) => (
            <span key={s.id} className="rounded-[3px]" style={{ flex: `${s.poids} 1 0`, background: YOUR_SEGMENT[s.ton] }} />
          ))}
        </div>
      )}
      {forecast && (
        <p className="m-0 mx-2 mb-3.5 text-xs text-texte-discret" data-testid="focus-planned-end">
          Fin prévue {hour(forecast.fin)}
          {forecast.decalage != null && forecast.decalage > 0 && (
            <b className={forecast.decalage > 5 ? "text-ton-erreur" : "text-ton-attention"}> (+{duration(forecast.decalage)})</b>
          )}
        </p>
      )}

      {done.length > 0 && (
        <div className="mb-2">
          <button
            type="button"
            onClick={() => setFolded((r) => !r)}
            aria-expanded={!folded}
            aria-controls={finishedId}
            key={jump}
            className={`flex w-full items-center gap-3 rounded-xl bg-[#f0ece3] px-2.5 py-2 text-left text-[13px] font-bold text-encre-douce hover:bg-[#efeae0] ${jump ? "motion-safe:animate-[rebond-termines_.6s_ease-out]" : ""} ${focus}`}
            data-testid="focus-done-toggle"
          >
            <span className="grid h-[22px] w-[22px] flex-none place-items-center rounded-full bg-vert-action text-xs font-black text-white" aria-hidden="true">
              ✓
            </span>
            <span className="min-w-0 flex-1 truncate">Terminés</span>
            <svg className={`flex-none text-texte-discret transition-transform ${folded ? "" : "rotate-180"}`} width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <path d="m6 9 6 6 6-6" />
            </svg>
          </button>
          <ol id={finishedId} hidden={folded} className="m-0 mt-1 flex list-none flex-col gap-px border-b border-encre/9 p-0 pb-1.5" data-testid="focus-done-list">
            {done.map((p) => (
              <li key={p.id}>
                <button
                  type="button"
                  onClick={() => onSee(p)}
                  aria-current={seen === p.id ? "true" : undefined}
                  className={`flex w-full items-center gap-3 rounded-[10px] px-2.5 py-1.5 text-left hover:bg-[#efeae0] aria-[current=true]:bg-tuile-lavande ${focus}`}
                >
                  <span className="w-[22px] flex-none text-center text-[13px] font-black text-vert-action" aria-hidden="true">
                    ✓
                  </span>
                  <span className="min-w-0 flex-1 truncate text-[13px] text-texte-discret">{p.title || "Pause"}</span>
                </button>
              </li>
            ))}
          </ol>
        </div>
      )}

      {remaining.length === 0 && agenda.length > 0 && (
        <p className="m-0 rounded-xl bg-fond-vide px-3 py-4 text-sm text-texte-discret" data-testid="focus-agenda-empty">
          Tout l'ordre du jour est traité.
        </p>
      )}
      {agenda.length === 0 && (
        <p className="m-0 rounded-xl bg-fond-vide px-3 py-4 text-sm text-texte-discret">Pas encore de point à l'ordre du jour.</p>
      )}

      <ol className="m-0 flex list-none flex-col gap-0.5 p-0" data-testid="focus-agenda-list">
        {remaining.map((p) => {
          const current = p.state === "current";
          const movable = organized && !current;
          const sees = seen === p.id;
          const before = dragged != null && hover === p.id && dragged !== p.id ? (agenda.findIndex((x) => x.id === dragged) > agenda.findIndex((x) => x.id === p.id) ? "haut" : "bas") : null;
          const meta = [p.duration_minutes ? duration(p.duration_minutes) : null, p.owner ? firstName(p.owner) : null]
            .filter(Boolean)
            .join(" · ");
          return (
            <li
              key={p.id}
              className={`group relative rounded-xl ${dragged === p.id ? "opacity-40" : ""} ${before === "haut" ? "shadow-[0_-3px_0_0_var(--color-prune)]" : before === "bas" ? "shadow-[0_3px_0_0_var(--color-prune)]" : ""} ${placed?.id === p.id ? "motion-safe:animate-[pose-ligne_.9s_ease-out]" : ""}`}
              draggable={movable}
              onDragStart={(e: DragEvent) => {
                if (!movable) return;
                e.dataTransfer.effectAllowed = "move";
                e.dataTransfer.setData("text/plain", String(p.id));
                setDragged(p.id);
              }}
              onDragOver={(e: DragEvent) => {
                if (!movable || dragged == null) return;
                e.preventDefault();
                if (hover !== p.id) setHover(p.id);
              }}
              onDrop={(e: DragEvent) => {
                if (!movable) return;
                e.preventDefault();
                drop(p);
              }}
              onDragEnd={() => {
                setDragged(null);
                setHover(null);
              }}
              data-testid="focus-agenda-row"
              data-state={p.state}
            >
              {movable && (
                <span aria-hidden="true" title="Glisser pour déplacer" className="absolute top-3 -left-3 grid h-[18px] w-3 cursor-grab place-items-center text-filet-champ opacity-0 group-focus-within:opacity-100 group-hover:opacity-100">
                  <svg width="10" height="16" viewBox="0 0 10 16" fill="currentColor">
                    <circle cx="2.5" cy="3" r="1.4" />
                    <circle cx="7.5" cy="3" r="1.4" />
                    <circle cx="2.5" cy="8" r="1.4" />
                    <circle cx="7.5" cy="8" r="1.4" />
                    <circle cx="2.5" cy="13" r="1.4" />
                    <circle cx="7.5" cy="13" r="1.4" />
                  </svg>
                </span>
              )}
              <button
                type="button"
                onClick={() => onSee(p)}
                onKeyDown={(e) => {
                  if (!movable || !e.altKey) return;
                  if (e.key === "ArrowUp" || e.key === "ArrowDown") {
                    e.preventDefault();
                    toKeyboard(p, e.key === "ArrowUp" ? -1 : 1);
                  }
                }}
                aria-current={current ? "step" : sees ? "true" : undefined}
                aria-describedby={movable ? `${finishedId}-aide` : undefined}
                className={`flex w-full items-start gap-3 rounded-xl px-2.5 py-[9px] text-left ${current ? "bg-tuile-ble" : sees ? "bg-tuile-lavande" : "hover:bg-[#efeae0]"} ${focus}`}
              >
                {p.kind === "pause" ? (
                  <span className="mt-px grid h-[22px] w-[22px] flex-none place-items-center text-filet-champ" aria-hidden="true">
                    <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
                      <path d="M4 9h12v5a5 5 0 0 1-5 5H9a5 5 0 0 1-5-5zM16 10h2a2 2 0 0 1 0 4h-2M8 3v3M12 3v3" />
                    </svg>
                  </span>
                ) : (
                  <span
                    className={`mt-px grid h-[22px] w-[22px] flex-none place-items-center rounded-full text-xs font-black ${current ? "bg-point-miel text-encre" : "border-[1.5px] border-encre/25 text-texte-discret"}`}
                    aria-hidden="true"
                  >
                    {nums.get(p.id)}
                  </span>
                )}
                <span className="flex min-w-0 flex-1 flex-col gap-0.5">
                  <span className={`line-clamp-2 text-sm leading-[1.3] ${p.kind === "pause" ? "text-texte-discret" : current ? "font-black text-encre" : "font-bold text-encre"}`}>
                    {p.kind === "point" && <span className="sr-only">Point {nums.get(p.id)} : </span>}
                    {p.title || "Pause"}
                  </span>
                  {(meta || current) && (
                    <span className="flex items-center gap-1.5 text-xs text-texte-discret">
                      {meta}
                      {current && <>{meta ? " · " : ""}en cours</>}
                      {p.slides && (
                        <span title="Slides jointes" className="inline-flex text-prune">
                          <ScreenIcon taille={14} />
                          <span className="sr-only">, slides jointes</span>
                        </span>
                      )}
                    </span>
                  )}
                </span>
              </button>
            </li>
          );
        })}
      </ol>
      {organized && (
        <p id={`${finishedId}-aide`} className="sr-only">
          Alt et flèche haut ou bas pour déplacer ce point.
        </p>
      )}

      <div className="mt-4 flex flex-col gap-1.5 px-2">
        {organized && (
          <button
            type="button"
            onClick={() => setModal("ajout")}
            className={`h-10 rounded-xl border-[1.5px] border-dashed border-encre/22 bg-transparent px-3 text-left text-sm font-bold text-encre-douce hover:border-prune hover:text-prune ${focus}`}
            data-testid="focus-add-point"
          >
            + Ajouter un point ou une pause
          </button>
        )}
        {m.proposals && (proposals > 0 || m.proposals.can_propose) && (
          <button
            type="button"
            onClick={() => setModal("propositions")}
            className={`flex h-10 items-center justify-between rounded-xl bg-tuile-lavande px-3 text-sm font-bold text-encre hover:bg-[#dcd8ee] ${focus}`}
            data-testid="focus-proposals"
          >
            {proposals > 0 ? "Propositions en attente" : "Proposer un point"}
            {proposals > 0 && <span className="rounded-full bg-white px-2 py-0.5 text-xs">{proposals}</span>}
          </button>
        )}
        {toSort > 0 && (
          <button
            type="button"
            onClick={() => setModal("tri")}
            aria-haspopup="dialog"
            className={`flex h-10 items-center justify-between rounded-xl bg-tuile-ble px-3 text-sm font-bold text-encre hover:bg-[#f3e2ad] ${focus}`}
            data-testid="focus-triage"
          >
            Tâches à trier
            <span className="rounded-full bg-white px-2 py-0.5 text-xs">{toSort}</span>
          </button>
        )}
        {m.last_time && (
          <button
            type="button"
            onClick={() => setModal("passe")}
            aria-haspopup="dialog"
            className={`px-1 py-1.5 text-left text-[13px] text-prune underline underline-offset-[3px] hover:text-encre ${focus}`}
            data-testid="focus-last-time"
          >
            La dernière fois : {m.last_time.previous.label}
          </button>
        )}
      </div>

      {modal === "ajout" && (
        <Modal titleId="focus-ajout-titre" onClose={() => setModal(null)} barre={<CloseBar title={m.title} onClose={() => setModal(null)} />}>
          <h2 id="focus-ajout-titre" className="m-0 mb-4 text-xl font-black">
            Ajouter un point ou une pause
          </h2>
          <div className="pb-6">
            <QuickAddition m={m} feedback={feedback} onClose={() => setModal(null)} />
          </div>
        </Modal>
      )}
      {modal === "propositions" && (
        <Modal titleId="meeting-proposals" onClose={() => setModal(null)} barre={<CloseBar title={m.title} onClose={() => setModal(null)} />}>
          <div className="pb-6">
            <MeetingProposals m={m} feedback={feedback} />
          </div>
        </Modal>
      )}
      {modal === "tri" && (
        <Modal titleId="meeting-triage" onClose={() => setModal(null)} barre={<CloseBar title={m.title} onClose={() => setModal(null)} />}>
          <div className="pb-6">
            <MeetingTriage m={m} feedback={feedback} whole />
          </div>
        </Modal>
      )}
      {modal === "passe" && (
        <Modal titleId="focus-passe-titre" onClose={() => setModal(null)} barre={<CloseBar title={m.title} onClose={() => setModal(null)} />}>
          <h2 id="focus-passe-titre" className="sr-only">
            La dernière fois
          </h2>
          <div className="pb-6">
            <MeetingLastTime m={m} unfolded />
          </div>
        </Modal>
      )}
    </nav>
  );
}

// The bar of this column's windows: which meeting is behind, and a way out
// that a phone can reach (there, the window covers the whole screen).
function CloseBar({ title, onClose }: { title: string; onClose: () => void }) {
  return (
    <div className="flex items-center justify-between gap-3 px-4 py-2.5 sm:px-7 sm:py-3">
      <p className="m-0 min-w-0 truncate text-secondaire font-bold text-texte-discret">{title}</p>
      <Button onClick={onClose}>Fermer</Button>
    </div>
  );
}
