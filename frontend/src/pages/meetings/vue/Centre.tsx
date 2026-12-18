import { useEffect, useId, useRef, useState } from "react";
import { useEditPoint, usePostponePoint, useSaveMyNote, useSavePointNote, type AgendaPoint, type MeetingPage } from "../../../api/meetings";
import { useAlertText } from "../../../lib/announce";
import { Visage } from "./Visage";
import { EditeurDocument, type EditeurHandle } from "../../messagerie/EditeurRiche";
import { focus } from "../../academy/CadreAcademy";
import { refusal, type Feedback } from "../Common";
import { Chrono } from "./Chrono";
import { CarteSlides } from "./Slides";
import { debutsVivants, duree, heure } from "./calculs";

// Le centre de la vue réunion : le point qu'on regarde (le point en cours, ou
// celui qu'on a choisi à gauche), en grand. Son chrono, qui le porte, sa
// description repliée à deux lignes, puis ses notes : « Notes du point »,
// partagées et écrites ensemble, et « Mes notes », pour soi. Au pied, pour les
// organisateurs : « Reporter » (à la prochaine réunion du même type) et le
// geste principal, « Traité » (ou « Pause terminée », ou « Passer à ce point »
// quand on regarde un autre point que celui en cours).

const DELAI = 1200;
const corps = (html: string) => (html.trim() ? html : "<p></p>");

export function Centre({
  m,
  point,
  numero,
  totalPoints,
  feedback,
  onTraite,
  onPasser,
  enCours,
  onTaches,
  onAfficherSlides,
}: {
  m: MeetingPage;
  point: AgendaPoint | null;
  numero: number | null;
  totalPoints: number;
  feedback: Feedback;
  onTraite: () => void;
  onPasser: (p: AgendaPoint) => void;
  enCours: boolean;
  // Phone: the drawer's bar gives way to a « Tâches » button in this footer.
  onTaches: () => void;
  onAfficherSlides: () => void;
}) {
  const [onglet, setOnglet] = useState<"partage" | "moi">("partage");
  const [deplie, setDeplie] = useState(false);
  const allonger = useEditPoint(m.id);
  const reporter = usePostponePoint(m.id);
  const organise = m.can_organize;
  useEffect(() => setDeplie(false), [point?.id]);

  if (!point) {
    return (
      <div className="flex h-full flex-col items-center justify-center gap-2 px-6 text-center" data-testid="focus-centre-empty">
        <p className="m-0 text-xl font-black text-encre">Pas encore de point à l'ordre du jour</p>
        <p className="m-0 text-texte-discret">Ajoute un point à gauche, ou prends tes notes dans « Mes notes ».</p>
      </div>
    );
  }

  const courant = point.state === "current";
  const fait = point.state === "covered";
  const pause = point.kind === "pause";
  const debut = debutsVivants(m.starts_at, m.agenda, Date.now()).get(point.id);
  const sur = pause
    ? `Pause${fait ? " · terminée" : courant ? " · en cours" : ""}`
    : `Point ${numero ?? "?"} sur ${totalPoints}${fait ? " · traité" : courant ? " · en cours" : " · à venir"}`;
  const prevu = [point.duration_minutes ? `prévu ${duree(point.duration_minutes)}` : null, debut ? `${courant ? "· commencé à" : "à partir de"} ${heure(debut)}` : null].filter(Boolean).join(" ");
  const reportable = organise && !pause && !fait && Boolean(m.proposals?.postpone_to) && !point.postponed_to;

  const plus5 = () => {
    if (allonger.isPending) return;
    allonger.mutate(
      { pointId: point.id, duration_minutes: (point.duration_minutes ?? 0) + 5 },
      { onSuccess: () => feedback.announce(`« ${point.title} » : 5 minutes de plus.`), onError: (e) => feedback.announce(refusal(e)) },
    );
  };
  const reporterLePoint = () => {
    if (reporter.isPending) return;
    reporter.mutate(point.id, {
      onSuccess: () => feedback.announce(`« ${point.title} » part à la prochaine réunion, comme proposition.`),
      onError: (e) => feedback.announce(refusal(e)),
    });
  };

  return (
    <div className="flex min-h-full flex-col" data-testid="focus-centre" data-point={point.id}>
      <div className="flex-1 px-4 pt-5 pb-6 sm:px-8 lg:px-11 lg:pt-7">
        <div className="flex flex-wrap items-start justify-between gap-x-4 gap-y-3">
          <p className="m-0 pt-2.5 text-xs font-black uppercase tracking-[0.1em] text-texte-discret" data-testid="focus-eyebrow">
            {sur}
          </p>
          {courant && point.current_since && (
            <div className="hidden lg:block">
              <Chrono since={point.current_since} planned={point.duration_minutes} organise={organise} onPlus5={plus5} onSuivant={onTraite} />
            </div>
          )}
        </div>
        <h2 className={`m-0 mt-2 font-black leading-[1.08] tracking-[-0.02em] text-encre ${pause ? "text-[30px] sm:text-[34px]" : "text-[30px] sm:text-[40px]"}`} data-testid="focus-point-title">
          {point.title || "Pause"}
        </h2>
        {courant && point.current_since && (
          <div className="mt-3 lg:hidden">
            <Chrono since={point.current_since} planned={point.duration_minutes} organise={organise} onPlus5={plus5} onSuivant={onTraite} compact debut />
          </div>
        )}
        {(point.owner || prevu) && (
          <p className="m-0 mt-3 flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-texte-discret">
            {point.owner && (
              <span className="inline-flex items-center gap-2">
                <Visage name={point.owner} size={24} />
                <span>
                  porté par <b className="text-encre">{point.owner}</b>
                </span>
              </span>
            )}
            {point.owner && prevu && <span aria-hidden="true" className="hidden sm:inline">·</span>}
            {prevu && <span>{prevu}</span>}
          </p>
        )}
        {point.postponed_to && (
          <p className="m-0 mt-3 inline-flex rounded-full bg-tuile-lavande px-3 py-1 text-sm font-bold text-prune">Reporté au {point.postponed_to.date}</p>
        )}
        {point.description_html && (
          <div className="mt-4 max-w-[70ch]">
            <div
              className={`rich-text text-[15px] leading-relaxed text-encre-douce ${deplie ? "" : "line-clamp-2"}`}
              dangerouslySetInnerHTML={{ __html: point.description_html }}
              data-testid="focus-description"
            />
            <button type="button" onClick={() => setDeplie((d) => !d)} aria-expanded={deplie} className={`mt-1 text-sm text-prune underline underline-offset-[3px] ${focus}`}>
              {deplie ? "Replier" : "Lire la suite"}
            </button>
          </div>
        )}

        {!pause && (point.slides || m.can_write) && (
          <div className="mt-5 max-w-[760px]">
            <CarteSlides m={m} point={point} feedback={feedback} onAfficher={onAfficherSlides} />
          </div>
        )}

        <div role="tablist" aria-label="Notes" className="mt-6 flex gap-1.5">
          {(
            [
              ["partage", pause ? "Notes de la pause" : "Notes du point"],
              ["moi", "Mes notes"],
            ] as const
          ).map(([cle, libelle]) => (
            <button
              key={cle}
              type="button"
              role="tab"
              aria-selected={onglet === cle}
              onClick={() => setOnglet(cle)}
              className={`h-9 rounded-full px-3.5 text-sm font-bold ${onglet === cle ? "bg-encre text-white" : "text-encre-douce hover:bg-encre/[0.06]"} ${focus}`}
            >
              {libelle}
            </button>
          ))}
        </div>
        <div className="mt-2.5" role="tabpanel">
          {onglet === "partage" ? <NotesDuPoint key={point.id} m={m} point={point} feedback={feedback} /> : <MesNotes m={m} feedback={feedback} />}
        </div>
      </div>

      {(
        <div className={`sticky bottom-0 z-[4] ${organise ? "flex" : "flex lg:hidden"} flex-none items-center gap-2.5 border-t border-encre/8 bg-canevas px-4 pt-3 pb-[max(12px,env(safe-area-inset-bottom))] sm:px-8 lg:z-[1] lg:border-transparent lg:px-11 lg:pt-3.5 lg:pb-[76px]`} data-testid="focus-footer">
          <button
            type="button"
            onClick={onTaches}
            className={`inline-flex h-11 flex-none items-center gap-2 rounded-full border-[1.5px] border-encre/20 bg-white px-4 text-[15px] font-bold text-encre lg:hidden ${focus}`}
            data-testid="focus-footer-tasks"
          >
            Tâches
            <span className="grid h-6 min-w-6 place-items-center rounded-full bg-point-miel px-1.5 text-xs font-black text-encre">{m.actions.length}</span>
          </button>
          <span className="flex-1" />
          {reportable && (
            <button
              type="button"
              onClick={reporterLePoint}
              aria-disabled={reporter.isPending || undefined}
              title={m.proposals?.postpone_to ?? undefined}
              className={`h-11 whitespace-nowrap rounded-full border-[1.5px] border-encre/20 bg-white px-[18px] text-[15px] font-bold text-encre hover:border-prune ${focus}`}
              data-testid="focus-postpone"
            >
              Reporter
            </button>
          )}
          {!organise ? null : courant ? (
            <button
              type="button"
              onClick={onTraite}
              aria-disabled={enCours || undefined}
              className={`h-11 whitespace-nowrap rounded-full bg-vert-action px-5 text-[15px] font-black text-white hover:bg-vert-action-fort aria-disabled:opacity-70 ${focus}`}
              data-testid="focus-done"
              aria-keyshortcuts="T"
            >
              {pause ? "Pause terminée" : "Traité"}
            </button>
          ) : !fait ? (
            <button
              type="button"
              onClick={() => onPasser(point)}
              aria-disabled={enCours || undefined}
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
function useAutosave(envoyer: (html: string) => Promise<unknown>, initial: string) {
  const envoye = useRef(initial);
  const courant = useRef(initial);
  const enVol = useRef(false);
  const timer = useRef<number | undefined>(undefined);
  const [etat, setEtat] = useState<"repos" | "modifie" | "envoi" | "enregistre">("repos");
  const [erreur, setErreur, cle] = useAlertText();
  const fn = useRef(envoyer);
  fn.current = envoyer;

  const flush = async () => {
    window.clearTimeout(timer.current);
    if (enVol.current || courant.current === envoye.current) return;
    enVol.current = true;
    setEtat("envoi");
    const html = courant.current;
    try {
      await fn.current(corps(html));
      envoye.current = html;
      setErreur(null);
      setEtat("enregistre");
    } catch (e) {
      setErreur(refusal(e));
      setEtat("modifie");
    } finally {
      enVol.current = false;
    }
  };
  const flushRef = useRef(flush);
  flushRef.current = flush;
  useEffect(() => () => void flushRef.current(), []);

  const surChange = (html: string) => {
    courant.current = html;
    setEtat("modifie");
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => void flushRef.current(), DELAI);
  };
  return { etat, erreur, cle, surChange };
}

function Statut({ etat, autres }: { etat: string; autres?: string }) {
  return (
    <span className="inline-flex items-center gap-1.5 text-xs text-texte-discret" data-testid="focus-note-status">
      <span className={`h-1.5 w-1.5 rounded-full ${etat === "modifie" || etat === "envoi" ? "bg-point-miel" : "bg-vert-action"}`} aria-hidden="true" />
      {etat === "envoi" ? "Enregistrement…" : etat === "modifie" ? "Modifié" : "Enregistré"}
      {autres && <> · {autres}</>}
    </span>
  );
}

export function NotesDuPoint({ m, point, feedback, pleine = false }: { m: MeetingPage; point: AgendaPoint; feedback: Feedback; pleine?: boolean }) {
  const save = useSavePointNote(m.id);
  const editeur = useRef<EditeurHandle>(null);
  const initial = useRef(point.note_source ?? "");
  const peut = Boolean(point.can_note);
  const { etat, erreur, cle, surChange } = useAutosave((html) => save.mutateAsync({ pointId: point.id, html, background: true }), initial.current);
  const id = useId();
  void feedback;
  if (!peut) {
    return point.note_html ? (
      <div className="rich-text rounded-2xl bg-white px-6 py-5 text-[16px] leading-relaxed shadow-carte-douce" dangerouslySetInnerHTML={{ __html: point.note_html }} />
    ) : (
      <p className="m-0 rounded-2xl bg-white px-6 py-5 text-texte-discret shadow-carte-douce">Pas encore de note sur ce point.</p>
    );
  }
  return (
    <div className={`flex flex-col gap-2 ${pleine ? "min-h-0 flex-1" : ""}`} data-testid="focus-point-notes">
      <div className={`focus-editeur min-w-0 ${pleine ? "flex min-h-0 flex-1 flex-col" : ""}`}>
        <EditeurDocument
          ref={editeur}
          id={`${id}-notes`}
          label={`Notes du point « ${point.title || "Pause"} »`}
          initial={initial.current}
          invalid={!!erreur}
          describedBy={erreur ? `${id}-erreur` : undefined}
          onChange={(html) => surChange(html)}
          hauteur="min-h-[260px] lg:min-h-[320px]"
        />
      </div>
      <div className="flex flex-none justify-end px-1">
        <Statut etat={etat} />
      </div>
      {erreur && (
        <p id={`${id}-erreur`} key={cle} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </div>
  );
}

export function MesNotes({ m, feedback, pleine = false }: { m: MeetingPage; feedback: Feedback; pleine?: boolean }) {
  const save = useSaveMyNote(m.id);
  const initial = useRef(m.my_note?.html ?? "");
  const { etat, erreur, cle, surChange } = useAutosave((html) => save.mutateAsync(html), initial.current);
  const id = useId();
  void feedback;
  return (
    <div className={`flex flex-col gap-2 ${pleine ? "min-h-0 flex-1" : ""}`} data-testid="focus-my-notes">
      <div className={`focus-editeur min-w-0 ${pleine ? "flex min-h-0 flex-1 flex-col" : ""}`}>
        <EditeurDocument
          id={`${id}-mes-notes`}
          label="Mes notes de la réunion"
          initial={initial.current}
          invalid={!!erreur}
          describedBy={erreur ? `${id}-erreur` : undefined}
          onChange={(html) => surChange(html)}
          hauteur="min-h-[260px] lg:min-h-[320px]"
        />
      </div>
      <div className="flex flex-none justify-end px-1">
        <Statut etat={etat} />
      </div>
      {erreur && (
        <p id={`${id}-erreur`} key={cle} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </div>
  );
}
