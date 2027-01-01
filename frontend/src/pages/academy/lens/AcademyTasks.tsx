import { useEffect, useId, useRef, useState, type FormEvent, type RefObject } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../../../api/client";
import { useAddAcademyTask, useNewAcademyList, useAcademyTasks, type TaskBlock, type AcademyTasks as Data } from "../../../api/academyLens";
import { shortRange } from "../../../lib/dates";
import { emptyBody } from "../../messaging/rich";
import { type EditorHandle } from "../../messaging/RichEditor";
import { Body } from "../../project/editing";
import { FROM_ACADEMY } from "../../project/fromAcademy";
import { TaskTool } from "../../project/Tasks";
import { SearchableList } from "../../../ui/SearchableList";
import { button as buttonClass, card as cardClass, ChromeLens, focus, AppLink } from "./Chrome";

// Academy › Tâches, d'après l'écran v1 `/academio/tasks` : les tâches du projet
// du pôle Academy et de toutes les sessions, projet par projet. Filtres
// « Toutes / Les miennes » et une session (bouton « Filtrer », jamais au
// changement du menu). « Ajouter une tâche » demande où la poser.
// Chaque projet se rend avec l'outil Tâches du projet v2, tel que l'onglet Tâches
// d'un projet le monte : cocher, ajouter dans une liste, un groupe ou en tâche libre,
// ajouter un groupe, monter ou descendre une liste ou un groupe (à la place du glisser),
// renommer un groupe. Le titre d'une liste ouvre sa page (renommer, décrire, déplacer,
// copier, archiver, mettre à la corbeille) et une tâche la sienne (modifier, déplacer
// dans une autre liste, copier, mettre à la corbeille) : ce sont les gestes du menu
// ··· de la v1. « Nouvelle liste » d'un projet qui n'a pas encore l'outil Tâches le
// crée avec sa première liste (comme la v1).

export function AcademyTasks() {
  const [params, setParams] = useSearchParams();
  const mine = params.get("filter") === "mine";
  const read = Number(params.get("session_id"));
  const sessionId = Number.isInteger(read) && read > 0 ? read : null;
  const [open, setOpen] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  const [announcement, setAnnouncement] = useState("");

  const link = (m: boolean, s: number | null) => {
    const p = new URLSearchParams();
    if (s) p.set("session_id", String(s));
    if (m) p.set("filter", "mine");
    const q = p.toString();
    return `/academy/tasks${q ? `?${q}` : ""}`;
  };

  const close = (returnFocus: boolean) => {
    setOpen(false);
    if (returnFocus) requestAnimationFrame(() => trigger.current?.focus());
  };

  return (
    <ChromeLens<Data>
      tab="tasks"
      thread={[{ label: "Tâches" }]}
      query={(active) => useAcademyTasks(mine, sessionId, active)}
      load="Chargement des tâches…"
      failure="Impossible de charger les tâches."
      actions={(d) =>
        d.destinations.length > 0 ? (
          <button
            ref={trigger}
            type="button"
            aria-expanded={open}
            aria-controls="nouvelle-tache-academy"
            onClick={() => (open ? close(false) : setOpen(true))}
            className={`${buttonClass.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}
          >
            <span aria-hidden="true">+</span>Nouvelle tâche
          </button>
        ) : null
      }
    >
      {(d) => (
        <>
          <p role="status" className="sr-only">
            {announcement}
          </p>
          <div className="flex flex-wrap items-center gap-3">
            <nav aria-label="Quelles tâches">
              <ul className="m-0 flex list-none gap-1 rounded-full bg-tuile-lavande p-1 text-sm font-bold">
                {([
                  [false, "Toutes"],
                  [true, "Les miennes"],
                ] as const).map(([m, label]) => (
                  <li key={label}>
                    <Link
                      to={link(m, sessionId)}
                      aria-current={mine === m ? "page" : undefined}
                      className={`inline-flex min-h-11 items-center whitespace-nowrap rounded-full px-4 no-underline ${focus} ${
                        mine === m ? "bg-white text-encre shadow-sm" : "text-texte-discret hover:text-encre"
                      }`}
                    >
                      {label}
                    </Link>
                  </li>
                ))}
              </ul>
            </nav>
            <SessionFilter
              sessions={d.sessions}
              chosen={d.filter.session_id}
              onFilter={(s) => setParams(new URLSearchParams(link(mine, s).split("?")[1] ?? ""))}
            />
          </div>

          {open && (
            <NewTask
              data={d}
              byDefault={d.filter.session_id}
              onCancel={() => close(true)}
              onAdded={(heading, project) => {
                setAnnouncement(`« ${heading} » ajoutée dans ${project}.`);
                close(true);
              }}
            />
          )}

          {d.projects.length === 0 ? (
            <div className={`${cardClass} p-6`}>
              <h2 className="m-0 text-xl font-black text-encre">Aucune tâche à faire.</h2>
            </div>
          ) : (
            <div className="flex flex-col gap-10">
              {d.projects.map((b) => (
                <ProjectBlock key={b.id} block={b} />
              ))}
            </div>
          )}
        </>
      )}
    </ChromeLens>
  );
}

const GROUP_LABELS = { a_venir: "À venir", passees: "Passées" } as const;

function SessionFilter({ sessions, chosen, onFilter }: { sessions: Data["sessions"]; chosen: number | null; onFilter: (id: number | null) => void }) {
  const [value, setValue] = useState(chosen ? String(chosen) : "");
  useEffect(() => setValue(chosen ? String(chosen) : ""), [chosen]);
  return (
    <form
      className="flex min-w-0 flex-wrap items-center gap-2"
      onSubmit={(e) => {
        e.preventDefault();
        onFilter(value ? Number(value) : null);
      }}
    >
      <SearchableList
        label="Filtrer par session"
        options={[
          { value: "", label: "Toutes les sessions" },
          ...sessions.map((s) => ({ value: String(s.id), label: s.name, group: GROUP_LABELS[s.group] })),
        ]}
        value={value}
        onChoose={setValue}
        testId="filtre-session"
        className="w-72 max-w-full"
      />
      <button type="submit" className={`${buttonClass} border border-encre/20 text-encre`}>
        Filtrer
      </button>
    </form>
  );
}

function ProjectBlock({ block: b }: { block: TaskBlock }) {
  const heading = useRef<HTMLHeadingElement>(null);
  const [announcement, setAnnouncement] = useState("");
  const titleId = `academy-taches-projet-${b.id}`;
  const dates = shortRange(b.from, b.until);
  return (
    <section aria-labelledby={titleId} id={`academio-tasks-project-${b.id}`} className="flex scroll-mt-24 flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 border-b border-encre/10 pb-1.5">
        <h2 id={titleId} ref={heading} tabIndex={-1} className="m-0 flex min-w-0 flex-wrap items-center gap-x-2 text-lg font-black text-encre focus:outline-2 focus:outline-prune">
          <span className="min-w-0 [overflow-wrap:anywhere]">
            {b.color && <span aria-hidden="true" className="mr-2 inline-block size-2.5 rounded-full align-middle" style={{ background: b.color }} />}
            {b.name}
          </span>
          {dates && <span className="text-xs font-bold uppercase tracking-[0.08em] text-texte-discret">{dates}</span>}
        </h2>
        <div className="flex flex-wrap items-center gap-x-3">
          {b.open_action && (
            <AppLink
              url={b.open_action.url}
              aria-label={`${b.open_action.label} ${b.name}`}
              className={`inline-flex min-h-11 items-center text-sm font-bold text-texte-discret underline hover:text-encre ${focus}`}
            >
              {b.open_action.label}
            </AppLink>
          )}
        </div>
      </div>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {b.todoset ? (
        <TaskTool data={b} projectId={String(b.id)} title={heading} level={3} taskPage moveTool={false} fromAcademy={FROM_ACADEMY} />
      ) : (
        <>
          <p className="m-0 text-sm text-texte-discret">Aucune liste pour l'instant.</p>
          {!b.project.read_only && <NewList block={b} title={heading} announce={setAnnouncement} />}
        </>
      )}
    </section>
  );
}

// « Nouvelle liste » dans un projet sans outil Tâches (v1 `academio/tasks#create_list`) :
// un nom, une description facultative, le suivi sur la colline. L'outil Tâches
// est installé avec la liste ; le focus rejoint le titre du projet, qui reste.
function NewList({ block, title: heading, announce }: { block: TaskBlock; title: RefObject<HTMLHeadingElement | null>; announce: (text: string) => void }) {
  const create = useNewAcademyList();
  const ids = useId();
  const [open, setOpen] = useState(false);
  const [name, setName] = useState("");
  const [hill, setHill] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  const trigger = useRef<HTMLButtonElement>(null);
  const field = useRef<HTMLInputElement>(null);
  const editor = useRef<EditorHandle>(null);
  const closeAgain = useRef(false);

  useEffect(() => {
    if (open) field.current?.focus();
    else if (closeAgain.current) {
      closeAgain.current = false;
      trigger.current?.focus();
    }
  }, [open]);

  const close = () => {
    closeAgain.current = true;
    setOpen(false);
    setName("");
    setHill(false);
    setError(null);
  };

  const fail = (text: string) => {
    setError(text);
    setNError((n) => n + 1);
    field.current?.focus();
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    const title = name.trim();
    if (!title) return fail("Donne un nom à la liste.");
    setError(null);
    const html = editor.current?.html() ?? "";
    create.mutate(
      { project_id: block.id, title: title, ...(emptyBody(html) ? {} : { description: html }), ...(hill ? { track_on_hill: true } : {}) },
      {
        onSuccess: () => {
          // Le bloc se recharge avec son outil Tâches (ce formulaire disparaît) : l'annonce vit dans le bloc,
          // et le focus se pose sur le titre du projet, qui reste.
          setOpen(false);
          setName("");
          setHill(false);
          announce(`Liste « ${title} » créée dans ${block.name}.`);
          heading.current?.focus();
        },
        onError: (err) =>
          fail(
            err instanceof ApiError && err.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire."
              : "La liste n'a pas pu être créée. Réessaie.",
          ),
      },
    );
  };

  if (!open) {
    return (
      <div>
        <button ref={trigger} type="button" onClick={() => setOpen(true)} className={`${buttonClass} bg-encre text-white`}>
          Nouvelle liste
        </button>
      </div>
    );
  }

  return (
    <form
      noValidate
      onSubmit={send}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          close();
        }
      }}
      aria-label={`Nouvelle liste dans ${block.name}`}
      className="flex flex-col gap-4 rounded-2xl border border-encre/10 bg-white px-4 py-4 shadow-sm sm:px-6"
    >
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-nom`} className="text-sm font-bold text-encre">
          Nom de la liste
        </label>
        <input
          ref={field}
          id={`${ids}-nom`}
          type="text"
          value={name}
          autoComplete="off"
          maxLength={500}
          readOnly={create.isPending}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${ids}-erreur` : undefined}
          onChange={(e) => setName(e.target.value)}
          className={`min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base font-bold text-encre sm:text-[15px] ${focus}`}
        />
        {error && (
          <p key={nError} id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
          </p>
        )}
      </div>
      <Body ids={ids} editor={editor} initial="" label="Description (facultative)" />
      <label className="inline-flex min-h-11 items-center gap-2 text-sm font-bold text-encre">
        <input type="checkbox" checked={hill} onChange={(e) => setHill(e.target.checked)} className="size-5" />
        Suivre cette liste sur la colline
      </label>
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={create.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {create.isPending ? "Création…" : "Créer la liste"}
        </button>
        <button type="button" onClick={close} className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function NewTask({
  data: d,
  byDefault,
  onCancel,
  onAdded,
}: {
  data: Data;
  byDefault: number | null;
  onCancel: () => void;
  onAdded: (heading: string, project: string) => void;
}) {
  const add = useAddAcademyTask();
  const first = d.destinations.find((p) => p.id === byDefault) ?? d.destinations[0]!;
  const [heading, setTitle] = useState("");
  const [project, setProject] = useState(String(first.id));
  const [dueDate, setDueDate] = useState("");
  const [forWhom, setFor] = useState("");
  const [error, setError] = useState<string | null>(null);
  const field = useRef<HTMLInputElement>(null);

  useEffect(() => field.current?.focus(), []);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    const text = heading.trim();
    if (!text) {
      setError("Écris ce qu'il faut faire.");
      field.current?.focus();
      return;
    }
    setError(null);
    const name = d.destinations.find((p) => String(p.id) === project)?.name ?? "";
    add.mutate(
      { project_id: Number(project), title: text, ...(dueDate ? { due_on: dueDate } : {}), ...(forWhom ? { assignee_ids: [Number(forWhom)] } : {}) },
      {
        onSuccess: () => onAdded(text, name),
        onError: () => {
          setError("La tâche n'a pas pu être ajoutée. Réessaie.");
          field.current?.focus();
        },
      },
    );
  };

  const check = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre placeholder:text-texte-discret ${focus}`;
  const label = "flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce";
  return (
    <section id="nouvelle-tache-academy" aria-labelledby="titre-nouvelle-tache" className={`${cardClass} p-5`}>
      <h2 id="titre-nouvelle-tache" className="m-0 text-xl font-black text-encre">
        Ajouter une tâche
      </h2>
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
      >
        <label className={`${label} sm:col-span-2`}>
          Tâche
          <input
            ref={field}
            value={heading}
            onChange={(e) => setTitle(e.target.value)}
            maxLength={500}
            autoComplete="off"
            placeholder="Que faut-il faire ?"
            aria-invalid={error !== null}
            aria-describedby={error ? "erreur-tache-academy" : undefined}
            className={check}
          />
        </label>
        <div className="sm:col-span-2">
          <SearchableList
            label="Dans"
            visibleLabel={label}
            options={d.destinations.map((p) => ({ value: String(p.id), label: p.name }))}
            value={project}
            onChoose={setProject}
            testId="nouvelle-tache-projet"
          />
        </div>
        <label className={label}>
          Échéance
          <input type="date" value={dueDate} onChange={(e) => setDueDate(e.target.value)} className={check} />
        </label>
        <SearchableList
          label="Pour"
          visibleLabel={label}
          options={[{ value: "", label: "Personne" }, ...d.people.map((p) => ({ value: String(p.id), label: p.name }))]}
          value={forWhom}
          onChoose={setFor}
          testId="nouvelle-tache-pour"
        />
        {error && (
          <p id="erreur-tache-academy" role="alert" className="m-0 text-sm text-alerte sm:col-span-2 lg:col-span-4">
            {error}
          </p>
        )}
        <div className="flex flex-wrap items-end gap-2 sm:col-span-2">
          <button type="submit" aria-disabled={add.isPending} className={`${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
            Ajouter
          </button>
          <button type="button" onClick={onCancel} className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}>
            Annuler
          </button>
        </div>
      </form>
    </section>
  );
}
