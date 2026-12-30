import { forwardRef, useImperativeHandle, useRef, useState, type FormEvent, type ReactNode } from "react";
import type { Me } from "../../../api/me";
import { useAddAction, type MeetingPage } from "../../../api/meetings";
import { useAlertText } from "../../../lib/announce";
import { Face } from "./Face";
import { SearchableList } from "../../../ui/SearchableList";
import { focus } from "../../academy/AcademyLayout";
import { refusal, type Feedback } from "../Common";
import { firstName } from "./calculations";

// La colonne de droite : ce qu'on tire de la réunion, sans quitter le point.
// « Une tâche à ajouter » : quoi, qui (des visages à cocher, plusieurs
// possibles) et, si on veut, le projet où la ranger. La tâche part dans le
// tiroir du bas, qui sautille pour le dire.

export type DecideHandle = { focusTask: () => void };

const labelClass = "m-0 mb-1.5 block text-xs font-black uppercase tracking-[0.08em] text-texte-discret";
const fieldClass = `h-11 w-full rounded-xl border-[1.5px] border-encre/14 bg-white px-3 text-[15px] text-encre ${focus} focus-visible:border-prune`;

export const Decide = forwardRef<DecideHandle, { m: MeetingPage; me: Me | undefined; feedback: Feedback; onAddition: () => void; decisions?: ReactNode }>(function Decide(
  { m, me, feedback, onAddition, decisions },
  ref,
) {
  const what = useRef<HTMLInputElement>(null);
  useImperativeHandle(ref, () => ({ focusTask: () => what.current?.focus() }), []);
  return (
    <div className="flex flex-col gap-8 px-4 pt-5 pb-28 sm:px-6 lg:px-6 lg:pt-6" data-testid="focus-decide">
      {decisions && (
        <>
          {decisions}
          <hr className="m-0 h-px border-0 bg-encre/10" />
        </>
      )}
      <NewTask m={m} me={me} feedback={feedback} onAddition={onAddition} champ={what} />
    </div>
  );
});

function NewTask({ m, me, feedback, onAddition, champ: fieldWhat }: { m: MeetingPage; me: Me | undefined; feedback: Feedback; onAddition: () => void; champ: React.RefObject<HTMLInputElement | null> }) {
  const add = useAddAction(m.id);
  const [text, setText] = useState("");
  const [who, setWho] = useState<number[] | null>(null);
  const [project, setProject] = useState("");
  const [more, setMore] = useState(false);
  const [error, setError, key] = useAlertText();
  const self = me && m.people.some((p) => p.id === me.id) ? [me.id] : [];
  const chosen = who ?? self;
  // Michael, 2026-12-18: only the participants by default (and me, and whoever
  // is already chosen); a small link shows or hides everybody else.
  const [all, setAll] = useState(false);
  const participants = new Set(m.participant_ids ?? []);
  const near = (id: number) => participants.has(id) || id === me?.id || chosen.includes(id);
  const other = participants.size > 0 ? m.people.filter((p) => !near(p.id)).length : 0;
  const visible = m.people.filter((p) => all || other === 0 || near(p.id));
  const projects = m.task_targets?.projects ?? [];

  const toggle = (id: number) => setWho(chosen.includes(id) ? chosen.filter((x) => x !== id) : [...chosen, id]);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    const t = text.trim();
    if (!t) {
      setError("Écris d'abord la tâche.");
      fieldWhat.current?.focus();
      return;
    }
    add.mutate(
      { body: t, assignee_ids: chosen, project_id: project ? Number(project) : null },
      {
        onSuccess: () => {
          setText("");
          setError(null);
          onAddition();
          feedback.announce(`« ${t} » est ajoutée aux tâches de la réunion.`);
          fieldWhat.current?.focus();
        },
        onError: (x) => setError(refusal(x)),
      },
    );
  };

  return (
    <form onSubmit={send} noValidate aria-labelledby="focus-task-title" className="flex flex-col" data-testid="focus-task-form">
      <h2 id="focus-task-title" className="m-0 mb-3.5 text-[17px] font-black text-encre">
        Une tâche à ajouter
      </h2>
      <label htmlFor="t-quoi" className={labelClass}>
        Quoi
      </label>
      <input
        id="t-quoi"
        ref={fieldWhat}
        value={text}
        onChange={(e) => {
          setText(e.target.value);
          if (error) setError(null);
        }}
        aria-invalid={error ? true : undefined}
        aria-describedby={error ? "t-quoi-erreur" : undefined}
        aria-keyshortcuts="N"
        autoComplete="off"
        className={fieldClass}
      />
      {error && (
        <p id="t-quoi-erreur" key={key} role="alert" className="m-0 mt-1.5 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      {m.people.length > 0 && (
        <fieldset className="m-0 mt-4 border-0 p-0">
          <legend className={labelClass}>Qui</legend>
          <div className="flex flex-wrap gap-1.5" data-testid="focus-task-people">
            {[...visible].sort((a, b) => (a.id === me?.id ? -1 : b.id === me?.id ? 1 : 0)).map((p) => {
              const on = chosen.includes(p.id);
              return (
                <button
                  key={p.id}
                  type="button"
                  role="checkbox"
                  aria-checked={on}
                  onClick={() => toggle(p.id)}
                  title={p.name}
                  className={`inline-flex h-9 items-center gap-1.5 rounded-full border-[1.5px] py-0 pr-3 pl-1 text-[13px] font-bold ${on ? "border-encre bg-encre text-white" : "border-encre/14 bg-white text-encre hover:border-prune"} ${focus}`}
                >
                  <Face name={p.name} size={28} />
                  {firstName(p.name)}
                </button>
              );
            })}
          </div>
          {other > 0 && (
            <button
              type="button"
              onClick={() => setAll(!all)}
              aria-expanded={all}
              className={`mt-2 border-0 bg-transparent p-0 text-[13px] font-bold text-prune underline decoration-prune/40 underline-offset-2 hover:decoration-prune ${focus}`}
              data-testid="focus-task-people-toggle"
            >
              {all ? "Masquer les autres personnes" : other === 1 ? "Afficher 1 autre personne" : `Afficher les ${other} autres personnes`}
            </button>
          )}
        </fieldset>
      )}
      {more && projects.length > 0 && (
        <div className="mt-3">
          <SearchableList
            etiquette="Projet où la ranger"
            visibleLabel="Projet"
            options={[{ valeur: "", libelle: "La liste de cet événement" }, ...projects.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
            valeur={project}
            onChoose={setProject}
            testId="focus-task-project"
          />
        </div>
      )}
      <div className="mt-4 flex flex-wrap items-center gap-x-4 gap-y-2">
        <button
          type="submit"
          aria-disabled={add.isPending || undefined}
          className={`h-11 rounded-full bg-vert-action px-5 text-[15px] font-black text-white hover:bg-vert-action-fort aria-disabled:opacity-70 ${focus}`}
          data-testid="focus-task-add"
        >
          {add.isPending ? "Ajout…" : "Ajouter la tâche"}
        </button>
        {projects.length > 0 && !more && (
          <button type="button" onClick={() => setMore(true)} className={`text-[13px] text-prune underline underline-offset-[3px] hover:text-encre ${focus}`}>
            Dans un projet…
          </button>
        )}
      </div>
    </form>
  );
}
