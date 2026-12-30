import { useEffect, useRef, useState, type FormEvent } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useEnableTasks, useAddSessionTask, useSessionTasks, type SessionTasks } from "../../api/academySessionTasks";
import { TaskTool } from "../project/Tasks";
import { classesButton, ButtonContent } from "../../ui/Button";
import { button as buttonClass, card as cardClass, focus } from "./AcademyLayout";
import { SessionHeader } from "./SessionHeader";
import { SessionThread } from "./Attendances";

// L'onglet « Tâches » d'une session, d'après l'écran v1 `participant_lists/tasks` :
// les vraies to-dos de l'outil Tâches de la session, qu'on coche ici et qui
// apparaissent aussi dans « Mes tâches » de qui les porte. Les listes se lisent
// comme l'onglet Tâches d'un projet (même composant, mêmes gestes). Propres à
// l'onglet : « Ajouter une tâche » (titre, échéance, pour qui) et, sur une
// session sans outil, « Activer les tâches ».

const classeTitleClass = "m-0 text-2xl font-extrabold text-encre outline-none";
const secondaryClass = `${buttonClass} border border-encre/20 bg-white text-encre`;

export function SessionTasks() {
  const { id } = useParams();
  const page = useSessionTasks(id);
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <SessionThread id={id} nom={page.data?.entete.session.nom} page="Tâches" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des tâches…
        </p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger les tâches.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <SessionHeader entete={page.data.entete} actif="tasks" />
          <Tab d={page.data} sessionId={Number(id)} />
        </>
      )}
    </div>
  );
}

function Tab({ d, sessionId }: { d: SessionTasks; sessionId: number }) {
  const title = useRef<HTMLHeadingElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = useState(false);
  const [announcement, setAnnouncement] = useState("");
  // Une annonce identique à la précédente se tairait : on vide la région, puis
  // on la remplit au tour suivant pour qu'elle soit relue.
  const timer = useRef<number | undefined>(undefined);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  const announce = (text: string) => {
    window.clearTimeout(timer.current);
    setAnnouncement("");
    timer.current = window.setTimeout(() => setAnnouncement(text), 50);
  };
  const [error, setError] = useState<{ texte: string; n: number } | null>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const enable = useEnableTasks(sessionId, d.projet.id);
  // Après l'activation, le bouton disparaît : le focus va au titre une fois l'outil relu.
  const [aimTitle, setAimTitle] = useState(0);
  useEffect(() => {
    if (aimTitle) title.current?.focus();
  }, [aimTitle]);
  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);

  const close = (renderFocus: boolean) => {
    setOpen(false);
    if (renderFocus) requestAnimationFrame(() => trigger.current?.focus());
  };

  const canAdd = d.can_write && d.todoset !== null;

  return (
    <section aria-labelledby="session-taches-titre" className="flex flex-col gap-5">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div className="min-w-0">
          <h2 id="session-taches-titre" ref={title} tabIndex={-1} className={classeTitleClass}>
            Tâches
          </h2>
          <p className="m-0 mt-1 max-w-2xl text-texte-discret">
            Les tâches de la session : on les coche ici, elles apparaissent aussi dans « Mes tâches » de la personne qui les porte.
          </p>
        </div>
        {canAdd && (
          <button
            ref={trigger}
            type="button"
            aria-expanded={open}
            aria-controls={open ? "session-nouvelle-tache" : undefined}
            onClick={() => (open ? close(false) : setOpen(true))}
            className={classesButton("create")}
            data-testid="add-session-task"
          >
            <ButtonContent variant="create">Ajouter une tâche</ButtonContent>
          </button>
        )}
      </div>
      <p role="status" className="sr-only" data-testid="taches-annonce">
        {announcement}
      </p>
      {error && (
        <p key={error.n} ref={alert} role="alert" tabIndex={-1} className="m-0 font-bold text-alerte focus:outline-none">
          {error.texte}
        </p>
      )}

      {open && canAdd && (
        <NewTask
          d={d}
          sessionId={sessionId}
          onCancel={() => close(true)}
          onAdded={(t, warning) => {
            // L'absence de la personne choisie informe sans interdire (#823), comme en v1.
            announce(`Tâche ajoutée : ${t}.${warning ? ` ${warning}` : ""}`);
            close(true);
          }}
        />
      )}

      {d.todoset ? (
        <TaskTool data={d} projetId={String(d.projet.id)} titre={title} niveau={3} />
      ) : (
        <div className="flex flex-col items-start gap-3" data-testid="session-tasks-no-tool">
          <p className="m-0 w-full rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">La session n'a pas encore de liste de tâches.</p>
          {d.can_enable && (
            <button
              type="button"
              aria-disabled={enable.isPending || undefined}
              onClick={() => {
                if (enable.isPending) return;
                window.clearTimeout(timer.current);
                setAnnouncement("");
                enable.mutate(undefined, {
                  onSuccess: () => {
                    setError(null);
                    announce("Les tâches sont activées pour cette session.");
                    setAimTitle((n) => n + 1);
                  },
                  onError: (e) =>
                    setError((x) => ({
                      texte:
                        e instanceof ApiError && e.code === "read_only_project"
                          ? "Tu ne fais que lire cette session : les tâches ne s'activent pas d'ici."
                          : "Les tâches n'ont pas pu être activées. Réessaie dans un instant.",
                      n: (x?.n ?? 0) + 1,
                    })),
                });
              }}
              className={secondaryClass}
              data-testid="enable-session-tasks"
            >
              {enable.isPending ? "Activation…" : "Activer les tâches"}
            </button>
          )}
        </div>
      )}
    </section>
  );
}

function NewTask({ d, sessionId, onCancel, onAdded }: { d: SessionTasks; sessionId: number; onCancel: () => void; onAdded: (title: string, warning?: string) => void }) {
  const add = useAddSessionTask(sessionId, d.projet.id);
  const [title, setTitle] = useState("");
  const [dueDate, setDueDate] = useState("");
  const [forWhom, setFor] = useState("");
  const [error, setError] = useState<{ texte: string; n: number } | null>(null);
  const report = (text: string) => setError((x) => ({ texte: text, n: (x?.n ?? 0) + 1 }));
  const field = useRef<HTMLInputElement>(null);

  useEffect(() => field.current?.focus(), []);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    const text = title.trim();
    if (!text) {
      report("Écris ce qu'il faut faire.");
      field.current?.focus();
      return;
    }
    setError(null);
    add.mutate(
      { title: text, ...(dueDate ? { due_on: dueDate } : {}), ...(forWhom ? { assignee_ids: [Number(forWhom)] } : {}) },
      {
        onSuccess: (r) => onAdded(text, r.avertissement),
        onError: (x) => {
          report(
            x instanceof ApiError && x.code === "read_only_project"
              ? "Tu ne fais que lire cette session : la tâche ne s'ajoute pas d'ici."
              : x instanceof ApiError && x.code === "invalid_due_on"
                ? "Cette échéance n'est pas une date lisible."
                : "La tâche n'a pas pu être ajoutée. Réessaie.",
          );
          field.current?.focus();
        },
      },
    );
  };

  const check = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre placeholder:text-texte-discret ${focus}`;
  const label = "flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce";
  return (
    <section id="session-nouvelle-tache" aria-labelledby="session-nouvelle-tache-titre" className={`${cardClass} p-5`}>
      <h3 id="session-nouvelle-tache-titre" className="m-0 text-lg font-black text-encre">
        Ajouter une tâche
      </h3>
      <form
        noValidate
        onSubmit={send}
        onKeyDown={(e) => {
          if (e.key === "Escape") {
            e.preventDefault();
            onCancel();
          }
        }}
        className="mt-4 grid gap-4 sm:grid-cols-2 lg:grid-cols-4"
        data-testid="session-task-form"
      >
        <label className={`${label} sm:col-span-2`}>
          Tâche
          <input
            ref={field}
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            maxLength={500}
            autoComplete="off"
            placeholder="Que faut-il faire ?"
            aria-invalid={error !== null || undefined}
            aria-describedby={error ? "session-erreur-tache" : undefined}
            className={check}
          />
        </label>
        <label className={label}>
          Échéance
          <input type="date" value={dueDate} onChange={(e) => setDueDate(e.target.value)} className={check} />
        </label>
        <label className={label}>
          Pour
          <select value={forWhom} onChange={(e) => setFor(e.target.value)} className={check}>
            <option value="">Personne</option>
            {d.personnes.map((p) => (
              <option key={p.id} value={p.id}>
                {p.nom}
              </option>
            ))}
          </select>
        </label>
        {error && (
          <p key={error.n} id="session-erreur-tache" role="alert" className="m-0 text-sm text-alerte sm:col-span-2 lg:col-span-4">
            {error.texte}
          </p>
        )}
        <div className="flex flex-wrap items-end gap-2 sm:col-span-2 lg:col-span-4">
          <button type="submit" aria-disabled={add.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
            {add.isPending ? "Ajout…" : "Ajouter"}
          </button>
          <button type="button" onClick={onCancel} className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}>
            Annuler
          </button>
        </div>
      </form>
    </section>
  );
}
