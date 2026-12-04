import { Link, useNavigate } from "react-router";
import { useCreateEventPage, useOpenRegistrations, type MeetingPage } from "../../api/meetings";
import { bouton, focus } from "../academy/CadreAcademy";
import type { Feedback } from "./Common";

// The rest of the v1 event screen (`_details` and `_menu`), for an event as for a
// meeting: « Ajouter à mon agenda (.ics) », the Google Calendar sync state, the
// event's page (open it, or create it when one writes in the project), and the
// public registrations, shown only to who writes in the project (#226): their
// state and count with the check-in page, or « Ouvrir les inscriptions publiques ».

const lien = `inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`;

const TEINTE: Record<string, string> = { synced: "text-feuille-700", failed: "text-danger-700", pending: "text-loam-600" };

export function EventExtras({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const e = m.event;
  const google = e.google_sync;
  return (
    <section aria-labelledby="event-extras-title" className="flex flex-col gap-3" data-testid="event-extras">
      <h2 id="event-extras-title" className="sr-only">
        Agenda, page et inscriptions
      </h2>
      <div className="flex flex-wrap items-center gap-x-5 gap-y-1">
        <a href={e.ics_url} className={lien} data-testid="event-ics">
          Ajouter à mon agenda (.ics)
        </a>
        {google && (
          <span className={`text-sm ${TEINTE[google.state] ?? TEINTE.pending}`} data-testid="event-google-sync">
            <span className="font-bold text-loam-800">Google Agenda : </span>
            {google.label}
            {google.url && (
              <>
                {" · "}
                <a href={google.url} target="_blank" rel="noopener noreferrer" className={lien}>
                  Voir dans Google<span className="sr-only"> (nouvel onglet)</span>
                </a>
              </>
            )}
          </span>
        )}
        <PageDeLEvenement m={m} feedback={feedback} />
      </div>
      {e.registrations && <Inscriptions m={m} feedback={feedback} />}
    </section>
  );
}

function PageDeLEvenement({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const creer = useCreateEventPage(m.id);
  const naviguer = useNavigate();
  const e = m.event;
  if (e.page) {
    return (
      <Link to={e.page.url.replace(/^\/app/, "")} className={lien} data-testid="event-page-open">
        Ouvrir la page de l'événement
      </Link>
    );
  }
  if (!e.can_create_page || !m.project) return null;
  const projet = m.project.id;
  return (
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
      className={`${bouton} border border-loam-900/15 bg-white text-loam-800`}
      data-testid="event-page-create"
    >
      {creer.isPending ? "Création de la page…" : "Créer la page de l'événement"}
    </button>
  );
}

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
          className={`${bouton} border border-loam-900/15 bg-white text-loam-800`}
          data-testid="event-registrations-open"
        >
          {ouvrir.isPending ? "Ouverture…" : "Ouvrir les inscriptions publiques"}
        </button>
      </div>
    );
  }
  return (
    <div className="flex flex-wrap items-center gap-x-4 gap-y-1 rounded-xl bg-loam-50 px-4 py-2" data-testid="event-registrations">
      <span className="font-bold text-loam-800">Inscriptions publiques</span>
      <span className="text-sm text-loam-700">
        {r.status_label} · {r.count === 0 ? "aucune inscription" : r.count === 1 ? "1 inscription" : `${r.count} inscriptions`}
      </span>
      <Link to={r.url.replace(/^\/app/, "")} className={lien} data-testid="event-registrations-link">
        Voir les inscriptions
      </Link>
    </div>
  );
}
