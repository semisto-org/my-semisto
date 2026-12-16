import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useMatch, useParams } from "react-router";
import { useCreateMeetingLink, useMeetPresence, useMeeting, useMeetingLive, useUpdateMeetingLocation, type MeetingPage } from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { lieuAVisiter, lienItineraireTexte } from "../../lib/itineraire";
import { lienItineraire } from "../agenda/lienItineraire";
import { Avatar } from "../../ui/Avatar";
import { bouton, focus } from "../academy/CadreAcademy";
import { dateEtHeure } from "../projet/FilDuRecording";
import { Breadcrumb, CopierLeLien, LoadState, UsefulLinks, useFeedback, useRefocus, type Feedback } from "./Common";
import { EventExtras, EventLogistics, LigneGoogle, PageDeLEvenement, legacyEventPageAllowed } from "./EventExtras";
import { MeetingAgenda } from "./MeetingAgenda";
import { RunningSince } from "./MeetingClock";
import { MeetingHeld } from "./MeetingHeld";
import { MeetingLastTime } from "./MeetingLastTime";
import { EventMinutes, MeetingMinutes } from "./MeetingMinutes";
import { MeetingNotes } from "./MeetingNotes";
import { MeetingOrganisation } from "./MeetingOrganisation";
import { MeetingPointNotesColumn } from "./MeetingPointNotesColumn";
import { MeetingProposals } from "./MeetingProposals";
import { MeetingTasks } from "./MeetingTasks";
import { MeetingHeures } from "./MeetingHeures";
import { MeetingTimesheet } from "./MeetingTimesheet";
import { MeetingComments } from "./MeetingThread";
import { MeetingTranscript } from "./MeetingTranscript";

function showPageFact(m: MeetingPage): boolean {
  return Boolean(m.event.page) && legacyEventPageAllowed(m);
}

// The page of a meeting, after the v1 `schedule_entries#show` screen: the header
// with its facts and the useful links of its type, the neighbouring editions,
// « La dernière fois », the agenda with each point's description and note and
// the proposals of points, the meeting notes, the tasks, the transcript (read
// only) and the minutes (once the meeting has ended). Its organizers start and
// end the meeting and hold the agenda here; whoever writes in the project keeps
// their notes and triages the tasks, and, once it has ended, writes the minutes
// or asks Nova for them. The clock of the running meeting and of its current
// point, the group's hours, and a single ··· menu (organisation + rangement:
// mode, delete, move, archive). Start lives on the agenda. Also depositing
// the transcript and naming its voices (`/meetings/:id/voices`).
// Who added it, its recurrence and when it ended sit at the very bottom.
// Nothing is left on v1.

const STATUS: Record<string, { label: string; className: string }> = {
  upcoming: { label: "À venir", className: "bg-encre/7 text-encre-douce" },
  running: { label: "En cours", className: "bg-tuile-pousse text-ton-succes" },
  ended: { label: "Terminée", className: "bg-tuile-ble text-ton-attention" },
};

const lien = `underline ${focus}`;

// Wide point-notes for the scribe, kept for this tab and this meeting only.
export const POINT_NOTES_WIDE_KEY = "semisto.notes-du-point-larges";

function readPointNotesWide(id: number): boolean {
  try {
    return window.sessionStorage.getItem(`${POINT_NOTES_WIDE_KEY}:${id}`) === "1";
  } catch {
    return false;
  }
}

function writePointNotesWide(id: number, wide: boolean) {
  try {
    const key = `${POINT_NOTES_WIDE_KEY}:${id}`;
    if (wide) window.sessionStorage.setItem(key, "1");
    else window.sessionStorage.removeItem(key);
  } catch {
    // Private mode: the choice lasts for this view only.
  }
}

// The same page serves an event (`/events/:id`, where Agenda, Accueil and Tout
// lead) and a meeting (`/meetings/:id`): outside meeting mode, the wording is
// the event's, and the breadcrumb skips « Types de réunions ».
export function Meeting() {
  const { id } = useParams();
  const parEvenement = useMatch("/events/:id") !== null;
  const meeting = useMeeting(id);
  const m = meeting.data;
  useMeetingLive(m?.id);
  const reunion = m ? m.meeting_mode : !parEvenement;
  const steps = [
    { label: "Agenda", to: "/agenda" },
    ...(reunion ? [{ label: "Types de réunions", to: "/meetings" }] : []),
    ...(m?.type && reunion ? [{ label: m.type.name, to: m.type.url.replace(/^\/app/, "") }] : []),
  ];
  const enCours = Boolean(m?.meeting_mode && m.status === "running" && !m.cancelled);
  return (
    <div className={`flex flex-col pb-16 ${enCours ? "max-w-6xl" : "max-w-3xl"}`}>
      <Breadcrumb steps={steps} current={m?.title ?? (reunion ? "Réunion" : "Événement")} />
      <LoadState query={meeting} what={reunion ? "Cette réunion" : "Cet événement"}>
        {m && <Page m={m} />}
      </LoadState>
    </div>
  );
}

function DateChip({ iso }: { iso: string }) {
  const d = new Date(iso);
  const mois = new Intl.DateTimeFormat("fr-BE", { month: "short", timeZone: "Europe/Brussels" }).format(d).replace(/\./g, "").toUpperCase();
  const jour = new Intl.DateTimeFormat("fr-BE", { day: "numeric", timeZone: "Europe/Brussels" }).format(d);
  return (
    <time dateTime={iso} className="flex h-14 w-14 flex-none flex-col items-center justify-center rounded-lg bg-encre text-white" data-testid="meeting-date-chip">
      <span className="text-[10px] font-bold uppercase tracking-wide opacity-90">{mois}</span>
      <span className="text-xl font-black leading-none">{jour}</span>
    </time>
  );
}

function QuiEstLa({ m }: { m: MeetingPage }) {
  const noms = [...new Set([...m.organizers, ...m.participants, ...m.attendees])];
  if (noms.length === 0) return null;
  return (
    <section aria-labelledby="meeting-who" className="flex flex-col gap-3" data-testid="meeting-who">
      <h2 id="meeting-who" className="m-0 text-xs font-bold uppercase tracking-[0.1em] text-texte-discret">
        Qui est là
      </h2>
      <ul className="m-0 flex list-none flex-wrap items-center gap-x-5 gap-y-3 p-0">
        {noms.map((name) => {
          const organise = m.organizers.includes(name);
          return (
            <li key={name} className="flex items-center gap-2">
              <Avatar name={name} size={36} />
              <span className="flex flex-col gap-0.5">
                <span className="text-sm font-medium text-encre">{name.split(/\s+/)[0] ?? name}</span>
                {organise && <span className="rounded-full bg-tuile-ble px-1.5 py-px text-[10px] font-medium text-ton-attention">organise</span>}
              </span>
            </li>
          );
        })}
      </ul>
    </section>
  );
}

function Page({ m }: { m: MeetingPage }) {
  const status = m.status ? STATUS[m.status] : null;
  const { feedback, regions } = useFeedback();
  const heuresSurPersonnes = Boolean(m.timesheets?.linked_in_participants && m.timesheets.people.length > 0);
  const enCours = m.meeting_mode && m.status === "running" && !m.cancelled;
  const [notePin, setNotePin] = useState<number | null>(null);
  const [notesFor, setNotesFor] = useState(m.id);
  const [notesWide, setNotesWide] = useState(() => readPointNotesWide(m.id));
  if (notesFor !== m.id) {
    setNotesFor(m.id);
    setNotesWide(readPointNotesWide(m.id));
  }
  const toggleNotesWide = () => {
    setNotesWide((wide) => {
      const next = !wide;
      writePointNotesWide(m.id, next);
      return next;
    });
  };

  const faits = (
    <dl className="m-0 flex flex-col gap-3.5 text-[15px]" data-testid="meeting-facts">
      {m.when_label && (
        <Fact label="Quand">
          <span>{m.when_label}</span>
        </Fact>
      )}
      {m.event.google_sync && (
        <Fact label="Google Agenda">
          <LigneGoogle m={m} />
        </Fact>
      )}
      {(m.location || m.video_url || m.meeting_link_offer?.available || m.can_write) && (
        <Fact label="Lieu">
          <Lieu m={m} feedback={feedback} />
        </Fact>
      )}
      {m.meeting_mode && m.type && (
        <Fact label="Type">
          <Link to={m.type.url.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center font-bold text-prune ${lien}`}>
            {m.type.name}
          </Link>
        </Fact>
      )}
      {m.organizers.length > 0 && (
        <Fact label="Organisé par">
          <Personnes names={m.organizers} />
        </Fact>
      )}
      {!heuresSurPersonnes && (
        <Fact label="Participants">
          {m.participants.length > 0 ? <Personnes names={m.participants} /> : "Personne n'est invité pour l'instant."}
        </Fact>
      )}
      {!heuresSurPersonnes && m.attendees.length > 0 && (
        <Fact label="Présent·es">
          <Personnes names={m.attendees} />
        </Fact>
      )}
      {m.notes_html && (
        <Fact label="Notes">
          <RichText html={m.notes_html} />
        </Fact>
      )}
      {showPageFact(m) && (
        <Fact label="Page">
          <PageDeLEvenement m={m} feedback={feedback} sansEtiquette />
        </Fact>
      )}
    </dl>
  );

  const metaBas = (
    <>
      {!m.video_url && m.meeting_link_offer && !m.meeting_link_offer.available && (
        <p className="m-0 text-sm text-texte-discret" data-testid="meeting-link-unavailable">
          Visio Google pas encore branchée : colle ton lien dans le lieu
          {m.can_write ? " (Modifier, juste au-dessus)." : "."}
        </p>
      )}
      <EventLogistics m={m} />
      <EventExtras m={m} feedback={feedback} />
      <MeetingHeld m={m} feedback={feedback} />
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
    </>
  );

  const byline = (m.creator || m.recurrence_label || m.ended_times) && (
    <p className="m-0 mt-10 flex flex-wrap items-center gap-x-3 gap-y-1.5 text-sm text-texte-discret" data-testid="meeting-byline">
      {m.creator && (
        <span className="inline-flex min-w-0 flex-wrap items-center gap-2">
          <Avatar name={m.creator} size={28} />
          <span className="[overflow-wrap:anywhere]">
            Ajouté par <span className="font-bold text-encre">{m.creator}</span>
            {m.created_at && (
              <>
                {" "}
                · <time dateTime={m.created_at}>{dateEtHeure(m.created_at)}</time>
              </>
            )}
          </span>
        </span>
      )}
      {m.recurrence_label && (
        <span className="rounded-full bg-tuile-lavande px-2.5 py-0.5 text-xs text-encre-douce">
          <span className="sr-only">Récurrence :</span> {m.recurrence_label}
        </span>
      )}
      {m.ended_times && <span>{m.ended_times}</span>}
    </p>
  );

  return (
    <div className="mt-5 flex flex-col">
      {regions}
      {m.event.archived && (
        <p className="m-0 rounded-vide bg-tuile-lavande px-4 py-3 font-bold text-encre" data-testid="meeting-archived">
          {m.meeting_mode ? "Cette réunion est archivée." : "Cet événement est archivé."}
        </p>
      )}
      {m.cancelled && (
        <div className="mt-4 rounded-vide bg-tuile-rose px-5 py-4 text-ton-erreur" data-testid="meeting-cancelled">
          <p className="m-0 font-black text-encre">{m.meeting_mode ? "Cette réunion est annulée." : "Cet événement est annulé."}</p>
          {(m.cancelled.reason || m.cancelled.by) && (
            <p className="m-0 mt-1 text-sm">{[m.cancelled.reason, m.cancelled.by && `${m.meeting_mode ? "Annulée" : "Annulé"} par ${m.cancelled.by}.`].filter(Boolean).join(" ")}</p>
          )}
        </div>
      )}

      <header className="mt-4 flex flex-col gap-5">
        <div className="flex items-start justify-between gap-x-3 gap-y-2">
          <div className="flex min-w-0 flex-1 items-start gap-3">
            {enCours && m.starts_at && <DateChip iso={m.starts_at} />}
            <div className="flex min-w-0 flex-1 flex-col gap-1.5">
              <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
                <h1 id="meeting-title" data-focus="meeting-title" tabIndex={-1} className={`m-0 min-w-0 break-words outline-none text-[clamp(1.5rem,3.5vw,2.25rem)] font-black leading-tight tracking-[-0.02em] text-encre ${m.cancelled ? "line-through decoration-2" : ""}`}>
                  {m.title}
                </h1>
                {status && !enCours && <span className={`rounded-full px-2.5 py-0.5 text-xs font-bold ${status.className}`}>{status.label}</span>}
              </div>
              {m.status === "running" && m.started_at && (
                <div className="flex flex-wrap items-center gap-2">
                  <span className="inline-flex h-2 w-2 rounded-full bg-ton-succes" aria-hidden="true" />
                  <RunningSince since={m.started_at} planned={m.planned_minutes} />
                </div>
              )}
            </div>
          </div>
          <div className="flex shrink-0 flex-wrap items-start justify-end gap-1">
            <MeetingOrganisation m={m} feedback={feedback} />
          </div>
        </div>

        {!enCours && faits}
        {!enCours && metaBas}
      </header>

      {enCours ? (
        <>
          {/* Running meeting: agenda (3) beside a sticky notes column (2).
              Wide notes take the first row; agenda and tasks share the next. */}
          <div
            className="mt-4 flex flex-col gap-9 lg:grid lg:grid-cols-5 lg:items-start lg:gap-8"
            data-testid="meeting-columns"
            data-notes-wide={notesWide ? "true" : "false"}
          >
            <div className={`flex min-w-0 flex-col gap-8 lg:col-span-3 ${notesWide ? "order-2" : ""}`}>
              {m.meeting_mode && (
                <div className="flex flex-col gap-8 rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce" data-testid="meeting-agenda-card">
                  <MeetingAgenda m={m} feedback={feedback} notesInSidebar onOpenNoteSidebar={setNotePin} />
                  <MeetingProposals m={m} feedback={feedback} />
                </div>
              )}
              <QuiEstLa m={m} />
            </div>
            <aside
              className={notesWide ? "contents" : "min-w-0 lg:sticky lg:top-4 lg:col-span-2"}
              data-testid="meeting-notes-column"
              data-wide={notesWide ? "true" : "false"}
            >
              <div className={`rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce ${notesWide ? "order-1 min-w-0 lg:col-span-5" : ""}`} data-testid="meeting-point-notes-card">
                <MeetingPointNotesColumn m={m} feedback={feedback} pin={notePin} onPin={setNotePin} wide={notesWide} onToggleWide={toggleNotesWide} />
              </div>
              <div className={`rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce ${notesWide ? "order-3 min-w-0 lg:col-span-2" : "mt-6"}`} data-testid="meeting-tasks-card">
                <MeetingTasks m={m} feedback={feedback} />
              </div>
            </aside>
          </div>
          <div className="mt-10 flex flex-col" data-testid="meeting-below-fold">
            <Chapitre>
              {faits}
              {metaBas}
            </Chapitre>
            <Chapitre>
              <UsefulLinks id="meeting-type-links" links={m.type_links} />
            </Chapitre>
            <Chapitre>
              <MeetingLastTime m={m} feedback={feedback} />
            </Chapitre>
            <Chapitre>
              <div className="rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce" data-testid="meeting-notes-card">
                <MeetingNotes m={m} feedback={feedback} />
              </div>
            </Chapitre>
            <Chapitre>
              <MeetingTimesheet m={m} feedback={feedback} />
              <MeetingHeures m={m} />
            </Chapitre>
            <Chapitre>
              <MeetingTranscript m={m} feedback={feedback} />
            </Chapitre>
            <Chapitre>
              <EventMinutes m={m} feedback={feedback} />
            </Chapitre>
            <Chapitre>
              <MeetingComments m={m} feedback={feedback} />
            </Chapitre>
            {byline}
          </div>
        </>
      ) : (
        <>
          <Chapitre>
            <UsefulLinks id="meeting-type-links" links={m.type_links} />
          </Chapitre>
          <Chapitre>
            <MeetingLastTime m={m} feedback={feedback} />
          </Chapitre>
          <Chapitre>
            {m.meeting_mode && (
              <div className="flex flex-col gap-8 rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce" data-testid="meeting-agenda-card">
                <MeetingAgenda m={m} feedback={feedback} />
                <MeetingProposals m={m} feedback={feedback} />
              </div>
            )}
          </Chapitre>
          <Chapitre>
            <div className="rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce" data-testid="meeting-tasks-card">
              <MeetingTasks m={m} feedback={feedback} />
            </div>
          </Chapitre>
          <Chapitre>
            <div className="rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce" data-testid="meeting-notes-card">
              <MeetingNotes m={m} feedback={feedback} />
            </div>
          </Chapitre>
          <Chapitre>
            <MeetingTimesheet m={m} feedback={feedback} />
            <MeetingHeures m={m} />
          </Chapitre>
          <Chapitre>
            <MeetingTranscript m={m} feedback={feedback} />
          </Chapitre>
          <Chapitre>
            <EventMinutes m={m} feedback={feedback} />
            {m.meeting_mode && m.status === "ended" && <MeetingMinutes m={m} feedback={feedback} />}
          </Chapitre>
          <Chapitre>
            <MeetingComments m={m} feedback={feedback} />
          </Chapitre>
          {byline}
        </>
      )}
    </div>
  );
}

// The place, the « Rejoindre » button, and, while the event has no video link,
// « Obtenir un lien Google Meet » (v1 `_details`, ISC-821): open to anyone who
// sees the event, never automatic. Once Google has made the room, its address
// joins the place and the focus goes to « Rejoindre ». Google not connected
// yet: the reason is said in words, and pasting a link in the place still works.
// Whoever writes in the project edits the place here (also on the event
// composer): empty shows « à définir ». The video URL stays in the stored
// location when we save, so « Rejoindre » and Google Agenda stay intact.
function Lieu({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const creer = useCreateMeetingLink(m.id);
  const enregistrer = useUpdateMeetingLocation(m.id);
  const refocus = useRefocus();
  const [editing, setEditing] = useState(false);
  const [draft, setDraft] = useState(m.location ?? "");
  const input = useRef<HTMLInputElement>(null);
  const champId = useId();
  const peutEditer = m.can_write;

  useEffect(() => {
    if (editing) input.current?.focus();
  }, [editing]);
  useEffect(() => {
    if (!editing) setDraft(m.location ?? "");
  }, [m.location, editing]);

  const ouvrir = () => {
    setDraft(m.location ?? "");
    setEditing(true);
  };
  const fermer = () => {
    setEditing(false);
    setDraft(m.location ?? "");
    refocus("meeting-location-edit");
  };
  const sauver = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending) return;
    feedback.clear();
    const place = draft.trim();
    // The API strips the video URL from `location` for display; put it back so
    // a place-only edit does not wipe « Rejoindre ».
    const location = m.video_url ? [place || null, m.video_url].filter(Boolean).join(" · ") : place;
    enregistrer.mutate(location, {
      onSuccess: () => {
        feedback.announce(place ? "Lieu enregistré." : "Lieu retiré.");
        setEditing(false);
        refocus("meeting-location-edit");
      },
      onError: feedback.fail,
    });
  };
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
  const modifierLieu = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;
  // Le lieu de formation du projet (coordonnées saisies) l'emporte ; sinon le texte du lieu, s'il ressemble à un lieu.
  const texte = lieuAVisiter(m.location);
  const itineraire = m.training_location
    ? { href: lienItineraire(m.training_location), vers: m.training_location.name }
    : texte
      ? { href: lienItineraireTexte(texte), vers: texte }
      : null;
  return (
    <span className="flex min-w-0 flex-col items-start gap-2">
      {editing ? (
        <form onSubmit={sauver} className="flex w-full min-w-0 flex-col gap-2" data-testid="meeting-location-form" noValidate>
          <label htmlFor={champId} className="text-sm font-bold text-encre">
            Lieu
          </label>
          <input
            ref={input}
            id={champId}
            value={draft}
            onChange={(e) => setDraft(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Escape") {
                e.preventDefault();
                fermer();
              }
            }}
            placeholder="Adresse, salle, lien de visio…"
            className={`min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focus}`}
            data-testid="meeting-location-input"
          />
          <div className="flex flex-wrap gap-2">
            <button type="submit" aria-disabled={enregistrer.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
              {enregistrer.isPending ? "Enregistrement…" : "Enregistrer"}
            </button>
            <button type="button" onClick={fermer} className={`${bouton} border border-encre/14 bg-white text-encre-douce`}>
              Annuler
            </button>
          </div>
        </form>
      ) : (
        (m.location || peutEditer) && (
          <span className="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-1">
            <span className={m.location ? "[overflow-wrap:anywhere]" : "text-texte-discret"} data-testid="meeting-location-value">
              {m.location ?? "à définir"}
            </span>
            {itineraire && (
              <a href={itineraire.href} target="_blank" rel="noreferrer noopener" className={modifierLieu} data-testid="meeting-location-directions">
                Itinéraire{" "}<span className="sr-only">vers {itineraire.vers} sur Google Maps (nouvel onglet)</span>
              </a>
            )}
            {peutEditer && (
              <button type="button" data-focus="meeting-location-edit" aria-label="Modifier le lieu" onClick={ouvrir} className={modifierLieu} data-testid="meeting-location-edit">
                Modifier
              </button>
            )}
          </span>
        )
      )}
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

function Fact({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="grid grid-cols-1 gap-0.5 sm:grid-cols-[10rem_1fr] sm:items-baseline sm:gap-x-6">
      <dt className="font-semibold text-encre-douce">{label}</dt>
      <dd className="m-0 min-w-0 break-words text-encre [overflow-wrap:anywhere]">{children}</dd>
    </div>
  );
}

function Personnes({ names }: { names: string[] }) {
  return (
    <ul className="m-0 flex list-none flex-wrap gap-x-4 gap-y-2 p-0">
      {names.map((name, i) => (
        <li key={`${name}-${i}`} className="flex items-center gap-2">
          <Avatar name={name} size={28} />
          <span>{name}</span>
        </li>
      ))}
    </ul>
  );
}

// A chapter of the page: a hairline and air. Hidden when children render null
// (`:empty` fails on whitespace text nodes; `:has(*)` only cares about elements).
function Chapitre({ children }: { children: ReactNode }) {
  return <div className="mt-8 flex flex-col gap-8 border-t border-encre/10 pt-7 [&:not(:has(*))]:hidden">{children}</div>;
}
