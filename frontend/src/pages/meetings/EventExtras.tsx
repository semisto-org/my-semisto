import { type ReactNode } from "react";
import { Link, useNavigate } from "react-router";
import { useCreateEventPage, useOpenRegistrations, type MeetingPage } from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { dayOf } from "../../lib/dates";
import { button as buttonClass, focus } from "../academy/AcademyLayout";
import { sectionTitle as sectionTitleClass, type Feedback } from "./Common";

// The rest of the v1 event screen (`_details` and `_menu`), for an event as for a
// meeting: the Google Calendar sync state (the organiser resync lives in
// « ··· Organisation »), the event's page (« Page de l'événement : <titre> » and
// its excerpt, or create it when one writes in the project), and the public
// registrations, shown only to who writes in the project (#226). The Inscriptions
// strip (`event-registrations`) only appears when EventRegistrationForm#enabled
// (same flag as the composer « Inscriptions publiques » / public_registrations),
// whether currently open or closed; disabled → hidden. Edit, cancel, reinstate
// and delete, plus move/archive, live in the single « ··· » menu.

const linkClass = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;
const secondaryClass = `${buttonClass} border border-encre/14 bg-white text-encre aria-disabled:opacity-60`;

const TINT: Record<string, string> = { synced: "text-ton-succes", failed: "text-ton-erreur", pending: "text-texte-discret" };

// Legacy linked document page (fact + « Créer la page… »): kept for events
// before this Brussels calendar day, hidden from then on.
const LEGACY_EVENT_PAGE_CUTOFF = "2026-11-01";

export function legacyEventPageAllowed(m: MeetingPage): boolean {
  if (!m.starts_at) return true;
  return dayOf(m.starts_at) < LEGACY_EVENT_PAGE_CUTOFF;
}

// The Google mirror, one line of the identity grid (v1 `_details`). Null when the hub sync is off.
export function GoogleRow({ m }: { m: MeetingPage }) {
  const google = m.event.google_sync;
  if (!google) return null;
  return (
    <span className="text-sm" data-testid="event-google-sync">
      <span className={TINT[google.state] ?? TINT.pending}>{google.label}</span>
      {google.state === "failed" && (
        <span className="text-texte-discret">
          {" "}
          {m.event.can_resync_google ? "Utilise « ··· » → « Renvoyer vers Google Agenda » pour réessayer." : "Un organisateur peut le renvoyer vers Google Agenda."}
        </span>
      )}
      {google.url && (
        <>
          {" · "}
          <a href={google.url} target="_blank" rel="noopener noreferrer" className={linkClass}>
            Voir dans Google<span className="sr-only"> (nouvel onglet)</span>
          </a>
        </>
      )}
    </span>
  );
}

// What you do to the event, under the identity: create its page, open registrations.
// The date, the Google line and the page link live in the grid above; edit and
// cancel live in « ··· Organisation ».
export function EventExtras({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const e = m.event;
  const create = !e.page && e.can_create_page && !!m.project && legacyEventPageAllowed(m);
  const registrations = !!e.registrations && (e.registrations.form || e.registrations.can_open);
  if (!create && !registrations) return null;
  return (
    <section aria-labelledby="event-extras-title" className="flex flex-col gap-2" data-testid="event-extras">
      <h2 id="event-extras-title" className="sr-only">
        Page et inscriptions
      </h2>
      {create && <EventPage m={m} feedback={feedback} />}
      {registrations && <Registrations m={m} feedback={feedback} />}
    </section>
  );
}

// The logistics of an Academy activity (v1 `_details`), under the facts.
export function EventLogistics({ m }: { m: MeetingPage }) {
  const l = m.event.logistics;
  if (!l) return null;
  return (
    <section aria-labelledby="event-logistics-title" className="flex flex-col gap-3">
      <h2 id="event-logistics-title" className={sectionTitleClass}>
        Logistique
      </h2>
      <dl className="m-0 flex flex-col gap-3.5" data-testid="event-logistics">
        {l.meeting_point && <Done label="Point de rendez-vous">{l.meeting_point}</Done>}
        {l.day_program_html && (
          <Done label="Déroulé de la journée">
            <RichText html={l.day_program_html} />
          </Done>
        )}
        {l.accommodation_html && (
          <Done label="Hébergement">
            <RichText html={l.accommodation_html} />
          </Done>
        )}
        {l.meals_html && (
          <Done label="Repas">
            <RichText html={l.meals_html} />
          </Done>
        )}
        {l.packing_list.length > 0 && (
          <Done label="À emporter">
            <ul className="m-0 list-disc pl-5">
              {l.packing_list.map((item, i) => (
                <li key={i}>{item}</li>
              ))}
            </ul>
          </Done>
        )}
        {l.facilitators.length > 0 && <Done label="Animateurs">{l.facilitators.join(", ")}</Done>}
      </dl>
    </section>
  );
}

function Done({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="grid grid-cols-1 gap-0.5 sm:grid-cols-[10rem_1fr] sm:items-baseline sm:gap-x-6">
      <dt className="font-semibold text-encre-douce">{label}</dt>
      <dd className="m-0 min-w-0 break-words text-encre [overflow-wrap:anywhere]">{children}</dd>
    </div>
  );
}

export function EventPage({ m, feedback, withoutLabel = false }: { m: MeetingPage; feedback: Feedback; withoutLabel?: boolean }) {
  const create = useCreateEventPage(m.id);
  const navigate = useNavigate();
  const e = m.event;
  if (e.page) {
    if (!legacyEventPageAllowed(m)) return null;
    return (
      <div data-testid="event-page">
        <p className="m-0 flex flex-wrap items-center gap-x-2 text-encre">
          {!withoutLabel && <span className="font-bold">Page de l'événement :</span>}
          <Link to={e.page.url.replace(/^\/app/, "")} className={`${linkClass} [overflow-wrap:anywhere]`} data-testid="event-page-open">
            {e.page.title}
          </Link>
        </p>
        {e.page.excerpt && (
          <p className="m-0 text-sm text-texte-discret [overflow-wrap:anywhere]" data-testid="event-page-excerpt">
            {e.page.excerpt}
          </p>
        )}
      </div>
    );
  }
  if (withoutLabel) return null;
  if (!e.can_create_page || !m.project || !legacyEventPageAllowed(m)) return null;
  const project = m.project.id;
  return (
    <div>
      <button
        type="button"
        aria-disabled={create.isPending || undefined}
        onClick={() => {
          if (create.isPending) return;
          feedback.clear();
          create.mutate(undefined, {
            onSuccess: (page) => void navigate(`/projects/${project}/documents/document/${page.id}/edit`),
            onError: feedback.fail,
          });
        }}
        className={secondaryClass}
        data-testid="event-page-create"
      >
        {create.isPending ? "Création de la page…" : "Créer la page de l'événement"}
      </button>
    </div>
  );
}

// Status strip when public registrations are enabled (API only sends form:true
// then); « Ouvrir » only when no form exists yet (composer owns re-enable).
function Registrations({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const open = useOpenRegistrations(m.id);
  const navigate = useNavigate();
  const r = m.event.registrations;
  if (!r) return null;
  if (!r.form) {
    if (!r.can_open) return null;
    return (
      <div>
        <button
          type="button"
          aria-disabled={open.isPending || undefined}
          onClick={() => {
            if (open.isPending) return;
            feedback.clear();
            open.mutate(undefined, {
              onSuccess: () => void navigate(`/events/${m.id}/registrations`),
              onError: feedback.fail,
            });
          }}
          className={secondaryClass}
          data-testid="event-registrations-open"
        >
          {open.isPending ? "Ouverture…" : "Ouvrir les inscriptions publiques"}
        </button>
      </div>
    );
  }
  return (
    <div className="flex flex-wrap items-center gap-x-4 gap-y-1 rounded-xl bg-fond-vide px-4 py-2" data-testid="event-registrations">
      <span className="font-bold text-encre">Inscriptions publiques</span>
      <span className="text-sm text-encre-douce">
        {r.status_label} · {r.count === 0 ? "aucune inscription" : r.count === 1 ? "1 inscription" : `${r.count} inscriptions`}
      </span>
      <Link to={r.url.replace(/^\/app/, "")} className={linkClass} data-testid="event-registrations-link">
        Voir les inscriptions
      </Link>
    </div>
  );
}
