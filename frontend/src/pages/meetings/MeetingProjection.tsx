import { useEffect } from "react";
import { useParams } from "react-router";
import { BandeauPriseIdentite } from "../../app/BandeauPriseIdentite";
import { useMe } from "../../api/me";
import { useMeeting, type MeetingPage } from "../../api/meetings";
import { minutesLabel, minutesSince, RunningSince } from "./MeetingClock";

// Le mur de projection d'une réunion physique, après la v1 `projections#show` :
// la même réunion, lue de l'autre bout de la salle. Le point courant en très
// grand, le temps écoulé, la suite de l'ordre du jour et les actions posées, et
// rien d'autre : pas de barre ni de fil, un écran projeté ne se clique pas.
// Lecture pure, sous la même frontière que la fiche ; la page se relit seule.

const plain = (html: string | null) => (html ? new DOMParser().parseFromString(html, "text/html").body.textContent?.replace(/\s+/g, " ").trim() ?? "" : "");
const coupe = (texte: string, max: number) => (texte.length > max ? `${texte.slice(0, max - 1).trimEnd()}…` : texte);

// Le mur vit hors de la coque de l'app : pendant une prise d'identité, le
// bandeau permanent s'y pose quand même (v1 `shared/_impersonation_banner`).
function Prise() {
  const me = useMe();
  return me.data?.impersonation ? <BandeauPriseIdentite prise={me.data.impersonation} /> : null;
}

export function MeetingProjection() {
  const { id } = useParams();
  const q = useMeeting(id, true);
  const m = q.data;
  if (!m) {
    const status = (q.error as { status?: number } | null)?.status;
    return (
      <main className="mx-auto flex min-h-dvh max-w-6xl flex-col justify-center px-8 py-8">
        <Prise />
        <p role={q.error ? "alert" : "status"} className="m-0 text-3xl text-texte-discret">
          {status === 404 || status === 403 ? "Cette réunion est introuvable, ou tu n'y as pas accès." : q.error ? "Impossible de charger la réunion." : "Chargement…"}
        </p>
      </main>
    );
  }
  if (!m.meeting_mode)
    return (
      <main className="mx-auto flex min-h-dvh max-w-6xl flex-col justify-center px-8 py-8">
        <Prise />
        <p className="m-0 text-3xl text-texte-discret" data-testid="projection-not-meeting">
          Cet événement n'est pas une réunion : il n'y a rien à projeter.
        </p>
      </main>
    );
  return <Wall m={m} />;
}

function Wall({ m }: { m: MeetingPage }) {
  useEffect(() => {
    document.title = `${m.title} : Mode projection`;
  }, [m.title]);
  const running = m.status === "running";
  const points = m.agenda.filter((a) => a.kind === "point");
  const courant = running ? (m.agenda.find((a) => a.state === "current") ?? null) : null;
  const rang = courant ? m.agenda.indexOf(courant) : -1;
  const suite = (courant ? m.agenda.slice(rang + 1) : m.agenda).slice(0, 5);
  const note = courant?.kind === "point" ? coupe(plain(courant.note_html), 220) : "";
  const actions = m.actions.slice(-5);
  return (
    <main className="mx-auto flex min-h-dvh max-w-6xl flex-col px-8 py-8" data-testid="meeting-projection">
      <Prise />
      <header className="flex flex-wrap items-baseline justify-between gap-x-8 gap-y-2 border-b border-encre/10 pb-5">
        <h1 className="m-0 text-3xl font-semibold tracking-tight text-encre md:text-4xl" data-testid="projection-title">
          {m.title}
        </h1>
        {running && m.started_at ? (
          <p className="m-0 text-2xl font-medium text-texte-discret md:text-3xl" data-testid="projection-elapsed">
            <RunningSince since={m.started_at} planned={null} />
          </p>
        ) : m.status === "ended" ? (
          <p className="m-0 text-2xl font-medium text-texte-discret md:text-3xl" data-testid="projection-ended">
            Réunion terminée
          </p>
        ) : (
          <p className="m-0 text-2xl font-medium text-texte-discret md:text-3xl" data-testid="projection-upcoming">
            Pas encore commencée
          </p>
        )}
      </header>

      <section aria-label="Point en cours" className="flex flex-1 flex-col justify-center py-10" data-testid="projection-current">
        {courant ? (
          <>
            <p className="m-0 text-2xl font-semibold uppercase tracking-wide text-texte-discret md:text-3xl" data-testid="projection-position">
              {courant.kind === "pause" ? "Pause" : `Point ${points.indexOf(courant) + 1} sur ${points.length}`}
              {courant.current_since && <span className="ml-4 normal-case">{minutesLabel(minutesSince(courant.current_since))}{courant.duration_minutes ? ` / ${minutesLabel(courant.duration_minutes, true)}` : ""}</span>}
            </p>
            <p className="m-0 mt-4 text-6xl font-semibold leading-tight tracking-tight text-encre md:text-8xl" data-testid="projection-current-title">
              {courant.title}
            </p>
            {courant.kind === "point" && courant.owner && <p className="m-0 mt-4 text-3xl text-texte-discret">{courant.owner}</p>}
            {courant.kind === "point" && courant.description_html && (
              <div className="mt-8 max-w-5xl text-3xl leading-snug text-encre-douce md:text-4xl" data-testid="projection-current-description" dangerouslySetInnerHTML={{ __html: courant.description_html }} />
            )}
            {note && (
              <p className="m-0 mt-8 max-w-5xl text-3xl leading-snug text-texte-discret md:text-4xl" data-testid="projection-current-note">
                {note}
              </p>
            )}
          </>
        ) : (
          <p className="m-0 text-4xl font-semibold leading-tight tracking-tight text-texte-discret md:text-6xl" data-testid="projection-no-current">
            {m.status === "ended" ? "Réunion terminée" : "Aucun point en cours"}
          </p>
        )}
      </section>

      <div className="grid gap-10 border-t border-encre/10 pt-6 lg:grid-cols-2">
        <section aria-labelledby="projection-suite" data-testid="projection-agenda">
          <h2 id="projection-suite" className="m-0 text-xl font-semibold uppercase tracking-wide text-texte-discret">
            Ensuite
          </h2>
          <ol className="m-0 mt-3 flex list-none flex-col gap-2 p-0 text-2xl md:text-3xl">
            {suite.map((a) => (
              <li
                key={a.id}
                className={`flex items-baseline justify-between gap-6 ${a.kind === "pause" ? "italic text-texte-discret" : a.state === "covered" ? "text-texte-discret line-through" : "text-encre"}`}
                data-testid="projection-agenda-item"
                data-covered={a.state === "covered"}
              >
                <span>{a.title}</span>
                {a.duration_minutes != null && <span className="flex-none text-texte-discret">{minutesLabel(a.duration_minutes, true)}</span>}
              </li>
            ))}
            {suite.length === 0 && (
              <li className="text-texte-discret" data-testid="projection-agenda-empty">
                Plus rien après ce point
              </li>
            )}
          </ol>
        </section>
        <section aria-labelledby="projection-actions" data-testid="projection-actions">
          <h2 id="projection-actions" className="m-0 text-xl font-semibold uppercase tracking-wide text-texte-discret">
            Actions
          </h2>
          <ol className="m-0 mt-3 flex list-none flex-col gap-2 p-0 text-2xl md:text-3xl">
            {actions.map((a) => (
              <li key={a.id} className="flex items-baseline gap-4 text-encre" data-testid="projection-action">
                <span className="flex-none text-ton-succes" aria-hidden="true">
                  •
                </span>
                <span>
                  {a.body}
                  {a.assignees.length > 0 && <span className="text-texte-discret"> ({a.assignees.join(", ")})</span>}
                </span>
              </li>
            ))}
            {actions.length === 0 && (
              <li className="text-texte-discret" data-testid="projection-actions-empty">
                Aucune action pour l'instant
              </li>
            )}
          </ol>
        </section>
      </div>
    </main>
  );
}
