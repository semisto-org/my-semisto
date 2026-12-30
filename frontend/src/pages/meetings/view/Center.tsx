import { useEffect, useId, useRef, useState } from "react";
import { useEditPoint, usePostponePoint, useSaveMyNote, useSavePointNote, type AgendaPoint, type MeetingPage } from "../../../api/meetings";
import { useAlertText } from "../../../lib/announce";
import { Face } from "./Face";
import { useMe } from "../../../api/me";
import { CollabEditor } from "../../../collab/CollabEditor";
import { DocumentEditor } from "../../messaging/RichEditor";
import { focus } from "../../academy/AcademyLayout";
import { refusal, type Feedback } from "../Common";
import { Timer } from "./Timer";
import { SlideCard } from "./Slides";
import { liveStarts, duration, hour } from "./calculations";
import { currentNow } from "../../../lib/clock";

// Le centre de la vue réunion : le point qu'on regarde (le point en cours, ou
// celui qu'on a choisi à gauche), en grand. Son chrono, qui le porte, sa
// description repliée à deux lignes, puis ses notes : « Notes du point »,
// partagées et écrites ensemble, et « Mes notes », pour soi. Au pied, pour les
// organisateurs : « Reporter » (à la prochaine réunion du même type) et le
// geste principal, « Traité » (ou « Pause terminée », ou « Passer à ce point »
// quand on regarde un autre point que celui en cours).

const DELAY = 1200;
const body = (html: string) => (html.trim() ? html : "<p></p>");

export function Center({
  m,
  point,
  numero: number,
  totalPoints,
  feedback,
  onProcessed,
  onPass,
  inProgress,
  onTasks,
  onShowSlides,
}: {
  m: MeetingPage;
  point: AgendaPoint | null;
  numero: number | null;
  totalPoints: number;
  feedback: Feedback;
  onProcessed: () => void;
  onPass: (p: AgendaPoint) => void;
  inProgress: boolean;
  // Phone: the drawer's bar gives way to a « Tâches » button in this footer.
  onTasks: () => void;
  onShowSlides: () => void;
}) {
  const [tab, setTab] = useState<"partage" | "moi">("partage");
  const [unfolded, setUnfolded] = useState(false);
  const extend = useEditPoint(m.id);
  const postpone = usePostponePoint(m.id);
  const organized = m.can_organize;
  useEffect(() => setUnfolded(false), [point?.id]);

  if (!point) {
    return (
      <div className="flex h-full flex-col items-center justify-center gap-2 px-6 text-center" data-testid="focus-centre-empty">
        <p className="m-0 text-xl font-black text-encre">Pas encore de point à l'ordre du jour</p>
        <p className="m-0 text-texte-discret">Ajoute un point à gauche, ou prends tes notes dans « Mes notes ».</p>
      </div>
    );
  }

  const current = point.state === "current";
  const done = point.state === "covered";
  const pause = point.kind === "pause";
  const start = liveStarts(m.starts_at, m.agenda, currentNow()).get(point.id);
  const on = pause
    ? `Pause${done ? " · terminée" : current ? " · en cours" : ""}`
    : `Point ${number ?? "?"} sur ${totalPoints}${done ? " · traité" : current ? " · en cours" : " · à venir"}`;
  const planned = [point.duration_minutes ? `prévu ${duration(point.duration_minutes)}` : null, start ? `${current ? "· commencé à" : "à partir de"} ${hour(start)}` : null].filter(Boolean).join(" ");
  const postponable = organized && !pause && !done && Boolean(m.proposals?.postpone_to) && !point.postponed_to;

  const more5 = () => {
    if (extend.isPending) return;
    extend.mutate(
      { pointId: point.id, duration_minutes: (point.duration_minutes ?? 0) + 5 },
      { onSuccess: () => feedback.announce(`« ${point.title} » : 5 minutes de plus.`), onError: (e) => feedback.announce(refusal(e)) },
    );
  };
  const postponePoint = () => {
    if (postpone.isPending) return;
    postpone.mutate(point.id, {
      onSuccess: () => feedback.announce(`« ${point.title} » part à la prochaine réunion, comme proposition.`),
      onError: (e) => feedback.announce(refusal(e)),
    });
  };

  return (
    <div className="flex min-h-full flex-col" data-testid="focus-centre" data-point={point.id}>
      <div className="flex-1 px-4 pt-5 pb-6 sm:px-8 lg:px-11 lg:pt-7">
        <div className="flex flex-wrap items-start justify-between gap-x-4 gap-y-3">
          <p className="m-0 pt-2.5 text-xs font-black uppercase tracking-[0.1em] text-texte-discret" data-testid="focus-eyebrow">
            {on}
          </p>
          {current && point.current_since && (
            <div className="hidden lg:block">
              <Timer since={point.current_since} planned={point.duration_minutes} organized={organized} onMore5={more5} onNext={onProcessed} />
            </div>
          )}
        </div>
        <h2 className={`m-0 mt-2 font-black leading-[1.08] tracking-[-0.02em] text-encre ${pause ? "text-[30px] sm:text-[34px]" : "text-[30px] sm:text-[40px]"}`} data-testid="focus-point-title">
          {point.title || "Pause"}
        </h2>
        {current && point.current_since && (
          <div className="mt-3 lg:hidden">
            <Timer since={point.current_since} planned={point.duration_minutes} organized={organized} onMore5={more5} onNext={onProcessed} compact debut />
          </div>
        )}
        {(point.owner || planned) && (
          <p className="m-0 mt-3 flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-texte-discret">
            {point.owner && (
              <span className="inline-flex items-center gap-2">
                <Face name={point.owner} size={24} />
                <span>
                  porté par <b className="text-encre">{point.owner}</b>
                </span>
              </span>
            )}
            {point.owner && planned && <span aria-hidden="true" className="hidden sm:inline">·</span>}
            {planned && <span>{planned}</span>}
          </p>
        )}
        {point.postponed_to && (
          <p className="m-0 mt-3 inline-flex rounded-full bg-tuile-lavande px-3 py-1 text-sm font-bold text-prune">Reporté au {point.postponed_to.date}</p>
        )}
        {point.description_html && (
          <div className="mt-4 max-w-[70ch]">
            <div
              className={`rich-text text-[15px] leading-relaxed text-encre-douce ${unfolded ? "" : "line-clamp-2"}`}
              dangerouslySetInnerHTML={{ __html: point.description_html }}
              data-testid="focus-description"
            />
            <button type="button" onClick={() => setUnfolded((d) => !d)} aria-expanded={unfolded} className={`mt-1 text-sm text-prune underline underline-offset-[3px] ${focus}`}>
              {unfolded ? "Replier" : "Lire la suite"}
            </button>
          </div>
        )}

        {!pause && (point.slides || m.can_write) && (
          <div className="mt-5 max-w-[760px]">
            <SlideCard m={m} point={point} feedback={feedback} onShow={onShowSlides} />
          </div>
        )}

        <div role="tablist" aria-label="Notes" className="mt-6 flex gap-1.5">
          {(
            [
              ["partage", pause ? "Notes de la pause" : "Notes du point"],
              ["moi", "Mes notes"],
            ] as const
          ).map(([key, label]) => (
            <button
              key={key}
              type="button"
              role="tab"
              aria-selected={tab === key}
              onClick={() => setTab(key)}
              className={`h-9 rounded-full px-3.5 text-sm font-bold ${tab === key ? "bg-encre text-white" : "text-encre-douce hover:bg-encre/[0.06]"} ${focus}`}
            >
              {label}
            </button>
          ))}
        </div>
        <div className="mt-2.5" role="tabpanel">
          {tab === "partage" ? <PointNotes key={point.id} m={m} point={point} feedback={feedback} /> : <MyNotes m={m} feedback={feedback} />}
        </div>
      </div>

      {(
        <div className={`sticky bottom-0 z-[4] ${organized ? "flex" : "flex lg:hidden"} flex-none items-center gap-2.5 border-t border-encre/8 bg-canevas px-4 pt-3 pb-[max(12px,env(safe-area-inset-bottom))] sm:px-8 lg:z-[1] lg:border-transparent lg:px-11 lg:pt-3.5 lg:pb-[76px]`} data-testid="focus-footer">
          <button
            type="button"
            onClick={onTasks}
            className={`inline-flex h-11 flex-none items-center gap-2 rounded-full border-[1.5px] border-encre/20 bg-white px-4 text-[15px] font-bold text-encre lg:hidden ${focus}`}
            data-testid="focus-footer-tasks"
          >
            Tâches
            <span className="grid h-6 min-w-6 place-items-center rounded-full bg-point-miel px-1.5 text-xs font-black text-encre">{m.actions.length}</span>
          </button>
          <span className="flex-1" />
          {postponable && (
            <button
              type="button"
              onClick={postponePoint}
              aria-disabled={postpone.isPending || undefined}
              title={m.proposals?.postpone_to ?? undefined}
              className={`h-11 whitespace-nowrap rounded-full border-[1.5px] border-encre/20 bg-white px-[18px] text-[15px] font-bold text-encre hover:border-prune ${focus}`}
              data-testid="focus-postpone"
            >
              Reporter
            </button>
          )}
          {!organized ? null : current ? (
            <button
              type="button"
              onClick={onProcessed}
              aria-disabled={inProgress || undefined}
              className={`h-11 whitespace-nowrap rounded-full bg-vert-action px-5 text-[15px] font-black text-white hover:bg-vert-action-fort aria-disabled:opacity-70 ${focus}`}
              data-testid="focus-done"
              aria-keyshortcuts="T"
            >
              {pause ? "Pause terminée" : "Traité"}
            </button>
          ) : !done ? (
            <button
              type="button"
              onClick={() => onPass(point)}
              aria-disabled={inProgress || undefined}
              className={`h-11 whitespace-nowrap rounded-full bg-encre px-5 text-[15px] font-black text-white hover:bg-encre-douce aria-disabled:opacity-70 ${focus}`}
              data-testid="focus-go"
            >
              Passer à ce point
            </button>
          ) : null}
        </div>
      )}
    </div>
  );
}

// L'enregistrement au fil de la frappe : 1,2 s après la dernière touche, et au
// départ (changer de point, quitter la vue). Un seul envoi à la fois.
function useAutosave(send: (html: string) => Promise<unknown>, initial: string) {
  const sent = useRef(initial);
  const current = useRef(initial);
  const inFlight = useRef(false);
  const timer = useRef<number | undefined>(undefined);
  const [state, setState] = useState<"repos" | "modifie" | "envoi" | "enregistre">("repos");
  const [error, setError, key] = useAlertText();
  const fn = useRef(send);
  fn.current = send;

  const flush = async () => {
    window.clearTimeout(timer.current);
    if (inFlight.current || current.current === sent.current) return;
    inFlight.current = true;
    setState("envoi");
    const html = current.current;
    try {
      await fn.current(body(html));
      sent.current = html;
      setError(null);
      setState("enregistre");
    } catch (e) {
      setError(refusal(e));
      setState("modifie");
    } finally {
      inFlight.current = false;
    }
  };
  const flushRef = useRef(flush);
  flushRef.current = flush;
  useEffect(() => () => void flushRef.current(), []);

  const onChange = (html: string) => {
    current.current = html;
    setState("modifie");
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => void flushRef.current(), DELAY);
  };
  return { etat: state, erreur: error, cle: key, onChange };
}

function Status({ etat: state, autres: other }: { etat: string; autres?: string }) {
  return (
    <span className="inline-flex items-center gap-1.5 text-xs text-texte-discret" data-testid="focus-note-status">
      <span className={`h-1.5 w-1.5 rounded-full ${state === "modifie" || state === "envoi" ? "bg-point-miel" : "bg-vert-action"}`} aria-hidden="true" />
      {state === "envoi" ? "Enregistrement…" : state === "modifie" ? "Modifié" : "Enregistré"}
      {other && <> · {other}</>}
    </span>
  );
}

// The point's notes are ONE shared document (Michael, 2026-12-19: on the
// Semisto Day, each participant only saw their own typing). Same co-editing
// as the Bibliothèque documents: Yjs over CollabDocChannel (subject
// AgendaItem), live cursors, and the HTML copy saved on the note for the
// minutes, the agenda line and the API.
export function PointNotes({ m, point, feedback, full = false }: { m: MeetingPage; point: AgendaPoint; feedback: Feedback; full?: boolean }) {
  const save = useSavePointNote(m.id);
  const me = useMe().data;
  const can = Boolean(point.can_note);
  void feedback;
  if (!can || !me) {
    return point.note_html ? (
      <div className="rich-text rounded-2xl bg-white px-6 py-5 text-[16px] leading-relaxed shadow-carte-douce" dangerouslySetInnerHTML={{ __html: point.note_html }} />
    ) : (
      <p className="m-0 rounded-2xl bg-white px-6 py-5 text-texte-discret shadow-carte-douce">Pas encore de note sur ce point.</p>
    );
  }
  return (
    <div className={`focus-notes-collab flex flex-col ${full ? "min-h-0 flex-1" : ""}`} data-testid="focus-point-notes">
      <CollabEditor
        key={point.id}
        subjectType="AgendaItem"
        subjectId={point.id}
        recordingId={m.id}
        user={{ id: me.id, name: me.name }}
        writable={can}
        initialHtml={point.note_html ?? null}
        placeholder=""
        label={`Notes du point « ${point.title || "Pause"} »`}
        full={full}
        enregistrer={(html, background) => save.mutateAsync({ pointId: point.id, html, background })}
      />
    </div>
  );
}

export function MyNotes({ m, feedback, full = false }: { m: MeetingPage; feedback: Feedback; full?: boolean }) {
  const save = useSaveMyNote(m.id);
  const initial = useRef(m.my_note?.html ?? "");
  const { etat: state, erreur: error, cle: key, onChange } = useAutosave((html) => save.mutateAsync(html), initial.current);
  const id = useId();
  void feedback;
  return (
    <div className={`flex flex-col gap-2 ${full ? "min-h-0 flex-1" : ""}`} data-testid="focus-my-notes">
      <div className={`focus-editeur min-w-0 ${full ? "flex min-h-0 flex-1 flex-col" : ""}`}>
        <DocumentEditor
          id={`${id}-mes-notes`}
          label="Mes notes de la réunion"
          initial={initial.current}
          invalid={!!error}
          describedBy={error ? `${id}-erreur` : undefined}
          onChange={(html) => onChange(html)}
          hauteur="min-h-[260px] lg:min-h-[320px]"
        />
      </div>
      <div className="flex flex-none justify-end px-1">
        <Status etat={state} />
      </div>
      {error && (
        <p id={`${id}-erreur`} key={key} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}
