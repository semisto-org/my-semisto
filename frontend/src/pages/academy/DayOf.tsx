import { useId, useRef, useState } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useToggle, useDayOf, type DayOfPage, type DayOfPerson } from "../../api/academyAttendances";
import { SessionHeader } from "./SessionHeader";
import { SessionThread, longDay, classSessionDay, refusalMessage } from "./Attendances";

// Le Jour J d'une session Academy, d'après l'écran v1
// `/participant_lists/:id/day_of` et le panneau sombre de la maquette
// « AcademyParticipants ». Pensé pour un téléphone tenu d'une main, sur place :
// la séance, le compteur d'arrivées, une grande ligne par personne qu'on coche
// d'un pouce (avec ses remarques : un régime, une allergie), puis « Écrire au
// groupe » et les formateur·rices à joindre. Une ligne cochée ici l'est aussi
// dans la matrice des présences : c'est la même bascule. La v1 n'a pas d'état
// « Excusé·e » ; l'écran n'en invente pas.

const focusLight = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white";
const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-2 rounded-full px-4 text-[15px] font-bold no-underline`;

export function DayOf() {
  const { id } = useParams();
  const [params] = useSearchParams();
  const page = useDayOf(id, params.get("class"));
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-4">
      <SessionThread id={id} nom={page.data?.session.nom} page="Jour J" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du Jour J…
        </p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le Jour J.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white ${focus}`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <SessionHeader entete={page.data.entete} actif="attendance" jourJ={false} />
          <Panel page={page.data} id={id} />
        </>
      )}
    </div>
  );
}

function Panel({ page, id }: { page: DayOfPage; id: string | undefined }) {
  const s = page.seance;
  const venueAndHour = s ? [longDay(s.jour), s.heure, s.lieu].filter(Boolean).join(" · ") : null;
  const total = page.personnes.length;
  const [search, setSearch] = useState("");
  const searchId = useId();
  const filter = search.trim().toLocaleLowerCase("fr");
  const visible = filter ? page.personnes.filter((p) => p.nom.toLocaleLowerCase("fr").includes(filter)) : page.personnes;
  // Changer de séance se dit : la liste a changé sous le doigt.
  const [announcedClassSession, setAnnouncedClassSession] = useState(s?.id ?? null);
  const [classSessionAnnouncement, setClassSessionAnnouncement] = useState("");
  if ((s?.id ?? null) !== announcedClassSession) {
    setAnnouncedClassSession(s?.id ?? null);
    setClassSessionAnnouncement(s ? `Séance du ${longDay(s.jour)} : ${page.arrived} sur ${total} arrivé·es.` : "");
  }

  return (
    <section aria-labelledby="titre-jour-j" className="mx-auto flex w-full max-w-xl flex-col gap-5 rounded-[22px] bg-encre p-4 text-white sm:p-6" data-testid="jour-j">
      <header className="flex flex-col gap-1">
        <h2 id="titre-jour-j" className="m-0 self-start rounded-full bg-encre px-3 py-1 text-sm font-bold uppercase tracking-[0.13em]">
          Jour J
        </h2>
        {venueAndHour && (
          <p className="m-0 text-white/75" data-testid="seance">
            {venueAndHour}
          </p>
        )}
      </header>

      <p role="status" className="sr-only">
        {classSessionAnnouncement}
      </p>

      {page.class_sessions.length > 1 && (
        <nav aria-label="Séances" className="-mx-1 flex gap-2 overflow-x-auto px-1 pb-1">
          {page.class_sessions.map((x) => {
            const current = x.id === s?.id;
            return (
              <Link
                key={x.id}
                to={`?class=${x.id}`}
                replace
                aria-current={current ? "page" : undefined}
                className={`inline-flex min-h-11 flex-none items-center rounded-full px-4 text-sm font-semibold no-underline ${focusLight} ${
                  current ? "bg-white text-encre" : "bg-white/10 text-white hover:bg-white/20"
                }`}
              >
                {classSessionDay(x.jour)}
              </Link>
            );
          })}
        </nav>
      )}

      {!s ? (
        <p className="m-0 rounded-xl bg-white/10 px-4 py-6 text-center">Aucune séance n'est planifiée pour cette session.</p>
      ) : (
        <>
          <div className="flex flex-wrap items-baseline justify-between gap-2">
            <p className="m-0 text-2xl font-extrabold tabular-nums" data-testid="compteur">
              {page.arrived} / {total} <span className="text-base font-semibold text-white/75">arrivé·es</span>
            </p>
            {page.session.lecture && <span className="text-sm text-white/75">Lecture seule</span>}
          </div>

          {total === 0 ? (
            <p className="m-0 rounded-xl bg-white/10 px-4 py-6 text-center">Personne n'est encore inscrit·e à cette session.</p>
          ) : (
            <>
              {total > 8 && (
                <div className="flex flex-col gap-1">
                  <label htmlFor={searchId} className="text-sm font-semibold text-white/80">
                    Chercher un nom
                  </label>
                  <input
                    id={searchId}
                    type="search"
                    value={search}
                    onChange={(e) => setSearch(e.target.value)}
                    autoComplete="off"
                    className={`min-h-11 rounded-xl border-0 bg-white px-3 text-[15px] text-encre ${focusLight}`}
                  />
                  <p role="status" className="m-0 text-sm text-white/75">
                    {filter ? (visible.length === 0 ? "Aucun nom ne correspond." : visible.length === 1 ? "1 personne trouvée." : `${visible.length} personnes trouvées.`) : ""}
                  </p>
                </div>
              )}
              <People page={page} visible={visible} id={id} />
            </>
          )}
        </>
      )}

      {page.write_to_group.length > 0 && (
        <a
          href={`mailto:?bcc=${encodeURIComponent(page.write_to_group.join(","))}&subject=${encodeURIComponent(page.session.nom)}`}
          className={`${buttonClass} w-full bg-encre text-white hover:bg-encre-douce ${focusLight}`}
        >
          {page.write_to_group.length === 1 ? "Écrire au groupe (1 personne)" : `Écrire au groupe (${page.write_to_group.length} personnes)`}
        </a>
      )}

      {page.formateurs.length > 0 && (
        <div className="flex flex-col gap-2">
          <h2 className="m-0 text-sm font-bold uppercase tracking-wide text-white/75">Formateur·rices</h2>
          <ul className="m-0 flex list-none flex-col divide-y divide-white/10 p-0" data-testid="formateurs">
            {page.formateurs.map((f) => (
              <li key={f.id} className="flex flex-wrap items-center justify-between gap-2 py-2">
                <span className="min-w-0 break-words font-semibold">{f.nom}</span>
                <span className="flex flex-wrap gap-2">
                  {f.telephone && (
                    <a href={`tel:${f.telephone.replace(/[^\d+]/g, "")}`} aria-label={`Appeler ${f.nom}, ${f.telephone}`} className={`${buttonClass} bg-white/10 text-sm text-white hover:bg-white/20 ${focusLight}`}>
                      {f.telephone}
                    </a>
                  )}
                  {f.email && (
                    <a href={`mailto:${f.email}`} aria-label={`Écrire à ${f.nom}`} className={`${buttonClass} bg-white/10 text-sm text-white hover:bg-white/20 ${focusLight}`}>
                      E-mail
                    </a>
                  )}
                </span>
              </li>
            ))}
          </ul>
        </div>
      )}

      <Link to={`/academy/sessions/${id}/attendance`} className={`inline-flex min-h-11 items-center self-center text-sm font-semibold text-white/80 underline ${focusLight}`}>
        Voir toutes les présences
      </Link>
    </section>
  );
}

function People({ page, visible, id }: { page: DayOfPage; visible: DayOfPerson[]; id: string | undefined }) {
  const toggle = useToggle(page.session.id, id);
  const [announcement, setAnnouncement] = useState("");
  const [error, setError] = useState<string | null>(null);
  const inProgress = useRef(new Set<number>());
  const classSession = page.seance!;

  const check = (p: DayOfPerson) => {
    if (inProgress.current.has(p.id)) return;
    inProgress.current.add(p.id);
    setError(null);
    setAnnouncement("");
    const hasArrived = !p.arrived;
    const arrived = page.arrived + (hasArrived ? 1 : -1);
    toggle.mutate(
      { seance: classSession.id, participant: p.id },
      {
        onSuccess: () => setAnnouncement(`${p.nom} : ${hasArrived ? "arrivé·e" : "attendu·e"}. ${arrived} sur ${page.personnes.length} arrivé·es.`),
        onError: (e) => setError(refusalMessage(e)),
        onSettled: () => inProgress.current.delete(p.id),
      },
    );
  };

  return (
    <>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {error && (
        <p role="alert" className="m-0 rounded-xl bg-tuile-rose px-3 py-2 text-sm font-semibold text-ton-erreur">
          {error}
        </p>
      )}
      {visible.length === 0 ? (
        <p className="m-0 text-white/75" aria-hidden="true">
          Personne ne porte ce nom parmi les inscrit·es.
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="personnes">
          {visible.map((p) => {
            const content = (
              <>
                <span
                  aria-hidden="true"
                  className={`flex h-10 w-10 flex-none items-center justify-center rounded-full text-lg font-bold ${p.arrived ? "bg-ton-succes text-white" : "text-white/40 ring-2 ring-inset ring-white/30"}`}
                >
                  ✓
                </span>
                <span className="min-w-0 flex-1 text-left">
                  <span className="block break-words font-bold">{p.nom}</span>
                  {p.remarks && (
                    <span className="mt-0.5 block text-sm text-white/70">
                      <span className="sr-only">, </span>
                      {p.remarks}
                    </span>
                  )}
                </span>
                <span aria-hidden="true" className={`flex-none text-sm font-semibold ${p.arrived ? "text-tuile-pousse" : "text-white/60"}`}>{p.arrived ? "Arrivé·e" : "Attendu·e"}</span>
              </>
            );
            const row = `flex min-h-14 w-full items-center gap-3 rounded-xl px-3 py-3 ${p.arrived ? "bg-ton-succes/40" : "bg-white/10"}`;
            return (
              <li key={p.id} data-testid="personne" data-arrived={p.arrived}>
                {page.session.lecture ? (
                  <div className={row}>{content}</div>
                ) : (
                  <button type="button" aria-pressed={p.arrived} onClick={() => check(p)} className={`${row} text-white transition hover:bg-white/15 ${focusLight}`}>
                    {content}
                  </button>
                )}
              </li>
            );
          })}
        </ul>
      )}
    </>
  );
}
