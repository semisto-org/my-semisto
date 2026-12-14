import { useState, type ReactNode } from "react";
import { Link, useMatch, useParams } from "react-router";
import { useCreateMeetingLink, useEndMeeting, useMeetPresence, useMeeting, useStartMeeting, type MeetingPage } from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { Breadcrumb, CopierLeLien, LoadState, UsefulLinks, useFeedback, useRefocus, type Feedback } from "./Common";
import { EventExtras, EventLogistics } from "./EventExtras";
import { MeetingAgenda } from "./MeetingAgenda";
import { RunningSince } from "./MeetingClock";
import { MeetingHeld } from "./MeetingHeld";
import { MeetingLastTime } from "./MeetingLastTime";
import { MeetingManage } from "./MeetingManage";
import { EventMinutes, MeetingMinutes } from "./MeetingMinutes";
import { MeetingNotes } from "./MeetingNotes";
import { MeetingProposals } from "./MeetingProposals";
import { MeetingTasks } from "./MeetingTasks";
import { MeetingHeures } from "./MeetingHeures";
import { MeetingTimesheet } from "./MeetingTimesheet";
import { MeetingBoosts, MeetingComments } from "./MeetingThread";
import { MeetingTranscript } from "./MeetingTranscript";

// The page of a meeting, after the v1 `schedule_entries#show` screen: the header
// with who added it, its recurrence and when it ended, its facts and the useful
// links of its type, the neighbouring editions, « La dernière fois », the agenda
// with each point's description and note and the proposals of points, the meeting notes, the tasks, the
// transcript (read only) and the minutes (once the meeting has ended). Its organizers start and end the meeting and hold the
// agenda here; whoever writes in the project keeps their notes and triages the
// tasks, and, once it has ended, writes the minutes or asks Nova for them. The
// clock of the running meeting and of its current point, the group's hours,
// leaving the meeting mode and deleting are here too, and so are moving the
// event to another project, archiving it, spotlighting it and closing its
// comments, depositing the transcript and naming its voices (`/meetings/:id/voices`)
// and the projection wall (`/meetings/:id/projection`). Nothing is left on v1.

const STATUS: Record<string, { label: string; className: string }> = {
  upcoming: { label: "À venir", className: "bg-encre/7 text-encre-douce" },
  running: { label: "En cours", className: "bg-tuile-pousse text-ton-succes" },
  ended: { label: "Terminée", className: "bg-tuile-ble text-ton-attention" },
};

const lien = `underline ${focus}`;

// The same page serves an event (`/events/:id`, where Agenda, Accueil and Tout
// lead) and a meeting (`/meetings/:id`): outside meeting mode, the wording is
// the event's, and the breadcrumb skips « Types de réunions ».
export function Meeting() {
  const { id } = useParams();
  const parEvenement = useMatch("/events/:id") !== null;
  const meeting = useMeeting(id);
  const m = meeting.data;
  const reunion = m ? m.meeting_mode : !parEvenement;
  const steps = [
    { label: "Agenda", to: "/agenda" },
    ...(reunion ? [{ label: "Types de réunions", to: "/meetings" }] : []),
    ...(m?.type && reunion ? [{ label: m.type.name, to: m.type.url.replace(/^\/app/, "") }] : []),
  ];
  return (
    <div className="flex max-w-[1100px] flex-col gap-6 pb-10">
      <Breadcrumb steps={steps} current={m?.title ?? (reunion ? "Réunion" : "Événement")} />
      <LoadState query={meeting} what={reunion ? "Cette réunion" : "Cet événement"}>
        {m && <Page m={m} />}
      </LoadState>
    </div>
  );
}

function Page({ m }: { m: MeetingPage }) {
  const status = m.status ? STATUS[m.status] : null;
  const { feedback, regions } = useFeedback();
  return (
    <>
      {regions}
      {m.event.archived && (
        <p className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 font-bold text-encre" data-testid="meeting-archived">
          {m.meeting_mode ? "Cette réunion est archivée." : "Cet événement est archivé."}
        </p>
      )}
      {m.cancelled && (
        <div className="rounded-2xl border border-alerte/20 bg-tuile-rose px-5 py-4 text-ton-erreur" data-testid="meeting-cancelled">
          <p className="m-0 font-bold">{m.meeting_mode ? "Cette réunion est annulée." : "Cet événement est annulé."}</p>
          {(m.cancelled.reason || m.cancelled.by) && (
            <p className="m-0 mt-1">{[m.cancelled.reason, m.cancelled.by && `${m.meeting_mode ? "Annulée" : "Annulé"} par ${m.cancelled.by}.`].filter(Boolean).join(" ")}</p>
          )}
        </div>
      )}

      <header className="flex flex-col gap-2">
        <div className="flex flex-wrap items-center gap-2">
          {m.type && (
            <Link to={m.type.url.replace(/^\/app/, "")} className={`inline-flex min-h-11 min-w-11 items-center text-xs font-bold uppercase tracking-[0.13em] text-texte-discret no-underline hover:text-encre ${focus}`}>
              {m.type.name}
            </Link>
          )}
          {status && <span className={`rounded-full px-2.5 py-0.5 text-xs font-bold ${status.className}`}>{status.label}</span>}
          {m.status === "running" && m.started_at && <RunningSince since={m.started_at} planned={m.planned_minutes} />}
        </div>
        <h1 id="meeting-title" data-focus="meeting-title" tabIndex={-1} className={`m-0 break-words outline-none text-[clamp(1.75rem,5vw,2.5rem)] font-extrabold leading-tight text-encre ${m.cancelled ? "line-through decoration-2" : ""}`}>{m.title}</h1>
        {(m.creator || m.recurrence_label) && (
          <p className="m-0 flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-texte-discret" data-testid="meeting-byline">
            {m.creator && <span>Ajouté par {m.creator}</span>}
            {m.recurrence_label && (
              <span className="rounded-full bg-tuile-lavande px-2.5 py-0.5 text-xs text-encre-douce">
                <span aria-hidden="true">↻ </span>
                <span className="sr-only">Récurrence :</span> {m.recurrence_label}
              </span>
            )}
          </p>
        )}
        {m.ended_times && <p className="m-0 text-xs text-texte-discret">{m.ended_times}</p>}
        {m.can_write && (
          <div>
            <Link to={`/events/${m.id}/edit`} className={`${bouton} border border-encre/14 bg-white text-encre`} data-testid="meeting-edit">
              Modifier
            </Link>
          </div>
        )}
        {m.next_edition?.known && (
          <p className="m-0 text-sm text-encre-douce" data-testid="meeting-next-edition-known">
            Prochaine édition déjà planifiée :{" "}
            <Link to={m.next_edition.known.url.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center font-bold text-prune ${lien}`} data-testid="meeting-next-edition-existing">
              {m.next_edition.known.date_label}
            </Link>
          </p>
        )}
        {m.next_edition && !m.next_edition.known && (
          <div className="flex flex-col items-start gap-2">
            <p className="m-0 text-sm text-encre-douce" data-testid="meeting-next-edition-hint">
              {m.next_edition.hint}
            </p>
            <Link
              to={`/events/new?hub=${m.next_edition.hub_id}&target_project_id=${m.next_edition.project_id}&next_from=${m.id}`}
              className={`${bouton} border-2 border-prune bg-white text-prune`}
              data-testid="meeting-next-edition"
            >
              Planifier la prochaine
            </Link>
          </div>
        )}
        {m.can_organize && m.meeting_mode && !m.cancelled && <MeetingState m={m} feedback={feedback} />}
      </header>
      <MeetingHeld m={m} feedback={feedback} />

      {m.meeting_mode && m.status === "running" && (
        <div>
          <a
            href={`/app/meetings/${m.id}/projection`}
            target="_blank"
            rel="noopener noreferrer"
            className={`${bouton} border-2 border-prune bg-white text-prune`}
            data-testid="meeting-projection-link"
          >
            Mode projection<span className="sr-only"> (s'ouvre dans un nouvel onglet)</span>
          </a>
        </div>
      )}

      <dl className={`${carte} m-0 grid gap-x-6 gap-y-3 p-5 sm:grid-cols-[max-content_1fr]`} data-testid="meeting-facts">
        {m.when_label && <Fact label="Quand">{m.when_label}</Fact>}
        {(m.location || m.video_url || m.meeting_link_offer) && (
          <Fact label="Lieu">
            <Lieu m={m} feedback={feedback} />
          </Fact>
        )}
        {m.project && (
          <Fact label="Projet">
            <Link to={m.project.url.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center font-bold text-prune ${lien}`}>
              {m.project.name}
            </Link>
          </Fact>
        )}
        {m.organizers.length > 0 && <Fact label="Organisé par">{m.organizers.join(", ")}</Fact>}
        <Fact label="Participants">{m.participants.length > 0 ? m.participants.join(", ") : "Personne n'est invité pour l'instant."}</Fact>
        {m.attendees.length > 0 && <Fact label="Présent·es">{m.attendees.join(", ")}</Fact>}
      </dl>

      <EventLogistics m={m} />

      {(m.previous || m.next) && (
        <nav aria-label="Éditions voisines" className="flex flex-wrap justify-between gap-3 text-sm">
          {m.previous ? (
            <Link to={m.previous.url.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center font-bold text-prune ${lien}`}>
              <span aria-hidden="true">←&nbsp;</span>Édition précédente : {m.previous.title}
              {m.previous.date_label && `, ${m.previous.date_label}`}
            </Link>
          ) : (
            <span />
          )}
          {m.next && (
            <Link to={m.next.url.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center font-bold text-prune ${lien}`}>
              Édition suivante : {m.next.title}
              {m.next.date_label && `, ${m.next.date_label}`}
              <span aria-hidden="true">&nbsp;→</span>
            </Link>
          )}
        </nav>
      )}

      <EventExtras m={m} feedback={feedback} />
      <EventMinutes m={m} feedback={feedback} />
      <MeetingTimesheet m={m} feedback={feedback} />
      <MeetingHeures m={m} />

      {m.notes_html && (
        <Section id="meeting-description" title="Notes">
          <RichText html={m.notes_html} />
        </Section>
      )}

      <UsefulLinks id="meeting-type-links" links={m.type_links} />
      <MeetingBoosts m={m} feedback={feedback} />

      {m.status !== "running" && <MeetingLastTime m={m} feedback={feedback} />}
      {m.meeting_mode && <MeetingAgenda m={m} feedback={feedback} />}
      {m.meeting_mode && <MeetingProposals m={m} feedback={feedback} />}
      <MeetingNotes m={m} feedback={feedback} />
      <MeetingTasks m={m} feedback={feedback} />
      {m.status === "running" && <MeetingLastTime m={m} feedback={feedback} />}
      <MeetingTranscript m={m} feedback={feedback} />
      {m.meeting_mode && m.status === "ended" && <MeetingMinutes m={m} feedback={feedback} />}
      <MeetingComments m={m} feedback={feedback} />
      <MeetingManage m={m} feedback={feedback} />
    </>
  );
}

// The place, the « Rejoindre » button, and, while the event has no video link,
// « Obtenir un lien Google Meet » (v1 `_details`, ISC-821): open to anyone who
// sees the event, never automatic. Once Google has made the room, its address
// joins the place and the focus goes to « Rejoindre ». Google not connected
// yet: the reason is said in words, and pasting a link in the place still works.
function Lieu({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const creer = useCreateMeetingLink(m.id);
  const refocus = useRefocus();
  const obtenir = () => {
    if (creer.isPending) return;
    feedback.clear();
    creer.mutate(undefined, {
      onSuccess: () => {
        feedback.announce("Lien Google Meet créé et posé dans le lieu.");
        refocus("meeting-join");
      },
      onError: feedback.fail,
    });
  };
  const offre = !m.video_url ? m.meeting_link_offer : null;
  return (
    <span className="flex min-w-0 flex-col items-start gap-2">
      {m.location && <span className="[overflow-wrap:anywhere]">{m.location}</span>}
      {m.video_url && (
        <span className="flex min-w-0 flex-wrap items-center gap-2">
          <a href={m.video_url} target="_blank" rel="noopener noreferrer" data-focus="meeting-join" className={`${bouton} bg-vert-action text-white hover:bg-vert-action-fort`}>
            Rejoindre<span className="sr-only"> la visio (s'ouvre dans un nouvel onglet)</span>
          </a>
          <CopierLeLien url={m.video_url} quoi="de la visio" feedback={feedback} testId="meeting-copy-join" />
          {m.meet_presence && <EnLigne id={m.id} />}
        </span>
      )}
      {offre?.available && (
        <button
          type="button"
          data-focus="meeting-link"
          aria-disabled={creer.isPending || undefined}
          onClick={obtenir}
          className={`${bouton} border-2 border-prune bg-white text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`}
          data-testid="meeting-link-create"
        >
          {creer.isPending ? "Création du lien…" : "Obtenir un lien Google Meet"}
        </button>
      )}
      {offre && !offre.available && (
        <span className="text-sm text-texte-discret" data-testid="meeting-link-unavailable">
          Visio Google pas encore branchée : colle ton lien de visio dans le champ Lieu, il s'affichera pareil.
        </span>
      )}
    </span>
  );
}

// « N en ligne » (v1 `_meet_presence_badge`) : relu toutes les 30 secondes
// pendant le créneau ; rien à 0 ni quand Google ne répond pas.
function EnLigne({ id }: { id: number }) {
  const { data: n } = useMeetPresence(id, true);
  if (!n || n <= 0) return null;
  return (
    <span
      className="inline-flex items-center gap-1.5 whitespace-nowrap rounded-full bg-tuile-pousse px-2.5 py-0.5 text-sm font-bold text-ton-succes ring-1 ring-inset ring-ton-succes/20"
      title="Personnes dans la visio Google Meet en ce moment (mis à jour toutes les 30 secondes)"
      data-testid="meet-presence-count"
    >
      <span className="h-2 w-2 rounded-full bg-ton-succes" aria-hidden="true" />
      {n} en ligne<span className="sr-only"> dans la visio Google Meet</span>
    </span>
  );
}

// Start and end, for the organizers (v1: the toolbar's « Démarrer la réunion »
// and the banner's « Terminer la réunion » with its confirmation). The focus
// follows the control that takes the place of the one pressed.
function MeetingState({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const start = useStartMeeting(m.id);
  const end = useEndMeeting(m.id);
  const [confirm, setConfirm] = useState(false);
  const refocus = useRefocus();
  const busy = start.isPending || end.isPending;
  const demarrer = () => {
    if (busy) return;
    start.mutate(undefined, {
      onSuccess: () => {
        feedback.announce("La réunion a démarré.");
        refocus("meeting-end");
      },
      onError: feedback.fail,
    });
  };
  const terminer = () => {
    if (busy) return;
    end.mutate(undefined, {
      onSuccess: () => {
        setConfirm(false);
        feedback.announce("La réunion est terminée : place au compte rendu et au tri des tâches.");
        refocus("meeting-title");
      },
      onError: feedback.fail,
    });
  };
  if (m.status === "upcoming")
    return (
      <div>
        <button type="button" data-focus="meeting-start" aria-disabled={busy || undefined} onClick={demarrer} className={`${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {start.isPending ? "Démarrage…" : "Démarrer la réunion"}
        </button>
      </div>
    );
  if (m.status !== "running") return null;
  if (!confirm)
    return (
      <div>
        <button
          type="button"
          data-focus="meeting-end"
          onClick={() => {
            setConfirm(true);
            refocus("meeting-end-yes");
          }}
          className={`${bouton} border-2 border-prune bg-white text-prune`}
        >
          Terminer la réunion
        </button>
      </div>
    );
  return (
    <div
      role="group"
      aria-labelledby="meeting-end-q"
      className="flex flex-col gap-2 rounded-xl bg-fond-vide px-4 py-3"
      data-testid="meeting-end-confirm"
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          setConfirm(false);
          refocus("meeting-end");
        }
      }}
    >
      <p id="meeting-end-q" className="m-0 font-bold text-encre">
        Terminer la réunion ?
      </p>
      <p className="m-0 text-sm text-encre-douce">La page repasse en mode normal : place au compte rendu et au tri des tâches. Les notes et les tâches restent telles quelles.</p>
      <div className="flex flex-wrap gap-2">
        <button type="button" data-focus="meeting-end-yes" aria-disabled={busy || undefined} onClick={terminer} className={`${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {end.isPending ? "Fin en cours…" : "Oui, terminer"}
        </button>
        <button
          type="button"
          onClick={() => {
            setConfirm(false);
            refocus("meeting-end");
          }}
          className={`${bouton} border border-encre/14 bg-white text-encre-douce`}
        >
          Annuler
        </button>
      </div>
    </div>
  );
}

function Fact({ label, children }: { label: string; children: ReactNode }) {
  return (
    <>
      <dt className="font-bold text-encre">{label}</dt>
      <dd className="m-0 min-w-0 break-words text-encre">{children}</dd>
    </>
  );
}

function Section({ id, title, count, children }: { id: string; title: string; count?: string; children: ReactNode }) {
  return (
    <section aria-labelledby={id} className="flex flex-col gap-3">
      <div className="flex flex-wrap items-baseline gap-x-3">
        <h2 id={id} className="m-0 text-xl font-extrabold text-encre">
          {title}
        </h2>
        {count && <span className="text-sm text-texte-discret">{count}</span>}
      </div>
      {children}
    </section>
  );
}
