import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link } from "react-router";
import { ApiError } from "../api/client";
import {
  useArchive,
  useChoice,
  useCreateTask,
  useMove,
  useFileReminder,
  type HubChoice,
  type Minutes,
  type Destination,
} from "../api/myTasks";
import { SearchableList, type Option } from "../ui/SearchableList";

// Les gestes de « Mes tâches » que la v1 offrait dans sa popup, avec les mêmes
// modèles côté serveur :
//   • la création rapide (`QuickTask`) : une to-do dans un projet, un point
//     pour une réunion à venir, ou un rappel à soi ;
//   • déplacer une to-do de liste, ou ranger un rappel (`TaskMove`), dans une
//     destination cherchable ;
//   • archiver une tâche (le geste de la spine, restaurable depuis le projet).
// Chaque geste se joue dans le hub de ce qu'il touche (X-Hub-Id).

const fieldClass =
  "min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre focus-visible:outline-2 focus-visible:outline-prune aria-[invalid=true]:border-alerte";
const buttonClass =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-sm font-bold focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-60";
const mainClass = `${buttonClass} bg-encre text-white`;
const secondaryClass = `${buttonClass} border border-encre/14 bg-white text-encre-douce`;
const textErrorClass = "m-0 text-sm font-semibold text-alerte";
const helpClass = "m-0 text-sm text-texte-discret";

const DESTINATIONS: { id: Destination; label: string }[] = [
  { id: "project", label: "Équipe ou activité" },
  { id: "meeting", label: "Pour une réunion" },
  { id: "reminder", label: "Rappel perso" },
];

// « 4 déc. », comme la v1 (`%-d %b`).
const shortDay = (iso: string) => new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", { day: "numeric", month: "short" });

// Ce que le serveur dit d'un refus : les phrases du modèle, sinon un message.
function messageOf(e: unknown, defaultValue: string) {
  if (e instanceof ApiError) {
    const err = (e.details as { error?: { messages?: string[]; message?: string } }).error;
    if (err?.messages?.length) return err.messages.join(" ");
    if (err?.message) return err.message;
    if (e.status === 404) return "Cette tâche est introuvable, ou tu n'y as plus accès.";
  }
  return defaultValue;
}

// Le focus se pose dans un effet, une fois la cible rendue : la clé change à
// chaque demande, même vers la même cible.
function useFocusRequest<C extends string>(ids: Record<C, string>) {
  const [request, setRequest] = useState<{ target: C; n: number } | null>(null);
  useEffect(() => {
    if (request) document.getElementById(ids[request.target])?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [request]);
  return (target: C) => setRequest((d) => ({ target: target, n: (d?.n ?? 0) + 1 }));
}

// ── La création rapide ──────────────────────────────────────────────────────

type FieldError = { field: "title" | "project" | "meeting" | "hub"; message: string };

export function NewTask({
  id,
  announce,
  onClose,
  destinationInitial = "project",
}: {
  id: string;
  announce: (m: string) => void;
  onClose: () => void;
  // « Nouveau rappel » (les post-it) ouvre le formulaire sur « Rappel perso ».
  destinationInitial?: Destination;
}) {
  const choice = useChoice(true);
  const create = useCreateTask();
  const base = useId();
  const ids = {
    title: `${base}-titre`,
    project: `${base}-projet`,
    meeting: `${base}-reunion`,
    hub: `${base}-hub`,
    error: `${base}-erreur`,
  };
  const focus = useFocusRequest(ids);

  const [title, setTitle] = useState("");
  const [destination, setDestination] = useState<Destination>(destinationInitial);
  const [project, setProject] = useState("");
  const [meeting, setMeeting] = useState("");
  const [hubReminder, setHubReminder] = useState("");
  const [due, setDue] = useState("");
  const [error, setError] = useState<(FieldError & { n: number }) | null>(null);
  const [done, setDone] = useState<Minutes | null>(null);

  // Le titre prend le focus à l'ouverture, une fois le formulaire rendu.
  const ready = !!choice.data;
  useEffect(() => {
    if (ready) focus("title");
  }, [ready]); // eslint-disable-line react-hooks/exhaustive-deps

  const hubs = choice.data ?? [];
  const several = hubs.length > 1;
  const prefix = (h: HubChoice) => (several ? `${h.name} › ` : "");
  const projectOptions: Option[] = [
    { value: "", label: "Choisir une équipe ou une activité…" },
    ...hubs.flatMap((h) => h.projects.map((p) => ({ value: `${h.id}:${p.id}`, label: `${prefix(h)}${p.name}` }))),
  ];
  const meetingOptions: Option[] = [
    { value: "", label: "Choisir une réunion…" },
    ...hubs.flatMap((h) =>
      h.meetings.map((m) => ({
        value: `${h.id}:${m.id}`,
        label: `${prefix(h)}${m.title} · ${shortDay(m.date)} (${m.organizes ? "tu organises" : "tu participes"})`,
      })),
    ),
  ];
  const optionsHubs: Option[] = [{ value: "", label: "Choisir un hub…" }, ...hubs.map((h) => ({ value: String(h.id), label: h.name }))];
  const noProject = projectOptions.length === 1;
  const noMeeting = meetingOptions.length === 1;

  const refuse = (e: FieldError) => {
    setError((x) => ({ ...e, n: (x?.n ?? 0) + 1 }));
    focus(e.field);
  };
  const errorOn = (c: FieldError["field"]) => (error?.field === c ? error : null);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    setDone(null);
    if (!title.trim()) return refuse({ field: "title", message: "Écris d'abord ce qu'il y a à faire." });
    const [hubId, target] = (destination === "project" ? project : destination === "meeting" ? meeting : "").split(":").map(Number);
    if (destination === "project" && !target) return refuse({ field: "project", message: "Choisis une équipe ou une activité." });
    if (destination === "meeting" && !target) return refuse({ field: "meeting", message: "Choisis une réunion." });
    const reminderHub = several ? Number(hubReminder) : hubs[0]?.id;
    if (destination === "reminder" && !reminderHub) return refuse({ field: "hub", message: "Choisis le hub du rappel." });
    setError(null);
    create.mutate(
      {
        hubId: destination === "reminder" ? reminderHub! : hubId!,
        title: title.trim(),
        destination,
        due_on: destination === "meeting" ? null : due || null,
        project_id: destination === "project" ? target : null,
        schedule_entry_id: destination === "meeting" ? target : null,
      },
      {
        onSuccess: (cr) => {
          setDone(cr);
          announce(cr.message);
          // La v1 garde la destination choisie : on enchaîne la suivante.
          setTitle("");
          setDue("");
          focus("title");
        },
      },
    );
  };

  return (
    <section id={id} aria-labelledby={`${base}-legende`} className="rounded-2xl border border-encre/10 bg-white p-4 shadow-sm sm:p-6">
      <h2 id={`${base}-legende`} className="m-0 text-lg font-black text-encre">
        Nouvelle tâche
      </h2>
      {choice.isPending ? (
        <p role="status" className={helpClass}>
          Chargement des destinations…
        </p>
      ) : choice.isError ? (
        <div role="alert" className="mt-2 flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes équipes, tes activités et tes réunions.</p>
          <button type="button" onClick={() => void choice.refetch()} className={mainClass}>
            Réessayer
          </button>
        </div>
      ) : (
        <form noValidate onSubmit={send} className="mt-3 flex flex-col gap-4" data-testid="nouvelle-tache">
          <div className="flex flex-col gap-1">
            <label htmlFor={ids.title} className="text-sm font-bold text-encre-douce">
              Intitulé de la tâche
            </label>
            <input
              id={ids.title}
              type="text"
              value={title}
              placeholder="Ce qu'il y a à faire…"
              onChange={(e) => setTitle(e.target.value)}
              aria-invalid={errorOn("title") ? true : undefined}
              aria-describedby={errorOn("title") ? ids.error : undefined}
              className={fieldClass}
            />
            {errorOn("title") && <FieldErrorText key={error!.n} id={ids.error} message={error!.message} />}
          </div>

          <fieldset className="m-0 flex flex-col gap-1 border-0 p-0">
            <legend className="mb-1 p-0 text-sm font-bold text-encre-douce">Où l'envoyer</legend>
            <div className="flex flex-wrap gap-x-4">
              {DESTINATIONS.map((d) => (
                <label key={d.id} className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-[15px]">
                  <input
                    type="radio"
                    name={`${base}-destination`}
                    value={d.id}
                    checked={destination === d.id}
                    onChange={() => {
                      setDestination(d.id);
                      setError(null);
                    }}
                    className="h-5 w-5 accent-prune"
                  />
                  {d.label}
                </label>
              ))}
            </div>
          </fieldset>

          {destination === "project" &&
            (noProject ? (
              <p className={helpClass}>Aucune de tes équipes n'a de liste de tâches.</p>
            ) : (
              <div className="flex flex-col gap-1">
                <SearchableList
                  label="Équipe ou activité de la tâche"
                  visibleLabel="text-sm font-bold text-encre-douce"
                  options={projectOptions}
                  value={project}
                  onChoose={(v) => {
                    setProject(v);
                    if (error?.field === "project") setError(null);
                  }}
                  inputId={ids.project}
                  invalid={!!errorOn("project")}
                  describedBy={errorOn("project") ? ids.error : `${base}-aide-projet`}
                  testId="choix-projet"
                />
                <p id={`${base}-aide-projet`} className={helpClass}>
                  Elle arrive dans les tâches sans liste, assignée à toi.
                </p>
                {errorOn("project") && <FieldErrorText key={error!.n} id={ids.error} message={error!.message} />}
              </div>
            ))}

          {destination === "meeting" &&
            (noMeeting ? (
              <p className={helpClass}>Aucune réunion à venir où tu es participant·e ou organisateur·rice dans les 60 prochains jours.</p>
            ) : (
              <div className="flex flex-col gap-1">
                <SearchableList
                  label="Réunion de la tâche"
                  visibleLabel="text-sm font-bold text-encre-douce"
                  options={meetingOptions}
                  value={meeting}
                  onChoose={(v) => {
                    setMeeting(v);
                    if (error?.field === "meeting") setError(null);
                  }}
                  inputId={ids.meeting}
                  invalid={!!errorOn("meeting")}
                  describedBy={errorOn("meeting") ? ids.error : `${base}-aide-reunion`}
                  testId="choix-reunion"
                />
                <p id={`${base}-aide-reunion`} className={helpClass}>
                  Si tu organises, le point va à l'ordre du jour ; sinon, il est proposé aux organisateurs.
                </p>
                {errorOn("meeting") && <FieldErrorText key={error!.n} id={ids.error} message={error!.message} />}
              </div>
            ))}

          {destination === "reminder" && (
            <div className="flex flex-col gap-1">
              {several && (
                <SearchableList
                  label="Hub du rappel"
                  visibleLabel="text-sm font-bold text-encre-douce"
                  options={optionsHubs}
                  value={hubReminder}
                  onChoose={(v) => {
                    setHubReminder(v);
                    if (error?.field === "hub") setError(null);
                  }}
                  inputId={ids.hub}
                  invalid={!!errorOn("hub")}
                  describedBy={errorOn("hub") ? ids.error : undefined}
                  testId="choix-hub"
                />
              )}
              <p className={helpClass}>Rien que pour toi. Il reste ici, dans « Mes tâches », jusqu'à ce que tu le coches.</p>
              {errorOn("hub") && <FieldErrorText key={error!.n} id={ids.error} message={error!.message} />}
            </div>
          )}

          {destination !== "meeting" && (
            <div className="flex flex-col gap-1 sm:max-w-xs">
              <label htmlFor={`${base}-due`} className="text-sm font-bold text-encre-douce">
                Échéance (facultative)
              </label>
              <input id={`${base}-due`} type="date" value={due} onChange={(e) => setDue(e.target.value)} className={fieldClass} />
            </div>
          )}

          {create.isError && (
            <p key={create.submittedAt} role="alert" className={textErrorClass}>
              {messageOf(create.error, "La tâche n'a pas été ajoutée. Réessaie dans un instant.")}
            </p>
          )}
          {done && (
            <p className="m-0 text-sm font-semibold text-ton-succes" data-testid="tache-ajoutee">
              {done.message}
              {done.url && (
                <>
                  {" "}
                  <Link to={done.url.replace(/^\/app/, "")} className="inline-flex min-h-11 items-center font-bold text-prune underline">
                    Ouvrir
                  </Link>
                </>
              )}
            </p>
          )}

          <div className="flex flex-wrap gap-2">
            <button type="submit" aria-disabled={create.isPending || undefined} className={mainClass}>
              {create.isPending ? "Ajout…" : "Ajouter"}
            </button>
            <button type="button" onClick={onClose} className={secondaryClass}>
              Fermer
            </button>
          </div>
        </form>
      )}
    </section>
  );
}

function FieldErrorText({ id, message }: { id: string; message: string }) {
  return (
    <p id={id} role="alert" className={textErrorClass}>
      {message}
    </p>
  );
}

// ── Déplacer et archiver, sous une ligne ────────────────────────────────────

export type Target =
  | { kind: "tache"; id: number; hubId: number | null; title: string; movable: boolean; place: string | null }
  | { kind: "rappel"; id: number; hubId: number; title: string };

// La barre des gestes d'une ligne, ouverte par « ⋯ ». `afterDisappearance` pose
// le focus ailleurs quand la ligne va quitter l'écran (archivée, rappel rangé) ;
// `renderFocus` le rend au bouton « ⋯ » quand la barre se referme.
export function RowActions({
  id,
  target,
  announce,
  afterDisappearance,
  returnFocus,
  directMove = false,
}: {
  id: string;
  target: Target;
  announce: (m: string) => void;
  afterDisappearance: () => void;
  returnFocus: () => void;
  // Ouvert droit sur le choix de la destination (le tiroir d'un rappel) : « Annuler » referme.
  directMove?: boolean;
}) {
  const base = useId();
  const ids = { move: `${base}-deplacer`, archiver: `${base}-archiver`, combo: `${base}-combo` };
  const focus = useFocusRequest(ids);
  const [mode, setMode] = useState<"bar" | "move">(directMove ? "move" : "bar");
  const archive = useArchive();
  const canMove = target.kind === "rappel" || target.movable;

  // La barre s'ouvre sur son premier geste.
  useEffect(() => {
    if (!directMove) focus(canMove ? "move" : "archiver");
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <div id={id} className={`flex flex-col gap-3 pb-3 ${directMove ? "" : "pl-8"}`} data-testid="gestes-ligne">
      {mode !== "move" && (
        <div className="flex flex-wrap gap-2">
          {canMove && (
            <button id={ids.move} type="button" onClick={() => setMode("move")} className={secondaryClass}>
              {target.kind === "rappel" ? "En faire une tâche" : "Déplacer"}
            </button>
          )}
          {target.kind === "tache" && (
            // Archiver au clic, sans confirmation (demande de Michael, 2026-08-24) :
            // la ligne s'en va, l'annonce le dit, le focus passe à la suivante.
            <button
              id={ids.archiver}
              type="button"
              aria-disabled={archive.isPending || undefined}
              onClick={() => {
                if (archive.isPending) return;
                archive.mutate(
                  { id: target.id, hubId: target.hubId },
                  {
                    onSuccess: () => {
                      announce(`« ${target.title} » est archivée.`);
                      afterDisappearance();
                    },
                  },
                );
              }}
              className={secondaryClass}
            >
              {archive.isPending ? "Archivage…" : "Archiver"}
            </button>
          )}
        </div>
      )}
      {archive.isError && (
        <p key={archive.submittedAt} role="alert" className={textErrorClass}>
          {messageOf(archive.error, "La tâche n'a pas été archivée. Réessaie dans un instant.")}
        </p>
      )}
      {mode === "move" && (
        <Move
          target={target}
          comboId={ids.combo}
          announce={announce}
          onDone={() => (target.kind === "rappel" ? afterDisappearance() : returnFocus())}
          onCancel={() => {
            if (directMove) return returnFocus();
            setMode("bar");
            focus("move");
          }}
        />
      )}
    </div>
  );
}

function Move({
  target,
  comboId,
  announce,
  onDone,
  onCancel,
}: {
  target: Target;
  comboId: string;
  announce: (m: string) => void;
  onDone: () => void;
  onCancel: () => void;
}) {
  const choice = useChoice(true);
  const move = useMove();
  const file = useFileReminder();
  const action = target.kind === "rappel" ? file : move;
  const base = useId();
  const [value, setValue] = useState("");
  const [error, setError] = useState(0);
  const title = useRef<HTMLParagraphElement>(null);

  useEffect(() => {
    if (choice.data) document.getElementById(comboId)?.focus();
  }, [choice.data, comboId]);
  useEffect(() => {
    if (error) document.getElementById(comboId)?.focus();
  }, [error, comboId]);

  const hub = choice.data?.find((h) => h.id === target.hubId);
  const excluded = target.kind === "tache" ? target.place : null;
  const options: Option[] = [
    { value: "", label: "Choisir une liste…" },
    ...(hub?.destinations ?? []).flatMap((d) =>
      d.entries.filter((e) => e.value !== excluded).map((e) => ({ value: e.value, label: `${d.project} › ${e.label}` })),
    ),
  ];

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (action.isPending) return;
    if (!value) return setError((n) => n + 1);
    setError(0);
    const venue = options.find((o) => o.value === value)?.label ?? "";
    if (target.kind === "rappel") {
      file.mutate(
        { id: target.id, hubId: target.hubId, destination: value },
        {
          onSuccess: () => {
            announce(`Rappel rangé dans « ${venue} ».`);
            onDone();
          },
        },
      );
    } else {
      move.mutate(
        { id: target.id, hubId: target.hubId, destination: value },
        {
          onSuccess: (r) => {
            announce(r.message);
            onDone();
          },
        },
      );
    }
  };

  const textTitle = target.kind === "rappel" ? "Ranger ce rappel dans…" : "Déplacer cette tâche vers…";

  return (
    <form noValidate onSubmit={send} aria-labelledby={`${base}-titre`} className="flex flex-col gap-2" data-testid="deplacer">
      <p ref={title} id={`${base}-titre`} className="m-0 font-bold text-encre">
        {textTitle}
      </p>
      {target.kind === "rappel" && <p className={helpClass}>Il devient une tâche là où tu le ranges, assignée à toi, avec la même échéance.</p>}
      {choice.isPending ? (
        <p role="status" className={helpClass}>
          Chargement des listes…
        </p>
      ) : choice.isError ? (
        <p role="alert" className={textErrorClass}>
          Impossible de charger les listes.
        </p>
      ) : options.length === 1 ? (
        <p className={helpClass}>Aucune liste où la ranger dans ce hub.</p>
      ) : (
        <SearchableList
          label="Chercher une équipe, une activité ou une liste…"
          options={options}
          value={value}
          onChoose={(v) => {
            setValue(v);
            setError(0);
          }}
          inputId={comboId}
          invalid={error > 0}
          describedBy={error > 0 ? `${base}-erreur` : undefined}
          testId="choix-destination"
        />
      )}
      {error > 0 && (
        <p key={error} id={`${base}-erreur`} role="alert" className={textErrorClass}>
          Choisis une liste.
        </p>
      )}
      {action.isError && (
        <p key={action.submittedAt} role="alert" className={textErrorClass}>
          {messageOf(action.error, "Ce déplacement n'est pas possible : la destination n'existe plus ou tu n'as pas les droits nécessaires.")}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={action.isPending || undefined} className={mainClass}>
          {target.kind === "rappel" ? "Ranger" : "Déplacer"}
        </button>
        <button type="button" onClick={onCancel} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}
