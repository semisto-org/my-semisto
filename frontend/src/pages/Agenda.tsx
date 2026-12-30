import { useEffect, useMemo, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router";
import { SegmentedControl } from "../ui/Fields";
import { useAgenda, useAgendaFilters, type Poster, type Agenda as AgendaData, type Event, type DatedTask } from "../api/agenda";
import {
  addDays,
  addMonth,
  longDate,
  monthLast,
  hour,
  dayOf,
  shortWeekDay,
  daysBetween,
  mondayOf,
  yearMonth,
  dayNumber,
  range,
  monthFirst,
} from "../lib/dates";
import { openRecording } from "../lib/v1";
import { useAnnouncer } from "../lib/announce";
import { useWideScreen } from "../lib/wideScreen";
import { Upcoming } from "./agenda/Upcoming";
import { readAddress } from "./agenda/address";
import { WeekGrid } from "./agenda/WeekGrid";
import { NewEventPanel, type ComposerOpening } from "./agenda/NewEventPanel";
import { PanelSupplier, EventPanel } from "./agenda/EventPanel";
import { EventLink } from "./agenda/EventLink";
import { Year } from "./agenda/Year";
import { emptyWeekMessage, emptyWeek } from "./agenda/empty";
import { knownProjects } from "./agenda/Filters";
import { Breadcrumb } from "../ui/Navigation";
import { useFocusToArrival } from "./project/arrivalAnnouncement";
import "../styles/memberSpace.css";

// L'Agenda v2 : tous les hubs réunis, deux vues (semaine et mois), les congés
// scolaires et les anniversaires. La barre de filtres (portée, hubs, pôles,
// projets) n'est pas affichée. Un lien peut encore arriver filtré (`?scope=`,
// `?poles=`, `?hub=`, `?projects=`, `?favorites=`, `?person=`, `?q=`) : le bandeau
// « Vue filtrée » le dit, et « Tout afficher » l'enlève. L'adresse porte la vue
// (`?view=mois`) et le jour (`?date=`). « Cette semaine » / « Ce mois-ci » et « Semaine » ôtent le
// paramètre : c'est le défaut. Sans `?show=`, l'API sert « Événements et tâches »
// (ou la préférence retenue) ; un choix de la bascule écrit `?show=` et se retient.

type Scope = "tout" | "moi";

// Styles from the Agenda mockups (DESIGN.md): compact white pills for the period controls, cards at 22 px.
const buttonClass =
  "inline-flex min-h-11 items-center justify-center rounded-full px-3 text-secondaire font-bold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune md:min-h-[30px]";
const blankButtonClass = `${buttonClass} bg-surface text-encre ring-1 ring-inset ring-encre/14 hover:bg-canevas`;
// No background in `carte`: each use sets its own (bg-surface, or the warm card on a school holiday), so two
// background utilities never compete on one element.
const cardClass = "rounded-carte shadow-carte-douce";
const subtleClass = "m-0 text-sm text-texte-discret";

export function Agenda() {
  const [params, setParams] = useSearchParams();
  const { vue: view, date, filtres: filters, poles: polesBeds } = readAddress(params);
  const scope: Scope = filters.scope;

  // Le jour visé : celui de l'adresse, sinon aujourd'hui (à Bruxelles).
  const anchor = date ?? dayOf(new Date());
  const [start, end] =
    view === "semaine"
      ? [mondayOf(anchor), addDays(mondayOf(anchor), 6)]
      : view === "annee"
        ? [`${anchor.slice(0, 4)}-01-01`, `${anchor.slice(0, 4)}-12-31`]
        : [mondayOf(monthFirst(anchor)), addDays(mondayOf(monthLast(anchor)), 6)];
  const agenda = useAgenda(start, end, filters, view === "annee");
  const choice = useAgendaFilters();
  const [announcement, announce] = useAnnouncer();
  // #381 : l'événement ouvert dans le panneau latéral (feuille plein écran au téléphone).
  const [isOpen, setOpen] = useState<{ e: Event; origine: HTMLElement | null } | null>(null);
  const openPanel = (e: Event, origin: HTMLElement | null) => setOpen({ e, origine: origin });
  const [composer, setComposer] = useState<ComposerOpening | null>(null);
  const openComposer = (date: string | null, origin: HTMLElement | null, extra?: Pick<ComposerOpening, "hubId" | "targetProjectId" | "nextFrom" | "retour">) => {
    setOpen(null);
    setComposer({
      date,
      hubId: extra?.hubId ?? null,
      targetProjectId: extra?.targetProjectId ?? null,
      nextFrom: extra?.nextFrom ?? null,
      retour: extra?.retour ?? null,
      origine: origin,
    });
  };
  const closeComposer = () => setComposer(null);
  const wideScreen = useWideScreen();

  const [hubsOff, setHubsOff] = useState<Set<number>>(new Set());

  const applyChange = (change: Record<string, string | null>) => {
    const next = new URLSearchParams(params);
    for (const [key, value] of Object.entries(change)) {
      if (value === null) next.delete(key);
      else next.set(key, value);
    }
    setParams(next, { replace: true });
  };
  // Stepping from year to year leaves the page where it is: the « next year » button must stay under the pointer
  // (and keep the focus) for the following step. Entering the view, or « Cette année », opens on the current month.
  const onMonth = useRef(true);
  const shift = (direction: number) => {
    onMonth.current = false;
    applyChange({ date: view === "semaine" ? addDays(mondayOf(anchor), 7 * direction) : view === "annee" ? `${Number(anchor.slice(0, 4)) + direction}-01-01` : addMonth(anchor, direction) });
  };

  // « Ce mois-ci » / « Cette semaine » is greyed out while that period is already on screen.
  const todayHere = dayOf(new Date());
  const currentPeriod =
    view === "semaine" ? mondayOf(anchor) === mondayOf(todayHere) : view === "annee" ? anchor.slice(0, 4) === todayHere.slice(0, 4) : anchor.slice(0, 7) === todayHere.slice(0, 7);
  const neighbourYear = (direction: number) => String(Number(anchor.slice(0, 4)) + direction);

  const data = agenda.data;
  // #376: « Agenda » on a hub page opens the agenda on THAT hub (`?hub=`). The other hubs are switched off once, on
  // arrival; a hub that is not mine is ignored. « Tout afficher » les rallume.
  const requestedHub = /^\d{1,12}$/.test(params.get("hub") ?? "") ? Number(params.get("hub")) : null;
  const requestedHubApplied = useRef(false);
  useEffect(() => {
    if (requestedHubApplied.current || requestedHub === null || !data) return;
    requestedHubApplied.current = true;
    if (data.hubs.length > 1 && data.hubs.some((h) => h.id === requestedHub))
      setHubsOff(new Set(data.hubs.filter((h) => h.id !== requestedHub).map((h) => h.id)));
  }, [data, requestedHub]);
  // `/events/new` et les anciens liens arrivent ici avec `nouveau=1`.
  useEffect(() => {
    if (params.get("new") !== "1") return;
    const dateP = /^\d{4}-\d{2}-\d{2}$/.test(params.get("date") ?? "") ? params.get("date") : null;
    const hubP = /^\d{1,12}$/.test(params.get("hub") ?? "") ? Number(params.get("hub")) : null;
    const target = params.get("target_project_id");
    const nextFrom = /^\d+$/.test(params.get("next_from") ?? "") ? params.get("next_from") : null;
    openComposer(dateP, null, {
      hubId: hubP,
      targetProjectId: target,
      nextFrom,
      retour: params.get("return_to"),
    });
    const next = new URLSearchParams(params);
    next.delete("new");
    next.delete("target_project_id");
    next.delete("next_from");
    setParams(next, { replace: true });
  }, [params, setParams]);
  const visible = useMemo(
    () => (data?.evenements ?? []).filter((e) => (polesBeds === null || polesBeds.includes(e.pole)) && !hubsOff.has(e.hub_id)),
    [data, polesBeds, hubsOff],
  );
  const visibleTasks = useMemo(
    () => (data?.taches ?? []).filter((t) => (polesBeds === null || polesBeds.includes(t.pole)) && !hubsOff.has(t.hub_id)),
    [data, polesBeds, hubsOff],
  );
  const severalHubs = (data?.hubs.length ?? 0) > 1;
  const hubName = (id: number) => (severalHubs ? (data?.hubs.find((h) => h.id === id)?.name ?? null) : null);
  const today = data?.date ?? dayOf(new Date());
  const eventPoster = (data?.show ?? "events_tasks") !== "tasks";

  // Les filtres qui RETIRENT des événements, dits en clair : « Vue filtrée ».
  const activeFilters: string[] = [];
  if (scope === "moi") activeFilters.push("Ce qui me concerne");
  if (filters.personne) {
    const name = choice.data?.personnes.find((p) => String(p.id) === filters.personne)?.name;
    activeFilters.push(`Agenda de ${name ?? "cette personne"}`);
  }
  if (polesBeds) activeFilters.push(`Pôles : ${polesBeds.map((k) => data?.poles.find((p) => p.key === k)?.label ?? k).join(", ")}`);
  if (filters.favoris) activeFilters.push("Projets favoris");
  if (filters.projets.length > 0) {
    const n = knownProjects(filters.projets, choice.data);
    activeFilters.push(`${n} projet${n > 1 ? "s" : ""} sur ${choice.data?.projets.length ?? "…"}`);
  }
  if (filters.q) activeFilters.push(`Recherche « ${filters.q} »`);
  if (hubsOff.size > 0) activeFilters.push(`Hubs : ${(data?.hubs ?? []).filter((h) => !hubsOff.has(h.id)).map((h) => h.name).join(", ") || "aucun"}`);
  // Arrivée depuis le composer (créé, modifié, supprimé) ou par un lien : le
  // bouton cliqué a disparu, le focus irait sur BODY ; le H1 le prend.
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusToArrival(data ? "agenda" : null, h1);

  const masks = data ? Math.max(data.total - visible.length, 0) : 0;
  const allShow = () => {
    setHubsOff(new Set());
    applyChange({ scope: null, person: null, q: null, projects: null, favorites: null, poles: null });
    announce("Tous les événements sont affichés.");
    // Le bandeau disparaît avec son bouton : le focus passe au titre, jamais sur BODY.
    h1.current?.focus();
  };

  const colorOf = (key: string) => data?.poles.find((p) => p.key === key)?.color ?? "#5b5781";

  // While another period loads, the previous answer stays in `donnees`: under a new year's title it would read
  // « Rien de prévu » twelve times.
  const readyYear = Boolean(data?.annee) && data?.debut.slice(0, 4) === anchor.slice(0, 4);
  // The current year opens on its current month, once its lines are there (a skeleton's heights would miss the spot).
  // Only when the year is shown, never on a refetch; a month already in the upper half of the screen stays put.
  // The focus follows, so that Tab goes on from there instead of jumping back to the top; it is left alone when the
  // person has moved it out of the page's title and toolbar (a panel, a field), and the page then stays put too.
  // Keep this AFTER useFocusALArrivee: focusing the title scrolls back to the top.
  const bar = useRef<HTMLDivElement>(null);
  const currentMonth = useRef<HTMLElement>(null);
  const shownYear = view === "annee" && readyYear ? anchor.slice(0, 4) : null;
  useEffect(() => {
    const el = currentMonth.current;
    if (!shownYear) return;
    const open = onMonth.current;
    onMonth.current = true;
    if (!open || !el || el.getBoundingClientRect().top <= window.innerHeight / 2) return;
    const active = document.activeElement;
    const free = !active || active === document.body || active.id === "contenu" || active === h1.current || bar.current?.contains(active);
    if (!free) return;
    el.scrollIntoView?.({ block: "start" });
    el.querySelector<HTMLElement>("h2")?.focus({ preventScroll: true });
  }, [shownYear]);
  // The clicked month is gone with the year: the title takes the focus (and the scroll), never BODY.
  const openMonth = (date: string) => {
    applyChange({ view: "mois", date });
    h1.current?.focus();
    // A title that already holds the focus does not scroll by itself.
    h1.current?.scrollIntoView?.({ block: "center" });
  };

  const afterCreation = (day: string) => {
    closeComposer();
    if (day < start || day > end) applyChange({ date: day });
    announce("Événement ajouté.");
  };

  // 1068 px: the content width of the mockups (their 1180 px page minus 56 px on each side).
  return (
    <PanelSupplier value={openPanel}>
      <div className="flex max-w-page flex-col gap-5 pb-10">
        <Breadcrumb items={[{ libelle: "Agenda" }]} />
        <header className="flex flex-wrap items-end justify-between gap-4">
          {/* Le titre est la période affichée ; « Agenda » reste le nom de la page (onglet, menu). */}
          <h1 ref={h1} tabIndex={-1} aria-live="polite" className="m-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre focus:outline-none">
            {view === "semaine" ? range(start, end) : view === "annee" ? anchor.slice(0, 4) : yearMonth(anchor)}
          </h1>
          <div data-page-actions="" className="flex flex-wrap items-center gap-2">
            <Link to="/decisions" className={`${blankButtonClass} no-underline`}>
              Décisions
            </Link>
            <Link to="/meetings" className={`${blankButtonClass} no-underline`}>
              Types de réunions
            </Link>
            <button
              type="button"
              onClick={(e) => openComposer(anchor, e.currentTarget)}
              className="inline-flex min-h-11 items-center gap-1.5 rounded-icone bg-vert-action px-3 text-secondaire font-bold text-white hover:bg-vert-action-fort focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune md:min-h-[29px]"
            >
              <span aria-hidden="true">+</span>Nouvel événement
            </button>
          </div>
        </header>

        <div ref={bar} className="flex flex-wrap items-center gap-3">
          <div className="flex min-w-0 flex-wrap items-center gap-2">
            <Toggle
              nom="Vue"
              options={[
                ["semaine", "Semaine"],
                ["mois", "Mois"],
                ["annee", "Année"],
              ]}
              valeur={view}
              onChoice={(v) => {
                onMonth.current = true;
                applyChange({ view: v === "semaine" ? null : v });
              }}
            />
            <div role="group" aria-label="Période" className="flex flex-wrap items-center gap-1">
              {view === "semaine" ? (
                <button type="button" onClick={() => shift(-1)} aria-label="Semaine précédente" className={`${blankButtonClass} w-11 px-0 md:w-[30px]`}>
                  <span aria-hidden="true">‹</span>
                </button>
              ) : view === "annee" ? (
                <button type="button" onClick={() => shift(-1)} aria-label={`Année précédente, ${neighbourYear(-1)}`} className={`${blankButtonClass} gap-1.5`}>
                  <span aria-hidden="true">‹</span>
                  {neighbourYear(-1)}
                </button>
              ) : (
                <button type="button" onClick={() => shift(-1)} aria-label={`Mois précédent, ${neighbourMonth(anchor, -1, true)}`} className={`${blankButtonClass} gap-1.5`}>
                  <span aria-hidden="true">‹</span>
                  {neighbourMonth(anchor, -1)}
                </button>
              )}
              <button
                type="button"
                onClick={() => {
                  onMonth.current = true;
                  applyChange({ date: null });
                }}
                disabled={currentPeriod}
                className={`${blankButtonClass} disabled:cursor-default disabled:text-texte-discret disabled:hover:bg-surface`}
              >
                {view === "semaine" ? "Cette semaine" : view === "annee" ? "Cette année" : "Ce mois-ci"}
              </button>
              {view === "semaine" ? (
                <button type="button" onClick={() => shift(1)} aria-label="Semaine suivante" className={`${blankButtonClass} w-11 px-0 md:w-[30px]`}>
                  <span aria-hidden="true">›</span>
                </button>
              ) : view === "annee" ? (
                <button type="button" onClick={() => shift(1)} aria-label={`Année suivante, ${neighbourYear(1)}`} className={`${blankButtonClass} gap-1.5`}>
                  {neighbourYear(1)}
                  <span aria-hidden="true">›</span>
                </button>
              ) : (
                <button type="button" onClick={() => shift(1)} aria-label={`Mois suivant, ${neighbourMonth(anchor, 1, true)}`} className={`${blankButtonClass} gap-1.5`}>
                  {neighbourMonth(anchor, 1)}
                  <span aria-hidden="true">›</span>
                </button>
              )}
              {view !== "annee" && <GoToMonth ancre={anchor} onChoice={(date) => applyChange({ date })} />}
            </div>
          </div>
          {/* The year view always reads events only (the API imposes it). */}
          {view !== "annee" && (
            <div className="ml-auto">
              <Toggle<Poster>
                nom="Afficher"
                options={[
                  ["events", "Événements"],
                  ["tasks", "Tâches"],
                  ["events_tasks", "Événements et tâches"],
                ]}
                // Default matches the API (AgendaPersonnel) when the URL omits `show`.
                valeur={data?.show ?? filters.show ?? "events_tasks"}
                onChoice={(v) => applyChange({ show: v })}
              />
            </div>
          )}
        </div>

        <p role="status" className="sr-only">
          {announcement}
        </p>
        {activeFilters.length > 0 && (
          <p role="status" data-testid="agenda-filtre" className="m-0 flex flex-wrap items-center gap-x-3 gap-y-1 rounded-xl border border-filet-champ bg-tuile-ble px-4 py-2 text-sm text-ton-attention">
            <span className="font-bold">Vue filtrée</span>
            <span>{activeFilters.join(" · ")}</span>
            {eventPoster && data && (
              <span>({masks === 0 ? "aucun événement masqué" : masks === 1 ? "1 événement masqué" : `${masks} événements masqués`})</span>
            )}
            <button type="button" className="min-h-11 font-bold underline" onClick={allShow}>
              Tout afficher
            </button>
          </p>
        )}

        {view === "annee" && !agenda.isError ? (
          <Year annee={anchor.slice(0, 4)} data={readyYear ? data! : null} evenements={readyYear ? visible : []} aujourdhui={today} hubName={hubName} currentMonth={currentMonth} onOpenMonth={openMonth} />
        ) : agenda.isPending ? (
          <p role="status" className="text-texte-discret">
            Chargement de l'agenda…
          </p>
        ) : agenda.isError ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger l'agenda.</p>
            <button type="button" onClick={() => void agenda.refetch()} className={`${buttonClass} bg-prune px-4 text-white`}>
              Réessayer
            </button>
          </div>
        ) : view === "semaine" && wideScreen ? (
          <WeekGrid jours={daysBetween(start, end)} data={data!} evenements={visible} taches={visibleTasks} aujourdhui={today} hubName={hubName} onAdd={(day, origin) => openComposer(day, origin)} />
        ) : view === "semaine" ? (
          <Week jours={daysBetween(start, end)} data={data!} evenements={visible} taches={visibleTasks} aujourdhui={today} hubName={hubName} onAdd={openComposer} />
        ) : (
          <Month ancre={anchor} jours={daysBetween(start, end)} data={data!} evenements={visible} taches={visibleTasks} aujourdhui={today} hubName={hubName} onAdd={openComposer} />
        )}

        {data && <Upcoming data={data} colorOf={colorOf} hubName={hubName} polesBeds={polesBeds} hubsOff={hubsOff} />}
        {isOpen && (
          <EventPanel
            key={isOpen.e.id}
            e={isOpen.e}
            origine={isOpen.origine}
            hubName={hubName}
            poleLabel={(key) => data?.poles.find((p) => p.key === key)?.label}
            onClose={() => setOpen(null)}
            onDeleted={(message) => {
              setOpen(null);
              announce(message);
            }}
          />
        )}
        {composer && (
          <NewEventPanel
            key={`${composer.hubId ?? "h"}-${composer.date ?? "d"}-${composer.targetProjectId ?? "t"}-${composer.nextFrom ?? "n"}`}
            opening={composer}
            onClose={closeComposer}
            onCreated={afterCreation}
            onHubChange={(hubId) => setComposer((c) => (c ? { ...c, hubId } : c))}
          />
        )}
      </div>
    </PanelSupplier>
  );
}

// A view switch: the kit's segmented control. `valeur` may be null (a person's agenda is shown): no segment is pressed.
function Toggle<T extends string>({ nom: name, options, valeur: value, onChoice }: { nom: string; options: [T, string][]; valeur: T | null; onChoice: (v: T) => void }) {
  return <SegmentedControl label={name} valeur={value as T} onChange={onChoice} choix={options.map(([v, label]) => ({ valeur: v, libelle: label }))} />;
}

type HubName = (id: number) => string | null;

// Les jours couverts par un événement (un stage de trois jours tombe sur les trois).
function daysOf(e: Event): [string, string] {
  const du = dayOf(e.starts_at);
  const to = e.ends_at ? dayOf(e.ends_at) : du;
  return [du, to < du ? du : to];
}

function byDay(events: Event[], days: string[]) {
  const map = new Map<string, Event[]>(days.map((j) => [j, []]));
  for (const e of events) {
    const [du, to] = daysOf(e);
    for (const j of days) if (j >= du && j <= to) map.get(j)!.push(e);
  }
  for (const list of map.values()) list.sort((a, b) => Number(b.all_day) - Number(a.all_day) || a.starts_at.localeCompare(b.starts_at));
  return map;
}

function tasksByDay(tasks: DatedTask[], days: string[]) {
  const map = new Map<string, DatedTask[]>(days.map((j) => [j, []]));
  for (const t of tasks) map.get(t.due_on)?.push(t);
  return map;
}

function colorOf(data: AgendaData, e: { pole: string }) {
  return data.poles.find((p) => p.key === e.pole)?.color ?? "#5b5781";
}

// Le congé scolaire d'un jour, avec son libellé (« Vacances de Noël »).
function leaveOf(data: AgendaData, day: string) {
  return data.conges.find((c) => day >= c.du && day <= c.au) ?? null;
}

type Layer = { data: AgendaData; evenements: Event[]; taches: DatedTask[]; aujourdhui: string; hubName: HubName };

type AddEvent = (date: string | null, origin: HTMLElement | null) => void;

function Week({ jours: days, data, evenements: events, taches: tasks, aujourdhui: today, hubName, onAdd }: { jours: string[]; onAdd: AddEvent } & Layer) {
  const map = byDay(events, days);
  const byTask = tasksByDay(tasks, days);
  const empty = emptyWeek(data, events, tasks);
  return (
    <div className="flex flex-col gap-3" data-help="agenda-days">
      {empty && <p className={`${cardClass} m-0 bg-surface px-6 py-5 text-texte-discret`}>{emptyWeekMessage(data)}</p>}
      {days.map((j) => (
        <Day key={j} jour={j} evenements={map.get(j)!} taches={byTask.get(j)!} data={data} aujourdhui={today} hubName={hubName} hideEmpty={empty} onAdd={onAdd} />
      ))}
    </div>
  );
}

function Day({
  jour: day,
  evenements: events,
  taches: tasks,
  data,
  aujourdhui: today,
  hubName,
  hideEmpty = false,
  onAdd,
}: {
  jour: string;
  evenements: Event[];
  taches: DatedTask[];
  data: AgendaData;
  aujourdhui: string;
  hubName: HubName;
  hideEmpty?: boolean;
  onAdd: AddEvent;
}) {
  const birthdays = data.anniversaires.filter((a) => a.date === day);
  const leave = leaveOf(data, day);
  if (hideEmpty && events.length === 0 && tasks.length === 0 && birthdays.length === 0) return null;
  const isToday = day === today;
  const nothing = events.length === 0 && tasks.length === 0 && birthdays.length === 0;
  return (
    <section aria-label={longDate(day)} className={`${cardClass} px-6 py-4 ${leave ? "bg-carte-journee" : "bg-surface"} ${isToday ? "ring-2 ring-prune" : ""}`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h3 className="m-0 flex flex-wrap items-baseline gap-2 text-h2 font-black text-encre">
          {longDate(day)}
          {isToday && <span className="rounded-full bg-prune px-2 py-px text-pastille font-bold text-white">Aujourd'hui</span>}
          {leave && <span className="text-xs font-bold text-prune">{leave.label ? `Congé scolaire : ${leave.label}` : "Congé scolaire"}</span>}
        </h3>
        <button
          type="button"
          onClick={(e) => onAdd(day, e.currentTarget)}
          className="inline-flex min-h-11 items-center px-2 text-sm font-bold text-prune underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-prune"
        >
          <span aria-hidden="true">+&nbsp;</span>Ajouter<span className="sr-only"> un événement le {longDate(day).toLowerCase()}</span>
        </button>
      </div>
      {birthdays.map((a) => (
        <p key={a.name} className={`${subtleClass} pt-1`}>
          Anniversaire de {a.name}
        </p>
      ))}
      {nothing && <p className={`${subtleClass} pt-1`}>Rien de prévu.</p>}
      <ul className="m-0 list-none p-0">
        {events.map((e) => (
          <EventRow key={e.id} e={e} jour={day} couleur={colorOf(data, e)} pole={data.poles.find((p) => p.key === e.pole)?.label ?? ""} hub={hubName(e.hub_id)} />
        ))}
        {tasks.map((t) => (
          <TaskRow key={`t${t.id}`} t={t} hub={hubName(t.hub_id)} />
        ))}
      </ul>
    </section>
  );
}

function schedule(e: Event, day: string): string {
  const [du, to] = daysOf(e);
  if (e.all_day) return "Journée";
  if (day > du && day < to) return "Journée";
  if (day > du) return e.ends_at ? `Jusqu'à ${hour(e.ends_at)}` : "Suite";
  if (to > du) return hour(e.starts_at);
  return e.ends_at ? `${hour(e.starts_at)} à ${hour(e.ends_at)}` : hour(e.starts_at);
}

// Une tâche datée garde son registre propre (feuille et coche) : ce n'est pas un rendez-vous.
function TaskRow({ t, hub }: { t: DatedTask; hub: string | null }) {
  return (
    <li className="flex items-center gap-3 border-t border-encre/10 bg-tuile-pousse px-2 py-2 first:border-t-0" data-testid="agenda-tache">
      <span aria-hidden="true" className="w-5 flex-none pl-1 text-ton-succes md:w-24">
        ✓
      </span>
      <a href={openRecording(t.id)} className="min-w-0 flex-1 truncate font-bold text-ton-succes no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune">
        <span className="sr-only">Tâche : </span>
        {t.title}
      </a>
      <span className="max-w-[40%] flex-none truncate text-xs text-texte-discret">{t.project}</span>
      {hub && <span className="flex-none rounded-full bg-encre/7 px-2 py-px text-xs font-bold text-encre-douce">{hub}</span>}
    </li>
  );
}

function EventRow({ e, jour: day, couleur: color, pole, hub }: { e: Event; jour: string; couleur: string; pole: string; hub: string | null }) {
  // L'événement EN COURS ressort : fond feuille, anneau, mention (jamais la couleur seule).
  const inProgress = e.en_cours && !e.cancelled;
  return (
    <li className={`flex items-start gap-3 border-t border-encre/10 py-2.5 first:border-t-0 ${inProgress ? "rounded-lg bg-tuile-pousse px-2 ring-1 ring-vert-action" : ""}`} data-ongoing={inProgress ? "true" : undefined}>
      <span className="w-24 flex-none pt-0.5 text-sm font-bold text-texte-discret tabular-nums">{schedule(e, day)}</span>
      <span aria-hidden="true" className="mt-1.5 h-2.5 w-2.5 flex-none rounded-full" style={{ background: color }} />
      <div className="min-w-0 flex-1">
        <p className={`m-0 font-bold ${e.cancelled ? "text-texte-discret line-through" : e.archived ? "text-texte-discret" : ""}`}>
          {e.cancelled && <span className="sr-only">Annulé : </span>}
          <EventLink e={e} className={`${e.archived && !e.cancelled ? "text-texte-discret" : e.cancelled ? "text-texte-discret" : "text-encre"} no-underline hover:underline`}>
            {e.title}
          </EventLink>
        </p>
        <p className={`${subtleClass} flex flex-wrap items-center gap-x-2`}>
          <span className="min-w-0 truncate">{[e.location, e.project].filter(Boolean).join(" · ")}</span>
          {e.organizers.length > 0 && <span className="min-w-0 truncate">{`organisé par ${e.organizers.join(", ")}`}</span>}
          {e.participants > 0 && <span className="flex-none">{e.participants === 1 ? "1 participant" : `${e.participants} participants`}</span>}
          <span className="sr-only">{`Pôle ${pole}.`}</span>
          {hub && <span className="flex-none rounded-full bg-encre/7 px-2 py-px text-xs font-bold text-encre-douce">{hub}</span>}
          {inProgress && <span className="flex-none rounded-full bg-vert-action px-2 py-px text-xs font-bold text-white">En cours</span>}
          {e.cancelled && <span aria-hidden="true" className="flex-none rounded-full bg-tuile-rose px-2 py-px text-xs font-bold text-alerte">Annulé</span>}
          {e.archived && <span className="flex-none rounded-full bg-tuile-lavande px-2 py-px text-xs font-bold text-encre-douce">Projet archivé</span>}
          {e.mine && !e.cancelled && <span className="flex-none rounded-full bg-tuile-lavande px-2 py-px text-xs font-bold text-prune">Tu y participes</span>}
          {e.organizes && !e.mine && <span className="flex-none rounded-full bg-tuile-lavande px-2 py-px text-xs font-bold text-prune">Tu organises</span>}
        </p>
      </div>
    </li>
  );
}

const MAX_BY_CHECKBOX = 3;

// One event inside a month cell. The title wraps in full (no ellipsis). A clickable one lifts on hover
// (white chip, soft shadow, Michael 2026-12-16). A plain click opens the same side
// panel as the week and the list; empty space and the day number stay on the day button underneath.
function MonthRow({ e, jour: day, past, couleur: color }: { e: Event; jour: string; past: boolean; couleur: string }) {
  const clickable = e.openable || Boolean(e.website_url ?? e.mail_url);
  return (
    <EventLink
      e={e}
      className={`${clickable ? "pointer-events-auto transition-[background-color,box-shadow] duration-150 hover:bg-white hover:shadow-[0_1px_4px_rgba(43,40,64,.14)] " : ""}flex min-w-0 items-start gap-1.5 rounded-md px-1 py-[3px] text-left text-[12.5px] no-underline focus-visible:outline-2 focus-visible:outline-offset-1 focus-visible:outline-prune ${e.cancelled ? "line-through opacity-60" : ""} ${e.en_cours && !e.cancelled ? "ring-1 ring-vert-action" : ""}`}
    >
      {/* A past event dims its dot only: DESIGN.md never dims text. */}
      <span className={`mt-1 h-2 w-2 flex-none rounded-full ${past ? "opacity-50" : ""}`} style={{ background: color }} />
      <span className="min-w-0">
        {!e.all_day && dayOf(e.starts_at) === day && <span className="block text-[11.5px] leading-tight text-texte-discret">{hour(e.starts_at)}</span>}
        <span className="block whitespace-normal font-bold leading-tight text-encre [overflow-wrap:anywhere]">{e.title}</span>
      </span>
    </EventLink>
  );
}

// La vue mois, « Carnet de saison » : des tuiles sur un fond doux, le chiffre du jour en Garamond, la tuile du
// jour foncée, une pastille de la couleur du pôle devant chaque ligne, les congés en bande avec leur libellé.
// A click on the day (its number or empty space) selects it. A click on an event opens the side panel.
// "+" (visible on hover and from the keyboard) creates an event.
// The neighbouring month named on the arrow pills (Weekly Academy 2026-12-16: with
// « ‹ Aujourd'hui › » people took the arrows for a day or a week step). « Janvier
// 2027 » carries its year when it changes; `complet` always does (screen readers).
function neighbourMonth(anchor: string, direction: number, full = false): string {
  const target = addMonth(anchor, direction);
  const name = MONTH_NAMES[Number(target.slice(5, 7)) - 1] ?? "";
  const year = target.slice(0, 4);
  if (full) return `${name} ${year}`;
  const label = name.charAt(0).toUpperCase() + name.slice(1);
  return year === anchor.slice(0, 4) ? label : `${label} ${year}`;
}

const MONTH_NAMES = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"];

// Deux listes (mois, année) plutôt qu'un champ « month » : Safari et Firefox
// ordinateur le rendent en texte libre, et Chrome naviguerait à chaque chiffre
// tapé. L'année de l'ancre est toujours proposée, même hors de la plage.
function GoToMonth({ ancre: anchor, onChoice }: { ancre: string; onChoice: (date: string) => void }) {
  const year = Number(anchor.slice(0, 4));
  const month = Number(anchor.slice(5, 7));
  const current = new Date().getFullYear();
  const years = Array.from({ length: 11 }, (_, i) => current - 5 + i);
  if (!years.includes(year)) years.push(year);
  years.sort((x, y) => x - y);
  // macOS paints the native caret on the pill curve. Hide it and draw one inset from the edge.
  const caret =
    "url(\"data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='10' height='6' viewBox='0 0 10 6' fill='none'%3E%3Cpath d='M1 1.1 5 4.9 9 1.1' stroke='%232b2840' stroke-width='1.5' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E\")";
  const classe =
    "min-h-11 appearance-none rounded-full border border-filet-champ bg-surface bg-[length:10px_6px] bg-[position:right_10px_center] bg-no-repeat pl-2.5 pr-7 text-secondaire font-bold text-encre md:min-h-[30px] focus-visible:outline-2 focus-visible:outline-prune";
  const go = (a: number, m: number) => onChoice(`${String(a).padStart(4, "0")}-${String(m).padStart(2, "0")}-01`);
  return (
    <div role="group" aria-label="Aller au mois" className="flex items-center gap-1.5 text-sm text-texte-discret">
      <label className="flex items-center gap-1.5">
        <span className="sr-only">Mois</span>
        <select value={month} onChange={(e) => go(year, Number(e.target.value))} className={classe} style={{ backgroundImage: caret }}>
          {MONTH_NAMES.map((name, i) => (
            <option key={name} value={i + 1}>
              {name}
            </option>
          ))}
        </select>
      </label>
      <label className="flex items-center gap-1.5">
        <span className="sr-only">Année</span>
        <select value={year} onChange={(e) => go(Number(e.target.value), month)} className={classe} style={{ backgroundImage: caret }}>
          {years.map((a) => (
            <option key={a} value={a}>
              {a}
            </option>
          ))}
        </select>
      </label>
    </div>
  );
}

function Month({ ancre: anchor, jours: days, data, evenements: events, taches: tasks, aujourdhui: today, hubName, onAdd }: { ancre: string; jours: string[]; onAdd: AddEvent } & Layer) {
  const map = byDay(events, days);
  const byTask = tasksByDay(tasks, days);
  const month = anchor.slice(0, 7);
  const [chosen, setChosen] = useState<string>(today.slice(0, 7) === month ? today : `${month}-01`);
  const chosenDay = chosen.slice(0, 7) === month ? chosen : `${month}-01`;
  const dayDate = (j: string) => longDate(j);
  return (
    <div className="flex flex-col gap-4">
      <div className={`${cardClass} overflow-hidden bg-surface`} data-testid="agenda-grille">
        <div className="grid grid-cols-7 border-b border-encre/8 bg-canevas/60" aria-hidden="true">
          {days.slice(0, 7).map((j, i) => (
            <span key={j} className={`px-1.5 py-2.5 text-left text-xs font-bold sm:px-2.5 sm:text-secondaire ${today.slice(0, 7) === month && days.indexOf(today) % 7 === i ? "text-prune" : "text-encre-douce"}`}>
              {shortWeekDay(j)}
            </span>
          ))}
        </div>
        <div className="grid grid-cols-7">
          {days.map((j, rank) => {
            const dayEvents = map.get(j)!;
            const dayTasks = byTask.get(j)!;
            const outsideMonth = j.slice(0, 7) !== month;
            const leave = leaveOf(data, j);
            const birthday = data.anniversaires.some((a) => a.date === j);
            const isToday = j === today;
            const past = !outsideMonth && j < today;
            const weekEnd = rank % 7 >= 5;
            const total = dayEvents.length;
            const name = `${dayDate(j)}${isToday ? ", aujourd'hui" : ""}, ${total === 0 ? "rien de prévu" : `${total} événement${total > 1 ? "s" : ""}`}${dayTasks.length > 0 ? `, ${dayTasks.length} tâche${dayTasks.length > 1 ? "s" : ""}` : ""}${leave ? ", congé scolaire" : ""}${birthday ? ", anniversaire" : ""}`;
            const rows = [...dayEvents.map((e) => ({ cle: `e${e.id}`, e, t: null as DatedTask | null })), ...dayTasks.map((t) => ({ cle: `t${t.id}`, e: null as Event | null, t }))];
            // As in the mockup: today gets a light prune tint and an ink disc on its number; only weekends are off-white,
            // days outside the month just have a paler number.
            // On a phone the holiday band is hidden, so the cell itself carries the holiday colour.
            const background = `${isToday ? "bg-prune/7" : weekEnd ? "bg-case-weekend" : "bg-surface"} ${leave ? "max-sm:bg-bande-conge" : ""}`;
            // Le premier jour d'un congé, et chaque lundi : le libellé de la bande.
            const eve = leaveOf(data, addDays(j, -1));
            const stripStart = leave && (rank % 7 === 0 || !eve || eve.label !== leave.label);
            return (
              <div key={j} className={`group relative min-h-16 border-encre/7 sm:min-h-[147px] ${rank % 7 > 0 ? "border-l" : ""} ${rank >= 7 ? "border-t" : ""} ${background} ${j === chosenDay ? "outline-2 -outline-offset-2 outline-prune" : ""}`}>
                <button
                  type="button"
                  onClick={() => setChosen(j)}
                  aria-pressed={j === chosenDay}
                  aria-label={name}
                  aria-current={isToday ? "date" : undefined}
                  className="absolute inset-0 z-0 hover:bg-canevas/60 focus-visible:outline-4 focus-visible:-outline-offset-4 focus-visible:outline-point-miel"
                />
                <div className="pointer-events-none relative z-[1] flex min-h-16 w-full flex-col items-stretch gap-1 p-1 text-left sm:min-h-[147px] sm:p-1.5">
                  <span className="flex h-6 items-center gap-1.5">
                    <span className={`inline-flex h-6 min-w-6 items-center justify-center rounded-full px-1 text-[13px] font-black leading-none tabular-nums sm:text-[15px] ${isToday ? "bg-encre text-white" : outsideMonth ? "text-texte-discret" : "text-encre"}`}>{dayNumber(j)}</span>
                  </span>
                  {leave && (
                    <span aria-hidden="true" className="-mx-1 hidden h-5 items-center gap-1 overflow-hidden bg-bande-conge px-1.5 text-xs leading-none text-encre-douce sm:flex sm:rounded-md sm:px-2">
                      {stripStart && <span className="truncate">{leave.label ?? "Congé scolaire"}</span>}
                    </span>
                  )}
                  {/* Mobile: dots. Wider screens: the lines, above the day button so an event can be opened. */}
                  <span aria-hidden="true" className="flex flex-wrap gap-0.5 sm:hidden">
                    {rows.slice(0, 4).map((l) => (
                      <span key={l.cle} className="h-1.5 w-1.5 rounded-full" style={{ background: l.e ? colorOf(data, l.e) : "#3d7d42" }} />
                    ))}
                  </span>
                  <span className="hidden min-w-0 flex-col gap-0.5 sm:flex">
                    {rows.slice(0, MAX_BY_CHECKBOX).map((l) =>
                      l.e ? (
                        <MonthRow key={l.cle} e={l.e} jour={j} past={past} couleur={colorOf(data, l.e)} />
                      ) : (
                        <span key={l.cle} className="truncate rounded px-1 text-xs bg-tuile-pousse text-ton-succes">
                          ✓ {l.t!.title}
                        </span>
                      ),
                    )}
                    {rows.length > MAX_BY_CHECKBOX && <span className="px-1 text-xs font-bold text-texte-discret">+{rows.length - MAX_BY_CHECKBOX}</span>}
                  </span>
                </div>
                <button
                  type="button"
                  onClick={(e) => onAdd(j, e.currentTarget)}
                  className="absolute bottom-1 right-1 z-[2] hidden min-h-11 min-w-11 items-center justify-center rounded-full bg-surface px-1.5 text-xs font-bold text-prune opacity-0 ring-1 ring-encre/14 transition focus:opacity-100 group-hover:opacity-100 sm:inline-flex"
                >
                  <span aria-hidden="true">+</span>
                  <span className="sr-only">Ajouter un événement le {dayDate(j).toLowerCase()}</span>
                </button>
              </div>
            );
          })}
        </div>
      </div>
      <Day jour={chosenDay} evenements={map.get(chosenDay) ?? []} taches={byTask.get(chosenDay) ?? []} data={data} aujourdhui={today} hubName={hubName} onAdd={onAdd} />
    </div>
  );
}
