import {
  useEffect,
  useId,
  useRef,
  useState,
  type FormEvent,
  type ReactNode,
} from "react";
import { Link, useMatch, useParams } from "react-router";
import {
  useCreateMeetingLink,
  useMeetPresence,
  useMeeting,
  useMeetingLive,
  useMeetingPresenceBeat,
  useUpdateMeetingLocation,
  type MeetingPage,
} from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { venueToVisit, textDirectionsLink } from "../../lib/directions";
import { directionsLink } from "../agenda/directionsLink";
import { Avatar } from "../../ui/Avatar";
import { button as buttonClass, focus } from "../academy/AcademyLayout";
import { dateAndHour } from "../project/RecordingThread";
import {
  Breadcrumb,
  CopyLink,
  LoadState,
  UsefulLinks,
  useFeedback,
  useRefocus,
  type Feedback,
} from "./Common";
import {
  EventExtras,
  EventLogistics,
  GoogleRow,
  EventPage,
  legacyEventPageAllowed,
} from "./EventExtras";
import { MeetingAgenda } from "./MeetingAgenda";
import { RunningSince } from "./MeetingClock";
import { MeetingHeld } from "./MeetingHeld";
import { MeetingLastTime } from "./MeetingLastTime";
import { MeetingTriage } from "./MeetingTriage";
import { HeaderSummary } from "./RecapSummary";
import { EventMinutes, MeetingMinutes } from "./MeetingMinutes";
import { MeetingNotes } from "./MeetingNotes";
import { MeetingOrganisation } from "./MeetingOrganisation";
import { MeetingContacts } from "./MeetingContacts";
import { MeetingEnded } from "./MeetingEnded";
import { MeetingPointNotesColumn } from "./MeetingPointNotesColumn";
import { MeetingProposals } from "./MeetingProposals";
import { MeetingTasks } from "./MeetingTasks";
import { MeetingHours } from "./MeetingHours";
import { MeetingTimesheet } from "./MeetingTimesheet";
import { MeetingComments } from "./MeetingThread";
import { MeetingTranscript } from "./MeetingTranscript";
import {
  MeetingView,
  retainMeetingView,
  wantedMeetingView,
} from "./view/MeetingView";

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

const link = `underline ${focus}`;

// Wide point-notes for the scribe, kept for this tab and this meeting only.
export const POINT_NOTES_WIDE_KEY = "semisto.notes-du-point-larges";

function readPointNotesWide(id: number): boolean {
  try {
    return (
      window.sessionStorage.getItem(`${POINT_NOTES_WIDE_KEY}:${id}`) === "1"
    );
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
// lead) and a meeting (`/meetings/:id`). The page follows the moment: a simple
// event shows its description, its infos and its thread; a meeting to come its
// agenda; an ended meeting its minutes first and the rest folded; a cancelled
// one only what still matters. One header for all of them (date chip, title,
// status, one line of facts, the neighbouring editions and the actions), and,
// from 1280 px, the infos in a column on the right.
export function Meeting() {
  const { id } = useParams();
  const byEvent = useMatch("/events/:id") !== null;
  const meeting = useMeeting(id);
  const m = meeting.data;
  useMeetingLive(m?.id);
  // Battre tant qu'une réunion peut encore tourner : à venir ou en cours.
  useMeetingPresenceBeat(
    m?.id,
    Boolean(m?.meeting_mode && !m.cancelled && m.status !== "ended"),
  );
  const currentMeeting = m ? m.meeting_mode : !byEvent;
  const typeStep =
    m?.type && currentMeeting
      ? [{ label: m.type.name, to: m.type.url.replace(/^\/app/, "") }]
      : [];
  const steps = [{ label: "Agenda", to: "/agenda" }, ...typeStep];
  const current = m
    ? typeStep.length > 0 && m.starts_at
      ? dayAndMonth(m.starts_at)
      : m.title
    : currentMeeting
      ? "Réunion"
      : "Événement";
  const inProgress = Boolean(
    m?.meeting_mode && m.status === "running" && !m.cancelled,
  );
  return (
    <div
      className={`flex flex-col pb-16 ${inProgress ? "max-w-6xl" : "max-w-page"}`}
    >
      <Breadcrumb steps={steps} current={current} />
      <LoadState
        query={meeting}
        what={currentMeeting ? "Cette réunion" : "Cet événement"}
      >
        {m && <Page m={m} />}
      </LoadState>
    </div>
  );
}

const BRUXELLES = "Europe/Brussels";

function dayAndMonth(iso: string): string {
  return new Intl.DateTimeFormat("fr-BE", {
    day: "numeric",
    month: "long",
    timeZone: BRUXELLES,
  }).format(new Date(iso));
}

function civilDay(d: Date): number {
  const [y = 0, mo = 1, j = 1] = new Intl.DateTimeFormat("en-CA", {
    timeZone: BRUXELLES,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  })
    .format(d)
    .split("-")
    .map(Number);
  return Date.UTC(y, mo - 1, j) / 86_400_000;
}

// « Aujourd'hui », « Demain », « Dans 5 jours » (jusqu'à trois semaines) ; rien au-delà.
export function soon(iso: string, now = new Date()): string | null {
  const gap = civilDay(new Date(iso)) - civilDay(now);
  if (gap < 0 || gap > 21) return null;
  if (gap === 0) return "Aujourd'hui";
  if (gap === 1) return "Demain";
  return `Dans ${gap} jours`;
}

// The date of the event, like a page torn from a calendar: the month on a band,
// the day below. Every state shows it; the running meeting too.
function DateChip({ iso, canceled: cancelled }: { iso: string; canceled: boolean }) {
  const d = new Date(iso);
  const month = new Intl.DateTimeFormat("fr-BE", {
    month: "short",
    timeZone: BRUXELLES,
  })
    .format(d)
    .replace(/\./g, "")
    .toUpperCase();
  const day = new Intl.DateTimeFormat("fr-BE", {
    day: "numeric",
    timeZone: BRUXELLES,
  }).format(d);
  return (
    <time
      dateTime={iso}
      className="flex h-[52px] w-12 flex-none flex-col overflow-hidden rounded-xl bg-white text-center shadow-carte-douce md:h-[68px] md:w-16 md:rounded-[14px]"
      data-testid="meeting-date-chip"
    >
      <span
        className={`py-0.5 text-[10px] font-black tracking-[0.08em] text-white md:text-[11px] ${cancelled ? "bg-texte-discret" : "bg-prune"}`}
      >
        {month}
      </span>
      <span className="flex flex-1 items-center justify-center text-xl font-black leading-none text-encre md:text-[28px]">
        {day}
      </span>
    </time>
  );
}

function WhoIs({ m }: { m: MeetingPage }) {
  const names = [
    ...new Set([...m.organizers, ...m.participants, ...m.attendees]),
  ];
  if (names.length === 0) return null;
  return (
    <section
      aria-labelledby="meeting-who"
      className="flex flex-col gap-3"
      data-testid="meeting-who"
    >
      <h2
        id="meeting-who"
        className="m-0 text-xs font-bold uppercase tracking-[0.1em] text-texte-discret"
      >
        Qui est là
      </h2>
      <ul className="m-0 flex list-none flex-wrap items-center gap-x-5 gap-y-3 p-0">
        {names.map((name) => {
          const organized = m.organizers.includes(name);
          return (
            <li key={name} className="flex items-center gap-2">
              <Avatar name={name} size={36} />
              <span className="flex flex-col gap-0.5">
                <span className="text-sm font-medium text-encre">
                  {name.split(/\s+/)[0] ?? name}
                </span>
                {organized && (
                  <span className="rounded-full bg-tuile-ble px-1.5 py-px text-[10px] font-medium text-ton-attention">
                    organise
                  </span>
                )}
              </span>
            </li>
          );
        })}
      </ul>
    </section>
  );
}

type Moment = "running" | "cancelled" | "ended" | "upcoming" | "event";

function momentOf(m: MeetingPage): Moment {
  if (m.cancelled) return "cancelled";
  if (!m.meeting_mode) return "event";
  if (m.status === "running") return "running";
  if (m.status === "ended") return "ended";
  return "upcoming";
}

function Page({ m }: { m: MeetingPage }) {
  const { feedback, regions } = useFeedback();
  const moment = momentOf(m);
  const inProgress = moment === "running";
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

  // An ended meeting says its times in the « Réunion terminée » callout, at the top.
  const endInRow = m.ended_times && moment !== "ended";
  const byline = (m.creator || m.recurrence_label || endInRow) && (
    <p
      className="m-0 flex flex-wrap items-center gap-x-3 gap-y-1.5 px-1 text-sm text-texte-discret"
      data-testid="meeting-byline"
    >
      {m.creator && (
        <span className="inline-flex min-w-0 flex-wrap items-center gap-2">
          <Avatar name={m.creator} size={24} />
          <span className="[overflow-wrap:anywhere]">
            Ajouté par <span className="font-bold text-encre">{m.creator}</span>
            {m.created_at && (
              <>
                {" "}
                ·{" "}
                <time dateTime={m.created_at}>{dateAndHour(m.created_at)}</time>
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
      {endInRow && <span>{m.ended_times}</span>}
    </p>
  );

  // Pendant la réunion, la vue réunion plein écran (Michael, 2026-12-17) ; on
  // peut la quitter pour la page complète, et y revenir.
  const [view, setView] = useState(() => wantedMeetingView(m.id));
  if (inProgress && view) {
    return (
      <>
        {regions}
        <MeetingView
          m={m}
          feedback={feedback}
          onLeave={() => {
            retainMeetingView(m.id, false);
            setView(false);
          }}
        />
      </>
    );
  }

  const infos = <Infos m={m} feedback={feedback} />;
  const continuation = <Continuation m={m} />;

  return (
    <div className="mt-5 flex flex-col">
      {regions}
      {m.event.archived && (
        <p
          className="m-0 mb-4 rounded-vide bg-tuile-lavande px-4 py-3 font-bold text-encre"
          data-testid="meeting-archived"
        >
          {m.meeting_mode
            ? "Cette réunion est archivée."
            : "Cet événement est archivé."}
        </p>
      )}

      <Header m={m} moment={moment} feedback={feedback} />

      {m.cancelled && (
        <div
          className="mt-6 flex flex-wrap items-baseline gap-x-2 gap-y-1 rounded-vide bg-tuile-rose px-5 py-4 text-ton-erreur"
          data-testid="meeting-cancelled"
        >
          <p className="m-0 font-black text-encre">
            {m.meeting_mode
              ? "Cette réunion est annulée."
              : "Cet événement est annulé."}
          </p>
          {(m.cancelled.reason || m.cancelled.by) && (
            <p className="m-0 text-sm">
              {[
                m.cancelled.reason,
                m.cancelled.by &&
                  `${m.meeting_mode ? "Annulée" : "Annulé"} par ${m.cancelled.by}.`,
              ]
                .filter(Boolean)
                .join(" ")}
            </p>
          )}
        </div>
      )}

      {inProgress ? (
        <>
          <button
            type="button"
            onClick={() => {
              retainMeetingView(m.id, true);
              setView(true);
            }}
            className={`mt-5 inline-flex min-h-11 items-center gap-2.5 self-start rounded-full bg-encre px-5 text-[15px] font-bold text-white hover:bg-encre-douce ${focus}`}
            data-testid="meeting-focus-back"
          >
            <span
              className="h-2.5 w-2.5 rounded-full bg-[#5fae64]"
              aria-hidden="true"
            />
            Revenir à la vue réunion
          </button>
          {/* Running meeting: agenda (3) beside a sticky notes column (2).
              Wide notes take the first row; agenda and tasks share the next. */}
          <div
            className="mt-6 flex flex-col gap-9 lg:grid lg:grid-cols-5 lg:items-start lg:gap-8"
            data-testid="meeting-columns"
            data-notes-wide={notesWide ? "true" : "false"}
          >
            <div
              className={`flex min-w-0 flex-col gap-8 lg:col-span-3 ${notesWide ? "order-2" : ""}`}
            >
              <div
                className="flex flex-col gap-8 rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce"
                data-testid="meeting-agenda-card"
              >
                <MeetingAgenda
                  m={m}
                  feedback={feedback}
                  notesInSidebar
                  onOpenNoteSidebar={setNotePin}
                />
                <MeetingProposals m={m} feedback={feedback} />
              </div>
              <WhoIs m={m} />
            </div>
            <aside
              className={
                notesWide
                  ? "contents"
                  : "min-w-0 lg:sticky lg:top-4 lg:col-span-2"
              }
              data-testid="meeting-notes-column"
              data-wide={notesWide ? "true" : "false"}
            >
              <div
                className={`rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce ${notesWide ? "order-1 min-w-0 lg:col-span-5" : ""}`}
                data-testid="meeting-point-notes-card"
              >
                <MeetingPointNotesColumn
                  m={m}
                  feedback={feedback}
                  pin={notePin}
                  onPin={setNotePin}
                  wide={notesWide}
                  onToggleWide={toggleNotesWide}
                />
              </div>
              <div
                className={`rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce ${notesWide ? "order-3 min-w-0 lg:col-span-2" : "mt-6"}`}
                data-testid="meeting-tasks-card"
              >
                <MeetingTasks m={m} feedback={feedback} />
              </div>
            </aside>
          </div>
          <div
            className="mt-12 grid grid-cols-1 gap-8 xl:grid-cols-[minmax(0,1fr)_21rem] xl:items-start"
            data-testid="meeting-below-fold"
          >
            <div className="flex min-w-0 flex-col gap-6">
              <MeetingTriage m={m} feedback={feedback} />
              <MeetingLastTime m={m} />
              <Card testId="meeting-notes-card">
                <MeetingNotes m={m} feedback={feedback} />
              </Card>
              <Block>
                <MeetingTimesheet m={m} feedback={feedback} />
                <MeetingHours m={m} />
              </Block>
              <MeetingTranscript m={m} feedback={feedback} />
              <EventMinutes m={m} feedback={feedback} />
              <MeetingComments m={m} feedback={feedback} />
            </div>
            <aside aria-label="Infos" className="flex min-w-0 flex-col gap-4">
              {infos}
              {continuation}
              {byline}
            </aside>
          </div>
        </>
      ) : (
        <div
          className="mt-7 grid grid-cols-1 gap-7 xl:grid-cols-[minmax(0,1fr)_21rem] xl:items-start xl:gap-8"
          data-testid="meeting-layout"
        >
          <div
            className={`flex min-w-0 flex-col gap-6 ${moment === "ended" || moment === "upcoming" ? "" : "order-2 xl:order-none"}`}
            data-testid="meeting-main"
          >
            <HeaderSummary m={m} feedback={feedback} />
            <Main m={m} moment={moment} feedback={feedback} />
          </div>
          <aside
            aria-label="Infos"
            className={`flex min-w-0 flex-col gap-4 ${moment === "ended" || moment === "upcoming" ? "" : "order-1 xl:order-none"}`}
          >
            {infos}
            {continuation}
            {byline}
          </aside>
        </div>
      )}
    </div>
  );
}

// One header for every moment: the date chip, the title and its status, a
// single line of facts, then (on the right) the neighbouring editions and the
// actions (start, end, ···).
function Header({
  m,
  moment,
  feedback,
}: {
  m: MeetingPage;
  moment: Moment;
  feedback: Feedback;
}) {
  const status = m.status && moment !== "cancelled" ? STATUS[m.status] : null;
  const next =
    m.starts_at && (moment === "upcoming" || moment === "event")
      ? soon(m.starts_at)
      : null;
  const venue = m.location ?? (m.video_url ? "En visio" : null);
  const n = m.participants.length;
  const people =
    moment === "ended" && m.attendees.length > 0
      ? `${m.attendees.length} présent·es${n > 0 ? ` sur ${n}` : ""}`
      : n > 0 && moment !== "cancelled"
        ? `${n} ${n > 1 ? "invité·es" : "invité·e"}`
        : null;
  const done = [m.when_label, venue, people].filter((x): x is string =>
    Boolean(x),
  );
  return (
    <header
      className="flex flex-wrap items-start gap-x-3 gap-y-3 sm:grid sm:grid-cols-[minmax(0,1fr)_auto] lg:grid-cols-[minmax(0,1fr)_auto_auto] lg:gap-x-2"
      data-testid="meeting-header"
    >
      <div className="col-start-1 row-start-1 flex min-w-64 flex-1 items-start gap-3.5 sm:min-w-0 md:gap-[18px] lg:mr-4">
        {m.starts_at && (
          <DateChip iso={m.starts_at} canceled={moment === "cancelled"} />
        )}
        <div className="flex min-w-0 flex-1 flex-col gap-2">
          <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
            <h1
              id="meeting-title"
              data-focus="meeting-title"
              tabIndex={-1}
              className="m-0 min-w-0 break-words outline-none text-[clamp(1.5rem,3.5vw,2.25rem)] font-black leading-tight tracking-[-0.02em] text-encre"
            >
              {m.title}
            </h1>
            {moment === "cancelled" && (
              <span className="rounded-full bg-tuile-rose px-2.5 py-0.5 text-xs font-bold text-ton-erreur">
                {m.meeting_mode ? "Annulée" : "Annulé"}
              </span>
            )}
            {status &&
              moment !== "running" &&
              !(moment === "upcoming" && next) && (
                <span
                  className={`rounded-full px-2.5 py-0.5 text-xs font-bold ${status.className}`}
                >
                  {status.label}
                </span>
              )}
            {next && (
              <span
                className="rounded-full bg-tuile-lavande px-2.5 py-0.5 text-xs font-bold text-prune"
                data-testid="meeting-soon"
              >
                {next}
              </span>
            )}
          </div>
          {done.length > 0 && (
            <p
              className="m-0 flex flex-col gap-y-0.5 text-[15px] text-encre-douce sm:flex-row sm:flex-wrap sm:items-center sm:gap-x-2.5 md:text-base"
              data-testid="meeting-header-facts"
            >
              {done.map((f, i) => (
                <span
                  key={i}
                  className="inline-flex min-w-0 items-center gap-2.5 [overflow-wrap:anywhere]"
                >
                  {i > 0 && (
                    <span
                      aria-hidden="true"
                      className="hidden text-texte-discret/70 sm:inline"
                    >
                      ·
                    </span>
                  )}
                  {f}
                </span>
              ))}
            </p>
          )}
          {moment === "running" && m.started_at && (
            <div className="flex flex-wrap items-center gap-2">
              <span
                className="inline-flex h-2 w-2 rounded-full bg-ton-succes"
                aria-hidden="true"
              />
              <RunningSince since={m.started_at} planned={m.planned_minutes} />
            </div>
          )}
        </div>
      </div>
      {(m.previous || m.next) && (
        <div className="order-3 col-span-2 row-start-2 flex sm:order-none sm:pl-[62px] md:pl-[82px] lg:col-span-1 lg:col-start-2 lg:row-start-1 lg:pl-0">
          <Editings m={m} />
        </div>
      )}
      <div className="order-2 col-start-2 row-start-1 flex flex-wrap items-center gap-2 sm:order-none sm:justify-end lg:col-start-3">
        <MeetingOrganisation m={m} feedback={feedback} />
      </div>
    </header>
  );
}

const short = (label: string) => label.replace(/\s+\d{4}$/, "");

// « ← 10 nov. | 12 janv. → » : the previous and next editions of the same
// type, each side only when it exists.
function Editings({ m }: { m: MeetingPage }) {
  if (!m.previous && !m.next) return null;
  const not = `inline-flex min-h-10 items-center gap-1.5 px-3.5 text-sm font-bold text-encre no-underline hover:bg-fond-vide ${focus}`;
  return (
    <nav
      aria-label={m.type ? `Éditions de ${m.type.name}` : "Éditions voisines"}
      className="inline-flex min-h-10 items-stretch divide-x divide-encre/12 overflow-hidden rounded-full border border-encre/12 bg-white"
      data-testid="meeting-editions"
    >
      {m.previous && (
        <Link
          to={m.previous.url.replace(/^\/app/, "")}
          aria-label={`Édition précédente : ${m.previous.title}${m.previous.date_label ? `, ${m.previous.date_label}` : ""}`}
          className={not}
        >
          <span aria-hidden="true">←</span>
          {m.previous.date_label ? short(m.previous.date_label) : "Précédente"}
        </Link>
      )}
      {m.next && (
        <Link
          to={m.next.url.replace(/^\/app/, "")}
          aria-label={`Édition suivante : ${m.next.title}${m.next.date_label ? `, ${m.next.date_label}` : ""}`}
          className={not}
        >
          {m.next.date_label ? short(m.next.date_label) : "Suivante"}
          <span aria-hidden="true">→</span>
        </Link>
      )}
    </nav>
  );
}

// The infos card on the right: who, where, the useful links, Google Agenda,
// the event's page.
function Infos({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const hoursOnPeople = Boolean(
    m.timesheets?.linked_in_participants && m.timesheets.people.length > 0,
  );
  const present =
    m.meeting_mode &&
    m.status === "ended" &&
    m.attendees.length > 0 &&
    !hoursOnPeople;
  const absent = present
    ? m.participants.filter((p) => !m.attendees.includes(p))
    : [];
  const guests = m.participants.filter((p) => !m.organizers.includes(p));
  const visibleVenue = Boolean(
    m.location || m.video_url || m.meeting_link_offer?.available || m.can_write,
  );
  return (
    <div
      className="flex flex-col gap-4 rounded-carte bg-white px-6 py-5 shadow-carte-douce"
      data-testid="meeting-infos"
    >
      <dl className="m-0 flex flex-col text-[15px]" data-testid="meeting-facts">
        {present ? (
          <Info
            label={`Présent·es`}
            extra={
              m.participants.length > 0
                ? `${m.attendees.length} sur ${m.participants.length}`
                : undefined
            }
          >
            <People names={m.attendees} organizers={m.organizers} />
            {absent.length > 0 && (
              <p className="m-0 mt-1 text-sm text-texte-discret">
                Absent·es : {absent.join(", ")}
              </p>
            )}
          </Info>
        ) : (
          <>
            {m.organizers.length > 0 && (
              <Info label="Organisé par">
                <People names={m.organizers} />
              </Info>
            )}
            {!hoursOnPeople && (
              <Info
                label={m.organizers.length > 0 ? "Invité·es" : "Participants"}
                extra={guests.length > 0 ? String(guests.length) : undefined}
              >
                {guests.length > 0 ? (
                  <People names={guests} />
                ) : m.participants.length > 0 ? (
                  <span className="text-texte-discret">
                    Les organisateurs seulement.
                  </span>
                ) : (
                  <span className="text-texte-discret">
                    Personne n'est invité pour l'instant.
                  </span>
                )}
              </Info>
            )}
            {!hoursOnPeople && m.attendees.length > 0 && (
              <Info label="Présent·es">
                <People names={m.attendees} />
              </Info>
            )}
          </>
        )}
        {visibleVenue && (
          <Info label={m.location || !m.video_url ? "Lieu" : "Visio"}>
            <Venue m={m} feedback={feedback} />
            {!m.video_url &&
              !m.location &&
              m.meeting_link_offer &&
              !m.meeting_link_offer.available && (
                <p
                  className="m-0 text-sm text-texte-discret"
                  data-testid="meeting-link-unavailable"
                >
                  Visio Google pas encore branchée : colle ton lien dans le lieu
                  {m.can_write ? " (Modifier, juste au-dessus)." : "."}
                </p>
              )}
          </Info>
        )}
        {(m.event.google_sync || showPageFact(m)) && (
          <div className="flex flex-col gap-1 border-t border-encre/7 py-3 text-sm last:pb-0">
            {m.event.google_sync && (
              <Row label="Google Agenda">
                <GoogleRow m={m} />
              </Row>
            )}
            {showPageFact(m) && (
              <Row label="Page">
                <EventPage m={m} feedback={feedback} withoutLabel />
              </Row>
            )}
          </div>
        )}
      </dl>
      {m.type_links.length > 0 && (
        <div className="border-t border-encre/7 pt-3">
          <UsefulLinks id="meeting-type-links" links={m.type_links} />
        </div>
      )}
    </div>
  );
}

function Info({
  label,
  extra,
  children,
}: {
  label: string;
  extra?: string;
  children: ReactNode;
}) {
  return (
    <div className="flex flex-col gap-2 border-t border-encre/7 py-3.5 first:border-t-0 first:pt-0 last:pb-0">
      <dt className="text-[13px] font-bold text-texte-discret">
        {label}
        {extra && <span className="font-normal"> {extra}</span>}
      </dt>
      <dd className="m-0 min-w-0 break-words text-encre [overflow-wrap:anywhere]">
        {children}
      </dd>
    </div>
  );
}

function Row({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="flex flex-wrap items-baseline justify-between gap-x-3">
      <dt className="text-encre-douce">{label}</dt>
      <dd className="m-0 min-w-0 text-right [overflow-wrap:anywhere]">
        {children}
      </dd>
    </div>
  );
}

// Under the infos card: what comes next for a meeting (the next edition, or
// plan it) and « Cette réunion a eu lieu » for an unstarted past meeting.
function Continuation({ m }: { m: MeetingPage }) {
  const n = m.next_edition;
  if (!n) return null;
  return (
    <div className="flex flex-col items-start gap-2 px-1">
      {n.known ? (
        <p
          className="m-0 text-sm text-encre-douce"
          data-testid="meeting-next-edition-known"
        >
          Prochaine édition déjà planifiée :{" "}
          <Link
            to={n.known.url.replace(/^\/app/, "")}
            className={`inline-flex min-h-11 items-center font-bold text-prune ${link}`}
            data-testid="meeting-next-edition-existing"
          >
            {n.known.date_label}
          </Link>
        </p>
      ) : (
        <>
          <p
            className="m-0 text-sm text-encre-douce"
            data-testid="meeting-next-edition-hint"
          >
            {n.hint}
          </p>
          <Link
            to={`/events/new?hub=${n.hub_id}&target_project_id=${n.project_id}&next_from=${m.id}`}
            className={`${buttonClass} border-2 border-prune bg-white text-prune`}
            data-testid="meeting-next-edition"
          >
            Planifier la prochaine
          </Link>
        </>
      )}
    </div>
  );
}

function Card({ testId, children }: { testId?: string; children: ReactNode }) {
  return (
    <div
      className="rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce [&:not(:has(*))]:hidden"
      data-testid={testId}
    >
      {children}
    </div>
  );
}

// A block of the main column, hidden when its children render nothing.
function Block({ children }: { children: ReactNode }) {
  return (
    <div className="flex flex-col gap-8 [&:not(:has(*))]:hidden">
      {children}
    </div>
  );
}

function Description({ m }: { m: MeetingPage }) {
  if (!m.notes_html) return null;
  return (
    <section
      aria-labelledby="meeting-description"
      className="flex flex-col gap-3 rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce"
      data-testid="meeting-description"
    >
      <h2 id="meeting-description" className={cardTitleClass}>
        Description
      </h2>
      <RichText html={m.notes_html} />
    </section>
  );
}

const cardTitleClass = "m-0 text-[19px] font-black leading-tight text-encre";

// The main column, by moment.
function Main({
  m,
  moment,
  feedback,
}: {
  m: MeetingPage;
  moment: Moment;
  feedback: Feedback;
}) {
  const [taskAddition, setTaskAddition] = useState(false);
  const [noteAddition, setNoteAddition] = useState(false);
  const taskHas = m.actions.length > 0;
  const noteHas = m.meeting_notes.length > 0 || Boolean(m.my_note);
  const showTasks = taskHas || taskAddition;
  const showNotes = noteHas || noteAddition;
  const bullets =
    m.can_write && moment !== "cancelled" && (!showTasks || !showNotes);
  const chips = bullets && (
    <div
      className="flex flex-wrap items-center gap-2"
      data-testid="meeting-add-chips"
    >
      <span className="mr-1 text-sm font-bold text-texte-discret">Ajouter</span>
      {!showTasks && (
        <button
          type="button"
          onClick={() => setTaskAddition(true)}
          className={bulletClass}
        >
          + Une tâche
        </button>
      )}
      {!showNotes && (
        <button
          type="button"
          onClick={() => setNoteAddition(true)}
          className={bulletClass}
        >
          + Des notes
        </button>
      )}
    </div>
  );
  const tasks = showTasks && (
    <Card testId="meeting-tasks-card">
      <MeetingTasks
        m={m}
        feedback={feedback}
        startAdding={taskAddition && !taskHas}
      />
    </Card>
  );
  const notes = showNotes && (
    <Card testId="meeting-notes-card">
      <MeetingNotes m={m} feedback={feedback} />
    </Card>
  );
  const hours = (
    <Block>
      <MeetingTimesheet m={m} feedback={feedback} />
      <MeetingHours m={m} />
    </Block>
  );
  const comments = <MeetingComments m={m} feedback={feedback} />;

  if (moment === "cancelled")
    return (
      <>
        <Description m={m} />
        <EventMinutes m={m} feedback={feedback} />
        {comments}
      </>
    );

  if (moment === "ended")
    return (
      <>
        <MeetingEnded m={m} feedback={feedback} />
        <MeetingHeld m={m} feedback={feedback} />
        <Card testId="meeting-minutes-card">
          <MeetingMinutes m={m} feedback={feedback} />
        </Card>
        <Card testId="meeting-tasks-card">
          <MeetingTasks m={m} feedback={feedback} />
        </Card>
        <MeetingContacts m={m} feedback={feedback} />
        <Folds m={m} feedback={feedback} hours={hours} />
        <MeetingLastTime m={m} />
        {m.event.registrations?.form && (
          <EventExtras m={m} feedback={feedback} />
        )}
        <Description m={m} />
        {comments}
      </>
    );

  if (moment === "upcoming")
    return (
      <>
        <MeetingHeld m={m} feedback={feedback} />
        <MeetingTriage m={m} feedback={feedback} />
        <MeetingLastTime m={m} />
        <div
          className="flex flex-col gap-8 rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce"
          data-testid="meeting-agenda-card"
        >
          <MeetingAgenda m={m} feedback={feedback} />
          <MeetingProposals m={m} feedback={feedback} />
        </div>
        <Description m={m} />
        <EventMinutes m={m} feedback={feedback} />
        {m.event.registrations?.form && (
          <EventExtras m={m} feedback={feedback} />
        )}
        {tasks}
        {notes}
        {hours}
        <MeetingTranscript m={m} feedback={feedback} />
        {chips}
        {comments}
      </>
    );

  return (
    <>
      <MeetingHeld m={m} feedback={feedback} />
      <Description m={m} />
      <EventLogistics m={m} />
      <EventExtras m={m} feedback={feedback} />
      <EventMinutes m={m} feedback={feedback} />
      {tasks}
      {notes}
      {hours}
      <MeetingTranscript m={m} feedback={feedback} />
      {chips}
      {comments}
    </>
  );
}

const bulletClass = `inline-flex min-h-11 items-center rounded-full border border-dashed border-encre/25 bg-white px-3.5 text-sm font-bold text-encre-douce hover:border-prune hover:text-prune md:min-h-9 ${focus}`;

// An ended meeting: what is behind it, folded, each with its count.
function Folds({
  m,
  feedback,
  hours: hours,
}: {
  m: MeetingPage;
  feedback: Feedback;
  hours: ReactNode;
}) {
  const points = m.agenda.filter((p) => p.kind !== "pause");
  const processed = points.filter((p) => p.state === "covered").length;
  const pending = m.proposals?.items.filter((p) => !p.refused).length ?? 0;
  const agenda = [
    points.length > 0
      ? `${processed} ${processed > 1 ? "points traités" : "point traité"} sur ${points.length}`
      : "Aucun point",
    pending > 0
      ? `${pending} ${pending > 1 ? "propositions" : "proposition"} en attente`
      : null,
  ]
    .filter(Boolean)
    .join(" · ");
  const n = m.meeting_notes.length;
  const t = m.transcript;
  const h = m.timesheets;
  return (
    <div
      className="flex flex-col rounded-carte bg-white px-carte-x py-1.5 shadow-carte-douce"
      data-testid="meeting-folds"
    >
      <Fold title="Ordre du jour" digest={agenda} testId="meeting-fold-agenda">
        <div className="flex flex-col gap-8" data-testid="meeting-agenda-card">
          <MeetingAgenda m={m} feedback={feedback} />
          <MeetingProposals m={m} feedback={feedback} />
        </div>
      </Fold>
      <Fold
        title="Notes de séance"
        digest={
          n > 0
            ? `${n} ${n > 1 ? "prises de notes" : "prise de notes"}`
            : m.my_note
              ? "Tes notes"
              : "Aucune"
        }
        testId="meeting-fold-notes"
      >
        <div data-testid="meeting-notes-card">
          <MeetingNotes m={m} feedback={feedback} />
        </div>
      </Fold>
      {(m.group_timesheet || h) && (
        <Fold
          title="Heures"
          digest={
            h
              ? [
                  h.count > 0
                    ? `${h.count} ${h.count > 1 ? "lignes" : "ligne"}`
                    : null,
                  h.total_label,
                ]
                  .filter(Boolean)
                  .join(" · ") || "À pointer"
              : "À pointer"
          }
          testId="meeting-fold-hours"
        >
          {hours}
        </Fold>
      )}
      {t && (
        <Fold
          title="Transcript"
          digest={
            t.present
              ? [
                  t.status_label,
                  t.voices_total > 0
                    ? `${t.voices_attributed} voix sur ${t.voices_total}`
                    : null,
                ]
                  .filter(Boolean)
                  .join(" · ")
              : "Rien de déposé"
          }
          ok={t.present && t.ready}
          testId="meeting-fold-transcript"
        >
          <MeetingTranscript m={m} feedback={feedback} />
        </Fold>
      )}
    </div>
  );
}

function Fold({
  title: title,
  digest: summary,
  ok = false,
  testId,
  children,
}: {
  title: string;
  digest: string;
  ok?: boolean;
  testId: string;
  children: ReactNode;
}) {
  return (
    <details
      className="group border-b border-encre/7 last:border-b-0"
      data-testid={testId}
    >
      <summary
        className={`flex min-h-14 cursor-pointer list-none flex-wrap items-center gap-x-3 gap-y-0.5 py-2.5 [&::-webkit-details-marker]:hidden ${focus}`}
      >
        <span
          aria-hidden="true"
          className="text-texte-discret transition-transform group-open:rotate-90"
        >
          ▸
        </span>
        <span className="min-w-0 flex-1 text-base font-black text-encre">
          {title}
        </span>
        <span
          className={`basis-full pl-6 text-sm sm:basis-auto sm:pl-0 sm:text-right ${ok ? "font-bold text-ton-succes" : "text-encre-douce"}`}
        >
          {summary}
        </span>
      </summary>
      <div className="pb-6 pt-2" data-fold-body>
        {children}
      </div>
    </details>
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
function Venue({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const create = useCreateMeetingLink(m.id);
  const submitSave = useUpdateMeetingLocation(m.id);
  const refocus = useRefocus();
  const [editing, setEditing] = useState(false);
  const [draft, setDraft] = useState(m.location ?? "");
  const input = useRef<HTMLInputElement>(null);
  const fieldId = useId();
  const canEdit = m.can_write;

  useEffect(() => {
    if (editing) input.current?.focus();
  }, [editing]);
  useEffect(() => {
    if (!editing) setDraft(m.location ?? "");
  }, [m.location, editing]);

  const open = () => {
    setDraft(m.location ?? "");
    setEditing(true);
  };
  const close = () => {
    setEditing(false);
    setDraft(m.location ?? "");
    refocus("meeting-location-edit");
  };
  const save = (e: FormEvent) => {
    e.preventDefault();
    if (submitSave.isPending) return;
    feedback.clear();
    const place = draft.trim();
    // The API strips the video URL from `location` for display; put it back so
    // a place-only edit does not wipe « Rejoindre ».
    const location = m.video_url
      ? [place || null, m.video_url].filter(Boolean).join(" · ")
      : place;
    submitSave.mutate(location, {
      onSuccess: () => {
        feedback.announce(place ? "Lieu enregistré." : "Lieu retiré.");
        setEditing(false);
        refocus("meeting-location-edit");
      },
      onError: feedback.fail,
    });
  };
  const obtain = () => {
    if (create.isPending) return;
    feedback.clear();
    create.mutate(undefined, {
      onSuccess: () => {
        feedback.announce("Lien Google Meet créé et posé dans le lieu.");
        refocus("meeting-join");
      },
      onError: feedback.fail,
    });
  };
  const offer = !m.video_url ? m.meeting_link_offer : null;
  const editVenue = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;
  // Le lieu de formation du projet (coordonnées saisies) l'emporte ; sinon le texte du lieu, s'il ressemble à un lieu.
  const text = venueToVisit(m.location);
  const directions = m.training_location
    ? {
        href: directionsLink(m.training_location),
        to: m.training_location.name,
      }
    : text
      ? { href: textDirectionsLink(text), to: text }
      : null;
  return (
    <span className="flex min-w-0 flex-col items-start gap-2">
      {editing ? (
        <form
          onSubmit={save}
          className="flex w-full min-w-0 flex-col gap-2"
          data-testid="meeting-location-form"
          noValidate
        >
          <label htmlFor={fieldId} className="text-sm font-bold text-encre">
            Lieu
          </label>
          <input
            ref={input}
            id={fieldId}
            value={draft}
            onChange={(e) => setDraft(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Escape") {
                e.preventDefault();
                close();
              }
            }}
            placeholder="Adresse, salle, lien de visio…"
            className={`min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focus}`}
            data-testid="meeting-location-input"
          />
          <div className="flex flex-wrap gap-2">
            <button
              type="submit"
              aria-disabled={submitSave.isPending || undefined}
              className={`${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}
            >
              {submitSave.isPending ? "Enregistrement…" : "Enregistrer"}
            </button>
            <button
              type="button"
              onClick={close}
              className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}
            >
              Annuler
            </button>
          </div>
        </form>
      ) : (
        (m.location || canEdit) && (
          <span className="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-1">
            {(m.location || !m.video_url) && (
              <span
                className={
                  m.location ? "[overflow-wrap:anywhere]" : "text-texte-discret"
                }
                data-testid="meeting-location-value"
              >
                {m.location ?? "à définir"}
              </span>
            )}
            {directions && (
              <a
                href={directions.href}
                target="_blank"
                rel="noreferrer noopener"
                className={editVenue}
                data-testid="meeting-location-directions"
              >
                Itinéraire{" "}
                <span className="sr-only">
                  vers {directions.to} sur Google Maps (nouvel onglet)
                </span>
              </a>
            )}
            {canEdit && (
              <button
                type="button"
                data-focus="meeting-location-edit"
                aria-label="Modifier le lieu"
                onClick={open}
                className={editVenue}
                data-testid="meeting-location-edit"
              >
                {m.location || !m.video_url ? "Modifier" : "Ajouter un lieu"}
              </button>
            )}
          </span>
        )
      )}
      {m.video_url && (
        <span className="flex min-w-0 flex-wrap items-center gap-2">
          <a
            href={m.video_url}
            target="_blank"
            rel="noopener noreferrer"
            data-focus="meeting-join"
            className={`${buttonClass} bg-vert-action text-white hover:bg-vert-action-fort`}
          >
            Rejoindre
            <span className="sr-only">
              {" "}
              la visio (s'ouvre dans un nouvel onglet)
            </span>
          </a>
          <CopyLink
            url={m.video_url}
            what="de la visio"
            feedback={feedback}
            testId="meeting-copy-join"
          />
          {m.meet_presence && <Online id={m.id} />}
        </span>
      )}
      {offer?.available && (
        <button
          type="button"
          data-focus="meeting-link"
          aria-disabled={create.isPending || undefined}
          onClick={obtain}
          className={`${buttonClass} border-2 border-prune bg-white text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`}
          data-testid="meeting-link-create"
        >
          {create.isPending
            ? "Création du lien…"
            : "Obtenir un lien Google Meet"}
        </button>
      )}
    </span>
  );
}

// « N en ligne » (v1 `_meet_presence_badge`) : relu toutes les 30 secondes
// pendant le créneau ; rien à 0 ni quand Google ne répond pas.
function Online({ id }: { id: number }) {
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

function People({
  names,
  organizers = [],
}: {
  names: string[];
  organizers?: string[];
}) {
  return (
    <ul className="m-0 flex list-none flex-col gap-2 p-0">
      {names.map((name, i) => (
        <li key={`${name}-${i}`} className="flex min-w-0 items-center gap-2.5">
          <Avatar name={name} size={28} />
          <span className="min-w-0 [overflow-wrap:anywhere]">{name}</span>
          {organizers.includes(name) && (
            <span className="text-xs text-texte-discret">organise</span>
          )}
        </li>
      ))}
    </ul>
  );
}
