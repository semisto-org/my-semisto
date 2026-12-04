import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { Link, useNavigate } from "react-router";
import {
  useCancelEvent,
  useCreateEventPage,
  useOpenRegistrations,
  useReinstateEvent,
  useResyncGoogle,
  type MeetingPage,
} from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { bouton, focus } from "../academy/CadreAcademy";
import { useRefocus, type Feedback } from "./Common";

// The rest of the v1 event screen (`_details` and `_menu`), for an event as for a
// meeting: « Ajouter à mon agenda (.ics) », the Google Calendar sync state and
// « Renvoyer vers Google Agenda » (organisers, hub sync on), the event's page
// (« Page de l'événement : <titre> » and its excerpt, or create it when one
// writes in the project), the public registrations, shown only to who writes in
// the project (#226), and « Annuler l'événement… » / « Rétablir l'événement »
// (v1 `_cancel_gesture`, the rights of Modifier, never on a series parent).

const lien = `inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`;
const secondaire = `${bouton} border border-loam-900/15 bg-white text-loam-800 aria-disabled:opacity-60`;
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-loam-400 bg-white px-3 text-[15px] text-loam-900 placeholder:text-loam-500 ${focus}`;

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
            {google.state === "failed" && (
              <span className="text-loam-600">
                {" "}
                {e.can_resync_google ? "Utilise « Renvoyer vers Google Agenda » pour réessayer." : "Un organisateur peut le renvoyer vers Google Agenda."}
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
        )}
      </div>
      <PageDeLEvenement m={m} feedback={feedback} />
      {e.registrations && <Inscriptions m={m} feedback={feedback} />}
      <Gestes m={m} feedback={feedback} />
    </section>
  );
}

// The logistics of an Academy activity (v1 `_details`), under the facts.
export function EventLogistics({ m }: { m: MeetingPage }) {
  const l = m.event.logistics;
  if (!l) return null;
  return (
    <section aria-labelledby="event-logistics-title" className="flex flex-col gap-3">
      <h2 id="event-logistics-title" className="m-0 text-xl font-extrabold text-loam-800">
        Logistique
      </h2>
      <dl className="m-0 grid gap-x-6 gap-y-3 sm:grid-cols-[max-content_1fr]" data-testid="event-logistics">
        {l.meeting_point && <Fait label="Point de rendez-vous">{l.meeting_point}</Fait>}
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
    <>
      <dt className="font-bold text-loam-800">{label}</dt>
      <dd className="m-0 min-w-0 break-words text-loam-800 [overflow-wrap:anywhere]">{children}</dd>
    </>
  );
}

function PageDeLEvenement({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const creer = useCreateEventPage(m.id);
  const naviguer = useNavigate();
  const e = m.event;
  if (e.page) {
    return (
      <div data-testid="event-page">
        <p className="m-0 flex flex-wrap items-center gap-x-2 text-loam-800">
          <span className="font-bold">Page de l'événement :</span>{" "}
          <Link to={e.page.url.replace(/^\/app/, "")} className={`${lien} [overflow-wrap:anywhere]`} data-testid="event-page-open">
            {e.page.title}
          </Link>
        </p>
        {e.page.excerpt && (
          <p className="m-0 text-sm text-loam-600 [overflow-wrap:anywhere]" data-testid="event-page-excerpt">
            {e.page.excerpt}
          </p>
        )}
      </div>
    );
  }
  if (!e.can_create_page || !m.project) return null;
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

// « Renvoyer vers Google Agenda », « Annuler l'événement… » (with an optional
// reason, 200 characters, like the v1 modal) and « Rétablir l'événement »
// (confirmed, like the v1 turbo_confirm). After a gesture the focus goes to the
// gesture that replaces it.
function Gestes({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const e = m.event;
  const annuler = useCancelEvent(m.id);
  const retablir = useReinstateEvent(m.id);
  const renvoyer = useResyncGoogle(m.id);
  const refocus = useRefocus();
  const [ouvert, setOuvert] = useState<"annuler" | "retablir" | null>(null);
  const [motif, setMotif] = useState("");
  const champMotif = useRef<HTMLInputElement>(null);
  const ident = useId();
  useEffect(() => {
    if (ouvert === "annuler") champMotif.current?.focus();
  }, [ouvert]);
  if (!e.can_cancel && !e.can_reinstate && !e.can_resync_google) return null;
  const fermer = (vers: string) => {
    setOuvert(null);
    refocus(vers);
  };
  const occupe = annuler.isPending || retablir.isPending;

  return (
    <div className="flex flex-col gap-2">
      <ul aria-label="Gestes sur l'événement" className="m-0 flex list-none flex-wrap items-center gap-2 p-0">
        {e.can_resync_google && (
          <li>
            <button
              type="button"
              aria-disabled={renvoyer.isPending || undefined}
              onClick={() => {
                if (renvoyer.isPending) return;
                feedback.clear();
                renvoyer.mutate(undefined, {
                  onSuccess: () => feedback.announce("L'événement a été renvoyé vers Google Agenda."),
                  onError: feedback.fail,
                });
              }}
              className={secondaire}
              data-testid="event-google-resync"
            >
              {renvoyer.isPending ? "Envoi vers Google…" : "Renvoyer vers Google Agenda"}
            </button>
          </li>
        )}
        {e.can_cancel && (
          <li>
            <button
              type="button"
              aria-expanded={ouvert === "annuler"}
              aria-controls={`${ident}-annuler`}
              onClick={() => setOuvert(ouvert === "annuler" ? null : "annuler")}
              className={secondaire}
              data-focus="event-cancel-open"
              data-testid="event-cancel-open"
            >
              Annuler l'événement…
            </button>
          </li>
        )}
        {e.can_reinstate && (
          <li>
            <button
              type="button"
              aria-expanded={ouvert === "retablir"}
              onClick={() => setOuvert(ouvert === "retablir" ? null : "retablir")}
              className={secondaire}
              data-focus="event-reinstate"
              data-testid="event-reinstate"
            >
              Rétablir l'événement
            </button>
          </li>
        )}
      </ul>

      {ouvert === "annuler" && e.can_cancel && (
        <form
          id={`${ident}-annuler`}
          aria-labelledby={`${ident}-annuler-titre`}
          className="flex max-w-md flex-col gap-3 rounded-xl border border-loam-200 bg-loam-50/80 p-4"
          data-testid="event-cancel-form"
          onKeyDown={(k) => {
            if (k.key === "Escape") {
              k.preventDefault();
              fermer("event-cancel-open");
            }
          }}
          onSubmit={(s) => {
            s.preventDefault();
            if (occupe) return;
            feedback.clear();
            annuler.mutate(motif, {
              onSuccess: () => {
                setOuvert(null);
                setMotif("");
                feedback.announce("L'événement est annulé. Les participants et les organisateurs sont prévenus.");
                refocus("event-reinstate");
              },
              onError: feedback.fail,
            });
          }}
        >
          <h3 id={`${ident}-annuler-titre`} className="m-0 text-base font-extrabold text-loam-900">
            Annuler cet événement ?
          </h3>
          <p className="m-0 text-sm text-loam-700">
            L'événement reste au calendrier, barré. Les rappels se taisent, les participants et les organisateurs sont prévenus. On peut le rétablir à tout moment.
          </p>
          <label className="flex flex-col gap-1">
            <span className="text-sm font-bold text-loam-800">Motif (facultatif)</span>
            <input
              ref={champMotif}
              value={motif}
              onChange={(c) => setMotif(c.target.value)}
              maxLength={200}
              autoComplete="off"
              placeholder="Reporté, trop peu d'inscrits, météo…"
              className={champ}
              data-testid="event-cancel-reason"
            />
          </label>
          <div className="flex flex-wrap gap-2">
            <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-brand-800 text-white aria-disabled:opacity-60`} data-testid="event-cancel-confirm">
              {annuler.isPending ? "Annulation…" : "Oui, annuler l'événement"}
            </button>
            <button type="button" onClick={() => fermer("event-cancel-open")} className={`${bouton} border border-loam-900/20 text-loam-900`}>
              Non, le garder
            </button>
          </div>
        </form>
      )}

      {ouvert === "retablir" && e.can_reinstate && (
        <ConfirmationEnLigne
          texte="Rétablir cet événement ? Les rappels repartiront."
          libelle="Rétablir l'événement"
          nommeeParLaQuestion
          envoi={retablir.isPending}
          testId="event-reinstate-confirm"
          onConfirmer={() => {
            feedback.clear();
            retablir.mutate(undefined, {
              onSuccess: () => {
                setOuvert(null);
                feedback.announce("L'événement est rétabli. Les rappels repartent.");
                refocus("event-cancel-open");
              },
              onError: feedback.fail,
            });
          }}
          libelleRetour="Ne pas rétablir"
          onAnnuler={() => fermer("event-reinstate")}
        />
      )}
    </div>
  );
}
