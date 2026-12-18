import { forwardRef, useImperativeHandle, useRef, useState, type FormEvent } from "react";
import { useAddDecision, useEditDecision, useRemoveDecision, type MeetingDecision, type MeetingPage } from "../../../api/meetings";
import { useAlertText } from "../../../lib/announce";
import { focus } from "../../academy/CadreAcademy";
import { refusal, type Feedback } from "../Common";
import { heure } from "./calculs";
import { Visage } from "./Visage";

// Les décisions de la réunion (Michael, 2026-12-17) : elles appartiennent à
// l'ÉVÉNEMENT, pas au point en cours. Un formulaire à droite (« Une décision à
// consigner »), des cartes dans le tiroir (« Décidé », Modifier, Supprimer) et
// une colonne dans l'écran de clôture. Elles partent dans le compte rendu et
// dans le registre des décisions du type de réunion.

const etiquette = "m-0 mb-1.5 block text-xs font-black uppercase tracking-[0.08em] text-texte-discret";
const champ = `w-full rounded-xl border-[1.5px] border-encre/14 bg-white px-3 text-[15px] text-encre ${focus} focus-visible:border-prune`;

export type DecisionHandle = { focus: () => void };

export const NouvelleDecision = forwardRef<DecisionHandle, { m: MeetingPage; feedback: Feedback; onAjout: () => void }>(function NouvelleDecision({ m, feedback, onAjout }, ref) {
  const ajouter = useAddDecision(m.id);
  const [sujet, setSujet] = useState("");
  const [tranche, setTranche] = useState("");
  const [erreur, setErreur, cle] = useAlertText();
  const champSujet = useRef<HTMLInputElement>(null);
  useImperativeHandle(ref, () => ({ focus: () => champSujet.current?.focus() }), []);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    const s = sujet.trim();
    if (!s) {
      setErreur("Écris d'abord le sujet de la décision.");
      champSujet.current?.focus();
      return;
    }
    ajouter.mutate(
      { subject: s, outcome: tranche.trim() || null },
      {
        onSuccess: () => {
          setSujet("");
          setTranche("");
          setErreur(null);
          onAjout();
          feedback.announce(`La décision « ${s} » est consignée.`);
          champSujet.current?.focus();
        },
        onError: (x) => setErreur(refusal(x)),
      },
    );
  };

  return (
    <form onSubmit={envoyer} noValidate aria-labelledby="focus-decision-title" className="flex flex-col" data-testid="focus-decision-form">
      <h2 id="focus-decision-title" className="m-0 mb-3.5 text-[17px] font-black text-encre">
        Une décision à consigner
      </h2>
      <label htmlFor="d-sujet" className={etiquette}>
        Sujet de la décision
      </label>
      <input
        id="d-sujet"
        ref={champSujet}
        value={sujet}
        maxLength={200}
        onChange={(e) => {
          setSujet(e.target.value);
          if (erreur) setErreur(null);
        }}
        aria-invalid={erreur ? true : undefined}
        aria-describedby={erreur ? "d-sujet-erreur" : undefined}
        aria-keyshortcuts="D"
        autoComplete="off"
        className={`h-11 ${champ}`}
      />
      {erreur && (
        <p id="d-sujet-erreur" key={cle} role="alert" className="m-0 mt-1.5 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
      <label htmlFor="d-tranche" className={`${etiquette} mt-3.5`}>
        Ce qu'on a tranché
      </label>
      <textarea id="d-tranche" rows={3} maxLength={2000} value={tranche} onChange={(e) => setTranche(e.target.value)} className={`resize-y py-2.5 ${champ}`} />
      <div className="mt-3">
        <button
          type="submit"
          aria-disabled={ajouter.isPending || undefined}
          className={`h-[42px] rounded-full bg-encre px-[18px] text-sm font-black text-white hover:bg-encre-douce aria-disabled:opacity-70 ${focus}`}
          data-testid="focus-decision-add"
        >
          {ajouter.isPending ? "Consignation…" : "Consigner la décision"}
        </button>
      </div>
    </form>
  );
});

function PouceDecide() {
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
export function ListeDecisions({ m, feedback, onNouvelle }: { m: MeetingPage; feedback: Feedback; onNouvelle: () => void }) {
  const liste = m.decisions ?? [];
  return (
    <div data-testid="focus-drawer-decisions-list">
      <div className="mb-2 flex min-h-8 items-center justify-between gap-3">
        <h3 className="m-0 text-xs font-black uppercase tracking-[0.08em] text-texte-discret">Décisions · {liste.length}</h3>
        {liste.length === 0 && m.can_write && (
          <button type="button" onClick={onNouvelle} className={`h-8 rounded-full bg-encre px-3 text-[13px] font-bold text-white hover:bg-encre-douce ${focus}`}>
            + Nouvelle décision
          </button>
        )}
      </div>
      {liste.length === 0 ? (
        <p className="m-0 rounded-xl bg-fond-vide px-3 py-4 text-sm text-texte-discret">Pas encore de décision. Elles se consignent à droite, quand on tranche.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2.5 p-0">
          {liste.map((d) => (
            <CarteDecision key={d.id} m={m} d={d} feedback={feedback} />
          ))}
        </ul>
      )}
    </div>
  );
}

function CarteDecision({ m, d, feedback }: { m: MeetingPage; d: MeetingDecision; feedback: Feedback }) {
  const modifier = useEditDecision(m.id);
  const supprimer = useRemoveDecision(m.id);
  const [mode, setMode] = useState<"lire" | "modifier" | "supprimer">("lire");
  const [sujet, setSujet] = useState(d.subject);
  const [tranche, setTranche] = useState(d.outcome ?? "");

  const enregistrer = (e: FormEvent) => {
    e.preventDefault();
    const s = sujet.trim();
    if (!s || modifier.isPending) return;
    modifier.mutate(
      { decisionId: d.id, subject: s, outcome: tranche.trim() || null },
      { onSuccess: () => setMode("lire"), onError: (x) => feedback.announce(refusal(x)) },
    );
  };

  return (
    <li className="rounded-2xl border border-encre/10 bg-canevas px-[18px] py-4 shadow-carte-douce" data-testid="focus-decision-card">
      {mode === "modifier" ? (
        <form onSubmit={enregistrer} className="flex flex-col gap-2">
          <label className="sr-only" htmlFor={`d-${d.id}-sujet`}>
            Sujet de la décision
          </label>
          <input id={`d-${d.id}-sujet`} autoFocus value={sujet} maxLength={200} onChange={(e) => setSujet(e.target.value)} className={`h-10 font-bold ${champ}`} />
          <label className="sr-only" htmlFor={`d-${d.id}-tranche`}>
            Ce qu'on a tranché
          </label>
          <textarea id={`d-${d.id}-tranche`} rows={2} maxLength={2000} value={tranche} onChange={(e) => setTranche(e.target.value)} className={`resize-y py-2 text-sm ${champ}`} />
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
          <PouceDecide />
          <p className="m-0 mt-2 text-base font-black leading-snug text-encre">{d.subject}</p>
          {d.outcome && <p className="m-0 mt-1 whitespace-pre-line text-sm leading-relaxed text-encre-douce">{d.outcome}</p>}
          {(d.created_by || d.created_at) && (
            <p className="m-0 mt-2 flex flex-wrap items-center gap-1.5 text-xs text-texte-discret">
              Consignée{d.created_at ? ` à ${heure(d.created_at)}` : ""}
              {d.created_by && (
                <>
                  {" "}par <Visage name={d.created_by} size={22} /> {d.created_by}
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
                    supprimer.mutate(d.id, {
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
export function DecisionsDeCloture({ m }: { m: MeetingPage }) {
  const liste = m.decisions ?? [];
  if (liste.length === 0) return <p className="m-0 text-sm text-texte-discret">Aucune décision consignée.</p>;
  return (
    <>
      <ul className="m-0 flex list-none flex-col gap-2 p-0">
        {liste.map((d) => (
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
