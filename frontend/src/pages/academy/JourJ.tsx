import { useId, useRef, useState } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useBasculer, useJourJ, type PageJourJ, type PersonneJourJ } from "../../api/academyPresences";
import { EnteteSession } from "./EnteteSession";
import { FilSession, jourLong, jourSeance, messageRefus } from "./Presences";

// Le Jour J d'une session Academy, d'après l'écran v1
// `/participant_lists/:id/day_of` et le panneau sombre de la maquette
// « AcademyParticipants ». Pensé pour un téléphone tenu d'une main, sur place :
// la séance, le compteur d'arrivées, une grande ligne par personne qu'on coche
// d'un pouce (avec ses remarques : un régime, une allergie), puis « Écrire au
// groupe » et les formateur·rices à joindre. Une ligne cochée ici l'est aussi
// dans la matrice des présences : c'est la même bascule. La v1 n'a pas d'état
// « Excusé·e » ; l'écran n'en invente pas.

const focusClair = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white";
const focus = "focus-visible:outline-2 focus-visible:outline-brand-600";
const bouton = `inline-flex min-h-11 items-center justify-center gap-2 rounded-full px-4 text-[15px] font-bold no-underline`;

export function JourJ() {
  const { id } = useParams();
  const [params] = useSearchParams();
  const page = useJourJ(id, params.get("seance"));
  const introuvable = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-[1280px] flex-col gap-4">
      <FilSession id={id} nom={page.data?.session.nom} page="Jour J" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-loam-500">
          Chargement du Jour J…
        </p>
      ) : introuvable || !page.data ? (
        page.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le Jour J.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${bouton} bg-brand-600 text-white ${focus}`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-loam-700">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <EnteteSession entete={page.data.entete} actif="attendance" jourJ={false} />
          <Panneau page={page.data} id={id} />
        </>
      )}
    </div>
  );
}

function Panneau({ page, id }: { page: PageJourJ; id: string | undefined }) {
  const s = page.seance;
  const lieuEtHeure = s ? [jourLong(s.jour), s.heure, s.lieu].filter(Boolean).join(" · ") : null;
  const total = page.personnes.length;
  const [recherche, setRecherche] = useState("");
  const idRecherche = useId();
  const filtre = recherche.trim().toLocaleLowerCase("fr");
  const visibles = filtre ? page.personnes.filter((p) => p.nom.toLocaleLowerCase("fr").includes(filtre)) : page.personnes;
  // Changer de séance se dit : la liste a changé sous le doigt.
  const [seanceAnnoncee, setSeanceAnnoncee] = useState(s?.id ?? null);
  const [annonceSeance, setAnnonceSeance] = useState("");
  if ((s?.id ?? null) !== seanceAnnoncee) {
    setSeanceAnnoncee(s?.id ?? null);
    setAnnonceSeance(s ? `Séance du ${jourLong(s.jour)} : ${page.arrives} sur ${total} arrivé·es.` : "");
  }

  return (
    <section aria-labelledby="titre-jour-j" className="mx-auto flex w-full max-w-xl flex-col gap-5 rounded-[22px] bg-encre p-4 text-white sm:p-6" data-testid="jour-j">
      <header className="flex flex-col gap-1">
        <h2 id="titre-jour-j" className="m-0 self-start rounded-full bg-brand-600 px-3 py-1 text-sm font-bold uppercase tracking-[0.13em]">
          Jour J
        </h2>
        {lieuEtHeure && (
          <p className="m-0 text-white/75" data-testid="seance">
            {lieuEtHeure}
          </p>
        )}
      </header>

      <p role="status" className="sr-only">
        {annonceSeance}
      </p>

      {page.seances.length > 1 && (
        <nav aria-label="Séances" className="-mx-1 flex gap-2 overflow-x-auto px-1 pb-1">
          {page.seances.map((x) => {
            const actuelle = x.id === s?.id;
            return (
              <Link
                key={x.id}
                to={`?seance=${x.id}`}
                replace
                aria-current={actuelle ? "page" : undefined}
                className={`inline-flex min-h-11 flex-none items-center rounded-full px-4 text-sm font-semibold no-underline ${focusClair} ${
                  actuelle ? "bg-white text-encre" : "bg-white/10 text-white hover:bg-white/20"
                }`}
              >
                {jourSeance(x.jour)}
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
              {page.arrives} / {total} <span className="text-base font-semibold text-white/75">arrivé·es</span>
            </p>
            {page.session.lecture && <span className="text-sm text-white/75">Lecture seule</span>}
          </div>

          {total === 0 ? (
            <p className="m-0 rounded-xl bg-white/10 px-4 py-6 text-center">Personne n'est encore inscrit·e à cette session.</p>
          ) : (
            <>
              {total > 8 && (
                <div className="flex flex-col gap-1">
                  <label htmlFor={idRecherche} className="text-sm font-semibold text-white/80">
                    Chercher un nom
                  </label>
                  <input
                    id={idRecherche}
                    type="search"
                    value={recherche}
                    onChange={(e) => setRecherche(e.target.value)}
                    autoComplete="off"
                    className={`min-h-11 rounded-xl border-0 bg-white px-3 text-[15px] text-encre ${focusClair}`}
                  />
                  <p role="status" className="m-0 text-sm text-white/75">
                    {filtre ? (visibles.length === 0 ? "Aucun nom ne correspond." : visibles.length === 1 ? "1 personne trouvée." : `${visibles.length} personnes trouvées.`) : ""}
                  </p>
                </div>
              )}
              <Personnes page={page} visibles={visibles} id={id} />
            </>
          )}
        </>
      )}

      {page.ecrire_au_groupe.length > 0 && (
        <a
          href={`mailto:?bcc=${encodeURIComponent(page.ecrire_au_groupe.join(","))}&subject=${encodeURIComponent(page.session.nom)}`}
          className={`${bouton} w-full bg-brand-600 text-white hover:bg-brand-700 ${focusClair}`}
        >
          {page.ecrire_au_groupe.length === 1 ? "Écrire au groupe (1 personne)" : `Écrire au groupe (${page.ecrire_au_groupe.length} personnes)`}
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
                    <a href={`tel:${f.telephone.replace(/[^\d+]/g, "")}`} aria-label={`Appeler ${f.nom}, ${f.telephone}`} className={`${bouton} bg-white/10 text-sm text-white hover:bg-white/20 ${focusClair}`}>
                      {f.telephone}
                    </a>
                  )}
                  {f.email && (
                    <a href={`mailto:${f.email}`} aria-label={`Écrire à ${f.nom}`} className={`${bouton} bg-white/10 text-sm text-white hover:bg-white/20 ${focusClair}`}>
                      E-mail
                    </a>
                  )}
                </span>
              </li>
            ))}
          </ul>
        </div>
      )}

      <Link to={`/academy/sessions/${id}/presences`} className={`inline-flex min-h-11 items-center self-center text-sm font-semibold text-white/80 underline ${focusClair}`}>
        Voir toutes les présences
      </Link>
    </section>
  );
}

function Personnes({ page, visibles, id }: { page: PageJourJ; visibles: PersonneJourJ[]; id: string | undefined }) {
  const basculer = useBasculer(page.session.id, id);
  const [annonce, setAnnonce] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const enCours = useRef(new Set<number>());
  const seance = page.seance!;

  const cocher = (p: PersonneJourJ) => {
    if (enCours.current.has(p.id)) return;
    enCours.current.add(p.id);
    setErreur(null);
    setAnnonce("");
    const arrive = !p.arrive;
    const arrives = page.arrives + (arrive ? 1 : -1);
    basculer.mutate(
      { seance: seance.id, participant: p.id },
      {
        onSuccess: () => setAnnonce(`${p.nom} : ${arrive ? "arrivé·e" : "attendu·e"}. ${arrives} sur ${page.personnes.length} arrivé·es.`),
        onError: (e) => setErreur(messageRefus(e)),
        onSettled: () => enCours.current.delete(p.id),
      },
    );
  };

  return (
    <>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {erreur && (
        <p role="alert" className="m-0 rounded-xl bg-danger-50 px-3 py-2 text-sm font-semibold text-danger-700">
          {erreur}
        </p>
      )}
      {visibles.length === 0 ? (
        <p className="m-0 text-white/75" aria-hidden="true">
          Personne ne porte ce nom parmi les inscrit·es.
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="personnes">
          {visibles.map((p) => {
            const contenu = (
              <>
                <span
                  aria-hidden="true"
                  className={`flex h-10 w-10 flex-none items-center justify-center rounded-full text-lg font-bold ${p.arrive ? "bg-feuille-500 text-white" : "text-white/40 ring-2 ring-inset ring-white/30"}`}
                >
                  ✓
                </span>
                <span className="min-w-0 flex-1 text-left">
                  <span className="block break-words font-bold">{p.nom}</span>
                  {p.remarques && (
                    <span className="mt-0.5 block text-sm text-humus-200">
                      <span className="sr-only">, </span>
                      {p.remarques}
                    </span>
                  )}
                </span>
                <span aria-hidden="true" className={`flex-none text-sm font-semibold ${p.arrive ? "text-feuille-200" : "text-white/60"}`}>{p.arrive ? "Arrivé·e" : "Attendu·e"}</span>
              </>
            );
            const ligne = `flex min-h-14 w-full items-center gap-3 rounded-xl px-3 py-3 ${p.arrive ? "bg-feuille-700/40" : "bg-white/10"}`;
            return (
              <li key={p.id} data-testid="personne" data-arrive={p.arrive}>
                {page.session.lecture ? (
                  <div className={ligne}>{contenu}</div>
                ) : (
                  <button type="button" aria-pressed={p.arrive} onClick={() => cocher(p)} className={`${ligne} text-white transition hover:bg-white/15 ${focusClair}`}>
                    {contenu}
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
