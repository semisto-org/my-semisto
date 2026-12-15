import { type ReactNode } from "react";
import { Link, useNavigate } from "react-router";
import { useCreateEventPage, useOpenRegistrations, type MeetingPage } from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { jourDe } from "../../lib/dates";
import { bouton, focus } from "../academy/CadreAcademy";
import { titreSection, type Feedback } from "./Common";

// The rest of the v1 event screen (`_details` and `_menu`), for an event as for a
// meeting: the Google Calendar sync state (the organiser resync lives in
// « ··· Organisation »), the event's page (« Page de l'événement : <titre> » and
// its excerpt, or create it when one writes in the project), and the public
// registrations, shown only to who writes in the project (#226). The Inscriptions
// strip (`event-registrations`) only appears when EventRegistrationForm#enabled
// (same flag as the composer « Inscriptions publiques » / public_registrations),
// whether currently open or closed; disabled → hidden. Edit, cancel, reinstate
// and delete, plus move/archive, live in the single « ··· » menu.

const lien = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;
const secondaire = `${bouton} border border-encre/14 bg-white text-encre aria-disabled:opacity-60`;

const TEINTE: Record<string, string> = { synced: "text-ton-succes", failed: "text-ton-erreur", pending: "text-texte-discret" };

// Legacy linked document page (fact + « Créer la page… »): kept for events
// before this Brussels calendar day, hidden from then on.
const LEGACY_EVENT_PAGE_CUTOFF = "2026-11-01";

export function legacyEventPageAllowed(m: MeetingPage): boolean {
  if (!m.starts_at) return true;
  return jourDe(m.starts_at) < LEGACY_EVENT_PAGE_CUTOFF;
}

// The Google mirror, one line of the identity grid (v1 `_details`). Null when the hub sync is off.
export function LigneGoogle({ m }: { m: MeetingPage }) {
  const google = m.event.google_sync;
  if (!google) return null;
  return (
    <span className="text-sm" data-testid="event-google-sync">
      <span className={TEINTE[google.state] ?? TEINTE.pending}>{google.label}</span>
      {google.state === "failed" && (
        <span className="text-texte-discret">
          {" "}
          {m.event.can_resync_google ? "Utilise « ··· » → « Renvoyer vers Google Agenda » pour réessayer." : "Un organisateur peut le renvoyer vers Google Agenda."}
        </span>
      )}
      {google.url && (
        <>
          {" · "}
          <a href={google.url} target="_blank" rel="noopener noreferrer" className={lien}>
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
  const creer = !e.page && e.can_create_page && !!m.project && legacyEventPageAllowed(m);
  const inscriptions = !!e.registrations && (e.registrations.form || e.registrations.can_open);
  if (!creer && !inscriptions) return null;
  return (
    <section aria-labelledby="event-extras-title" className="flex flex-col gap-2" data-testid="event-extras">
      <h2 id="event-extras-title" className="sr-only">
        Page et inscriptions
      </h2>
      {creer && <PageDeLEvenement m={m} feedback={feedback} />}
      {inscriptions && <Inscriptions m={m} feedback={feedback} />}
    </section>
  );
}

// The logistics of an Academy activity (v1 `_details`), under the facts.
export function EventLogistics({ m }: { m: MeetingPage }) {
  const l = m.event.logistics;
  if (!l) return null;
  return (
    <section aria-labelledby="event-logistics-title" className="flex flex-col gap-3">
      <h2 id="event-logistics-title" className={titreSection}>
        Logistique
      </h2>
      <dl className="m-0 flex flex-col gap-3.5" data-testid="event-logistics">
        {l.meeting_point && <Fait label="Point de rendez-vous">{l.meeting_point}</Fait>}
        {l.day_program_html && (
          <Fait label="Déroulé de la journée">
            <RichText html={l.day_program_html} />
          </Fait>
        )}
        {l.accommodation_html && (
          <Fait label="Hébergement">
            <RichText html={l.accommodation_html} />
          </Fait>
        )}
        {l.meals_html && (
          <Fait label="Repas">
            <RichText html={l.meals_html} />
          </Fait>
        )}
        {l.packing_list.length > 0 && (
          <Fait label="À emporter">
            <ul className="m-0 list-disc pl-5">
              {l.packing_list.map((item, i) => (
                <li key={i}>{item}</li>
              ))}
            </ul>
          </Fait>
        )}
        {l.facilitators.length > 0 && <Fait label="Animateurs">{l.facilitators.join(", ")}</Fait>}
      </dl>
    </section>
  );
}

function Fait({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="grid grid-cols-1 gap-0.5 sm:grid-cols-[10rem_1fr] sm:items-baseline sm:gap-x-6">
      <dt className="font-semibold text-encre-douce">{label}</dt>
      <dd className="m-0 min-w-0 break-words text-encre [overflow-wrap:anywhere]">{children}</dd>
    </div>
  );
}

export function PageDeLEvenement({ m, feedback, sansEtiquette = false }: { m: MeetingPage; feedback: Feedback; sansEtiquette?: boolean }) {
  const creer = useCreateEventPage(m.id);
  const naviguer = useNavigate();
  const e = m.event;
  if (e.page) {
    if (!legacyEventPageAllowed(m)) return null;
    return (
      <div data-testid="event-page">
        <p className="m-0 flex flex-wrap items-center gap-x-2 text-encre">
          {!sansEtiquette && <span className="font-bold">Page de l'événement :</span>}
          <Link to={e.page.url.replace(/^\/app/, "")} className={`${lien} [overflow-wrap:anywhere]`} data-testid="event-page-open">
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
  if (sansEtiquette) return null;
  if (!e.can_create_page || !m.project || !legacyEventPageAllowed(m)) return null;
  const projet = m.project.id;
  return (
    <div>
      <button
        type="button"
        aria-disabled={creer.isPending || undefined}
        onClick={() => {
          if (creer.isPending) return;
          feedback.clear();
          creer.mutate(undefined, {
            onSuccess: (page) => void naviguer(`/projets/${projet}/documents/document/${page.id}/modifier`),
            onError: feedback.fail,
          });
        }}
        className={secondaire}
        data-testid="event-page-create"
      >
        {creer.isPending ? "Création de la page…" : "Créer la page de l'événement"}
      </button>
    </div>
  );
}

// Status strip when public registrations are enabled (API only sends form:true
// then); « Ouvrir » only when no form exists yet (composer owns re-enable).
function Inscriptions({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const ouvrir = useOpenRegistrations(m.id);
  const naviguer = useNavigate();
  const r = m.event.registrations;
  if (!r) return null;
  if (!r.form) {
    if (!r.can_open) return null;
    return (
      <div>
        <button
          type="button"
          aria-disabled={ouvrir.isPending || undefined}
          onClick={() => {
            if (ouvrir.isPending) return;
            feedback.clear();
            ouvrir.mutate(undefined, {
              onSuccess: () => void naviguer(`/events/${m.id}/registrations`),
              onError: feedback.fail,
            });
          }}
          className={secondaire}
          data-testid="event-registrations-open"
        >
          {ouvrir.isPending ? "Ouverture…" : "Ouvrir les inscriptions publiques"}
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
      <Link to={r.url.replace(/^\/app/, "")} className={lien} data-testid="event-registrations-link">
        Voir les inscriptions
      </Link>
    </div>
  );
}
