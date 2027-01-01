import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useEnableTasks, useAddSessionTask, useSessionTasks, type SessionTasks } from "../../api/academySessionTasks";
import { fromActivity } from "../project/fromAcademy";
import { TaskTool } from "../project/Tasks";
import { Icon } from "../../ui/Icon";
import { SearchableList } from "../../ui/SearchableList";
import { button as buttonClass, card as cardClass, focus } from "./AcademyLayout";
import { registerLook, SessionHeader } from "./SessionHeader";
import { SessionThread } from "./Attendances";

// La liste de tâches d'une activité (Michael, 2027-01-01) : elle n'en a qu'une,
// montrée ici et dans la section « Tâches ». Ce que le modèle appelle des listes
// y sont ses groupes, en cartes ; les tâches sans groupe sont dans « Général »
// (même composant que l'onglet Tâches d'un projet, mêmes gestes). Propres à
// l'onglet : « Ajouter une tâche » (titre, échéance, pour qui) et, sur une
// session sans outil, « Activer les tâches ».

const secondaryClass = `${buttonClass} border border-encre/20 bg-white text-encre`;

export function SessionTasks() {
  const { id } = useParams();
  const page = useSessionTasks(id);
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <SessionThread id={id} name={page.data?.header.session.name} page="Tâches" />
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
        <Tab d={page.data} sessionId={Number(id)} />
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
  const [error, setError] = useState<{ text: string; n: number } | null>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const enable = useEnableTasks(sessionId, d.project.id);
  // Après l'activation, le bouton disparaît : le focus va au titre une fois l'outil relu.
  const [aimTitle, setAimTitle] = useState(0);
  useEffect(() => {
    if (aimTitle) title.current?.focus();
  }, [aimTitle]);
  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);

  const close = (returnFocus: boolean) => {
    setOpen(false);
    if (returnFocus) requestAnimationFrame(() => trigger.current?.focus());
  };

  const canAdd = d.can_write && d.todoset !== null;
  const t = d.todoset;
  const openCount = t ? t.free.tasks.length + t.lists.reduce((n, l) => n + l.tasks.length + l.groups.reduce((m, g) => m + g.tasks.length, 0), 0) : 0;
  const done = t ? t.free.completed.length + t.lists.reduce((n, l) => n + l.completed.length, 0) : 0;
  const total = openCount + done;

  const progress = total === 0 ? null : done === 0 ? `${total} à faire` : done === total ? "Tout est fait" : `${done} faite${done > 1 ? "s" : ""} sur ${total}`;
  const pageAction = (
    <>
      {progress && (
        <p className="m-0 text-courant text-texte-discret max-sm:hidden" data-testid="session-tasks-progress">
          {progress}
        </p>
      )}
      {canAdd && (
        <button
          ref={trigger}
          type="button"
          aria-expanded={open}
          aria-controls={open ? "session-nouvelle-tache" : undefined}
          onClick={() => (open ? close(false) : setOpen(true))}
          className={`${registerLook} ml-auto inline-flex`}
          data-testid="add-session-task"
        >
          <Icon name="add" size={15} />
          <span>
            Ajouter <span className="max-sm:sr-only">une tâche</span>
          </span>
        </button>
      )}
    </>
  );

  return (
    <>
    <SessionHeader header={d.header} active="tasks" pageAction={pageAction} />
    <section aria-labelledby="session-taches-titre" className="flex flex-col gap-5">
      {/* The switch above already says « Tâches » : the title stays for screen readers. */}
      <h2 id="session-taches-titre" ref={title} tabIndex={-1} className="sr-only">
        Tâches
      </h2>
      <p role="status" className="sr-only" data-testid="taches-annonce">
        {announcement}
      </p>
      {error && (
        <p key={error.n} ref={alert} role="alert" tabIndex={-1} className="m-0 font-bold text-alerte focus:outline-none">
          {error.text}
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

      {d.todoset && (
        <p className="m-0 flex items-center gap-3.5 rounded-carte bg-tuile-lavande px-5 py-3 text-courant leading-snug text-encre" data-testid="session-tasks-single">
          <span className="flex-none">
            <Icon name="tasks" size={18} />
          </span>
          <span>
            La même liste se trouve dans{" "}
            <Link to="/tasks" className={`font-bold text-encre no-underline hover:underline ${focus}`}>
              Tâches
            </Link>
            . Cette activité n'en a pas d'autre.
          </span>
        </p>
      )}

      {d.todoset ? (
        <TaskTool data={d} projectId={String(d.project.id)} title={title} level={3} taskPage grouped moveTool={false} fromAcademy={fromActivity(sessionId)} />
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
                      text:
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
    </>
  );
}

function NewTask({ d, sessionId, onCancel, onAdded }: { d: SessionTasks; sessionId: number; onCancel: () => void; onAdded: (title: string, warning?: string) => void }) {
  const add = useAddSessionTask(sessionId, d.project.id);
  const [title, setTitle] = useState("");
  const [dueDate, setDueDate] = useState("");
  const [forWhom, setFor] = useState("");
  const [error, setError] = useState<{ text: string; n: number } | null>(null);
  const report = (text: string) => setError((x) => ({ text: text, n: (x?.n ?? 0) + 1 }));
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
        onSuccess: (r) => onAdded(text, r.warning),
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
        <div className={label}>
          <span aria-hidden="true">Pour</span>
          <SearchableList
            label="Pour"
            options={[{ value: "", label: "Personne pour l'instant" }, ...d.people.map((p) => ({ value: String(p.id), label: p.name }))]}
            value={forWhom}
            onChoose={setFor}
            testId="session-task-assignee"
          />
        </div>
        {error && (
          <p key={error.n} id="session-erreur-tache" role="alert" className="m-0 text-sm text-alerte sm:col-span-2 lg:col-span-4">
            {error.text}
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
