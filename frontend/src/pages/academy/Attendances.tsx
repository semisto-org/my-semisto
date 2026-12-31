import { useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { Breadcrumb, TextLink } from "../../ui/Navigation";
import { SessionHeader } from "./SessionHeader";
import { useToggle, useAttendances, type PresenceState, type AttendancePage, type PresenceClassSession } from "../../api/academyAttendances";

// Les présences d'une session Academy, d'après l'écran v1
// `/participant_lists/:id/attendance` : une ligne par inscription, une colonne
// par séance datée (sans les séances annulées), une case à trois états,
// présent·e, absent·e, pas encore saisi. Un clic bascule la case par le point
// existant (nouvelle → présent·e, sinon présent·e ⇄ absent·e). Qui ne fait que
// lire voit la grille sans pouvoir la changer.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
const cardClass = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";

export const STATE_LABEL: Record<PresenceState, string> = { present: "Présent·e", absent: "Absent·e", unmarked: "Non renseigné" };
const GLYPH: Record<PresenceState, string> = { present: "✓", absent: "✗", unmarked: "·" };
const TINT: Record<PresenceState, string> = {
  present: "bg-tuile-pousse text-ton-succes ring-ton-succes/30 hover:bg-tuile-pousse/70",
  absent: "bg-tuile-lavande text-prune ring-prune/40 hover:bg-tuile-lavande",
  unmarked: "bg-fond-vide text-texte-discret ring-encre/10 hover:bg-survol-liste hover:text-encre-douce",
};

// Une date de séance (AAAA-MM-JJ, déjà dans le fuseau du hub) : « 9 janv. ».
export function classSessionDay(day: string): string {
  return new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: "UTC" }).format(new Date(`${day}T12:00:00Z`));
}

// « samedi 9 janvier », French keeps weekdays lowercase.
export function longDay(day: string): string {
  return new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long", timeZone: "UTC" }).format(new Date(`${day}T12:00:00Z`));
}

export function refusalMessage(e: unknown): string {
  if (e instanceof ApiError) {
    if (e.code === "read_only_project") return "Tu ne fais que lire cette session : les présences ne se changent pas d'ici.";
    if (e.status === 404) return "Cette séance ou cette inscription est introuvable, ou tu n'y as pas accès.";
  }
  return "La présence n'a pas été enregistrée. Réessaie dans un instant.";
}

// Above a tab of the session, one way back: Academy (the header below names the session and the tab).
// A page under a tab (`parent`: Réglages › Prix) or without that header (`full`: a registration) says where it stands.
export function SessionThread({ id, nom: name, page, parent, full = false }: { id: string | undefined; nom: string | undefined; page: string; parent?: { libelle: string; to: string }; full?: boolean }) {
  if (!parent && !full) {
    return (
      <nav aria-label="Fil d'Ariane" className="text-sm">
        <TextLink to="/academy" className="inline-flex min-h-11 items-center">
          Academy
        </TextLink>
      </nav>
    );
  }
  return (
    <Breadcrumb
      items={[
        { libelle: "Academy", to: "/academy" },
        ...(name
          ? [
              { libelle: name, to: `/academy/sessions/${id}${full ? "" : "/overview"}` },
              ...(parent ? [{ libelle: parent.libelle, to: parent.to }] : []),
              { libelle: page },
            ]
          : []),
      ]}
    />
  );
}

export function Attendances() {
  const { id } = useParams();
  const page = useAttendances(id);
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <SessionThread id={id} nom={page.data?.session.nom} page="Présences" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des présences…
        </p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger les présences.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <SessionHeader entete={page.data.entete} actif="attendance" />
          <Grid page={page.data} id={id} />
        </>
      )}
    </div>
  );
}

function Grid({ page, id }: { page: AttendancePage; id: string | undefined }) {
  const toggle = useToggle(page.session.id, id);
  const [announcement, setAnnouncement] = useState("");
  const [error, setError] = useState<string | null>(null);
  const inProgress = useRef(new Set<string>());
  const reading = page.session.lecture;
  const empty = page.participants.length === 0 || page.class_sessions.length === 0;

  const click = (s: PresenceClassSession, p: AttendancePage["participants"][number], state: PresenceState) => {
    const key = `${s.id}-${p.id}`;
    if (inProgress.current.has(key)) return;
    inProgress.current.add(key);
    setError(null);
    setAnnouncement("");
    const next: PresenceState = state === "present" ? "absent" : "present";
    toggle.mutate(
      { seance: s.id, participant: p.id },
      {
        onSuccess: () => setAnnouncement(`${p.nom}, ${classSessionDay(s.jour)}${s.heure ? ` ${s.heure}` : ""} : ${STATE_LABEL[next]}.`),
        onError: (e) => setError(refusalMessage(e)),
        onSettled: () => inProgress.current.delete(key),
      },
    );
  };

  return (
    <section aria-labelledby="titre-presences" className={`${cardClass} flex min-w-0 flex-col gap-4 p-5 sm:p-6`}>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div className="min-w-0">
          <h2 id="titre-presences" className="m-0 text-xl font-extrabold text-encre">
            Présences
          </h2>
          <p className="m-0 mt-1 text-sm text-texte-discret">
            {reading
              ? "Qui était là, séance par séance. Tu ne fais que lire cette session."
              : "Qui était là, séance par séance. Une case se bascule d'un clic : présent·e, absent·e, ou pas encore saisi."}
          </p>
        </div>
        {page.class_sessions.length > 0 && (
          <Link to={`/academy/sessions/${id}/day-of`} className={`${buttonClass} bg-encre text-white`}>
            Jour J
          </Link>
        )}
      </div>

      {error && (
        <p role="alert" className="m-0 text-sm font-semibold text-alerte">
          {error}
        </p>
      )}

      {empty ? (
        <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret" data-testid="presences-vide">
          Il faut au moins un participant et une séance planifiée pour saisir les présences.
        </p>
      ) : (
        <>
          {/* Les trois états : « absent·e » et « pas encore saisi » ne sont pas la même chose. */}
          <ul className="m-0 flex list-none flex-wrap items-center gap-4 p-0 text-sm text-texte-discret" aria-label="Légende" data-testid="legende">
            {(["present", "absent", "unmarked"] as const).map((e) => (
              <li key={e} className="inline-flex items-center gap-1.5">
                <span aria-hidden="true" className={`inline-flex h-6 w-6 items-center justify-center rounded-md font-semibold ring-1 ring-inset ${TINT[e]}`}>
                  {GLYPH[e]}
                </span>
                {STATE_LABEL[e]}
              </li>
            ))}
          </ul>

          <div className="overflow-x-auto rounded-xl border border-encre/10" tabIndex={0} role="region" aria-label="Grille des présences, défilable">
            <table className="min-w-full border-collapse text-sm" data-testid="grille">
              <caption className="sr-only">Présences par participant et par séance</caption>
              <thead>
                <tr className="border-b border-encre/10 text-texte-discret">
                  <th scope="col" className="sticky left-0 z-10 bg-white px-3 py-2.5 text-left font-semibold">
                    Participant·e
                  </th>
                  {page.class_sessions.map((s) => (
                    <th key={s.id} scope="col" className="whitespace-nowrap px-1 py-2.5 text-center font-semibold" data-testid="colonne-seance">
                      <span className="block text-encre-douce">{classSessionDay(s.jour)}</span>
                      {s.heure && <span className="block text-xs font-normal text-texte-discret">{s.heure}</span>}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {page.participants.map((p) => (
                  <tr key={p.id} className="border-b border-encre/7 last:border-0">
                    <th scope="row" className="sticky left-0 z-10 max-w-[45vw] bg-white px-3 py-1 text-left font-semibold text-encre sm:max-w-none">
                      <span className="block break-words">{p.nom}</span>
                    </th>
                    {page.class_sessions.map((s, i) => {
                      const state = p.checkboxes[i] ?? "unmarked";
                      const name = `${p.nom}, ${classSessionDay(s.jour)}${s.heure ? ` ${s.heure}` : ""} : ${STATE_LABEL[state]}`;
                      return (
                        <td key={s.id} className="px-1 py-1 text-center align-middle" data-testid="case" data-condition={state}>
                          {reading ? (
                            <span role="img" aria-label={name} className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-base font-semibold ring-1 ring-inset ${TINT[state]}`}>
                              <span aria-hidden="true">{GLYPH[state]}</span>
                            </span>
                          ) : (
                            <button
                              type="button"
                              aria-label={name}
                              onClick={() => click(s, p, state)}
                              className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-base font-semibold ring-1 ring-inset transition ${TINT[state]} ${focus}`}
                            >
                              <span aria-hidden="true">{GLYPH[state]}</span>
                            </button>
                          )}
                        </td>
                      );
                    })}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      )}

      <Link to={`/academy/sessions/${id}`} className={`inline-flex min-h-11 items-center self-start text-sm font-bold text-prune underline ${focus}`}>
        Retour à la session
      </Link>
    </section>
  );
}
