import { useState, type ReactNode } from "react";
import { useAskNova, useEndMeeting, usePostponePoint, type MeetingPage } from "../../../api/meetings";
import { Faces } from "./Face";
import { FileIcon, FileMenu } from "./FilingMenu";
import { Modal } from "../../../ui/Modal";
import { focus } from "../../academy/AcademyLayout";
import { refusal, type Feedback } from "../Common";

// « Terminer » ouvre l'écran de clôture (Michael, 2026-12-17) : avant de
// fermer, on voit ce qui reste. Les points non traités (cochés, ils partent à
// la prochaine réunion du même type, comme propositions), les tâches qui ne
// sont rangées nulle part, les décisions prises ; et, cochée par défaut, la
// demande du compte rendu à Nova, qui l'envoie aux participants quand il est
// écrit. « Continuer la réunion » referme sans rien toucher.

export function Closing({ m, feedback, onClose, decisions }: { m: MeetingPage; feedback: Feedback; onClose: () => void; decisions?: { n: number; list: ReactNode } }) {
  const finish = useEndMeeting(m.id);
  const postpone = usePostponePoint(m.id);
  const nova = useAskNova(m.id);
  const [inProgress, setInProgress] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const remaining = m.agenda.filter((p) => p.kind === "point" && p.state !== "covered" && !p.postponed_to);
  const possiblePostponement = Boolean(m.proposals?.postpone_to);
  const [keep, setKeep] = useState<Set<number>>(() => new Set(possiblePostponement ? remaining.map((p) => p.id) : []));
  // Born without a list (or without any task): to file.
  const toFile = m.actions.filter((a) => (!a.todo || a.todo.to_file !== false) && a.state !== "done_inline" && a.state !== "todo_done" && a.state !== "abandoned");
  const canNova = Boolean(m.minutes_gestures?.can_request ?? m.can_organize) && !m.minutes_gestures?.by_hand;
  const [send, setSend] = useState(canNova);
  const [range, setRange] = useState<number | null>(null);
  const lists = (m.task_targets?.activities?.length ?? 0) + (m.task_targets?.collective_lists?.length ?? 0) + (m.task_targets?.collective_todoset_id ? 1 : 0);
  const processed = m.agenda.filter((p) => p.kind === "point" && p.state === "covered").length;
  const total = m.agenda.filter((p) => p.kind === "point").length;
  const people = new Set([...m.organizers, ...m.participants]).size;

  const close = async () => {
    if (inProgress) return;
    setInProgress(true);
    setError(null);
    try {
      for (const id of keep) await postpone.mutateAsync(id);
      await finish.mutateAsync();
      if (send) await nova.mutateAsync(false).catch(() => undefined);
      feedback.announce(
        `La réunion est terminée.${keep.size ? ` ${keep.size} ${keep.size > 1 ? "points partent" : "point part"} à la prochaine.` : ""}${send ? " Nova rédige le compte rendu." : ""}`,
      );
      onClose();
    } catch (e) {
      setError(refusal(e));
      setInProgress(false);
    }
  };

  const summary = [`${processed} ${processed > 1 ? "points traités" : "point traité"} sur ${total}`, decisions ? `${decisions.n} ${decisions.n > 1 ? "décisions" : "décision"}` : null, `${m.actions.length} ${m.actions.length > 1 ? "tâches" : "tâche"}`]
    .filter(Boolean)
    .join(" · ");

  return (
    <Modal titleId="focus-closing-title" onClose={onClose} wide>
      <div className="flex flex-col gap-5 pb-5" data-testid="focus-closing">
        <div className="relative pr-12">
          <button
            type="button"
            onClick={onClose}
            aria-label="Fermer, continuer la réunion"
            className={`absolute top-0 right-0 grid h-9 w-9 place-items-center rounded-full bg-canevas text-encre hover:bg-tuile-lavande ${focus}`}
          >
            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" aria-hidden="true">
              <path d="M6 6l12 12M18 6 6 18" />
            </svg>
          </button>
          <p className="m-0 text-xs font-black uppercase tracking-[0.1em] text-texte-discret">Avant de terminer</p>
          <h2 id="focus-closing-title" className="m-0 mt-1 text-[26px] font-black text-encre">
            {m.title}
          </h2>
          <p className="m-0 mt-1.5 text-sm text-texte-discret">{summary}</p>
        </div>
        <div className={`grid gap-3.5 rounded-2xl bg-canevas p-3.5 ${decisions ? "lg:grid-cols-3" : "md:grid-cols-2"}`}>
          <Column n={remaining.length} title="Points non traités" tone="bg-tuile-ble">
            {remaining.length === 0 ? (
              <p className="m-0 text-sm text-texte-discret">Tout l'ordre du jour est traité.</p>
            ) : (
              <>
                <p className="m-0 mb-2 text-[13px] text-texte-discret">
                  {possiblePostponement ? "Coche ceux à reporter à la prochaine réunion du même type." : (m.proposals?.postpone_unavailable ?? "Pas de prochaine réunion du même type pour les reporter.")}
                </p>
                <ul className="m-0 list-none p-0">
                  {remaining.map((p) => {
                    const on = keep.has(p.id);
                    return (
                      <li key={p.id}>
                        <label className={`flex items-start gap-2.5 border-b border-encre/7 py-2 text-sm text-encre ${possiblePostponement ? "cursor-pointer" : ""}`}>
                          {possiblePostponement && (
                            <input
                              type="checkbox"
                              checked={on}
                              onChange={() => {
                                const s = new Set(keep);
                                if (on) s.delete(p.id);
                                else s.add(p.id);
                                setKeep(s);
                              }}
                              className="mt-0.5 h-[18px] w-[18px] flex-none accent-encre"
                            />
                          )}
                          <span className="leading-snug">{p.title}</span>
                        </label>
                      </li>
                    );
                  })}
                </ul>
              </>
            )}
          </Column>
          <Column n={toFile.length} title="Tâches à ranger" tone="bg-tuile-pousse">
            {toFile.length === 0 ? (
              <p className="m-0 text-sm text-texte-discret">Toutes les tâches sont rangées ou faites.</p>
            ) : (
              <>
                <p className="m-0 mb-2 text-[13px] text-texte-discret">Non rangées, elles attendent dans Tâches, sans liste.</p>
                <ul className="m-0 list-none p-0">
                  {toFile.map((a) => (
                    <li key={a.id} className="relative flex items-center gap-2.5 border-b border-encre/7 py-2 text-sm text-encre">
                      <span className="min-w-0 flex-1 leading-snug">{a.body}</span>
                      {a.assignees.length > 0 && <Faces names={a.assignees} max={2} size={22} />}
                      {lists > 0 && !a.no_access && (
                        <button
                          type="button"
                          onClick={() => setRange(range === a.id ? null : a.id)}
                          aria-expanded={range === a.id}
                          aria-label={`Ranger « ${a.body} »`}
                          title="Ranger dans une liste"
                          className={`grid h-8 w-8 flex-none place-items-center rounded-lg bg-tuile-pousse text-ton-succes hover:bg-bourgeon ${focus}`}
                        >
                          <FileIcon />
                        </button>
                      )}
                      {range === a.id && <FileMenu m={m} a={a} feedback={feedback} onEnd={() => setRange(null)} />}
                    </li>
                  ))}
                </ul>
              </>
            )}
          </Column>
          {decisions && (
            <Column n={decisions.n} title="Décisions" tone="bg-tuile-lavande">
              {decisions.list}
            </Column>
          )}
        </div>
        {canNova && (
          <label className="flex cursor-pointer items-start gap-3 rounded-2xl border-[1.5px] border-encre/10 px-4 py-3">
            <input type="checkbox" checked={send} onChange={() => setSend((x) => !x)} className="mt-0.5 h-[18px] w-[18px] flex-none accent-encre" data-testid="focus-closing-minutes" />
            <span className="flex flex-col gap-0.5">
              <span className="text-sm font-bold text-encre">Envoyer le compte rendu</span>
              <span className="text-[13px] text-texte-discret">Nova l'écrit à partir des notes et l'envoie {people > 0 ? `aux ${people} personnes de la réunion` : "aux participants"}.</span>
            </span>
          </label>
        )}
        {error && (
          <p role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
          </p>
        )}
        <div className="sticky bottom-0 -mx-4 flex flex-wrap items-center justify-end gap-2.5 border-t border-encre/8 bg-surface px-4 pt-3.5 pb-1 sm:-mx-7 sm:px-7">
          <button type="button" onClick={onClose} className={`h-11 rounded-full border-[1.5px] border-encre/20 bg-white px-[18px] text-[15px] font-bold text-encre hover:border-prune ${focus}`}>
            Continuer la réunion
          </button>
          <button
            type="button"
            onClick={() => void close()}
            aria-disabled={inProgress || undefined}
            className={`h-11 rounded-full bg-vert-action px-5 text-[15px] font-black text-white hover:bg-vert-action-fort aria-disabled:opacity-70 ${focus}`}
            data-testid="focus-closing-confirm"
          >
            {inProgress ? "Clôture…" : send ? "Terminer et envoyer le compte rendu" : "Terminer la réunion"}
          </button>
        </div>
      </div>
    </Modal>
  );
}

function Column({ n, title: title, tone: your, children }: { n: number; title: string; tone: string; children: ReactNode }) {
  return (
    <section className="flex min-w-0 flex-col rounded-[14px] bg-white p-4">
      <h3 className="m-0 mb-2.5 flex items-center gap-2 text-base font-black text-encre">
        <span className={`grid h-6 w-6 place-items-center rounded-full text-xs ${your}`}>{n}</span>
        {title}
      </h3>
      {children}
    </section>
  );
}
