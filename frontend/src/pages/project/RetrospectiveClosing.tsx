import { useState, type FormEvent } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useAddAction, useCompleteAction, useStartFollowUp, type RetroAction, type RetrospectivePage } from "../../api/projectRetrospectives";
import { completingClasses, useTaskCheckOff } from "../../lib/taskCompletion";
import { openRecording } from "../../lib/v1";
import { SearchableList } from "../../ui/SearchableList";
import { focus } from "../academy/AcademyLayout";
import { useRefocus, type Feedback } from "../meetings/Common";
import { link as linkClass, primary as primaryClass, retrosPath, useBoardId } from "./Retrospectives";
import { fieldClass, labelClass, TextField, type Autosave } from "./retroFields";

// The end of the retro, after the v1 partials `_decisions`, `_follow` and
// `_observations`: step 4, where the actions decided become to-dos of the
// project (three at most, each with someone and a date); « Suivi », the
// checklist that makes the lessons travel, the date of the follow-up visit and
// « Préparer la rétro de suivi »; and, on a follow-up retro, what was seen
// back on the ground. Fields save themselves as they are written; an action
// goes through POST /recordings (type Todo, parent the retro) and its
// completion through PATCH /recordings/:id.

const secondaryClass = `${focus} inline-flex min-h-11 items-center justify-center rounded-full border-2 border-prune bg-white px-4 font-bold text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`;
const underClass = "m-0 text-base font-extrabold text-encre";

type Props = { data: RetrospectivePage; autosave: Autosave; feedback: Feedback };

function Intro({ children, minutes }: { children: string; minutes?: number }) {
  return (
    <p className="m-0 max-w-3xl text-encre-douce">
      {minutes && <span className="mr-2 inline-block rounded-full bg-tuile-lavande px-2 py-0.5 text-sm font-semibold text-encre-douce">{minutes} min</span>}
      {children}
    </p>
  );
}

function actionRefusal(e: unknown, max: number, fallback: string) {
  if (e instanceof ApiError && e.code === "retro_actions_full") return `${max} tâches au plus : c'est la règle de la trame. La page vient d'être relue.`;
  if (e instanceof ApiError && e.code === "read_only_project") return "Tu lis ce projet sans pouvoir y écrire : la rétro ne se change pas d'ici.";
  if (e instanceof ApiError && e.status === 404) return "Cette tâche n'est plus là : la page vient d'être relue.";
  return fallback;
}

// ── Observations (a follow-up retro only) ─────────────────────────────────────

const OBSERVATIONS: [string, string][] = [
  ["survival", "Taux de reprise des plants, espèces qui ont souffert"],
  ["ownership", "Appropriation du lieu par le client, entretien réellement fait"],
  ["differently", "Ce qu'on concevrait différemment aujourd'hui"],
];

export function Observations({ data, autosave }: Omit<Props, "feedback">) {
  const r = data.retrospective;
  return (
    <>
      <Intro>Ce qu'on a vu en revenant sur le terrain ; c'est la matière de cette rétro de suivi.</Intro>
      <div className="grid min-w-0 gap-3 lg:grid-cols-3">
        {OBSERVATIONS.map(([key, label]) => (
          <TextField
            key={key}
            id={`retro-observation-${key}`}
            label={label}
            value={r.follow_up_observations[key] ?? ""}
            rows={4}
            field={(v) => ({ follow_up_observations: { [key]: v } })}
            autosave={autosave}
          />
        ))}
      </div>
    </>
  );
}

// ── 4. Décisions ──────────────────────────────────────────────────────────────

export function Decisions({ data, feedback }: Omit<Props, "autosave">) {
  const r = data.retrospective;
  const projectId = data.project.id;
  const complete = useCompleteAction(projectId, r.id, data.project.hub_id);
  const refocus = useRefocus();
  const full = r.actions.length >= r.max_actions;

  const toggle = (id: number, title: string, completed: boolean, onDone: () => void, onError: () => void) => {
    if (complete.isPending) return;
    complete.mutate(
      { id, completed },
      {
        onSuccess: () => {
          onDone();
          feedback.announce(completed ? `« ${title} » est faite.` : `« ${title} » est à refaire.`);
        },
        onError: (e) => {
          onError();
          feedback.refuse(actionRefusal(e, r.max_actions, "La tâche n'a pas pu être cochée. Réessaie dans un instant."));
        },
      },
    );
  };

  return (
    <>
      <Intro minutes={10}>
        On choisit 3 tâches maximum parmi les pistes KISS, par vote (3 gommettes par personne). Une tâche sans responsable ni échéance n'est pas une
        tâche.
      </Intro>
      <p className="m-0 text-sm text-encre-douce">
        {r.actions_list ? (
          <>
            Chaque tâche rejoint le projet, dans la liste « {r.actions_list.title} » : elle arrive dans « Mes tâches » de la personne responsable.{" "}
            {/* The list itself, as v1 `todolist_path` (the Tasks tab links its lists the same way). */}
            <a href={openRecording(r.actions_list.id)} className={linkClass}>
              Voir la liste de tâches
            </a>
          </>
        ) : (
          "Chaque tâche rejoint le projet, dans une liste à son nom ; elle arrive dans « Mes tâches » de la personne responsable."
        )}
      </p>

      <h3 id="retro-actions-heading" data-focus="retro-actions" tabIndex={-1} className={`${underClass} outline-none`}>
        Tâches décidées{" "}
        <span className="font-semibold text-texte-discret">
          ({r.actions.length} sur {r.max_actions})
        </span>
      </h3>
      {r.actions.length === 0 ? (
        <p className="m-0 text-texte-discret">Aucune tâche décidée pour l'instant.</p>
      ) : (
        <ul aria-labelledby="retro-actions-heading" className="m-0 flex list-none flex-col gap-2 p-0" data-testid="retro-actions">
          {r.actions.map((a) => (
            <RetroActionLine
              key={a.id}
              a={a}
              projectId={projectId}
              writable={data.project.writable}
              pending={complete.isPending}
              onToggle={(completed, onDone, onError) => toggle(a.id, a.title, completed, onDone, onError)}
            />
          ))}
        </ul>
      )}

      {data.project.writable &&
        (full ? (
          <p className="m-0 font-semibold text-ton-succes" data-testid="retro-actions-full">
            Les {r.max_actions} tâches sont décidées.
          </p>
        ) : (
          <ActionForm data={data} feedback={feedback} refocus={refocus} />
        ))}
      <p className="m-0 text-sm text-encre-douce">Le point est fait à la réunion d'équipe suivante.</p>
    </>
  );
}

function RetroActionLine({
  a,
  projectId,
  writable,
  pending,
  onToggle,
}: {
  a: RetroAction;
  projectId: number;
  writable: boolean;
  pending: boolean;
  onToggle: (completed: boolean, onDone: () => void, onError: () => void) => void;
}) {
  const { completing, begin, cancel } = useTaskCheckOff();
  const flourish = completingClasses(completing, false);
  const done = a.completed || completing;
  const tick = (next: boolean) => {
    if (pending || completing) return;
    if (!next) {
      onToggle(false, cancel, cancel);
      return;
    }
    begin(() => onToggle(true, cancel, cancel));
  };
  return (
    <li className={`flex min-w-0 items-start gap-3 rounded-xl border border-encre/10 bg-white px-3 py-2 ${flourish.row}`} data-testid="retro-action">
      <label className="inline-flex h-11 w-11 shrink-0 cursor-pointer items-center justify-center">
        <input
          type="checkbox"
          checked={done}
          disabled={!writable || completing}
          aria-disabled={pending || undefined}
          onChange={(e) => tick(e.target.checked)}
          className={`h-5 w-5 accent-prune ${focus} ${flourish.box}`}
        />
        <span className="sr-only">Fait : {a.title}</span>
      </label>
      <div className="flex min-w-0 flex-1 flex-col">
        <Link
          to={`/projects/${projectId}/todos/${a.id}`}
          className={`${focus} inline-flex min-h-11 items-center font-bold [overflow-wrap:anywhere] ${done ? "text-texte-discret line-through" : "text-encre"} hover:underline ${flourish.title}`}
        >
          {a.title}
        </Link>
        <p className="m-0 text-sm text-encre-douce [overflow-wrap:anywhere]">
          Responsable : {a.assignees.length ? a.assignees.join(", ") : "personne"} · Échéance : {a.due_on_label ?? "aucune"}
        </p>
      </div>
    </li>
  );
}

type Missing = { title: boolean; due: boolean; n: number };

function ActionForm({ data, feedback, refocus }: { data: RetrospectivePage; feedback: Feedback; refocus: (name: string) => void }) {
  const r = data.retrospective;
  const add = useAddAction(data.project.id, r.id, data.project.hub_id);
  const [title, setTitle] = useState("");
  const [assigned, setAssigned] = useState("");
  const [due, setDue] = useState("");
  // Each refusal has its number: the same refusal, repeated, is said again.
  const [missing, setMissing] = useState<Missing | null>(null);
  // The server refused the person (they cannot see the project): numbered too.
  const [foreign, setForeign] = useState(0);
  // The KISS tracks with votes, the most voted first (v1 shows five).
  const tracks = r.notes
    .filter((n) => ["keep", "improve", "start", "stop"].includes(n.kind) && n.votes_count > 0)
    .sort((a, b) => b.votes_count - a.votes_count || a.id - b.id)
    .slice(0, 5);

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    const t = title.trim();
    if (!t || !due) {
      setMissing((m) => ({ title: !t, due: !due, n: (m?.n ?? 0) + 1 }));
      refocus(!t ? "retro-action-title" : "retro-action-due");
      return;
    }
    setMissing(null);
    add.mutate(
      { title: t, assignee_id: assigned ? Number(assigned) : null, due_on: due },
      {
        onSuccess: () => {
          setTitle("");
          setAssigned("");
          setDue("");
          feedback.announce(`Tâche ajoutée au projet : « ${t} ».`);
          // The third one closes the form: the focus goes to the list.
          refocus(r.actions.length + 1 >= r.max_actions ? "retro-actions" : "retro-action-title");
        },
        onError: (x) => {
          // The person chosen is the field at fault: said on it, and the focus goes there.
          if (x instanceof ApiError && x.code === "not_project_members") {
            setForeign((n) => n + 1);
            refocus("retro-action-assignee");
            return;
          }
          feedback.refuse(actionRefusal(x, r.max_actions, "La tâche n'a pas pu être ajoutée. Ce que tu as écrit est gardé : réessaie dans un instant."));
        },
      },
    );
  };

  const message = missing && (missing.title && missing.due ? "Donne un intitulé et une échéance à la tâche." : missing.title ? "Donne un intitulé à la tâche." : "Donne une échéance à la tâche.");

  return (
    <form onSubmit={submit} noValidate className="flex min-w-0 flex-col gap-3 rounded-xl bg-fond-vide p-3" aria-labelledby="retro-action-form-title" data-testid="retro-action-form">
      <h3 id="retro-action-form-title" className={underClass}>
        Décider une tâche
      </h3>
      {tracks.length > 0 && (
        <div className="flex min-w-0 flex-col gap-1">
          <p id="retro-tracks" className="m-0 text-sm text-encre-douce">
            Pistes les plus votées : choisis-en une pour la reprendre comme intitulé.
          </p>
          <ul aria-labelledby="retro-tracks" className="m-0 flex list-none flex-wrap gap-2 p-0">
            {tracks.map((n) => (
              <li key={n.id} className="min-w-0">
                <button
                  type="button"
                  onClick={() => {
                    setTitle(n.text);
                    setMissing((m) => (m ? { ...m, title: false } : m));
                    refocus("retro-action-title");
                  }}
                  className={`${focus} inline-flex min-h-11 max-w-full items-center gap-1 rounded-full bg-white px-3 text-left text-sm font-semibold text-encre ring-1 ring-inset ring-encre/10 hover:ring-prune`}
                >
                  <span className="[overflow-wrap:anywhere]">{n.text}</span>
                  <span className="shrink-0 text-texte-discret">
                    · {n.votes_count} vote{n.votes_count > 1 ? "s" : ""}
                  </span>
                </button>
              </li>
            ))}
          </ul>
        </div>
      )}
      <div className="grid min-w-0 gap-3 md:grid-cols-[1fr_14rem_11rem]">
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor="retro-action-title" className={labelClass}>
            Tâche
          </label>
          <input
            id="retro-action-title"
            data-focus="retro-action-title"
            value={title}
            autoComplete="off"
            placeholder="Commencer par un verbe…"
            aria-invalid={missing?.title || undefined}
            aria-describedby={missing?.title ? "retro-action-error" : undefined}
            onChange={(e) => {
              setTitle(e.target.value);
              setMissing((m) => (m ? { ...m, title: false } : m));
            }}
            className={`${fieldClass} min-h-11`}
          />
        </div>
        <div className="flex min-w-0 flex-col gap-1">
          <span className={labelClass} aria-hidden="true">
            Responsable
          </span>
          <div data-focus="retro-action-assignee" className="min-w-0">
            <SearchableList
              etiquette="Responsable"
              inputId="retro-action-assignee"
              options={[{ valeur: "", libelle: "Personne" }, ...data.members.map((m) => ({ valeur: String(m.id), libelle: m.name }))]}
              valeur={assigned}
              onChoose={(v) => {
                setAssigned(v);
                setForeign(0);
              }}
              invalid={foreign > 0 || undefined}
              describedBy={foreign > 0 ? "retro-action-assignee-error" : undefined}
              testId="retro-action-assignee"
            />
          </div>
        </div>
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor="retro-action-due" className={labelClass}>
            Échéance
          </label>
          <input
            id="retro-action-due"
            data-focus="retro-action-due"
            type="date"
            value={due}
            aria-invalid={missing?.due || undefined}
            aria-describedby={missing?.due ? "retro-action-error" : undefined}
            onChange={(e) => {
              setDue(e.target.value);
              setMissing((m) => (m ? { ...m, due: false } : m));
            }}
            className={`${fieldClass} min-h-11`}
          />
        </div>
      </div>
      {foreign > 0 && (
        <p key={`foreign-${foreign}`} id="retro-action-assignee-error" role="alert" className="m-0 text-sm font-bold text-alerte">
          Cette personne ne voit pas ce projet : choisis un autre responsable.
        </p>
      )}
      {missing && (missing.title || missing.due) && (
        <p key={missing.n} id="retro-action-error" role="alert" className="m-0 text-sm font-bold text-alerte">
          {message}
        </p>
      )}
      <div>
        <button type="submit" aria-disabled={add.isPending || undefined} className={primaryClass}>
          {add.isPending ? "Ajout…" : "Ajouter la tâche"}
        </button>
      </div>
    </form>
  );
}

// ── Suivi ─────────────────────────────────────────────────────────────────────

const CHECKLIST: [string, string][] = [
  ["archive", "Archiver cette rétro avec le projet, dans sa carte Semisto Designer"],
  ["templates", "Mettre à jour les modèles concernés (devis, checklist de visite, trame de présentation client)"],
  ["playbook", "Ajouter les leçons transversales au Playbook"],
  ["thanks", "Envoyer un mot de remerciement au client avec la suite prévue"],
  ["follow_up_visit", "Programmer la visite de suivi à 1 an (et idéalement à 3 ans)"],
];

export function Follow({ data, autosave, feedback }: Props) {
  const r = data.retrospective;
  const navigate = useNavigate();
  const start = useStartFollowUp(data.project.id, data.project.hub_id, data.board.id);
  const [checked, setChecked] = useState(r.checklist);
  const [followUpOn, setFollowUpOn] = useState(r.follow_up_on ?? "");
  const boardId = useBoardId();

  const prepare = () => {
    if (start.isPending) return;
    start.mutate(
      { held_on: followUpOn || null, facilitator_id: r.facilitator?.id ?? null },
      {
        onSuccess: (x) =>
          navigate(retrosPath(data.project.id, boardId, `/${x.recording.id}`), {
            state: { annonce: "Rétro de suivi créée, avec la même trame." },
          }),
        onError: (e) => feedback.refuse(actionRefusal(e, r.max_actions, "La rétro de suivi n'a pas pu être créée. Réessaie dans un instant.")),
      },
    );
  };

  return (
    <>
      <Intro>
        La rétro n'a de valeur que si les leçons changent la façon de travailler sur le projet suivant. Une personne désignée s'en charge dans la
        semaine.
      </Intro>
      <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0" data-testid="retro-checklist">
        <legend className={`${underClass} mb-1 p-0`}>À faire dans la semaine</legend>
        {CHECKLIST.map(([item, label]) => (
          <label key={item} className="flex min-h-11 cursor-pointer items-start gap-3 py-1 text-[15px] text-encre">
            <input
              type="checkbox"
              checked={!!checked[item]}
              disabled={autosave.readOnly}
              onChange={(e) => {
                setChecked((c) => ({ ...c, [item]: e.target.checked }));
                autosave.now(`checklist-${item}`, { checklist: { [item]: e.target.checked } });
              }}
              className={`mt-0.5 h-5 w-5 shrink-0 accent-prune ${focus}`}
            />
            <span className="min-w-0 [overflow-wrap:anywhere]">{label}</span>
          </label>
        ))}
      </fieldset>
      <div className="flex max-w-xs min-w-0 flex-col gap-1">
        <label htmlFor="retro-follow-up-on" className={labelClass}>
          Date de la visite de suivi
        </label>
        <input
          id="retro-follow-up-on"
          type="date"
          value={followUpOn}
          readOnly={autosave.readOnly}
          onChange={(e) => {
            setFollowUpOn(e.target.value);
            autosave.now("follow_up_on", { follow_up_on: e.target.value });
          }}
          className={`${fieldClass} min-h-11`}
        />
      </div>
      <div className="flex min-w-0 flex-col gap-1">
        <h3 className={underClass}>Lors de la visite de suivi, on observe :</h3>
        <ul className="m-0 list-disc pl-5 text-[15px] text-encre-douce">
          <li>le taux de reprise des plants et les espèces qui ont souffert ;</li>
          <li>l'appropriation du lieu par le client et l'entretien réellement fait ;</li>
          <li>ce qu'on concevrait différemment aujourd'hui.</li>
        </ul>
        <p className="m-0 text-sm text-encre-douce">Ces observations alimentent une courte rétro de suivi (30 min) avec la même trame.</p>
      </div>
      {data.project.writable && r.kind !== "follow_up" && (
        <div>
          <button type="button" onClick={prepare} aria-disabled={start.isPending || undefined} className={secondaryClass} data-testid="retro-start-follow-up">
            {start.isPending ? "Création…" : "Préparer la rétro de suivi"}
          </button>
        </div>
      )}
    </>
  );
}
