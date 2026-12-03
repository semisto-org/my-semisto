import type { ReactNode } from "react";
import { Link, useParams } from "react-router";
import { useMeeting, type AgendaPoint, type MeetingAction, type MeetingPage } from "../../api/meetings";
import { assainir } from "../messagerie/riche";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { Breadcrumb, LoadState } from "./Common";

// The page of a meeting, read only, after the v1 `schedule_entries#show` screen:
// the header and its facts, the neighbouring editions, the agenda with each
// point's description and note, the meeting notes, the tasks and the minutes.
// The gestures (start, agenda, notes, triage, minutes) still live on the v1
// screen, which the page links to.

const STATUS: Record<string, { label: string; className: string }> = {
  upcoming: { label: "À venir", className: "bg-loam-100 text-loam-700" },
  running: { label: "En cours", className: "bg-success-50 text-success-700" },
  ended: { label: "Terminée", className: "bg-humus-50 text-humus-700" },
};

const POINT_STATE: Record<AgendaPoint["state"], string | null> = {
  current: "en cours",
  covered: "traité",
  pause: null,
  pending: "à traiter",
};

const rich = "prose-sm max-w-none break-words text-loam-900 [overflow-wrap:anywhere] [&_h2]:mt-3 [&_h2]:text-lg [&_h2]:font-extrabold [&_h3]:mt-3 [&_h3]:font-extrabold [&_ol]:list-decimal [&_ol]:pl-6 [&_p]:my-2 [&_ul]:list-disc [&_ul]:pl-6";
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
  return (
    <>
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
        <h1 className={`m-0 break-words text-[clamp(1.75rem,5vw,2.5rem)] font-extrabold leading-tight text-encre ${m.cancelled ? "line-through decoration-2" : ""}`}>{m.title}</h1>
      </header>

      <p className="m-0 flex flex-wrap items-center gap-x-3 gap-y-1 rounded-xl bg-loam-50 px-4 py-3 text-loam-700" data-testid="meeting-v1">
        Cette page se lit ici. Pour démarrer la réunion, tenir l'ordre du jour, écrire des notes ou trier les tâches :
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
          <div className={rich} dangerouslySetInnerHTML={{ __html: assainir(m.notes_html) }} />
        </Section>
      )}

      {m.meeting_mode && <Agenda points={m.agenda} />}
      <Notes notes={m.meeting_notes} />
      <Tasks actions={m.actions} />
      {m.meeting_mode && (
        <Section id="meeting-minutes" title="Compte rendu">
          {m.minutes ? (
            <>
              {(m.minutes.by_nova || m.minutes.edited_by) && (
                <p className="m-0 mb-2 text-sm text-loam-600">
                  {m.minutes.by_nova ? `Rédigé par Nova${m.minutes.template ? `, gabarit « ${m.minutes.template} »` : ""}.` : `Écrit par ${m.minutes.edited_by}.`}
                </p>
              )}
              <div className={`${carte} ${rich} p-5`} data-testid="meeting-minutes" dangerouslySetInnerHTML={{ __html: assainir(m.minutes.html) }} />
            </>
          ) : (
            <p className="m-0 italic text-loam-600">Pas encore de compte rendu.</p>
          )}
        </Section>
      )}
    </>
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

function Agenda({ points }: { points: AgendaPoint[] }) {
  const n = points.filter((p) => p.kind === "point").length;
  const covered = points.filter((p) => p.state === "covered").length;
  return (
    <Section id="meeting-agenda" title="Ordre du jour" count={n > 0 ? `${covered}/${n} ${n > 1 ? "points traités" : "point traité"}` : undefined}>
      {points.length === 0 ? (
        <p className="m-0 italic text-loam-600">Pas encore d'ordre du jour.</p>
      ) : (
        <ol className="m-0 flex list-none flex-col gap-3 p-0" data-testid="meeting-agenda">
          {points.map((p) => {
            const state = POINT_STATE[p.state];
            const meta = [p.duration_minutes ? `${p.duration_minutes} min` : null, p.owner].filter(Boolean).join(" · ");
            return (
              <li key={p.id} className={p.kind === "pause" ? "rounded-xl border border-dashed border-loam-300 px-4 py-2 text-loam-700" : `${carte} p-4`}>
                <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
                  <h3 className={`m-0 break-words text-base ${p.kind === "pause" ? "font-bold" : "font-extrabold"} ${p.state === "covered" ? "text-loam-600" : "text-loam-900"}`}>{p.title}</h3>
                  <span className="flex flex-wrap items-center gap-2 text-sm text-loam-600">
                    {meta}
                    {state && (
                      <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${p.state === "current" ? "bg-success-50 text-success-700" : p.state === "covered" ? "bg-loam-100 text-loam-700" : "bg-humus-50 text-humus-700"}`}>
                        {state}
                      </span>
                    )}
                  </span>
                </div>
                {p.description_html && <div className={`${rich} mt-1 text-loam-700`} dangerouslySetInnerHTML={{ __html: assainir(p.description_html) }} />}
                {p.note_html && (
                  <div className="mt-3 border-l-4 border-brand-200 pl-3">
                    <p className="m-0 text-xs font-bold uppercase tracking-[0.1em] text-loam-600">Note du point</p>
                    <div className={rich} dangerouslySetInnerHTML={{ __html: assainir(p.note_html) }} />
                  </div>
                )}
              </li>
            );
          })}
        </ol>
      )}
    </Section>
  );
}

function Notes({ notes }: { notes: MeetingPage["meeting_notes"] }) {
  return (
    <Section id="meeting-notes" title="Notes de séance" count={notes.length > 0 ? `${notes.length} ${notes.length > 1 ? "prises de notes" : "prise de notes"}` : undefined}>
      {notes.length === 0 ? (
        <p className="m-0 italic text-loam-600">Rien encore.</p>
      ) : (
        <div className="grid gap-3 md:grid-cols-2">
          {notes.map((n) => (
            <article key={n.id} aria-labelledby={`note-${n.id}`} className={`${carte} p-4`}>
              <h3 id={`note-${n.id}`} className="m-0 text-base font-extrabold text-loam-800">
                Notes de {n.author}
              </h3>
              <p className="m-0 text-xs text-loam-600">{n.updated_label}</p>
              <div className={`${rich} mt-2`} dangerouslySetInnerHTML={{ __html: assainir(n.html) }} />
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
