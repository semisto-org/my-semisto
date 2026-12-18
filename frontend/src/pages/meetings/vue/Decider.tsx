import { forwardRef, useImperativeHandle, useRef, useState, type FormEvent, type ReactNode } from "react";
import type { Me } from "../../../api/me";
import { useAddAction, type MeetingPage } from "../../../api/meetings";
import { useAlertText } from "../../../lib/announce";
import { Visage } from "./Visage";
import { ListeCherchable } from "../../../ui/ListeCherchable";
import { focus } from "../../academy/CadreAcademy";
import { refusal, type Feedback } from "../Common";
import { prenom } from "./calculs";

// La colonne de droite : ce qu'on tire de la réunion, sans quitter le point.
// « Une tâche à ajouter » : quoi, qui (des visages à cocher, plusieurs
// possibles) et, si on veut, le projet où la ranger. La tâche part dans le
// tiroir du bas, qui sautille pour le dire.

export type DeciderHandle = { focusTache: () => void };

const etiquette = "m-0 mb-1.5 block text-xs font-black uppercase tracking-[0.08em] text-texte-discret";
const champ = `h-11 w-full rounded-xl border-[1.5px] border-encre/14 bg-white px-3 text-[15px] text-encre ${focus} focus-visible:border-prune`;

export const Decider = forwardRef<DeciderHandle, { m: MeetingPage; me: Me | undefined; feedback: Feedback; onAjout: () => void; decisions?: ReactNode }>(function Decider(
  { m, me, feedback, onAjout, decisions },
  ref,
) {
  const quoi = useRef<HTMLInputElement>(null);
  useImperativeHandle(ref, () => ({ focusTache: () => quoi.current?.focus() }), []);
  return (
    <div className="flex flex-col gap-8 px-4 pt-5 pb-28 sm:px-6 lg:px-6 lg:pt-6" data-testid="focus-decide">
      {decisions && (
        <>
          {decisions}
          <hr className="m-0 h-px border-0 bg-encre/10" />
        </>
      )}
      <NouvelleTache m={m} me={me} feedback={feedback} onAjout={onAjout} champ={quoi} />
    </div>
  );
});

function NouvelleTache({ m, me, feedback, onAjout, champ: champQuoi }: { m: MeetingPage; me: Me | undefined; feedback: Feedback; onAjout: () => void; champ: React.RefObject<HTMLInputElement | null> }) {
  const ajouter = useAddAction(m.id);
  const [texte, setTexte] = useState("");
  const [qui, setQui] = useState<number[] | null>(null);
  const [projet, setProjet] = useState("");
  const [plus, setPlus] = useState(false);
  const [erreur, setErreur, cle] = useAlertText();
  const moi = me && m.people.some((p) => p.id === me.id) ? [me.id] : [];
  const choisis = qui ?? moi;
  // Michael, 2026-12-18: only the participants by default (and me, and whoever
  // is already chosen); a small link shows or hides everybody else.
  const [tous, setTous] = useState(false);
  const participants = new Set(m.participant_ids ?? []);
  const proches = (id: number) => participants.has(id) || id === me?.id || choisis.includes(id);
  const autres = participants.size > 0 ? m.people.filter((p) => !proches(p.id)).length : 0;
  const visibles = m.people.filter((p) => tous || autres === 0 || proches(p.id));
  const projets = m.task_targets?.projects ?? [];

  const basculer = (id: number) => setQui(choisis.includes(id) ? choisis.filter((x) => x !== id) : [...choisis, id]);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    const t = texte.trim();
    if (!t) {
      setErreur("Écris d'abord la tâche.");
      champQuoi.current?.focus();
      return;
    }
    ajouter.mutate(
      { body: t, assignee_ids: choisis, project_id: projet ? Number(projet) : null },
      {
        onSuccess: () => {
          setTexte("");
          setErreur(null);
          onAjout();
          feedback.announce(`« ${t} » est ajoutée aux tâches de la réunion.`);
          champQuoi.current?.focus();
        },
        onError: (x) => setErreur(refusal(x)),
      },
    );
  };

  return (
    <form onSubmit={envoyer} noValidate aria-labelledby="focus-task-title" className="flex flex-col" data-testid="focus-task-form">
      <h2 id="focus-task-title" className="m-0 mb-3.5 text-[17px] font-black text-encre">
        Une tâche à ajouter
      </h2>
      <label htmlFor="t-quoi" className={etiquette}>
        Quoi
      </label>
      <input
        id="t-quoi"
        ref={champQuoi}
        value={texte}
        onChange={(e) => {
          setTexte(e.target.value);
          if (erreur) setErreur(null);
        }}
        aria-invalid={erreur ? true : undefined}
        aria-describedby={erreur ? "t-quoi-erreur" : undefined}
        aria-keyshortcuts="N"
        autoComplete="off"
        className={champ}
      />
      {erreur && (
        <p id="t-quoi-erreur" key={cle} role="alert" className="m-0 mt-1.5 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
      {m.people.length > 0 && (
        <fieldset className="m-0 mt-4 border-0 p-0">
          <legend className={etiquette}>Qui</legend>
          <div className="flex flex-wrap gap-1.5" data-testid="focus-task-people">
            {[...visibles].sort((a, b) => (a.id === me?.id ? -1 : b.id === me?.id ? 1 : 0)).map((p) => {
              const on = choisis.includes(p.id);
              return (
                <button
                  key={p.id}
                  type="button"
                  role="checkbox"
                  aria-checked={on}
                  onClick={() => basculer(p.id)}
                  title={p.name}
                  className={`inline-flex h-9 items-center gap-1.5 rounded-full border-[1.5px] py-0 pr-3 pl-1 text-[13px] font-bold ${on ? "border-encre bg-encre text-white" : "border-encre/14 bg-white text-encre hover:border-prune"} ${focus}`}
                >
                  <Visage name={p.name} size={28} />
                  {prenom(p.name)}
                </button>
              );
            })}
          </div>
          {autres > 0 && (
            <button
              type="button"
              onClick={() => setTous(!tous)}
              aria-expanded={tous}
              className={`mt-2 border-0 bg-transparent p-0 text-[13px] font-bold text-prune underline decoration-prune/40 underline-offset-2 hover:decoration-prune ${focus}`}
              data-testid="focus-task-people-toggle"
            >
              {tous ? "Masquer les autres personnes" : autres === 1 ? "Afficher 1 autre personne" : `Afficher les ${autres} autres personnes`}
            </button>
          )}
        </fieldset>
      )}
      {plus && projets.length > 0 && (
        <div className="mt-3">
          <ListeCherchable
            etiquette="Projet où la ranger"
            etiquetteVisible="Projet"
            options={[{ valeur: "", libelle: "La liste de cet événement" }, ...projets.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
            valeur={projet}
            onChoisir={setProjet}
            testId="focus-task-project"
          />
        </div>
      )}
      <div className="mt-4 flex flex-wrap items-center gap-x-4 gap-y-2">
        <button
          type="submit"
          aria-disabled={ajouter.isPending || undefined}
          className={`h-11 rounded-full bg-vert-action px-5 text-[15px] font-black text-white hover:bg-vert-action-fort aria-disabled:opacity-70 ${focus}`}
          data-testid="focus-task-add"
        >
          {ajouter.isPending ? "Ajout…" : "Ajouter la tâche"}
        </button>
        {projets.length > 0 && !plus && (
          <button type="button" onClick={() => setPlus(true)} className={`text-[13px] text-prune underline underline-offset-[3px] hover:text-encre ${focus}`}>
            Dans un projet…
          </button>
        )}
      </div>
    </form>
  );
}
