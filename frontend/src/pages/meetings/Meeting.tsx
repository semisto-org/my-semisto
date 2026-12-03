import { useState, type ReactNode } from "react";
import { Link, useParams } from "react-router";
import { useEndMeeting, useMeeting, useStartMeeting, type MeetingAction, type MeetingPage } from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { Breadcrumb, LoadState, useFeedback, useRefocus, type Feedback } from "./Common";
import { MeetingAgenda } from "./MeetingAgenda";

// The page of a meeting, after the v1 `schedule_entries#show` screen: the header
// and its facts, the neighbouring editions, the agenda with each point's
// description and note, the meeting notes, the tasks and the minutes (once the
// meeting has ended). Its organizers start and end the meeting and hold the
// agenda here; the other gestures (notes, triage, minutes) still live on the v1
// screen, which the page links to.

const STATUS: Record<string, { label: string; className: string }> = {
  upcoming: { label: "À venir", className: "bg-loam-100 text-loam-700" },
  running: { label: "En cours", className: "bg-success-50 text-success-700" },
  ended: { label: "Terminée", className: "bg-humus-50 text-humus-700" },
};

const lien = `underline ${focus}`;

export function Meeting() {
  const { id } = useParams();
  const meeting = useMeeting(id);
  const m = meeting.data;
  const steps = [
    { label: "Agenda", to: "/agenda" },
    { label: "Réunions", to: "/meetings" },
    ...(m?.type ? [{ label: m.type.name, to: m.type.url.replace(/^\/app/, "") }] : []),
  ];
  return (
    <div className="flex max-w-[1100px] flex-col gap-6 pb-10">
      <Breadcrumb steps={steps} current={m?.title ?? "Réunion"} />
      <LoadState query={meeting} what="Cette réunion">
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
      {m.cancelled && (
        <div className="rounded-2xl border border-danger-100 bg-danger-50 px-5 py-4 text-danger-700" data-testid="meeting-cancelled">
          <p className="m-0 font-bold">Cette réunion est annulée.</p>
          {(m.cancelled.reason || m.cancelled.by) && (
            <p className="m-0 mt-1">{[m.cancelled.reason, m.cancelled.by && `Annulée par ${m.cancelled.by}.`].filter(Boolean).join(" ")}</p>
          )}
        </div>
      )}

      <header className="flex flex-col gap-2">
        <div className="flex flex-wrap items-center gap-2">
          {m.type && (
            <Link to={m.type.url.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center text-xs font-bold uppercase tracking-[0.13em] text-loam-600 no-underline hover:text-brand-700 ${focus}`}>
              {m.type.name}
            </Link>
          )}
          {status && <span className={`rounded-full px-2.5 py-0.5 text-xs font-bold ${status.className}`}>{status.label}</span>}
        </div>
        <h1 id="meeting-title" data-focus="meeting-title" tabIndex={-1} className={`m-0 break-words outline-none text-[clamp(1.75rem,5vw,2.5rem)] font-extrabold leading-tight text-encre ${m.cancelled ? "line-through decoration-2" : ""}`}>{m.title}</h1>
        {m.can_organize && m.meeting_mode && !m.cancelled && <MeetingState m={m} feedback={feedback} />}
      </header>

      <p className="m-0 flex flex-wrap items-center gap-x-3 gap-y-1 rounded-xl bg-loam-50 px-4 py-3 text-loam-700" data-testid="meeting-v1">
        Pour écrire des notes, trier les tâches ou rédiger le compte rendu :
        <a href={m.url_v1} className={`inline-flex min-h-11 items-center font-bold text-brand-700 ${lien}`}>
          Ouvrir l'écran complet
        </a>
      </p>

      <dl className={`${carte} m-0 grid gap-x-6 gap-y-3 p-5 sm:grid-cols-[max-content_1fr]`} data-testid="meeting-facts">
        {m.when_label && <Fact label="Quand">{m.when_label}</Fact>}
        {(m.location || m.video_url) && (
          <Fact label="Lieu">
            <span className="flex flex-wrap items-center gap-x-3">
              {m.location}
              {m.video_url && (
                <a href={m.video_url} target="_blank" rel="noopener noreferrer" className={`${bouton} bg-brand-600 text-white`}>
                  Rejoindre<span className="sr-only"> la visio (s'ouvre dans un nouvel onglet)</span>
                </a>
              )}
            </span>
          </Fact>
        )}
        {m.project && (
          <Fact label="Projet">
            <Link to={m.project.url.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center font-bold text-brand-700 ${lien}`}>
              {m.project.name}
            </Link>
          </Fact>
        )}
        {m.organizers.length > 0 && <Fact label="Organisé par">{m.organizers.join(", ")}</Fact>}
        <Fact label="Participants">{m.participants.length > 0 ? m.participants.join(", ") : "Personne n'est invité pour l'instant."}</Fact>
        {m.attendees.length > 0 && <Fact label="Présent·es">{m.attendees.join(", ")}</Fact>}
      </dl>

      {(m.previous || m.next) && (
        <nav aria-label="Éditions voisines" className="flex flex-wrap justify-between gap-3 text-sm">
          {m.previous ? (
            <Link to={m.previous.url.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center font-bold text-brand-700 ${lien}`}>
              <span aria-hidden="true">←&nbsp;</span>Édition précédente : {m.previous.title}
              {m.previous.date_label && `, ${m.previous.date_label}`}
            </Link>
          ) : (
            <span />
          )}
          {m.next && (
            <Link to={m.next.url.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center font-bold text-brand-700 ${lien}`}>
              Édition suivante : {m.next.title}
              {m.next.date_label && `, ${m.next.date_label}`}
              <span aria-hidden="true">&nbsp;→</span>
            </Link>
          )}
        </nav>
      )}

      {m.notes_html && (
        <Section id="meeting-description" title="Notes">
          <RichText html={m.notes_html} />
        </Section>
      )}

      {m.meeting_mode && <MeetingAgenda m={m} feedback={feedback} />}
      <Notes notes={m.meeting_notes} />
      <Tasks actions={m.actions} />
      {m.meeting_mode && m.status === "ended" && (
        <Section id="meeting-minutes" title="Compte rendu">
          {m.minutes ? (
            <>
              {(m.minutes.by_nova || m.minutes.edited_by) && (
                <p className="m-0 mb-2 text-sm text-loam-600">
                  {m.minutes.by_nova ? `Rédigé par Nova${m.minutes.template ? `, gabarit « ${m.minutes.template} »` : ""}.` : `Écrit par ${m.minutes.edited_by}.`}
                </p>
              )}
              <RichText html={m.minutes.html} className={`${carte} p-5`} data-testid="meeting-minutes" />
            </>
          ) : (
            <p className="m-0 italic text-loam-600">Pas encore de compte rendu.</p>
          )}
        </Section>
      )}
    </>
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
        <button type="button" data-focus="meeting-start" aria-disabled={busy || undefined} onClick={demarrer} className={`${bouton} bg-brand-600 text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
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
          className={`${bouton} border-2 border-brand-600 bg-white text-brand-700`}
        >
          Terminer la réunion
        </button>
      </div>
    );
  return (
    <div
      role="group"
      aria-labelledby="meeting-end-q"
      className="flex flex-col gap-2 rounded-xl bg-loam-50 px-4 py-3"
      data-testid="meeting-end-confirm"
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          setConfirm(false);
          refocus("meeting-end");
        }
      }}
    >
      <p id="meeting-end-q" className="m-0 font-bold text-loam-900">
        Terminer la réunion ?
      </p>
      <p className="m-0 text-sm text-loam-700">La page repasse en mode normal : place au compte rendu et au tri des tâches. Les notes et les tâches restent telles quelles.</p>
      <div className="flex flex-wrap gap-2">
        <button type="button" data-focus="meeting-end-yes" aria-disabled={busy || undefined} onClick={terminer} className={`${bouton} bg-brand-600 text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {end.isPending ? "Fin en cours…" : "Oui, terminer"}
        </button>
        <button
          type="button"
          onClick={() => {
            setConfirm(false);
            refocus("meeting-end");
          }}
          className={`${bouton} border border-loam-900/15 bg-white text-loam-700`}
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
      <dt className="font-bold text-loam-800">{label}</dt>
      <dd className="m-0 min-w-0 break-words text-loam-800">{children}</dd>
    </>
  );
}

function Section({ id, title, count, children }: { id: string; title: string; count?: string; children: ReactNode }) {
  return (
    <section aria-labelledby={id} className="flex flex-col gap-3">
      <div className="flex flex-wrap items-baseline gap-x-3">
        <h2 id={id} className="m-0 text-xl font-extrabold text-loam-800">
          {title}
        </h2>
        {count && <span className="text-sm text-loam-600">{count}</span>}
      </div>
      {children}
    </section>
  );
}

function Notes({ notes }: { notes: MeetingPage["meeting_notes"] }) {
  return (
    <Section id="meeting-notes" title="Notes de séance" count={notes.length > 0 ? `${notes.length} ${notes.length > 1 ? "prises de notes" : "prise de notes"}` : undefined}>
      {notes.length === 0 ? (
        <p className="m-0 italic text-loam-600">Rien encore.</p>
      ) : (
        <div className="grid grid-cols-1 gap-3 md:grid-cols-2">
          {notes.map((n) => (
            <article key={n.id} aria-labelledby={`note-${n.id}`} className={`${carte} min-w-0 p-4`}>
              <h3 id={`note-${n.id}`} className="m-0 text-base font-extrabold text-loam-800">
                Notes de {n.author}
              </h3>
              <p className="m-0 text-xs text-loam-600">{n.updated_label}</p>
              <RichText html={n.html} level={4} className="mt-2" />
            </article>
          ))}
        </div>
      )}
    </Section>
  );
}

function taskState(a: MeetingAction): ReactNode {
  switch (a.state) {
    case "done_inline":
      return "Réglé en séance";
    case "todo_done":
      return "Faite";
    case "todo_open":
      return a.todo?.url ? (
        <Link to={a.todo.url.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center ${lien}`}>
          Tâche créée dans {a.todo.location ?? "un projet"}
        </Link>
      ) : (
        `Tâche créée dans ${a.todo?.location ?? "un projet"}`
      );
    default:
      return "À trier";
  }
}

function Tasks({ actions }: { actions: MeetingAction[] }) {
  return (
    <Section id="meeting-tasks" title="Tâches" count={actions.length > 0 ? `${actions.length} ${actions.length > 1 ? "tâches" : "tâche"}` : undefined}>
      {actions.length === 0 ? (
        <p className="m-0 italic text-loam-600">Pas encore de tâche.</p>
      ) : (
        <ul className={`${carte} m-0 list-none divide-y divide-loam-100 p-0`} data-testid="meeting-tasks">
          {actions.map((a) => (
            <li key={a.id} className="flex flex-col gap-1 px-5 py-3">
              <p className={`m-0 break-words ${a.state === "done_inline" || a.state === "todo_done" ? "text-loam-600 line-through" : "text-loam-900"}`}>{a.body}</p>
              <p className="m-0 flex flex-wrap items-center gap-x-3 text-sm text-loam-600">
                <span>{a.assignees.length > 0 ? a.assignees.join(", ") : "porteur à définir"}</span>
                <span>{taskState(a)}</span>
                {a.carried && <span>Reprise de la dernière fois</span>}
              </p>
            </li>
          ))}
        </ul>
      )}
    </Section>
  );
}
