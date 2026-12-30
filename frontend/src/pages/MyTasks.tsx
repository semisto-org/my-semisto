import { createContext, useContext, useEffect, useId, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router";
import {
  useCheck,
  useCheckReminder,
  useEntrusted,
  useMyDay,
  useOpen,
  useFinished,
  type HubRef,
  type RowPole,
  type Reminder,
  type Task,
} from "../api/myTasks";
import { useAccount, useSaveWeeklyTasksEmail } from "../api/account";
import { useAnnouncer } from "../lib/announce";
import { gapInDays, dueDate, TIMEZONE } from "../lib/dates";
import { completingClasses, useTaskCheckOff } from "../lib/taskCompletion";
import { openGuardMessage, openProject, openRecording } from "../lib/v1";
import { Avatar } from "../ui/Avatar";
import { CLASSES_FIELD as CLASSES_FIELD_CLASS, SearchInput, SegmentedControl } from "../ui/Fields";
import { Failure as SharingFailure, initialFailure } from "../ui/Failure";
import { Breadcrumb } from "../ui/Navigation";
import { ReminderPanel, PostReminderIts } from "./MyReminders";
import { RowActions, NewTask } from "./MyTasksActions";

// « Mes tâches » v2, d'après la maquette du canevas. Tous hubs fusionnés :
// chaque ligne porte son hub quand on en a plusieurs. Quatre vues :
//   • Ma journée : en retard, aujourd'hui, puis ce que j'ai étoilé ;
//   • Toutes : par échéance ;
//   • Assignées par moi : par personne ;
//   • Terminées : les plus récentes.
// « Toutes » se groupe par échéance (la maquette) ou par projet puis liste, avec la
// pastille du pôle (le groupement de la v1) : `?group=projet`.
// Les rappels sont des post-it en haut de « Ma journée » et « Toutes », qui
// s'ouvrent dans un tiroir avec leurs détails (MyReminders.tsx).
// Cocher et étoiler passent par les gestes de la spine (api/myTasks.ts). Les
// gestes de la popup v1 (création rapide, déplacer, archiver) sont dans
// MyTasksActions.tsx.

// Ce qui vient de se passer, lu par les lecteurs d'écran (une seule zone par page).
const Announcement = createContext<(message: string) => void>(() => {});
// Ouvrir un rappel dans son tiroir (le post-it, ou sa ligne dans « Terminées »).
const OpenReminder = createContext<(r: Reminder) => void>(() => {});

type View = "jour" | "toutes" | "confiees" | "terminees";
const VIEWS: { id: View; label: string }[] = [
  { id: "jour", label: "Ma journée" },
  { id: "toutes", label: "Toutes" },
  { id: "confiees", label: "Assignées par moi" },
  { id: "terminees", label: "Terminées" },
];

type Row = { kind: "tache"; t: Task } | { kind: "rappel"; r: Reminder };
const titleOf = (l: Row) => (l.kind === "tache" ? l.t.title : l.r.title);
const dueDateOf = (l: Row) => (l.kind === "tache" ? l.t.due_on : l.r.due_on);
const hubOf = (l: Row) => (l.kind === "tache" ? l.t.hub_id : l.r.hub_id);
const key = (l: Row) => (l.kind === "tache" ? `t${l.t.id}` : `r${l.r.id}`);

// Styles from the « Mes tâches » mockup (DESIGN.md). « Ma journée » sits on the warm card, the other groups on white.
const cardClass = "rounded-carte bg-surface px-6 pb-2 pt-3 shadow-carte-douce";
const dayCardClass = "rounded-carte bg-carte-journee px-6 pb-2 pt-3 shadow-carte-douce";
const subtleClass = "m-0 text-courant text-texte-discret";


export function MyTasks() {
  const [params, setParams] = useSearchParams();
  const view = (VIEWS.find((v) => v.id === params.get("view"))?.id ?? "jour") as View;
  // Le groupement de « Toutes » : par échéance (défaut) ou par projet puis liste.
  const byProject = params.get("group") === "projet";
  const [text, setText] = useState(() => params.get("q") ?? "");
  const [hub, setHub] = useState<string>("");
  const [project, setProject] = useState("");

  const open = useOpen();
  const finished = useFinished(view === "terminees");
  const entrusted = useEntrusted(view === "confiees");

  const hubs: HubRef[] = open.data?.hubs ?? [];
  const date = open.data?.date ?? new Date().toISOString().slice(0, 10);

  const guard = useMemo(() => {
    const q = flat(text.trim());
    const p = flat(project.trim());
    return (l: Row) => {
      if (hub && String(hubOf(l)) !== hub) return false;
      const t = l.kind === "tache" ? l.t : null;
      if (p && !flat(t?.project ?? "").includes(p)) return false;
      if (!q) return true;
      return [titleOf(l), t?.project, t?.list].some((s) => flat(s ?? "").includes(q));
    };
  }, [text, hub, project]);

  // Le texte seul : les vues « Assignées par moi » et « Terminées » ne portent ni hub ni projet.
  const textGuard = useMemo(() => {
    const q = flat(text.trim());
    return (l: Row) => {
      if (!q) return true;
      const t = l.kind === "tache" ? l.t : null;
      return [titleOf(l), t?.project, t?.list].some((s) => flat(s ?? "").includes(q));
    };
  }, [text]);

  // « Assignées par moi » : comme la v1, le nom de la personne trouve aussi (tout son groupe reste), sinon on filtre ses tâches.
  const groupGuard = useMemo(() => {
    const q = flat(text.trim());
    return <G extends { person: { name: string }; taches: Task[] }>(g: G): G =>
      q && flat(g.person.name).includes(q) ? g : { ...g, taches: g.taches.filter((t) => textGuard({ kind: "tache", t })) };
  }, [text, textGuard]);

  const openRows: Row[] = useMemo(
    () => [
      ...(open.data?.taches ?? []).map((t) => ({ kind: "tache" as const, t })),
      ...(open.data?.rappels ?? []).map((r) => ({ kind: "rappel" as const, r })),
    ],
    [open.data],
  );
  const filtered = openRows.filter(guard);
  // Les rappels ont leurs post-it au-dessus : les lignes ne portent que les tâches.
  const filteredTasks = filtered.filter((l) => l.kind === "tache");
  const filterReminders = filtered.flatMap((l) => (l.kind === "rappel" ? [l.r] : []));
  const day = filteredTasks.filter((l) => dayIs(l, date));
  const nbTasks = openRows.filter((l) => l.kind === "tache");

  const entrustedGroups = useMemo(
    () => (entrusted.data?.groupes ?? []).map(groupGuard).filter((g) => g.taches.length > 0),
    [entrusted.data, groupGuard],
  );
  const entrustedDone = useMemo(
    () => (entrusted.data?.terminees ?? []).map(groupGuard).filter((g) => g.taches.length > 0),
    [entrusted.data, groupGuard],
  );

  const projects = useMemo(
    () => [...new Set((open.data?.taches ?? []).map((t) => t.project).filter((p): p is string => !!p))].sort((a, b) => a.localeCompare(b, "fr")),
    [open.data],
  );
  const hubName = (id: number | null) => (hubs.length > 1 && id ? (hubs.find((h) => h.id === id)?.name ?? null) : null);
  const projectList = useId();
  // Vidée puis reposée : une annonce identique à la précédente se redit.
  const [announcement, setAnnouncement] = useAnnouncer();
  // Le formulaire de création, ouvert sur une destination (« Nouveau rappel » ouvre « Rappel perso »).
  const [creation, setCreation] = useState<false | "project" | "reminder">(false);
  const [openReminder, setOpenReminder] = useState<Reminder | null>(null);
  const form = useId();
  const newButton = useRef<HTMLButtonElement>(null);
  // Le formulaire refermé rend le focus à son bouton (effet à compteur).
  const [newBack, setNewBack] = useState(0);
  useEffect(() => {
    if (newBack) newButton.current?.focus();
  }, [newBack]);

  return (
    <Announcement.Provider value={setAnnouncement}>
    <OpenReminder.Provider value={setOpenReminder}>
    {/* 1068 px: the content width of the mockup (its 1180 px page minus 56 px on each side). */}
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <Breadcrumb items={[{ libelle: "Mes tâches" }]} />
      <header className="flex flex-wrap items-end justify-between gap-4">
        <h1 id="titre-taches" tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre focus:outline-none">Mes tâches</h1>
        <button
          ref={newButton}
          type="button"
          aria-expanded={!!creation}
          aria-controls={creation ? form : undefined}
          onClick={() => setCreation((x) => (x ? false : "project"))}
          className="inline-flex min-h-11 items-center gap-1.5 rounded-icone bg-vert-action px-3 text-secondaire font-bold text-white hover:bg-vert-action-fort focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune md:min-h-[29px]"
        >
          <span aria-hidden="true">+</span>Nouvelle tâche
        </button>
      </header>
      {creation && (
        <NewTask
          key={creation}
          id={form}
          destinationInitial={creation}
          announce={setAnnouncement}
          onClose={() => {
            setCreation(false);
            setNewBack((n) => n + 1);
          }}
        />
      )}

      <div className="flex flex-wrap items-center justify-between gap-3">
      <SegmentedControl
        label="Vues de mes tâches"
        valeur={view}
        onChange={(id) => setParams(id === "jour" ? {} : { view: id }, { replace: true })}
        choix={VIEWS.map((v) => {
          const n = !open.data ? null : v.id === "jour" ? nbTasks.filter((l) => dayIs(l, date)).length : v.id === "toutes" ? nbTasks.length : null;
          return {
            valeur: v.id,
            ariaLabel: n === null ? undefined : `${v.label}, ${n} ${n > 1 ? "tâches" : "tâche"}`,
            libelle: (
              <>
                {v.label}
                {n !== null && <span className="ml-1.5 font-normal">{n}</span>}
              </>
            ),
          };
        })}
      />

      <div className="flex flex-1 flex-wrap items-center gap-2.5 md:justify-end" role="search">
          <SearchInput id="filtre-texte" label="Filtrer" placeholder="Filtrer" value={text} onChange={(e) => setText(e.target.value)} className="min-w-0 flex-1 basis-full sm:max-w-48 sm:basis-0" />
          {(view === "jour" || view === "toutes") && hubs.length > 1 && (
            <>
              <label className="sr-only" htmlFor="filtre-hub">
                Hub
              </label>
              <select id="filtre-hub" value={hub} onChange={(e) => setHub(e.target.value)} className={`${CLASSES_FIELD_CLASS} min-w-0 flex-1 sm:w-auto sm:flex-none`}>
                <option value="">Tous mes hubs</option>
                {hubs.map((h) => (
                  <option key={h.id} value={h.id}>
                    {h.name}
                  </option>
                ))}
              </select>
            </>
          )}
          {view === "toutes" && (
            <SegmentedControl
              label="Grouper les tâches"
              valeur={byProject ? "projet" : "echeance"}
              onChange={(id) => setParams(id === "projet" ? { view: "toutes", group: "projet" } : { view: "toutes" }, { replace: true })}
              choix={[
                { valeur: "echeance", libelle: "Par échéance" },
                { valeur: "projet", libelle: "Par projet" },
              ]}
            />
          )}
          {(view === "jour" || view === "toutes") && (
            <>
              <label className="sr-only" htmlFor="filtre-projet">
                Projet
              </label>
              <input id="filtre-projet" list={projectList} placeholder="Tous les projets" value={project} onChange={(e) => setProject(e.target.value)} className={`${CLASSES_FIELD_CLASS} min-w-0 flex-1 basis-full sm:max-w-56 sm:basis-0`} />
              <datalist id={projectList}>
                {projects.map((p) => (
                  <option key={p} value={p} />
                ))}
              </datalist>
            </>
          )}
      </div>
      </div>

      <MondayEmail announce={setAnnouncement} />

      {view === "jour" || view === "toutes" ? (
        open.isPending ? (
          <Loading />
        ) : open.isError ? (
          <Failure onRetry={() => void open.refetch()} />
        ) : (
          <>
            {/* Un filtre qui n'en garde aucun cache la rangée ; sans filtre, elle invite à en créer un. */}
            {(filterReminders.length > 0 || !(text.trim() || hub || project.trim())) && (
            <PostReminderIts
              rappels={filterReminders}
              date={date}
              hubName={hubName}
              onOpen={setOpenReminder}
              onNew={() => {
                setCreation("reminder");
                requestAnimationFrame(() => document.getElementById(form)?.scrollIntoView?.({ block: "nearest", behavior: "smooth" }));
              }}
              announce={setAnnouncement}
            />
            )}
            {view === "jour" ? (
              <MyDay lignes={day} date={date} hubName={hubName} total={nbTasks.length} />
            ) : byProject ? (
              <ByProject lignes={filteredTasks} date={date} hubName={hubName} />
            ) : (
              <All lignes={filteredTasks} date={date} hubName={hubName} />
            )}
          </>
        )
      ) : view === "confiees" ? (
        entrusted.isPending ? (
          <Loading />
        ) : entrusted.isError ? (
          <Failure onRetry={() => void entrusted.refetch()} />
        ) : (
          <>
            <Scope total={entrustedGroups.reduce((n, g) => n + g.taches.length, 0)} />
            {entrustedGroups.length === 0 ? (
              text.trim() ? (
                <EmptyState>Aucune tâche confiée ne correspond à ce filtre.</EmptyState>
              ) : (
                <div className="rounded-vide border border-dashed border-filet-champ px-5 py-6" data-testid="assigned-blank">
                  <p className="m-0 font-bold text-encre-douce">Rien en attente</p>
                  <p className="m-0 mt-1 text-sm text-texte-discret">Les tâches et les cartes que tu confies à quelqu'un d'autre apparaissent ici tant qu'elles ne sont pas faites.</p>
                </div>
              )
            ) : (
              entrustedGroups.map((g) => (
                <Group key={g.person.id} titre={g.person.name} entete={<PersonHeader nom={g.person.name} n={g.taches.length} />}>
                  {g.taches.map((t) => (
                    <TaskRow key={`t${t.id}`} ligne={{ kind: "tache", t }} date={entrusted.data.date} hub={hubName(t.hub_id)} singleReading />
                  ))}
                </Group>
              ))
            )}
            <details className="flex flex-col gap-4" open={params.get("done") === "1" || undefined} data-testid="assigned-completed">
              <summary className="min-h-11 cursor-pointer py-2 font-bold text-prune">Voir ce qui est fait</summary>
              <div className="mt-4 flex flex-col gap-6">
                {entrustedDone.length === 0 ? (
                  <p className="m-0 text-sm text-texte-discret" data-testid="assigned-completed-blank">
                    {text.trim() ? "Aucune tâche faite ne correspond à ce filtre." : "Rien de terminé pour l'instant."}
                  </p>
                ) : (
                  entrustedDone.map((g) => (
                    <Group key={g.person.id} titre={`${g.person.name}, fait`} entete={<PersonHeader nom={g.person.name} n={g.taches.length} fait />}>
                      {g.taches.map((t) => (
                        <TaskRow key={`t${t.id}`} ligne={{ kind: "tache", t }} date="" hub={hubName(t.hub_id)} faite singleReading />
                      ))}
                    </Group>
                  ))
                )}
              </div>
            </details>
          </>
        )
      ) : finished.isPending ? (
        <Loading />
      ) : finished.isError ? (
        <Failure onRetry={() => void finished.refetch()} />
      ) : (
        <Finished
          taches={finished.data.taches.filter((t) => textGuard({ kind: "tache", t }))}
          rappels={finished.data.rappels.filter((r) => textGuard({ kind: "rappel", r }))}
          hubName={hubName}
          filtre={text.trim() !== ""}
        />
      )}
      {openReminder && <ReminderPanel key={openReminder.id} reminder={openReminder} onClose={() => setOpenReminder(null)} announce={setAnnouncement} />}
    </div>
    </OpenReminder.Provider>
    </Announcement.Provider>
  );
}

// L'e-mail du lundi : le réglage vit là où l'on regarde ce qu'on a à faire (comme en v1).
function MondayEmail({ announce }: { announce: (message: string) => void }) {
  const account = useAccount();
  const save = useSaveWeeklyTasksEmail();
  const [refusal, setRefusal] = useState("");
  const active = account.data?.account.notifications.weekly_tasks_email_enabled;
  const toggled = useRef<HTMLButtonElement>(null);
  // Après un « Réessayer » qui réussit, l'alerte (et son bouton) laisse la place à la bascule : le focus la suit.
  const successfulFollowUp = useRef(false);
  useLayoutEffect(() => {
    if (active !== undefined && successfulFollowUp.current) {
      successfulFollowUp.current = false;
      toggled.current?.focus();
    }
  }, [active]);
  // Le réglage ne disparaît pas sans un mot : si le compte n'a pas pu être lu, on le dit et on propose de réessayer.
  // Le choix se fait sur `initialFailure` (pas sur `isError`, qui retombe à faux pendant l'essai) pour que le bouton reste monté.
  if (initialFailure(account)) {
    const query = {
      isFetching: account.isFetching,
      errorUpdateCount: account.errorUpdateCount,
      refetch: () =>
        account.refetch().then((r) => {
          successfulFollowUp.current = !r.isError;
          return r;
        }),
    };
    return <SharingFailure quoi="le réglage de l'e-mail du lundi" query={query} testId="weekly-tasks-echec" />;
  }
  if (active === undefined) return null;
  const toggle = () => {
    if (save.isPending) return;
    const wanted = !active;
    save.mutate(wanted, {
      onSuccess: () => {
        setRefusal("");
        announce(wanted ? "Tu recevras tes tâches par e-mail chaque lundi." : "Tu ne recevras plus tes tâches par e-mail le lundi.");
      },
      onError: () => {
        announce("");
        setRefusal("Le réglage n'a pas pu être changé. Réessaie dans un instant.");
      },
    });
  };
  return (
    <div className="flex flex-col gap-1">
      <button
        ref={toggled}
        type="button"
        role="switch"
        aria-checked={active}
        aria-disabled={save.isPending}
        onClick={toggle}
        data-testid="weekly-tasks-toggle"
        className={`inline-flex min-h-11 items-center gap-2 self-start rounded-lg px-3 text-sm font-bold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune aria-disabled:opacity-60 ${active ? "text-prune" : "text-texte-discret hover:text-prune"}`}
      >
        {active && <span aria-hidden="true">✓</span>}
        {active ? "Tes tâches par e-mail chaque lundi" : "Recevoir tes tâches par e-mail chaque lundi"}
      </button>
      {refusal && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {refusal}
        </p>
      )}
    </div>
  );
}

// « 30 nov. » : la date d'achèvement d'une tâche faite, à Bruxelles.
const frShortDay = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: TIMEZONE }).format(new Date(iso));

// « cloture » trouve « Clôture », comme le filtre de la v1.
const flat = (s: string) => s.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

function dayIs(l: Row, date: string) {
  const due = dueDateOf(l);
  if (due && gapInDays(due, date) <= 0) return true;
  return l.kind === "tache" && l.t.prioritaire;
}

type HubName = (id: number | null) => string | null;

function MyDay({ lignes: rows, date, hubName, total }: { lignes: Row[]; date: string; hubName: HubName; total: number }) {
  const overdue = rows.filter((l) => dueDateOf(l) && gapInDays(dueDateOf(l)!, date) < 0);
  const today = rows.filter((l) => dueDateOf(l) && gapInDays(dueDateOf(l)!, date) === 0);
  const starred = rows.filter((l) => !overdue.includes(l) && !today.includes(l));
  if (rows.length === 0) {
    return (
      <EmptyState>
        Rien pour aujourd'hui. Étoile une tâche pour l'ajouter à ta journée{total > 0 ? ` (${total} dans « Toutes »)` : ""}.
      </EmptyState>
    );
  }
  return (
    <section className={dayCardClass} aria-label="Ma journée">
      <Under titre="En retard" lignes={overdue} date={date} hubName={hubName} />
      <Under titre="Aujourd'hui" lignes={today} date={date} hubName={hubName} />
      <Under titre="Étoilées pour aujourd'hui" lignes={starred} date={date} hubName={hubName} />
    </section>
  );
}

function All({ lignes: rows, date, hubName }: { lignes: Row[]; date: string; hubName: HubName }) {
  const gap = (l: Row) => (dueDateOf(l) ? gapInDays(dueDateOf(l)!, date) : null);
  const groups: [string, Row[]][] = [
    ["En retard", rows.filter((l) => (gap(l) ?? 1) < 0)],
    ["Aujourd'hui", rows.filter((l) => gap(l) === 0)],
    ["Cette semaine", rows.filter((l) => { const e = gap(l); return e !== null && e > 0 && e <= 7; })],
    ["Plus tard", rows.filter((l) => (gap(l) ?? 0) > 7)],
    ["Sans échéance", rows.filter((l) => gap(l) === null)],
  ];
  if (rows.length === 0) return <EmptyState>Aucune tâche ouverte ne correspond.</EmptyState>;
  return (
    <>
      {groups
        .filter(([, ls]) => ls.length > 0)
        .map(([title, ls]) => (
          <Group key={title} titre={title}>
            {ls.map((l) => (
              <TaskRow key={key(l)} ligne={l} date={date} hub={hubName(hubOf(l))} />
            ))}
          </Group>
        ))}
    </>
  );
}

function Finished({ taches: tasks, rappels: reminders, hubName, filtre: filter }: { taches: Task[]; rappels: Reminder[]; hubName: HubName; filtre: boolean }) {
  const rows: Row[] = [...tasks.map((t) => ({ kind: "tache" as const, t })), ...reminders.map((r) => ({ kind: "rappel" as const, r }))].sort((a, b) =>
    String((b.kind === "tache" ? b.t.completed_at : b.r.completed_at) ?? "").localeCompare(String((a.kind === "tache" ? a.t.completed_at : a.r.completed_at) ?? "")),
  );
  if (rows.length === 0) return <EmptyState>{filter ? "Aucune tâche terminée ne correspond à ce filtre." : "Aucune tâche terminée pour l'instant."}</EmptyState>;
  return (
    <Group titre="Les plus récentes">
      {rows.map((l) => (
        <TaskRow key={key(l)} ligne={l} date="" hub={hubName(hubOf(l))} faite singleReading />
      ))}
    </Group>
  );
}

function Under({ titre: title, lignes: rows, date, hubName }: { titre: string; lignes: Row[]; date: string; hubName: HubName }) {
  if (rows.length === 0) return null;
  return (
    <div>
      <h2 className="m-0 mt-2 text-h2 font-black leading-normal text-encre">{title}</h2>
      {rows.map((l) => (
        <TaskRow key={key(l)} ligne={l} date={date} hub={hubName(hubOf(l))} />
      ))}
    </div>
  );
}

function Group({ titre: title, entete: header, children }: { titre: string; entete?: ReactNode; children: ReactNode }) {
  return (
    <section className={cardClass} aria-label={title}>
      <h2 className="m-0 mt-2 text-h2 font-black leading-normal text-encre">{header ?? title}</h2>
      <div className="pb-2">{children}</div>
    </section>
  );
}

function TaskRow({
  ligne: row,
  date,
  hub,
  faite: done = false,
  singleReading = false,
  withoutProject = false,
}: {
  ligne: Row;
  date: string;
  hub: string | null;
  faite?: boolean;
  singleReading?: boolean;
  // Le groupement par projet nomme déjà le projet et la liste : la ligne ne les répète pas.
  withoutProject?: boolean;
}) {
  const check = useCheck();
  const checkReminder = useCheckReminder();
  const day = useMyDay();
  const { completing, begin, cancel } = useTaskCheckOff();
  const flourish = completingClasses(completing, !done);
  const title = titleOf(row);
  const due = dueDateOf(row);
  const overdue = !done && !!due && !!date && gapInDays(due, date) < 0;
  const inProgress = check.isPending || checkReminder.isPending;
  // Un rappel terminé se rouvre (la v1 le décoche depuis ses terminées) ; une tâche terminée ne se décoche pas d'ici.
  const reopenable = row.kind === "rappel" && done;
  const checked = completing || (reopenable ? !inProgress || checkReminder.isError : done || (inProgress && !check.isError && !checkReminder.isError));
  const t = row.kind === "tache" ? row.t : null;
  const canCheck = reopenable || (!singleReading && (row.kind === "rappel" || !!t?.completable));
  const failure = check.isError || checkReminder.isError || day.isError;
  useEffect(() => {
    if (check.isError || checkReminder.isError) cancel();
  }, [check.isError, checkReminder.isError, cancel]);

  const announce = useContext(Announcement);
  const openReminder = useContext(OpenReminder);
  const checkboxRef = useRef<HTMLButtonElement>(null);
  const moreRef = useRef<HTMLButtonElement>(null);
  const actionsId = useId();
  const [actions, setActions] = useState(false);
  const [moreBack, setMoreBack] = useState(0);
  useEffect(() => {
    if (moreBack) moreRef.current?.focus();
  }, [moreBack]);
  const withActions = !singleReading && !done;

  // La ligne va disparaître (cochée, archivée, rappel rangé) : le focus passe à
  // la case suivante (ou précédente), sinon au titre de la page.
  const focusAfterDisappearance = () => {
    const checkboxes = [...document.querySelectorAll<HTMLButtonElement>("[data-tick]")];
    const i = checkboxRef.current ? checkboxes.indexOf(checkboxRef.current) : -1;
    const next = checkboxes[i + 1] ?? checkboxes[i - 1];
    if (next) next.focus();
    else document.getElementById("titre-taches")?.focus();
  };
  const afterCheck = () => {
    focusAfterDisappearance();
    announce(reopenable ? `« ${title} » est rouvert.` : `« ${title} » est faite.`);
  };

  const onCheck = () => {
    if (inProgress || completing) return;
    if (reopenable) {
      checkReminder.mutate({ id: row.r.id, hubId: row.r.hub_id, fait: false }, { onSuccess: afterCheck, onError: cancel });
      return;
    }
    begin(() => {
      if (row.kind === "tache") check.mutate({ id: row.t.id, hubId: row.t.hub_id, fait: true }, { onSuccess: afterCheck, onError: cancel });
      else checkReminder.mutate({ id: row.r.id, hubId: row.r.hub_id, fait: true }, { onSuccess: afterCheck, onError: cancel });
    });
  };

  return (
    <div className={`border-t border-encre/10 ${flourish.row}`}>
    {/* Sous sm, l'échéance et les gestes passent sous le titre : à 320 px, le
        titre gardait sinon une colonne de 39 px. */}
    <div className="flex flex-wrap items-center gap-x-3 gap-y-1 py-3.5 sm:flex-nowrap">
      {canCheck ? (
        <button
          ref={checkboxRef}
          data-tick
          type="button"
          onClick={onCheck}
          disabled={inProgress || completing}
          aria-label={reopenable ? `Rouvrir « ${title} »` : `Marquer « ${title} » comme faite`}
          className="-m-2.5 flex h-11 w-11 flex-none items-center justify-center"
        >
          <span aria-hidden="true" className={`h-5 w-5 rounded-md border-2 ${checked ? "border-prune bg-prune" : "border-filet-champ"} ${flourish.box}`} />
        </button>
      ) : (
        <span aria-hidden="true" className={`h-5 w-5 flex-none rounded-md border-2 ${done ? "border-prune bg-prune" : "border-dashed border-filet-champ"}`} />
      )}
      <div className="min-w-0 flex-1 basis-[calc(100%-2.25rem)] sm:basis-0">
        <p className={`m-0 text-base ${checked ? "text-texte-discret line-through" : ""} ${flourish.title}`}>
          {t ? (
            t.lien ? (
              <Link to={t.lien} className="text-encre no-underline hover:underline">
                {title}
              </Link>
            ) : t.in_todoset && t.project_id ? (
              <Link to={`/projects/${t.project_id}/todos/${t.id}`} className="text-encre no-underline hover:underline">
                {title}
              </Link>
            ) : (
              <a href={openRecording(t.id)} className="text-encre no-underline hover:underline">
                {title}
              </a>
            )
          ) : row.kind === "rappel" ? (
            <button type="button" onClick={() => openReminder(row.r)} className="text-left text-encre hover:underline" data-testid="ligne-rappel-ouvrir">
              {title}
            </button>
          ) : (
            title
          )}
        </p>
        <p className={`${subtleClass} flex min-w-0 flex-wrap items-center gap-x-1.5`}>
          {row.kind === "rappel" && <span className="flex-none rounded-full bg-tuile-ble px-2 py-px text-xs font-bold text-ton-attention">Rappel</span>}
          {!withoutProject && (t?.project || t?.list || t?.carte) && (
            <span className="min-w-0 max-w-full truncate">
              {t?.project && t.project_id && (
                <a
                  href={openProject(t.project_id)}
                  className={t.pole ? "inline-flex max-w-full items-center rounded-full px-2.5 py-0.5 text-xs font-semibold no-underline hover:underline" : "text-texte-discret"}
                  style={poleStyle(t.pole)}
                  data-testid="tache-projet"
                  data-pole={t.pole?.key ?? "default"}
                >
                  {t.project}
                </a>
              )}
              {t && (t.carte ? ` · ${t.lieu?.title ?? "Table de cartes"}${t.colonne ? ` : ${t.colonne}` : ""}` : t.list ? ` · ${t.list}` : "")}
            </span>
          )}
          {row.kind === "rappel" && row.r.saved_message_id && (
            <a href={openGuardMessage(row.r.saved_message_id)} className="inline-flex min-h-11 items-center text-xs font-bold text-prune hover:underline" data-testid="my-reminder-message">
              Voir le message
            </a>
          )}
          {hub && (
            <>
              {" "}
              <span className="flex-none rounded-full bg-vertpale px-2 py-px text-pastille font-bold text-encre-douce">{hub}</span>
            </>
          )}
        </p>
        {t && (t.assignees?.length ?? 0) > 0 && (
          <ul aria-label="Assignée à" className="m-0 mt-1 flex list-none flex-wrap gap-1 p-0" data-testid="tache-assignes">
            {t.assignees?.map((a) => (
              <li key={a.id} className="inline-flex items-center gap-1 rounded-full bg-tuile-lavande py-0.5 pl-0.5 pr-2 text-xs text-encre-douce" data-testid="my-task-assignee">
                <span aria-hidden="true">
                  <Avatar name={a.name} size={20} />
                </span>
                {a.short}
              </li>
            ))}
          </ul>
        )}
        {failure && (
          <p role="alert" className="m-0 text-sm text-alerte">
            Ça n'a pas marché. Réessaie.
          </p>
        )}
      </div>
      <div className="ml-9 flex flex-none items-center gap-3 sm:ml-0" data-testid="tache-gestes-ligne">
      {done && (t?.completed_at ?? (row.kind === "rappel" ? row.r.completed_at : null)) && (
        <span className="flex-none text-courant text-texte-discret" data-testid="tache-faite-le">
          <span className="sr-only">Faite le </span>
          {frShortDay(String(t?.completed_at ?? (row.kind === "rappel" ? row.r.completed_at : "")))}
        </span>
      )}
      {due && date && (
        <span className={`flex-none text-courant ${overdue ? "font-bold text-alerte" : "text-texte-discret"}`}>
          {overdue && <span className="sr-only">En retard : </span>}
          {dueDate(due, date)}
        </span>
      )}
      {t && !singleReading && (
        <button
          type="button"
          onClick={() => day.mutate({ id: t.id, hubId: t.hub_id, dedans: !t.prioritaire })}
          disabled={day.isPending}
          aria-pressed={t.prioritaire}
          aria-label={t.prioritaire ? `Retirer « ${title} » de ma journée` : `Ajouter « ${title} » à ma journée`}
          title={t.prioritaire ? "Retirer de ma journée" : "Ajouter à ma journée"}
          className={`-m-2 flex h-11 w-11 flex-none items-center justify-center text-lg ${t.prioritaire ? "text-point-miel [-webkit-text-stroke:1px_var(--color-encre)]" : "text-filet-champ hover:text-encre"}`}
        >
          <span aria-hidden="true">{t.prioritaire ? "★" : "☆"}</span>
        </button>
      )}
      {withActions && (row.kind === "rappel" || t) && (
        <button
          ref={moreRef}
          type="button"
          aria-expanded={actions}
          aria-controls={actions ? actionsId : undefined}
          aria-label={`Autres gestes pour « ${title} »`}
          onClick={() => setActions((x) => !x)}
          className="-m-2 flex h-11 w-11 flex-none items-center justify-center text-xl text-texte-discret hover:text-encre"
        >
          <span aria-hidden="true">⋯</span>
        </button>
      )}
      </div>
    </div>
    {actions && (
      <RowActions
        id={actionsId}
        cible={
          row.kind === "rappel"
            ? { kind: "rappel", id: row.r.id, hubId: row.r.hub_id, titre: title }
            : { kind: "tache", id: row.t.id, hubId: row.t.hub_id, titre: title, deplacable: !!row.t.deplacable, place: row.t.place ?? null }
        }
        announce={announce}
        afterDisappearance={focusAfterDisappearance}
        rendreFocus={() => {
          setActions(false);
          setMoreBack((n) => n + 1);
        }}
      />
    )}
    </div>
  );
}

// Ce que « Assignées par moi » montre : le périmètre annoncé (« Reste à faire ») et le total, comme le bandeau de la v1.
function Scope({ total }: { total: number }) {
  return (
    <p className="m-0 flex items-center gap-3 text-xs font-bold uppercase tracking-[0.12em] text-texte-discret" data-testid="assigned-scope">
      Reste à faire
      {total > 0 && (
        <span className="font-semibold tabular-nums" data-testid="assigned-scope-count">
          {total}
        </span>
      )}
      <span aria-hidden="true" className="h-px flex-1 bg-encre/10" />
    </p>
  );
}

// Le titre d'un groupe de « Assignées par moi » : l'avatar, le nom et le compte de la personne.
function PersonHeader({ nom: name, n, fait: done = false }: { nom: string; n: number; fait?: boolean }) {
  return (
    <span className="inline-flex items-center gap-2">
      <span aria-hidden="true">
        <Avatar name={name} size={24} />
      </span>
      <span data-testid="assigned-person">{done ? `${name}, fait` : name}</span>
      <span className="text-sm font-normal text-texte-discret">
        <span className="sr-only">, </span>({n})
      </span>
    </span>
  );
}

// Le groupement de la v1 : projet (la pastille de son pôle), puis liste (ou « Table de cartes : colonne »), puis les lignes.
// Les rappels n'y passent pas : ils ont leurs post-it au-dessus.
function ByProject({ lignes: rows, date, hubName }: { lignes: Row[]; date: string; hubName: HubName }) {
  const tasks = rows.filter((l): l is Extract<Row, { kind: "tache" }> => l.kind === "tache");
  const priority = tasks.filter((l) => l.t.prioritaire);
  const remainder = tasks.filter((l) => !l.t.prioritaire);
  if (rows.length === 0) return <EmptyState>Aucune tâche ouverte ne correspond.</EmptyState>;
  return (
    <>
      <Group titre="Tâches prioritaires">
        {priority.length === 0 ? (
          <p className={`${subtleClass} py-3`} data-testid="up-next-blank">
            Étoile une tâche pour la placer dans tes tâches prioritaires.
          </p>
        ) : (
          <ProjectGroups lignes={priority} date={date} hubName={hubName} />
        )}
      </Group>
      {remainder.length > 0 && (
        <Group titre="Le reste de mes tâches">
          <ProjectGroups lignes={remainder} date={date} hubName={hubName} />
        </Group>
      )}
    </>
  );
}

const underGroupOf = (t: Task) => (t.carte ? (t.colonne ? `Table de cartes : ${t.colonne}` : "Table de cartes") : (t.lieu?.title ?? t.list ?? "Sans liste"));
const byName = (a: string, b: string) => a.toLowerCase().localeCompare(b.toLowerCase(), "fr");
const sortedDueDate = (a: Task, b: Task) => (a.due_on ?? "9999").localeCompare(b.due_on ?? "9999") || a.id - b.id;

function ProjectGroups({ lignes: rows, date, hubName }: { lignes: Extract<Row, { kind: "tache" }>[]; date: string; hubName: HubName }) {
  const projects = new Map<string, { nom: string; t: Task; under: Map<string, Task[]> }>();
  for (const { t } of rows) {
    const projectKey = String(t.project_id ?? t.project ?? "");
    const project = projects.get(projectKey) ?? { nom: t.project ?? "Sans projet", t, under: new Map<string, Task[]>() };
    const under = underGroupOf(t);
    project.under.set(under, [...(project.under.get(under) ?? []), t]);
    projects.set(projectKey, project);
  }
  return (
    <>
      {[...projects.values()]
        .sort((a, b) => byName(a.nom, b.nom))
        .map((project) => (
          <div key={`${project.t.project_id}-${project.nom}`} className="mt-4 first:mt-2" data-testid="my-tasks-project">
            {project.t.project_id ? (
              <a href={openProject(project.t.project_id)} className={`${poleBadge(project.t.pole)} no-underline hover:underline`} style={poleStyle(project.t.pole)} data-testid="my-tasks-project-name" data-pole={project.t.pole?.key ?? "default"}>
                {project.nom}
              </a>
            ) : (
              <span className={poleBadge(project.t.pole)}>{project.nom}</span>
            )}
            {[...project.under.entries()]
              .sort(([a], [b]) => byName(a, b))
              .map(([label, ts]) => {
                const url = ts[0]?.lieu?.url;
                return (
                  <div key={label} className="mt-2">
                    <h3 className="m-0 text-sm font-bold text-encre-douce" data-testid="my-tasks-sublist">
                      {url ? (
                        <Link to={url} className="text-encre-douce hover:underline" data-testid="my-tasks-sublist-link">
                          {label}
                        </Link>
                      ) : (
                        label
                      )}
                    </h3>
                    {[...ts].sort(sortedDueDate).map((t) => (
                      <TaskRow key={`t${t.id}`} ligne={{ kind: "tache", t }} date={date} hub={hubName(t.hub_id)} withoutProject />
                    ))}
                  </div>
                );
              })}
          </div>
        ))}
    </>
  );
}

// La pastille d'un projet prend la teinte de son pôle (fond à 12 %, encre calculée pour être lue) ; prune sans pôle.
const poleBadge = (pole: RowPole | null | undefined) =>
  `inline-flex max-w-full items-center rounded-full px-3 py-1 text-sm font-semibold ${pole ? "" : "bg-encre/7 text-encre-douce"}`;
const poleStyle = (pole: RowPole | null | undefined) => (pole ? { background: poleBackground(pole.color), color: pole.ink } : undefined);
function poleBackground(hex: string) {
  const n = /^#[0-9a-f]{6}$/i.test(hex) ? hex : "#5b5781";
  return `rgba(${parseInt(n.slice(1, 3), 16)},${parseInt(n.slice(3, 5), 16)},${parseInt(n.slice(5, 7), 16)},0.12)`;
}

function Loading() {
  return (
    <p role="status" className="text-texte-discret">
      Chargement de tes tâches…
    </p>
  );
}

function Failure({ onRetry }: { onRetry: () => void }) {
  return (
    <div role="alert" className="flex flex-wrap items-center gap-3">
      <p className="m-0">Impossible de charger tes tâches.</p>
      <button type="button" onClick={onRetry} className="min-h-11 rounded-full bg-encre px-4 font-bold text-white">
        Réessayer
      </button>
    </div>
  );
}

function EmptyState({ children }: { children: ReactNode }) {
  return <p className={`${cardClass} m-0 py-5 text-texte-discret`}>{children}</p>;
}
