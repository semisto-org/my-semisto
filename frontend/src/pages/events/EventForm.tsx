import { useEffect, useId, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import type { DateTime, EventFields, EventLogistics, MeetingTypeOption, PersonOption, ProjectOption, Scope } from "../../api/events";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { bouton, focus } from "../academy/CadreAcademy";
import { ChampRechercheMultiple } from "../academy/nouvelle/ChampRecherche";
import { ChoixPersonnes } from "../academy/Reglages";
import { Riche } from "../academy/Seance";
import { notesEditables } from "../academy/TypeFiche";

// The event composer, after the v1 `schedule_entries/_form` partial (new and
// edit). Its behaviour follows the v1 `schedule_form` and `composer_actions`
// controllers:
// - the end follows the start: one hour later on a new event, and moving the
//   start keeps the duration; an end time typed without a date takes the
//   start's day; while the event fits in one day its end date stays hidden,
//   and « Sur plusieurs jours » shows it;
// - « Toute la journée » hides the times;
// - « Répéter » is a chip that becomes a section, with a cross that gives it up
//   (and empties it); the custom weekly and monthly settings and « Jusqu'au »
//   show according to the choice;
// - a chosen organizer joins the participants at once, where they can be
//   removed (`organizers_in_participants`);
// - on an event of a series, the scope of the change;
// - on an Academy activity (the chosen calendar is one), the logistics section of the
//   v1 composer: meeting point, lodging, meals, what to bring, facilitators. The lodging
//   and the meals are rich text; the editor keeps no attachment, image or table, so a
//   text that carries one is shown as read, with a way to the old version, which keeps it.
// Notes stay off the composer (Michael, 2026-10-28); Lieu is back so edit can
// change the place without opening the meeting page. The video URL is kept
// aside (`videoUrl`) and recombined on save, as on the meeting page.
// The recurrence is only chosen at creation: the v1 update path never writes it,
// so the edit page shows it as text.

export const champ = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre aria-[invalid=true]:border-alerte ${focus}`;
const etiquette = "font-bold text-encre";
const HEURE = 60 * 60 * 1000;
const JOURS: [string, string][] = [
  ["MO", "lun."],
  ["TU", "mar."],
  ["WE", "mer."],
  ["TH", "jeu."],
  ["FR", "ven."],
  ["SA", "sam."],
  ["SU", "dim."],
];

const pad = (n: number) => String(n).padStart(2, "0");

// Wall-clock arithmetic: the date and time fields are read as a naive moment,
// so a duration is kept as the person sees it.
function lire(m: DateTime): number | null {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(m.date)) return null;
  const [y = 0, mo = 1, d = 1] = m.date.split("-").map(Number);
  const [hh = 0, mm = 0] = (m.time || "00:00").split(":").map(Number);
  const v = Date.UTC(y, mo - 1, d, hh, mm);
  return Number.isNaN(v) ? null : v;
}

function ecrire(ms: number): DateTime {
  const d = new Date(ms);
  return { date: `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`, time: `${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())}` };
}

const moment = (m: DateTime, journee: boolean) => (m.date ? `${m.date}T${journee ? "00:00" : m.time || "00:00"}` : "");

export type EventFormValues = {
  title: string;
  starts: DateTime;
  ends: DateTime | null;
  allDay: boolean;
  meetingMode: boolean;
  meetingTypeId: number | null;
  organizerIds: number[];
  participantIds: number[];
  // Public / external registrations (EventRegistrationForm#enabled).
  publicRegistrations: boolean;
  location: string;
  // Kept out of the field; put back into `location` on submit when present.
  videoUrl?: string | null;
};

// Place alone in the field; Meet (or any video URL) rides along on save.
export function locationPourEnvoi(place: string, videoUrl?: string | null): string {
  const lieu = place.trim();
  if (!videoUrl) return lieu;
  return [lieu || null, videoUrl].filter(Boolean).join(" · ");
}

export type Submit = { fields: EventFields; target: string; scope: Scope };

export const LOGISTIQUE_VIDE: EventLogistics = { meeting_point: "", day_program: "", accommodation_info: "", meals_info: "", packing_list: "", facilitator_ids: [] };

export function EventForm({
  isNew,
  initial,
  people,
  meetingTypes,
  meetingTypesAdmin,
  recurrences,
  recurrenceLabel,
  inSeries,
  targets,
  target: targetInitial,
  targetLabel,
  poles = [],
  pole: poleInitial = null,
  logistics = LOGISTIQUE_VIDE,
  facilitators = [],
  oldVersionUrl,
  submitLabel,
  submitting,
  error,
  cancelTo,
  onCancel,
  onSubmit,
  before,
}: {
  isNew: boolean;
  initial: EventFormValues;
  people: PersonOption[];
  meetingTypes: MeetingTypeOption[];
  meetingTypesAdmin: boolean;
  recurrences?: { value: string; label: string }[];
  recurrenceLabel?: string | null;
  inSeries?: boolean;
  targets: ProjectOption[];
  target: string;
  targetLabel: string;
  // Calendrier unique (2026-12-15): the event's pole (its colour and filter in
  // the Agenda), optional; empty = Transversal. No pole list: no field (an
  // Academy seance keeps its session's pole).
  poles?: { value: string; label: string }[];
  pole?: string | null;
  // The Academy logistics as they stand (empty on a new event), the contacts that can facilitate, and
  // the v1 composer that keeps what the rich text editor cannot (an edited event only).
  logistics?: EventLogistics;
  facilitators?: PersonOption[];
  oldVersionUrl?: string;
  submitLabel: string;
  submitting: boolean;
  // `tour` keys the alert: the same refusal said again is announced again.
  error: { texte: string; tour: number } | null;
  cancelTo: string;
  onCancel?: () => void;
  onSubmit: (s: Submit) => void;
  before?: ReactNode;
}) {
  const id = useId();
  const [title, setTitle] = useState(initial.title);
  const [start, setStart] = useState<DateTime>(initial.starts);
  const [end, setEnd] = useState<DateTime>(initial.ends ?? { date: "", time: "" });
  const [allDay, setAllDay] = useState(initial.allDay);
  const [multiDay, setMultiDay] = useState(false);
  const duree = useRef<number | null>(null);
  const [target, setTarget] = useState(targetInitial);
  const [pole, setPole] = useState(poleInitial ?? "");

  const [repeatOpen, setRepeatOpen] = useState(false);
  const [recurrence, setRecurrence] = useState("none");
  const [interval, setInterval] = useState("1");
  const [weekdays, setWeekdays] = useState<string[]>([]);
  const [monthday, setMonthday] = useState(String(Number(initial.starts.date.slice(8, 10)) || 1));
  const [until, setUntil] = useState("");

  const [meetingMode, setMeetingMode] = useState(initial.meetingMode);
  const [meetingType, setMeetingType] = useState(initial.meetingTypeId ? String(initial.meetingTypeId) : "");
  const [organizers, setOrganizers] = useState(initial.organizerIds);
  const [participants, setParticipants] = useState(initial.participantIds);
  const [publicRegistrations, setPublicRegistrations] = useState(initial.publicRegistrations);
  const [location, setLocation] = useState(initial.location);
  const [scope, setScope] = useState<Scope>("this");
  const [meetingPoint, setMeetingPoint] = useState(logistics.meeting_point);
  const [packing, setPacking] = useState(logistics.packing_list);
  const [facilitatorIds, setFacilitatorIds] = useState(logistics.facilitator_ids);
  const dayProgram = useRef(logistics.day_program ?? "");
  const accommodation = useRef(logistics.accommodation_info);
  const meals = useRef(logistics.meals_info);
  const dayProgramEditable = useMemo(() => notesEditables(logistics.day_program ?? ""), [logistics.day_program]);
  const accommodationEditable = useMemo(() => notesEditables(logistics.accommodation_info), [logistics.accommodation_info]);
  const mealsEditable = useMemo(() => notesEditables(logistics.meals_info), [logistics.meals_info]);
  // Comme en v1 (`entry.logistics?`) : la section est repliée tant qu'elle est vide, ouverte dès qu'elle porte quelque chose.
  // Calculée une fois, sur l'état reçu : ce que la personne ouvre ou ferme ensuite lui appartient.
  const logistiqueOuverte = useMemo(
    () =>
      Boolean(
        logistics.meeting_point.trim() ||
          (logistics.day_program ?? "").trim() ||
          logistics.accommodation_info.trim() ||
          logistics.meals_info.trim() ||
          logistics.packing_list.trim() ||
          logistics.facilitator_ids.length > 0,
      ),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [],
  );
  const proposables = useMemo(() => facilitators.map((f) => ({ id: f.id, nom: f.name })), [facilitators]);
  // The logistics belong to an Academy activity: the chosen calendar decides.
  const academy = targets.find((t) => t.value === target)?.academy === true;
  const [titleError, setTitleError] = useState<string | null>(null);
  const [startError, setStartError] = useState<string | null>(null);
  // A counter keys the error messages: each refusal mounts a new role=alert,
  // so the same message said twice is announced twice (Compte's useErreurChamp).
  const [tourErreur, setTourErreur] = useState(0);

  const titleRef = useRef<HTMLInputElement>(null);
  const startDateRef = useRef<HTMLInputElement>(null);
  const endDateRef = useRef<HTMLInputElement>(null);
  const selectRef = useRef<HTMLSelectElement>(null);
  const chipRef = useRef<HTMLButtonElement>(null);
  const [focusApres, setFocusApres] = useState<"select" | "chip" | "endDate" | null>(null);

  // On a new event the end is laid one hour after the start; on an existing
  // one, its duration is what moving the start carries along.
  useEffect(() => {
    const s = lire(initial.starts);
    const e = initial.ends ? lire(initial.ends) : null;
    duree.current = s !== null && e !== null ? e - s : null;
    if (isNew && s !== null) {
      setEnd(ecrire(s + (duree.current ?? HEURE)));
      if (duree.current === null) duree.current = HEURE;
    }
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // The focus goes where a gesture sends it once the node is rendered.
  useEffect(() => {
    if (focusApres === "select") selectRef.current?.focus();
    if (focusApres === "chip") chipRef.current?.focus();
    if (focusApres === "endDate") endDateRef.current?.focus();
    if (focusApres) setFocusApres(null);
  }, [focusApres]);

  const changerDebut = (part: Partial<DateTime>) => {
    const s = { ...start, ...part };
    setStart(s);
    const ms = lire(s);
    if (ms === null) return;
    setEnd(ecrire(ms + (duree.current ?? HEURE)));
    if (duree.current === null) duree.current = HEURE;
  };

  const changerFin = (part: Partial<DateTime>) => {
    const e = { ...end, ...part };
    if (!e.date && start.date) e.date = start.date;
    setEnd(e);
    const s = lire(start);
    const f = lire(e);
    if (s !== null && f !== null && f - s >= 0) duree.current = f - s;
  };

  const replie = (!end.date || end.date === start.date) && !multiDay;

  const choisirOrganisateurs = (ids: number[]) => {
    const nouveaux = ids.filter((i) => !organizers.includes(i));
    setOrganizers(ids);
    if (nouveaux.length) setParticipants((p) => [...p, ...nouveaux.filter((i) => !p.includes(i))]);
  };

  const renoncerARepeter = () => {
    setRepeatOpen(false);
    setRecurrence("none");
    setInterval("");
    setWeekdays([]);
    setMonthday("");
    setUntil("");
    setFocusApres("chip");
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (submitting) return;
    if (!title.trim()) {
      setTitleError("Donne un titre à l'événement.");
      setTourErreur((n) => n + 1);
      titleRef.current?.focus();
      return;
    }
    setTitleError(null);
    if (!start.date) {
      setStartError("Choisis la date de début.");
      setTourErreur((n) => n + 1);
      startDateRef.current?.focus();
      return;
    }
    setStartError(null);
    const finDate = end.date || (end.time ? start.date : "");
    const fields: EventFields = {
      title: title.trim(),
      starts_at: moment(start, allDay),
      ends_at: moment({ date: finDate, time: end.time }, allDay),
      all_day: allDay,
      meeting_mode: meetingMode,
      public_registrations: publicRegistrations,
      location: locationPourEnvoi(location, initial.videoUrl),
      // As the v1 form: the organizers travel only when someone is chosen (an
      // occurrence carries none of its series' organizers, and an empty list
      // would clear the series' ones on « et les suivants » or « toute la
      // série »); the participants always travel, and an empty list changes nothing.
      ...(organizers.length > 0 ? { organizer_ids: organizers } : {}),
      participant_ids: participants,
      ...(meetingMode && meetingTypes.length > 0 ? { meeting_type_id: meetingType } : {}),
      ...(poles.length > 0 ? { pole_id: pole } : {}),
      // The v1 form posts the logistics only on an Academy activity; a rich text it cannot keep is not sent back.
      ...(academy
        ? {
            meeting_point: meetingPoint,
            packing_list: packing,
            facilitator_ids: facilitatorIds,
            ...(dayProgramEditable ? { day_program: dayProgram.current } : {}),
            ...(accommodationEditable ? { accommodation_info: accommodation.current } : {}),
            ...(mealsEditable ? { meals_info: meals.current } : {}),
          }
        : {}),
      // The v1 form posts the « Répéter » fields as they stand, the hidden ones included.
      ...(isNew ? { recurrence, interval, monthday, weekdays, recurrence_until: recurrence === "none" ? "" : until } : {}),
    };
    onSubmit({ fields, target, scope });
  };

  const choix = people.map((p) => ({ id: p.id, libelle: p.name }));

  return (
    <form onSubmit={envoyer} noValidate className="flex max-w-xl flex-col gap-5" data-testid="event-form">
      {before}
      {targets.length > 1 && (
        <ListeCherchable
          etiquette={targetLabel}
          etiquetteVisible={etiquette}
          options={targets.map((t) => ({ valeur: t.value, libelle: t.pole ? `${t.label} (${t.pole})` : t.label }))}
          valeur={target}
          onChoisir={setTarget}
          testId="event-target"
        />
      )}

      <div className="flex flex-col gap-1">
        <label htmlFor={`${id}-titre`} className={etiquette}>
          Titre
        </label>
        <input
          ref={titleRef}
          id={`${id}-titre`}
          value={title}
          onChange={(e) => {
            setTitle(e.target.value);
            setTitleError(null);
          }}
          placeholder="Titre de l'événement"
          aria-invalid={Boolean(titleError) || undefined}
          aria-describedby={titleError ? `${id}-titre-erreur` : undefined}
          className={`${champ} text-lg`}
          data-testid="event-title"
        />
        {titleError && (
          <p key={tourErreur} id={`${id}-titre-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {titleError}
          </p>
        )}
      </div>

      {poles.length > 0 && (
        <ListeCherchable
          etiquette="Pôle (facultatif)"
          etiquetteVisible={etiquette}
          options={[{ valeur: "", libelle: "Transversal" }, ...poles.map((p) => ({ valeur: p.value, libelle: p.label }))]}
          valeur={pole}
          onChoisir={setPole}
          testId="event-pole"
        />
      )}

      <div className="flex flex-col gap-4">
        <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0">
          <legend className={`${etiquette} mb-1 p-0`}>Début</legend>
          <div className="flex flex-wrap gap-2">
            <input
              ref={startDateRef}
              type="date"
              aria-label="Date de début"
              value={start.date}
              onChange={(e) => {
                changerDebut({ date: e.target.value });
                setStartError(null);
              }}
              aria-invalid={Boolean(startError) || undefined}
              aria-describedby={startError ? `${id}-debut-erreur` : undefined}
              className={`${champ} min-w-0 flex-1 basis-40`}
              data-testid="event-start-date"
            />
            {!allDay && (
              <input
                type="time"
                aria-label="Heure de début"
                value={start.time}
                onChange={(e) => changerDebut({ time: e.target.value })}
                className={`${champ} w-32 flex-none`}
                data-testid="event-start-time"
              />
            )}
          </div>
          {startError && (
            <p key={tourErreur} id={`${id}-debut-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
              {startError}
            </p>
          )}
        </fieldset>
        {!(replie && allDay) && (
          <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0" data-testid="event-end">
            <legend className={`${etiquette} mb-1 p-0`}>Fin</legend>
            <div className="flex flex-wrap gap-2">
              <input
                ref={endDateRef}
                type="date"
                aria-label="Date de fin"
                value={end.date}
                onChange={(e) => changerFin({ date: e.target.value })}
                tabIndex={replie ? -1 : undefined}
                className={`${champ} min-w-0 flex-1 basis-40 ${replie ? "invisible" : ""}`}
                data-testid="event-end-date"
              />
              {!allDay && (
                <input
                  type="time"
                  aria-label="Heure de fin"
                  value={end.time}
                  onChange={(e) => changerFin({ time: e.target.value })}
                  className={`${champ} w-32 flex-none`}
                  data-testid="event-end-time"
                />
              )}
            </div>
          </fieldset>
        )}
      </div>

      <div className="flex flex-wrap items-center gap-x-5 gap-y-2">
        <label className="inline-flex min-h-11 items-center gap-2 text-encre">
          <input type="checkbox" checked={allDay} onChange={(e) => setAllDay(e.target.checked)} className="size-5" data-testid="event-all-day" />
          Toute la journée
        </label>
        {replie && (
          <button
            type="button"
            onClick={() => {
              setMultiDay(true);
              setFocusApres("endDate");
            }}
            className={`inline-flex min-h-11 items-center text-encre-douce underline ${focus}`}
            data-testid="event-multi-day"
          >
            + Sur plusieurs jours
          </button>
        )}
      </div>

      <div className="flex flex-col gap-1">
        <label htmlFor={`${id}-lieu`} className={etiquette}>
          Lieu
        </label>
        <input
          id={`${id}-lieu`}
          value={location}
          onChange={(e) => setLocation(e.target.value)}
          placeholder="Adresse, salle, lieu de rendez-vous…"
          className={champ}
          data-testid="event-location"
        />
      </div>

      {isNew && recurrences && (
        <Repetition
          ouverte={repeatOpen}
          ouvrir={() => {
            setRepeatOpen(true);
            if (!interval) setInterval("1");
            if (!monthday) setMonthday(String(Number(start.date.slice(8, 10)) || 1));
            setFocusApres("select");
          }}
          renoncer={renoncerARepeter}
          chipRef={chipRef}
          selectRef={selectRef}
          recurrences={recurrences}
          recurrence={recurrence}
          setRecurrence={setRecurrence}
          interval={interval}
          setInterval={setInterval}
          weekdays={weekdays}
          setWeekdays={setWeekdays}
          monthday={monthday}
          setMonthday={setMonthday}
          until={until}
          setUntil={setUntil}
        />
      )}
      {!isNew && recurrenceLabel && (
        <p className="m-0 text-encre" data-testid="event-recurrence">
          <span aria-hidden="true">↻ </span>Se répète : {recurrenceLabel}
        </p>
      )}

      <div className="flex flex-col gap-1 rounded-xl border border-encre/10 bg-fond-vide px-3 py-2">
        <label className="inline-flex min-h-11 items-center gap-2 font-bold text-encre">
          <input
            type="checkbox"
            checked={meetingMode}
            onChange={(e) => setMeetingMode(e.target.checked)}
            aria-describedby={`${id}-reunion-aide`}
            className="size-5"
            data-testid="event-meeting-mode"
          />
          Cet événement est une réunion
        </label>
        <p id={`${id}-reunion-aide`} className="m-0 text-sm text-texte-discret">
          Ordre du jour, démarrage, compte rendu, transcript. Décoche pour une visite de terrain, une journée de travail ou un team building : les notes, les
          commentaires, les tâches, les présences et le pointage des heures restent.
        </p>
      </div>

      <div className="flex flex-col gap-1 rounded-xl border border-encre/10 bg-fond-vide px-3 py-2">
        <label className="inline-flex min-h-11 items-center gap-2 font-bold text-encre">
          <input
            type="checkbox"
            checked={publicRegistrations}
            onChange={(e) => setPublicRegistrations(e.target.checked)}
            aria-describedby={`${id}-inscriptions-aide`}
            className="size-5"
            data-testid="event-public-registrations"
          />
          Inscriptions publiques
        </label>
        <p id={`${id}-inscriptions-aide`} className="m-0 text-sm text-texte-discret">
          Ouvre un formulaire d'inscription pour les personnes hors du hub : chantier participatif, journée pour les bénévoles, conférence gratuite, etc. Tu
          pourras ensuite configurer les questions depuis la fiche de l'événement.
        </p>
      </div>

      {meetingMode && meetingTypes.length > 0 && (
        <div className="flex flex-col gap-1" data-testid="event-meeting-type">
          <ListeCherchable
            etiquette="Type de réunion"
            etiquetteVisible={etiquette}
            options={[{ valeur: "", libelle: "Aucun type" }, ...meetingTypes.map((t) => ({ valeur: String(t.id), libelle: t.name }))]}
            valeur={meetingType}
            onChoisir={setMeetingType}
          />
          <p className="m-0 text-sm text-texte-discret">
            À sélectionner seulement pour une réunion qui fait partie d'une série (ex. Semisto Days, Design Morning).{" "}
            {meetingTypesAdmin ? (
              <>
                Les types se gèrent dans les réglages du hub.{" "}
                <Link to="/hub/reglages/types-reunion" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                  Gérer les types
                </Link>
              </>
            ) : (
              "Un type manque ? Les types de réunion se gèrent par les admins du hub."
            )}
          </p>
        </div>
      )}

      {people.length > 0 && (
        <>
          <ChampRechercheMultiple
            libelle="Qui organise ?"
            options={choix}
            valeurs={organizers}
            onChange={choisirOrganisateurs}
            placeholder="Ajouter des organisateurs…"
            testid="event-organizers"
          />
          <ChampRechercheMultiple
            libelle="Participants"
            options={choix}
            valeurs={participants}
            onChange={setParticipants}
            placeholder="Ajouter des participants…"
            testid="event-participants"
          />
        </>
      )}

      {academy && (
        <details
          open={logistiqueOuverte}
          className="m-0 min-w-0 rounded-xl border border-encre/10 p-3 sm:p-4"
          data-testid="event-logistics"
        >
          <summary className={`inline-flex min-h-11 cursor-pointer items-center px-1 font-bold text-encre ${focus}`}>Logistique (facultatif)</summary>
          <div className="mt-3 flex min-w-0 flex-col gap-4">
            <div className="flex flex-col gap-1">
              <label htmlFor={`${id}-rdv`} className={etiquette}>
                Point de rendez-vous
              </label>
              <input
                id={`${id}-rdv`}
                value={meetingPoint}
                onChange={(e) => setMeetingPoint(e.target.value)}
                placeholder="ex. 8h30 au parking de la ferme"
                className={champ}
                data-testid="event-meeting-point"
              />
            </div>
            <Riche
              id={`${id}-deroule`}
              libelle="Déroulé de la journée"
              aideTexte="Heure par heure : accueil, ateliers, pauses, repas, clôture."
              initial={logistics.day_program ?? ""}
              editable={dayProgramEditable}
              plusOptions={oldVersionUrl ?? ""}
              onChange={(h) => (dayProgram.current = h)}
            />
            <div className="grid grid-cols-1 gap-4 md:grid-cols-2">
              <Riche
                id={`${id}-hebergement`}
                libelle="Hébergement"
                initial={logistics.accommodation_info}
                editable={accommodationEditable}
                plusOptions={oldVersionUrl ?? ""}
                onChange={(h) => (accommodation.current = h)}
              />
              <Riche
                id={`${id}-repas`}
                libelle="Repas"
                initial={logistics.meals_info}
                editable={mealsEditable}
                plusOptions={oldVersionUrl ?? ""}
                onChange={(h) => (meals.current = h)}
              />
            </div>
            <div className="flex flex-col gap-1">
              <label htmlFor={`${id}-emporter`} className={etiquette}>
                À emporter
              </label>
              <textarea
                id={`${id}-emporter`}
                value={packing}
                onChange={(e) => setPacking(e.target.value)}
                rows={3}
                placeholder="Une entrée par ligne"
                aria-describedby={`${id}-emporter-aide`}
                className={`${champ} py-2`}
                data-testid="event-packing-list"
              />
              <span id={`${id}-emporter-aide`} className="text-sm text-texte-discret">
                Une entrée par ligne.
              </span>
            </div>
            <ChoixPersonnes
              titre="Animateurs de la session"
              aideTexte="Les contacts du Réseau Academy qui animent cette séance."
              proposables={proposables}
              choisis={facilitatorIds}
              onChange={setFacilitatorIds}
            />
          </div>
        </details>
      )}

      {!isNew && inSeries && (
        <fieldset className="m-0 flex flex-col gap-1 rounded-xl border border-prune/20 bg-tuile-lavande px-3 py-2" data-testid="event-scope">
          <legend className="px-1 font-bold text-encre">Appliquer la modification à</legend>
          {(
            [
              ["this", "Cet événement"],
              ["following", "Cet événement et les suivants"],
              ["all", "Toute la série"],
            ] as [Scope, string][]
          ).map(([v, l]) => (
            <label key={v} className="inline-flex min-h-11 items-center gap-2 text-encre">
              <input type="radio" name={`${id}-portee`} value={v} checked={scope === v} onChange={() => setScope(v)} className="size-5" />
              {l}
            </label>
          ))}
        </fieldset>
      )}

      {error && (
        <p key={error.tour} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 font-bold text-ton-erreur" data-testid="event-error">
          {error.texte}
        </p>
      )}

      <div className="flex flex-wrap items-center gap-3">
        <button
          type="submit"
          aria-disabled={submitting || undefined}
          className={`${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}
          data-testid="event-submit"
        >
          {submitting ? "Enregistrement…" : submitLabel}
        </button>
        {onCancel ? (
          <button type="button" onClick={onCancel} className={`inline-flex min-h-11 items-center text-encre-douce underline ${focus}`}>
            Annuler
          </button>
        ) : cancelTo.startsWith("/calendar") ? (
          <a href={cancelTo} className={`inline-flex min-h-11 items-center text-encre-douce underline ${focus}`}>
            Annuler
          </a>
        ) : (
          <Link to={cancelTo} className={`inline-flex min-h-11 items-center text-encre-douce underline ${focus}`}>
            Annuler
          </Link>
        )}
      </div>
    </form>
  );
}

function Repetition({
  ouverte,
  ouvrir,
  renoncer,
  chipRef,
  selectRef,
  recurrences,
  recurrence,
  setRecurrence,
  interval,
  setInterval,
  weekdays,
  setWeekdays,
  monthday,
  setMonthday,
  until,
  setUntil,
}: {
  ouverte: boolean;
  ouvrir: () => void;
  renoncer: () => void;
  chipRef: React.RefObject<HTMLButtonElement | null>;
  selectRef: React.RefObject<HTMLSelectElement | null>;
  recurrences: { value: string; label: string }[];
  recurrence: string;
  setRecurrence: (v: string) => void;
  interval: string;
  setInterval: (v: string) => void;
  weekdays: string[];
  setWeekdays: (v: string[]) => void;
  monthday: string;
  setMonthday: (v: string) => void;
  until: string;
  setUntil: (v: string) => void;
}) {
  const id = useId();
  if (!ouverte)
    return (
      <div>
        <button
          ref={chipRef}
          type="button"
          onClick={ouvrir}
          className={`inline-flex min-h-11 items-center gap-2 rounded-full border border-encre/20 bg-white px-4 font-bold text-encre-douce ${focus}`}
          data-testid="event-repeat-chip"
        >
          <span aria-hidden="true">↻</span>Répéter
        </button>
      </div>
    );
  const petit = `min-h-11 w-20 rounded-xl border border-filet-champ bg-white px-2 text-[15px] ${focus}`;
  return (
    <section
      aria-labelledby={`${id}-titre`}
      className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-fond-vide px-3 py-3"
      data-testid="event-repeat"
    >
      <div className="flex items-center justify-between gap-2">
        <h2 id={`${id}-titre`} className="m-0 text-sm font-bold uppercase tracking-wide text-encre-douce">
          Répéter
        </h2>
        <button
          type="button"
          onClick={renoncer}
          aria-label="Retirer la répétition"
          className={`inline-flex size-11 items-center justify-center rounded-full text-texte-discret hover:bg-survol-liste ${focus}`}
          data-testid="event-repeat-remove"
        >
          <span aria-hidden="true">×</span>
        </button>
      </div>
      <label className="flex flex-col gap-1">
        <span className="font-bold text-encre">Récurrence</span>
        <select ref={selectRef} value={recurrence} onChange={(e) => setRecurrence(e.target.value)} className={champ} data-testid="event-recurrence-select">
          {recurrences.map((r) => (
            <option key={r.value} value={r.value}>
              {r.label}
            </option>
          ))}
        </select>
      </label>
      {recurrence === "weekly_custom" && (
        <div className="flex flex-col gap-2" data-testid="event-custom-weekly">
          <label className="flex flex-wrap items-center gap-2 text-encre">
            Tous les
            <input type="number" min={1} value={interval} onChange={(e) => setInterval(e.target.value)} className={petit} />
            semaine(s)
          </label>
          <div role="group" aria-label="Jours de la semaine" className="flex flex-wrap gap-2">
            {JOURS.map(([code, nom]) => (
              <label
                key={code}
                className="inline-flex min-h-11 cursor-pointer items-center rounded-full border border-encre/20 bg-white px-3 text-sm text-encre-douce has-[:checked]:border-prune has-[:checked]:bg-tuile-lavande has-[:checked]:font-bold has-[:checked]:text-encre has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune"
              >
                <input
                  type="checkbox"
                  className="sr-only"
                  checked={weekdays.includes(code)}
                  onChange={(e) => setWeekdays(e.target.checked ? [...weekdays, code] : weekdays.filter((d) => d !== code))}
                />
                {nom}
              </label>
            ))}
          </div>
        </div>
      )}
      {recurrence === "monthly_custom" && (
        <label className="flex flex-wrap items-center gap-2 text-encre" data-testid="event-custom-monthly">
          Le jour du mois
          <input type="number" min={1} max={31} value={monthday} onChange={(e) => setMonthday(e.target.value)} className={petit} />
        </label>
      )}
      {recurrence !== "none" && (
        <label className="flex flex-wrap items-center gap-2 text-encre" data-testid="event-repeat-until">
          Jusqu'au
          <input type="date" value={until} onChange={(e) => setUntil(e.target.value)} className={`${champ} w-auto`} />
          <span className="text-sm text-texte-discret">(laisser vide pour ne jamais finir)</span>
        </label>
      )}
    </section>
  );
}

// What a refused write says, in the composer's words.
// `geste`: what failed, said in the default sentence (« enregistré » or « supprimé »).
export function refusEvenement(error: unknown, geste: "enregistré" | "supprimé" = "enregistré"): string {
  const code = error instanceof ApiError ? error.code : null;
  switch (code) {
    case "no_project":
      return "Crée d'abord un projet pour y ajouter un événement.";
    case "organizers_only":
      return "Seul un organisateur peut changer le mode réunion.";
    case "meeting_running":
      return "La réunion est en cours : termine-la d'abord.";
    case "read_only_project":
      return "Tu ne fais que lire ce projet : l'événement ne se change pas d'ici.";
    case "not_found":
      return "Ce projet n'accepte pas l'événement : choisis-en un autre.";
    default:
      return `L'événement n'a pas pu être ${geste}. Réessaie dans un instant.`;
  }
}
