import { useEffect, useRef, useState } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import {
  useCreateEvent,
  useDeleteEvent,
  useEventComposerEdit,
  useEventComposerNew,
  useUpdateEvent,
  type EventComposerEdit,
  type EventComposerNew,
  type Scope,
} from "../../api/events";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { bouton, focus } from "../academy/CadreAcademy";
import { Breadcrumb, LoadState } from "../meetings/Common";
import { EventForm, refusEvenement, type Submit } from "./EventForm";
import { champsPourLaSerie } from "./serie";

// The pages of the event composer: /events/new (v1 `/calendar/new`) and
// /events/:eventId/edit (v1 `/schedule_entries/:id/edit`), with the delete
// gesture of the v1 event menu, scoped on a series.

const titre = "m-0 text-[clamp(1.75rem,5vw,2.5rem)] font-extrabold leading-tight text-brand-600 outline-none";

// The heading takes the focus on arrival, as on the other v2 screens.
function useTitreFocus(pret: boolean) {
  const ref = useRef<HTMLHeadingElement>(null);
  const fait = useRef(false);
  useEffect(() => {
    if (pret && !fait.current) {
      fait.current = true;
      ref.current?.focus();
    }
  }, [pret]);
  return ref;
}

// A refusal said again, even word for word, mounts a new role=alert (its key
// is the turn), so a screen reader announces it again.
function useErreur() {
  const [erreur, setEtat] = useState<{ texte: string; tour: number } | null>(null);
  const tours = useRef(0);
  const setErreur = (texte: string | null) => setEtat(texte === null ? null : { texte, tour: ++tours.current });
  return [erreur, setErreur] as const;
}

// « Annuler » revient là d'où l'on vient (v1 : le calendrier du projet). Le chemin de retour est borné à une
// adresse interne : l'app React (`/app/…`, jamais `//`, `..` ni schéma) ou le calendrier du hub (`/calendar…`).
export function retourBorne(brut: string | null): string | null {
  if (!brut || !/^\/(app\/|calendar(\?|$))[^\s\\]*$/.test(brut) || brut.includes("..") || brut.includes("//")) return null;
  return brut.startsWith("/app/") ? brut.slice(4) : brut;
}

export function EventNew() {
  const [params, setParams] = useSearchParams();
  const hubParam = Number(params.get("hub")) || null;
  const date = /^\d{4}-\d{2}-\d{2}$/.test(params.get("date") ?? "") ? params.get("date") : null;
  const composer = useEventComposerNew(hubParam, date, params.get("target_project_id"), /^\d+$/.test(params.get("next_from") ?? "") ? params.get("next_from") : null);
  const h1 = useTitreFocus(Boolean(composer.data));
  return (
    <div className="flex max-w-[1100px] flex-col gap-6 pb-10">
      <Breadcrumb steps={[{ label: "Agenda", to: "/agenda" }]} current="Ajouter l'événement" />
      <h1 ref={h1} tabIndex={-1} className={titre}>
        Ajouter l'événement
      </h1>
      <LoadState query={composer} what="Le composer">
        {composer.data && (
          <Nouveau
            key={composer.data.hub.id}
            c={composer.data}
            retour={retourBorne(params.get("retour")) ?? "/agenda"}
            changerDeHub={(id) => {
              const suivant = new URLSearchParams(params);
              suivant.set("hub", id);
              suivant.delete("target_project_id");
              suivant.delete("retour");
              setParams(suivant, { replace: true });
            }}
          />
        )}
      </LoadState>
    </div>
  );
}

function Nouveau({ c, retour, changerDeHub }: { c: EventComposerNew; retour: string; changerDeHub: (id: string) => void }) {
  const navigate = useNavigate();
  const creer = useCreateEvent();
  const [erreur, setErreur] = useErreur();
  const choixDuHub =
    c.hubs.length > 1 ? (
      <ListeCherchable
        etiquette="Hub"
        etiquetteVisible="font-bold text-loam-900"
        options={c.hubs.map((h) => ({ valeur: String(h.id), libelle: h.name }))}
        valeur={String(c.hub.id)}
        onChoisir={changerDeHub}
        testId="event-hub"
      />
    ) : null;

  if (c.no_project)
    return (
      <div className="flex flex-col gap-4">
        {choixDuHub}
        <p className="m-0 text-loam-800" data-testid="event-no-project">
          Crée d'abord un projet pour y ajouter un événement.
        </p>
        <Link to="/agenda" className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
          Retour à l'agenda
        </Link>
      </div>
    );

  const envoyer = ({ fields, target }: Submit) => {
    setErreur(null);
    creer.mutate(
      { hubId: c.hub.id, target, fields },
      {
        onSuccess: () => void navigate(`/agenda?date=${fields.starts_at.slice(0, 10)}`, { state: { message: "Événement ajouté." } }),
        onError: (e) => setErreur(refusEvenement(e)),
      },
    );
  };

  return (
    <EventForm
      isNew
      before={choixDuHub}
      initial={{
        title: c.prefill?.title ?? "",
        // The next edition's date is left empty on purpose: the composer asks for it.
        starts: c.prefill ? { date: "", time: c.starts.time } : c.starts,
        ends: c.prefill ? { date: "", time: c.ends.time } : c.ends,
        allDay: c.prefill?.all_day ?? false,
        meetingMode: true,
        meetingTypeId: c.prefill?.meeting_type_id ?? null,
        organizerIds: c.prefill?.organizer_ids ?? [],
        participantIds: c.prefill?.participant_ids ?? [],
      }}
      people={c.people}
      meetingTypes={c.meeting_types}
      meetingTypesAdmin={c.meeting_types_admin}
      recurrences={c.recurrences}
      targets={c.targets}
      target={c.target}
      targetLabel="Calendrier cible"
      facilitators={c.facilitators}
      submitLabel="Ajouter l'événement"
      submitting={creer.isPending}
      error={erreur}
      cancelTo={retour}
      onSubmit={envoyer}
    />
  );
}

export function EventEdit() {
  const { eventId } = useParams();
  const composer = useEventComposerEdit(eventId);
  const h1 = useTitreFocus(Boolean(composer.data));
  const e = composer.data;
  return (
    <div className="flex max-w-[1100px] flex-col gap-6 pb-10">
      <Breadcrumb steps={[{ label: "Agenda", to: "/agenda" }, ...(e ? [{ label: e.title, to: `/events/${e.id}` }] : [])]} current="Modifier l'événement" />
      <h1 ref={h1} tabIndex={-1} className={titre}>
        Modifier l'événement
      </h1>
      <LoadState query={composer} what="Cet événement">
        {e && <Edition e={e} />}
      </LoadState>
    </div>
  );
}

function Edition({ e }: { e: EventComposerEdit }) {
  const navigate = useNavigate();
  const modifier = useUpdateEvent(e.id);
  const [erreur, setErreur] = useErreur();
  const retour = `/events/${e.id}`;

  if (!e.can_write)
    return (
      <div className="flex flex-col gap-4">
        <p className="m-0 text-loam-800" data-testid="event-read-only">
          Tu ne fais que lire ce projet : l'événement ne se change pas d'ici.
        </p>
        <Link to={retour} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
          Retour à l'événement
        </Link>
      </div>
    );

  const envoyer = ({ fields: saisis, target, scope }: Submit) => {
    setErreur(null);
    const pourLaSerie = champsPourLaSerie(saisis, scope, e, e.series_starts && { starts: e.series_starts });
    if ("erreur" in pourLaSerie) {
      setErreur(pourLaSerie.erreur);
      return;
    }
    const { fields } = pourLaSerie;
    const deplace = target !== String(e.project_id);
    modifier.mutate(
      { hubId: e.hub_id, scope, targetProjectId: deplace ? target : undefined, fields },
      {
        onSuccess: () => {
          const projet = e.projects.find((p) => p.value === target)?.label;
          const message = deplace && projet ? `Événement mis à jour et déplacé dans « ${projet} ».` : "Événement mis à jour.";
          void navigate(`/agenda?date=${saisis.starts_at.slice(0, 10)}`, { state: { message } });
        },
        onError: (err) => setErreur(refusEvenement(err)),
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
        }}
        people={e.people}
        meetingTypes={e.meeting_types}
        meetingTypesAdmin={e.meeting_types_admin}
        recurrenceLabel={e.recurrence_label}
        inSeries={e.in_series}
        targets={e.projects}
        target={String(e.project_id)}
        targetLabel="Projet"
        logistics={e.logistics}
        facilitators={e.facilitators}
        oldVersionUrl={`/schedule_entries/${e.id}/edit?ancienne=1`}
        submitLabel="Enregistrer"
        submitting={modifier.isPending}
        error={erreur}
        cancelTo={retour}
        onSubmit={envoyer}
      />
      <Suppression e={e} />
    </div>
  );
}

// The delete entries of the v1 event menu: one « Supprimer », or, on an event
// of a series, « Cet événement », « Celui-ci et les suivants » and « Toute la
// série ». Each asks first, as the v1 confirmation does; the question takes
// the focus, and Annuler gives it back to the entry pressed.
function Suppression({ e }: { e: EventComposerEdit }) {
  const navigate = useNavigate();
  const supprimer = useDeleteEvent(e.id);
  const [demande, setDemande] = useState<Scope | null>(null);
  const [erreur, setErreur] = useErreur();
  const question = useRef<HTMLParagraphElement>(null);
  const boutons = useRef<Partial<Record<Scope, HTMLButtonElement | null>>>({});
  const [rendreA, setRendreA] = useState<Scope | null>(null);

  useEffect(() => {
    if (demande) question.current?.focus();
  }, [demande]);
  useEffect(() => {
    if (rendreA && !demande) {
      boutons.current[rendreA]?.focus();
      setRendreA(null);
    }
  }, [rendreA, demande]);

  const entrees: [Scope, string][] = e.in_series
    ? [
        ["this", "Cet événement"],
        ["following", "Celui-ci et les suivants"],
        ["all", "Toute la série"],
      ]
    : [["this", "Supprimer"]];

  const annuler = () => {
    const s = demande;
    setDemande(null);
    setRendreA(s);
  };

  const confirmer = () => {
    if (!demande || supprimer.isPending) return;
    setErreur(null);
    supprimer.mutate(
      { hubId: e.hub_id, scope: demande },
      {
        onSuccess: () => void navigate("/agenda", { state: { message: "Événement supprimé." } }),
        onError: (err) => setErreur(refusEvenement(err, "supprimé")),
      },
    );
  };

  return (
    <section aria-labelledby="event-delete-title" className="flex max-w-xl flex-col gap-3 border-t border-loam-900/10 pt-6" data-testid="event-delete">
      <h2 id="event-delete-title" className="m-0 text-xl font-extrabold text-loam-800">
        Supprimer
      </h2>
      {demande ? (
        <div
          role="group"
          aria-labelledby="event-delete-question"
          className="flex flex-col gap-2 rounded-xl bg-danger-50 px-4 py-3"
          onKeyDown={(k) => {
            if (k.key === "Escape") {
              k.preventDefault();
              annuler();
            }
          }}
        >
          <p id="event-delete-question" ref={question} tabIndex={-1} className="m-0 font-bold text-danger-700 outline-none">
            {demande === "all" ? "Supprimer toute la série ?" : "Supprimer cet événement ?"}
          </p>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={supprimer.isPending || undefined}
              onClick={confirmer}
              className={`${bouton} bg-danger-700 text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}
              data-testid="event-delete-confirm"
            >
              {supprimer.isPending ? "Suppression…" : "Oui, supprimer"}
            </button>
            <button type="button" onClick={annuler} className={`${bouton} border border-loam-900/15 bg-white text-loam-700`}>
              Annuler
            </button>
          </div>
        </div>
      ) : (
        <div className="flex flex-wrap gap-2">
          {entrees.map(([scope, libelle]) => (
            <button
              key={scope}
              ref={(el) => {
                boutons.current[scope] = el;
              }}
              type="button"
              onClick={() => setDemande(scope)}
              className={`${bouton} border border-danger-700 bg-white text-danger-700`}
              data-testid={`event-delete-${scope}`}
            >
              {libelle}
            </button>
          ))}
        </div>
      )}
      {erreur && (
        <p key={erreur.tour} role="alert" className="m-0 font-bold text-danger-700">
          {erreur.texte}
        </p>
      )}
    </section>
  );
}
