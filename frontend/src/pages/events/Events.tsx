import { useEffect, useRef, useState } from "react";
import { Link, Navigate, useNavigate, useParams, useSearchParams } from "react-router";
import {
  useCreateEvent,
  useDeleteEvent,
  useEventComposerEdit,
  useUpdateEvent,
  type EventComposerEdit,
  type EventComposerNew,
  type Scope,
} from "../../api/events";
import { SearchableList } from "../../ui/SearchableList";
import { button as buttonClass, focus } from "../academy/AcademyLayout";
import { Breadcrumb, LoadState } from "../meetings/Common";
import { EventForm, eventRefusal, type Submit } from "./EventForm";
import { fieldsForSeries } from "./series";

// The pages of the event composer: /events/new (v1 `/calendar/new`) and
// /events/:eventId/edit (v1 `/schedule_entries/:id/edit`), with the delete
// gesture of the v1 event menu, scoped on a series.

const titleClass = "m-0 text-[clamp(1.75rem,5vw,2.5rem)] font-extrabold leading-tight text-encre outline-none";

// The heading takes the focus on arrival, as on the other v2 screens.
function useFocusTitle(ready: boolean) {
  const ref = useRef<HTMLHeadingElement>(null);
  const done = useRef(false);
  useEffect(() => {
    if (ready && !done.current) {
      done.current = true;
      ref.current?.focus();
    }
  }, [ready]);
  return ref;
}

// A refusal said again, even word for word, mounts a new role=alert (its key
// is the turn), so a screen reader announces it again.
function useError() {
  const [error, setState] = useState<{ text: string; tour: number } | null>(null);
  const tours = useRef(0);
  const setError = (text: string | null) => setState(text === null ? null : { text: text, tour: ++tours.current });
  return [error, setError] as const;
}

// « Annuler » revient là d'où l'on vient (v1 : le calendrier du projet). Le chemin de retour est borné à une
// adresse interne : l'app React (`/app/…`, jamais `//`, `..` ni schéma) ou le calendrier du hub (`/calendar…`).
export function boundBack(raw: string | null): string | null {
  if (!raw || !/^\/(app\/|calendar(\?|$))[^\s\\]*$/.test(raw) || raw.includes("..") || raw.includes("//")) return null;
  return raw.startsWith("/app/") ? raw.slice(4) : raw;
}

// Deep links (`/app/events/new`) open the composer on the Agenda in a panel.
export function EventNew() {
  const [params] = useSearchParams();
  const next = new URLSearchParams();
  const date = params.get("date");
  if (date && /^\d{4}-\d{2}-\d{2}$/.test(date)) next.set("date", date);
  const hub = params.get("hub");
  if (hub && /^\d{1,12}$/.test(hub)) next.set("hub", hub);
  const target = params.get("target_project_id");
  if (target) next.set("target_project_id", target);
  const nextFrom = params.get("next_from");
  if (nextFrom && /^\d+$/.test(nextFrom)) next.set("next_from", nextFrom);
  const back = params.get("return_to");
  if (back) next.set("return_to", back);
  next.set("new", "1");
  return <Navigate to={`/agenda?${next}`} replace />;
}

export function NewContentEvent({
  c,
  onHubChange,
  onSuccess,
  onCancel,
  return_to: back = "/agenda",
}: {
  c: EventComposerNew;
  onHubChange: (id: string) => void;
  onSuccess: (day: string) => void;
  onCancel: () => void;
  return_to?: string;
}) {
  const cancelByLink = back.startsWith("/calendar");
  const create = useCreateEvent();
  const [error, setError] = useError();
  const hubChoice =
    c.hubs.length > 1 ? (
      <SearchableList
        label="Hub"
        visibleLabel="font-bold text-encre"
        options={c.hubs.map((h) => ({ value: String(h.id), label: h.name }))}
        value={String(c.hub.id)}
        onChoose={onHubChange}
        testId="event-hub"
      />
    ) : null;

  if (c.no_project)
    return (
      <div className="flex flex-col gap-4">
        {hubChoice}
        <p className="m-0 text-encre" data-testid="event-no-project">
          Crée d'abord un projet pour y ajouter un événement.
        </p>
        <button type="button" onClick={onCancel} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
          Retour à l'agenda
        </button>
      </div>
    );

  const send = ({ fields, target }: Submit) => {
    setError(null);
    create.mutate(
      { hubId: c.hub.id, target, fields },
      {
        onSuccess: () => onSuccess(fields.starts_at.slice(0, 10)),
        onError: (e) => setError(eventRefusal(e)),
      },
    );
  };

  return (
    <EventForm
      isNew
      before={hubChoice}
      initial={{
        title: c.prefill?.title ?? "",
        // The next edition's date is left empty on purpose: the composer asks for it.
        starts: c.prefill ? { date: "", time: c.starts.time } : c.starts,
        ends: c.prefill ? { date: "", time: c.ends.time } : c.ends,
        allDay: c.prefill?.all_day ?? false,
        meetingMode: true,
        meetingTypeId: c.prefill?.meeting_type_id ?? null,
        // Prefill from « Planifier la prochaine » wins; otherwise the API defaults (current user).
        organizerIds: c.prefill?.organizer_ids ?? c.organizer_ids,
        participantIds: c.prefill?.participant_ids ?? c.participant_ids,
        publicRegistrations: false,
        location: "",
      }}
      people={c.people}
      meetingTypes={c.meeting_types}
      meetingTypesAdmin={c.meeting_types_admin}
      recurrences={c.recurrences}
      targets={c.targets}
      target={c.target}
      targetLabel="Calendrier cible"
      poles={c.poles}
      pole={c.pole_id}
      facilitators={c.facilitators}
      submitLabel="Ajouter l'événement"
      submitting={create.isPending}
      error={error}
      cancelTo={back}
      onCancel={cancelByLink ? undefined : onCancel}
      onSubmit={send}
    />
  );
}

export function EventEdit() {
  const { eventId } = useParams();
  const composer = useEventComposerEdit(eventId);
  const h1 = useFocusTitle(Boolean(composer.data));
  const e = composer.data;
  return (
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <Breadcrumb steps={[{ label: "Agenda", to: "/agenda" }, ...(e ? [{ label: e.title, to: `/events/${e.id}` }] : [])]} current="Modifier l'événement" />
      <h1 ref={h1} tabIndex={-1} className={titleClass}>
        Modifier l'événement
      </h1>
      <LoadState query={composer} what="Cet événement">
        {e && <Editing e={e} />}
      </LoadState>
    </div>
  );
}

function Editing({ e }: { e: EventComposerEdit }) {
  const navigate = useNavigate();
  const edit = useUpdateEvent(e.id);
  const [error, setError] = useError();
  const back = `/events/${e.id}`;

  if (!e.can_write)
    return (
      <div className="flex flex-col gap-4">
        <p className="m-0 text-encre" data-testid="event-read-only">
          Tu ne fais que lire ce projet : l'événement ne se change pas d'ici.
        </p>
        <Link to={back} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
          Retour à l'événement
        </Link>
      </div>
    );

  const send = ({ fields: entered, target, scope }: Submit) => {
    setError(null);
    const forSeries = fieldsForSeries(entered, scope, e, e.series_starts && { starts: e.series_starts });
    if ("error" in forSeries) {
      setError(forSeries.error);
      return;
    }
    const { fields } = forSeries;
    // Calendrier unique : l'événement ne change plus de projet (la liste n'en propose qu'un, ou aucun).
    const moved = e.projects.length > 1 && target !== String(e.project_id);
    edit.mutate(
      { hubId: e.hub_id, scope, targetProjectId: moved ? target : undefined, fields },
      {
        onSuccess: () => {
          const project = e.projects.find((p) => p.value === target)?.label;
          const message = moved && project ? `Événement mis à jour et déplacé dans « ${project} ».` : "Événement mis à jour.";
          void navigate(`/agenda?date=${entered.starts_at.slice(0, 10)}`, { state: { message } });
        },
        onError: (err) => setError(eventRefusal(err)),
      },
    );
  };

  return (
    <div className="flex flex-col gap-8">
      <EventForm
        isNew={false}
        initial={{
          title: e.title,
          starts: e.starts,
          ends: e.ends,
          allDay: e.all_day,
          meetingMode: e.meeting_mode,
          meetingTypeId: e.meeting_type_id,
          organizerIds: e.organizer_ids,
          participantIds: e.participant_ids,
          publicRegistrations: e.public_registrations,
          location: e.location,
          videoUrl: e.video_url,
        }}
        people={e.people}
        meetingTypes={e.meeting_types}
        meetingTypesAdmin={e.meeting_types_admin}
        recurrenceLabel={e.recurrence_label}
        inSeries={e.in_series}
        targets={e.projects}
        target={String(e.project_id)}
        targetLabel="Équipe ou activité"
        poles={e.poles}
        pole={e.pole_id}
        logistics={e.logistics}
        facilitators={e.facilitators}
        oldVersionUrl={`/schedule_entries/${e.id}/edit?ancienne=1`}
        submitLabel="Enregistrer"
        submitting={edit.isPending}
        error={error}
        cancelTo={back}
        onSubmit={send}
      />
      <Deletion e={e} />
    </div>
  );
}

// The delete entries of the v1 event menu: one « Supprimer », or, on an event
// of a series, « Cet événement », « Celui-ci et les suivants » and « Toute la
// série ». Each asks first, as the v1 confirmation does; the question takes
// the focus, and Annuler gives it back to the entry pressed.
function Deletion({ e }: { e: EventComposerEdit }) {
  const navigate = useNavigate();
  const remove = useDeleteEvent(e.id);
  const [request, setRequest] = useState<Scope | null>(null);
  const [error, setError] = useError();
  const question = useRef<HTMLParagraphElement>(null);
  const buttons = useRef<Partial<Record<Scope, HTMLButtonElement | null>>>({});
  const [renderA, setRenderA] = useState<Scope | null>(null);

  useEffect(() => {
    if (request) question.current?.focus();
  }, [request]);
  useEffect(() => {
    if (renderA && !request) {
      buttons.current[renderA]?.focus();
      setRenderA(null);
    }
  }, [renderA, request]);

  const entries: [Scope, string][] = e.in_series
    ? [
        ["this", "Cet événement"],
        ["following", "Celui-ci et les suivants"],
        ["all", "Toute la série"],
      ]
    : [["this", "Supprimer"]];

  const cancel = () => {
    const s = request;
    setRequest(null);
    setRenderA(s);
  };

  const confirm = () => {
    if (!request || remove.isPending) return;
    setError(null);
    remove.mutate(
      { hubId: e.hub_id, scope: request },
      {
        onSuccess: () => void navigate("/agenda", { state: { message: "Événement supprimé." } }),
        onError: (err) => setError(eventRefusal(err, "supprimé")),
      },
    );
  };

  return (
    <section aria-labelledby="event-delete-title" className="flex max-w-xl flex-col gap-3 border-t border-encre/10 pt-6" data-testid="event-delete">
      <h2 id="event-delete-title" className="m-0 text-xl font-extrabold text-encre">
        Supprimer
      </h2>
      {request ? (
        <div
          role="group"
          aria-labelledby="event-delete-question"
          className="flex flex-col gap-2 rounded-xl bg-tuile-rose px-4 py-3"
          onKeyDown={(k) => {
            if (k.key === "Escape") {
              k.preventDefault();
              cancel();
            }
          }}
        >
          <p id="event-delete-question" ref={question} tabIndex={-1} className="m-0 font-bold text-alerte outline-none">
            {request === "all" ? "Supprimer toute la série ?" : "Supprimer cet événement ?"}
          </p>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={remove.isPending || undefined}
              onClick={confirm}
              className={`${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:cursor-wait aria-disabled:opacity-70`}
              data-testid="event-delete-confirm"
            >
              {remove.isPending ? "Suppression…" : "Oui, supprimer"}
            </button>
            <button type="button" onClick={cancel} className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}>
              Annuler
            </button>
          </div>
        </div>
      ) : (
        <div className="flex flex-wrap gap-2">
          {entries.map(([scope, label]) => (
            <button
              key={scope}
              ref={(el) => {
                buttons.current[scope] = el;
              }}
              type="button"
              onClick={() => setRequest(scope)}
              className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}
              data-testid={`event-delete-${scope}`}
            >
              {label}
            </button>
          ))}
        </div>
      )}
      {error && (
        <p key={error.tour} role="alert" className="m-0 font-bold text-alerte">
          {error.text}
        </p>
      )}
    </section>
  );
}
