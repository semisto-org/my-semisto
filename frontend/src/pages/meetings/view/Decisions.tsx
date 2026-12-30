import { forwardRef, useImperativeHandle, useRef, useState, type FormEvent } from "react";
import { useAddDecision, useEditDecision, useRemoveDecision, type MeetingDecision, type MeetingPage } from "../../../api/meetings";
import { useAlertText } from "../../../lib/announce";
import { focus } from "../../academy/AcademyLayout";
import { refusal, type Feedback } from "../Common";
import { hour } from "./calculations";
import { Face } from "./Face";

// Les décisions de la réunion (Michael, 2026-12-17) : elles appartiennent à
// l'ÉVÉNEMENT, pas au point en cours. Un formulaire à droite (« Une décision à
// consigner »), des cartes dans le tiroir (« Décidé », Modifier, Supprimer) et
// une colonne dans l'écran de clôture. Elles partent dans le compte rendu et
// dans le registre des décisions du type de réunion.

const labelClass = "m-0 mb-1.5 block text-xs font-black uppercase tracking-[0.08em] text-texte-discret";
const fieldClass = `w-full rounded-xl border-[1.5px] border-encre/14 bg-white px-3 text-[15px] text-encre ${focus} focus-visible:border-prune`;

export type DecisionHandle = { focus: () => void };

export const NewDecision = forwardRef<DecisionHandle, { m: MeetingPage; feedback: Feedback; onAddition: () => void }>(function NewDecision({ m, feedback, onAddition }, ref) {
  const add = useAddDecision(m.id);
  const [topic, setTopic] = useState("");
  const [tranche, setTranche] = useState("");
  const [error, setError, key] = useAlertText();
  const topicField = useRef<HTMLInputElement>(null);
  useImperativeHandle(ref, () => ({ focus: () => topicField.current?.focus() }), []);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    const s = topic.trim();
    if (!s) {
      setError("Écris d'abord le sujet de la décision.");
      topicField.current?.focus();
      return;
    }
    add.mutate(
      { subject: s, outcome: tranche.trim() || null },
      {
        onSuccess: () => {
          setTopic("");
          setTranche("");
          setError(null);
          onAddition();
          feedback.announce(`La décision « ${s} » est consignée.`);
          topicField.current?.focus();
        },
        onError: (x) => setError(refusal(x)),
      },
    );
  };

  return (
    <form onSubmit={send} noValidate aria-labelledby="focus-decision-title" className="flex flex-col" data-testid="focus-decision-form">
      <h2 id="focus-decision-title" className="m-0 mb-3.5 text-[17px] font-black text-encre">
        Une décision à consigner
      </h2>
      <label htmlFor="d-sujet" className={labelClass}>
        Sujet de la décision
      </label>
      <input
        id="d-sujet"
        ref={topicField}
        value={topic}
        maxLength={200}
        onChange={(e) => {
          setTopic(e.target.value);
          if (error) setError(null);
        }}
        aria-invalid={error ? true : undefined}
        aria-describedby={error ? "d-sujet-erreur" : undefined}
        aria-keyshortcuts="D"
        autoComplete="off"
        className={`h-11 ${fieldClass}`}
      />
      {error && (
        <p id="d-sujet-erreur" key={key} role="alert" className="m-0 mt-1.5 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <label htmlFor="d-tranche" className={`${labelClass} mt-3.5`}>
        Ce qu'on a tranché
      </label>
      <textarea id="d-tranche" rows={3} maxLength={2000} value={tranche} onChange={(e) => setTranche(e.target.value)} className={`resize-y py-2.5 ${fieldClass}`} />
      <div className="mt-3">
        <button
          type="submit"
          aria-disabled={add.isPending || undefined}
          className={`h-[42px] rounded-full bg-encre px-[18px] text-sm font-black text-white hover:bg-encre-douce aria-disabled:opacity-70 ${focus}`}
          data-testid="focus-decision-add"
        >
          {add.isPending ? "Consignation…" : "Consigner la décision"}
        </button>
      </div>
    </form>
  );
});

function DecidedThumb() {
  return (
    <span className="inline-flex items-center gap-1.5 rounded-full bg-tuile-lavande px-2.5 py-[3px] text-xs font-black text-[#3c3956]">
      <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
        <path d="M7 10v11M7 10l4-8a3 3 0 0 1 3 3v4h5.5a2 2 0 0 1 2 2.3l-1.4 8A2 2 0 0 1 18.1 21H7M7 21H4a1 1 0 0 1-1-1v-9a1 1 0 0 1 1-1h3" />
      </svg>
      Décidé
    </span>
  );
}

// Les cartes du tiroir.
export function DecisionList({ m, feedback, onNew }: { m: MeetingPage; feedback: Feedback; onNew: () => void }) {
  const list = m.decisions ?? [];
  return (
    <div data-testid="focus-drawer-decisions-list">
      <div className="mb-2 flex min-h-8 items-center justify-between gap-3">
        <h3 className="m-0 text-xs font-black uppercase tracking-[0.08em] text-texte-discret">Décisions · {list.length}</h3>
        {list.length === 0 && m.can_write && (
          <button type="button" onClick={onNew} className={`h-8 rounded-full bg-encre px-3 text-[13px] font-bold text-white hover:bg-encre-douce ${focus}`}>
            + Nouvelle décision
          </button>
        )}
      </div>
      {list.length === 0 ? (
        <p className="m-0 rounded-xl bg-fond-vide px-3 py-4 text-sm text-texte-discret">Pas encore de décision. Elles se consignent à droite, quand on tranche.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2.5 p-0">
          {list.map((d) => (
            <DecisionCard key={d.id} m={m} d={d} feedback={feedback} />
          ))}
        </ul>
      )}
    </div>
  );
}

function DecisionCard({ m, d, feedback }: { m: MeetingPage; d: MeetingDecision; feedback: Feedback }) {
  const edit = useEditDecision(m.id);
  const remove = useRemoveDecision(m.id);
  const [mode, setMode] = useState<"lire" | "modifier" | "supprimer">("lire");
  const [topic, setTopic] = useState(d.subject);
  const [tranche, setTranche] = useState(d.outcome ?? "");

  const save = (e: FormEvent) => {
    e.preventDefault();
    const s = topic.trim();
    if (!s || edit.isPending) return;
    edit.mutate(
      { decisionId: d.id, subject: s, outcome: tranche.trim() || null },
      { onSuccess: () => setMode("lire"), onError: (x) => feedback.announce(refusal(x)) },
    );
  };

  return (
    <li className="rounded-2xl border border-encre/10 bg-canevas px-[18px] py-4 shadow-carte-douce" data-testid="focus-decision-card">
      {mode === "modifier" ? (
        <form onSubmit={save} className="flex flex-col gap-2">
          <label className="sr-only" htmlFor={`d-${d.id}-sujet`}>
            Sujet de la décision
          </label>
          <input id={`d-${d.id}-sujet`} autoFocus value={topic} maxLength={200} onChange={(e) => setTopic(e.target.value)} className={`h-10 font-bold ${fieldClass}`} />
          <label className="sr-only" htmlFor={`d-${d.id}-tranche`}>
            Ce qu'on a tranché
          </label>
          <textarea id={`d-${d.id}-tranche`} rows={2} maxLength={2000} value={tranche} onChange={(e) => setTranche(e.target.value)} className={`resize-y py-2 text-sm ${fieldClass}`} />
          <div className="flex gap-1.5">
            <button type="submit" className={`h-8 rounded-full bg-encre px-3.5 text-[13px] font-bold text-white ${focus}`}>
              Enregistrer
            </button>
            <button type="button" onClick={() => setMode("lire")} className={`h-8 rounded-full px-3 text-[13px] font-bold text-encre-douce hover:bg-encre/[0.06] ${focus}`}>
              Annuler
            </button>
          </div>
        </form>
      ) : (
        <>
          <DecidedThumb />
          <p className="m-0 mt-2 text-base font-black leading-snug text-encre">{d.subject}</p>
          {d.outcome && <p className="m-0 mt-1 whitespace-pre-line text-sm leading-relaxed text-encre-douce">{d.outcome}</p>}
          {(d.created_by || d.created_at) && (
            <p className="m-0 mt-2 flex flex-wrap items-center gap-1.5 text-xs text-texte-discret">
              Consignée{d.created_at ? ` à ${hour(d.created_at)}` : ""}
              {d.created_by && (
                <>
                  {" "}par <Face name={d.created_by} size={22} /> {d.created_by}
                </>
              )}
            </p>
          )}
          {m.can_write &&
            (mode === "supprimer" ? (
              <div className="mt-2.5 flex flex-wrap items-center gap-1.5">
                <span className="text-[13px] text-encre">Supprimer cette décision ?</span>
                <button
                  type="button"
                  autoFocus
                  onClick={() =>
                    remove.mutate(d.id, {
                      onSuccess: () => feedback.announce(`La décision « ${d.subject} » est supprimée.`),
                      onError: (x) => {
                        setMode("lire");
                        feedback.announce(refusal(x));
                      },
                    })
                  }
                  className={`h-[30px] rounded-full bg-alerte px-3 text-[13px] font-bold text-white ${focus}`}
                >
                  Supprimer
                </button>
                <button type="button" onClick={() => setMode("lire")} className={`h-[30px] rounded-full px-2.5 text-[13px] font-bold text-encre-douce hover:bg-encre/[0.06] ${focus}`}>
                  Garder
                </button>
              </div>
            ) : (
              <div className="mt-2.5 flex gap-1">
                <button type="button" onClick={() => setMode("modifier")} className={`h-[30px] rounded-full bg-tuile-lavande px-2.5 text-[13px] font-bold text-encre ${focus}`}>
                  Modifier <span className="sr-only">« {d.subject} »</span>
                </button>
                <button type="button" onClick={() => setMode("supprimer")} className={`h-[30px] rounded-full px-2.5 text-[13px] font-bold text-ton-erreur hover:bg-tuile-rose ${focus}`}>
                  Supprimer <span className="sr-only">« {d.subject} »</span>
                </button>
              </div>
            ))}
        </>
      )}
    </li>
  );
}

// La colonne « Décisions » de l'écran de clôture.
export function ClosingDecisions({ m }: { m: MeetingPage }) {
  const list = m.decisions ?? [];
  if (list.length === 0) return <p className="m-0 text-sm text-texte-discret">Aucune décision consignée.</p>;
  return (
    <>
      <ul className="m-0 flex list-none flex-col gap-2 p-0">
        {list.map((d) => (
          <li key={d.id} className="rounded-xl bg-canevas px-3 py-2.5">
            <p className="m-0 text-sm font-black leading-snug text-encre">{d.subject}</p>
            {d.outcome && <p className="m-0 mt-0.5 text-[13px] leading-snug text-encre-douce">{d.outcome}</p>}
          </li>
        ))}
      </ul>
      <p className="m-0 mt-2.5 text-[13px] text-texte-discret">Elles vont dans le compte rendu et dans le registre des décisions{m.type ? ` des ${m.type.name}` : ""}.</p>
    </>
  );
}
