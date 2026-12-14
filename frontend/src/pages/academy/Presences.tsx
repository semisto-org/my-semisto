import { useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { EnteteSession } from "./EnteteSession";
import { useBasculer, usePresences, type EtatPresence, type PagePresences, type SeancePresence } from "../../api/academyPresences";

// Les présences d'une session Academy, d'après l'écran v1
// `/participant_lists/:id/attendance` : une ligne par inscription, une colonne
// par séance datée (sans les séances annulées), une case à trois états,
// présent·e, absent·e, pas encore saisi. Un clic bascule la case par le point
// existant (nouvelle → présent·e, sinon présent·e ⇄ absent·e). Qui ne fait que
// lire voit la grille sans pouvoir la changer.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold no-underline ${focus}`;
const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";

export const LIBELLE_ETAT: Record<EtatPresence, string> = { present: "Présent·e", absent: "Absent·e", unmarked: "Non renseigné" };
const GLYPHE: Record<EtatPresence, string> = { present: "✓", absent: "✗", unmarked: "·" };
const TEINTE: Record<EtatPresence, string> = {
  present: "bg-tuile-pousse text-ton-succes ring-ton-succes/30 hover:bg-tuile-pousse/70",
  absent: "bg-tuile-lavande text-prune ring-prune/40 hover:bg-tuile-lavande",
  unmarked: "bg-fond-vide text-texte-discret ring-encre/10 hover:bg-survol-liste hover:text-encre-douce",
};

// Une date de séance (AAAA-MM-JJ, déjà dans le fuseau du hub) : « 9 janv. ».
export function jourSeance(jour: string): string {
  return new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: "UTC" }).format(new Date(`${jour}T12:00:00Z`));
}

// « samedi 9 janvier » → « Samedi 9 janvier ».
export function jourLong(jour: string): string {
  const t = new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long", timeZone: "UTC" }).format(new Date(`${jour}T12:00:00Z`));
  return t.charAt(0).toUpperCase() + t.slice(1);
}

export function messageRefus(e: unknown): string {
  if (e instanceof ApiError) {
    if (e.code === "read_only_project") return "Tu ne fais que lire cette session : les présences ne se changent pas d'ici.";
    if (e.status === 404) return "Cette séance ou cette inscription est introuvable, ou tu n'y as pas accès.";
  }
  return "La présence n'a pas été enregistrée. Réessaie dans un instant.";
}

// `parent` : un onglet entre la session et la page (Aperçu › Nouvelle séance, Réglages › Prix).
export function FilSession({ id, nom, page, parent }: { id: string | undefined; nom: string | undefined; page: string; parent?: { libelle: string; vers: string } }) {
  return (
    <nav aria-label="Fil d'Ariane" className="text-sm text-texte-discret">
      <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
        <li>
          <Link to="/academy" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            Academy
          </Link>
        </li>
        {nom && (
          <>
            <li aria-hidden="true">›</li>
            <li className="min-w-0">
              <Link to={`/academy/sessions/${id}`} className={`inline-flex min-h-11 items-center break-words font-bold text-prune underline ${focus}`}>
                {nom}
              </Link>
            </li>
            {parent && (
              <>
                <li aria-hidden="true">›</li>
                <li>
                  <Link to={parent.vers} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                    {parent.libelle}
                  </Link>
                </li>
              </>
            )}
            <li aria-hidden="true">›</li>
            <li aria-current="page">{page}</li>
          </>
        )}
      </ol>
    </nav>
  );
}

export function Presences() {
  const { id } = useParams();
  const page = usePresences(id);
  const introuvable = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-[1280px] flex-col gap-6">
      <FilSession id={id} nom={page.data?.session.nom} page="Présences" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des présences…
        </p>
      ) : introuvable || !page.data ? (
        page.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger les présences.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <EnteteSession entete={page.data.entete} actif="attendance" />
          <Grille page={page.data} id={id} />
        </>
      )}
    </div>
  );
}

function Grille({ page, id }: { page: PagePresences; id: string | undefined }) {
  const basculer = useBasculer(page.session.id, id);
  const [annonce, setAnnonce] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const enCours = useRef(new Set<string>());
  const lecture = page.session.lecture;
  const vide = page.participants.length === 0 || page.seances.length === 0;

  const cliquer = (s: SeancePresence, p: PagePresences["participants"][number], etat: EtatPresence) => {
    const cle = `${s.id}-${p.id}`;
    if (enCours.current.has(cle)) return;
    enCours.current.add(cle);
    setErreur(null);
    setAnnonce("");
    const suivant: EtatPresence = etat === "present" ? "absent" : "present";
    basculer.mutate(
      { seance: s.id, participant: p.id },
      {
        onSuccess: () => setAnnonce(`${p.nom}, ${jourSeance(s.jour)}${s.heure ? ` ${s.heure}` : ""} : ${LIBELLE_ETAT[suivant]}.`),
        onError: (e) => setErreur(messageRefus(e)),
        onSettled: () => enCours.current.delete(cle),
      },
    );
  };

  return (
    <section aria-labelledby="titre-presences" className={`${carte} flex min-w-0 flex-col gap-4 p-5 sm:p-6`}>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div className="min-w-0">
          <h2 id="titre-presences" className="m-0 text-xl font-extrabold text-encre">
            Présences
          </h2>
          <p className="m-0 mt-1 text-sm text-texte-discret">
            {lecture
              ? "Qui était là, séance par séance. Tu ne fais que lire cette session."
              : "Qui était là, séance par séance. Une case se bascule d'un clic : présent·e, absent·e, ou pas encore saisi."}
          </p>
        </div>
        {page.seances.length > 0 && (
          <Link to={`/academy/sessions/${id}/jour-j`} className={`${bouton} bg-encre text-white`}>
            Jour J
          </Link>
        )}
      </div>

      {erreur && (
        <p role="alert" className="m-0 text-sm font-semibold text-alerte">
          {erreur}
        </p>
      )}

      {vide ? (
        <p className="m-0 rounded-xl border border-dashed border-encre/10 px-4 py-8 text-center text-sm text-texte-discret" data-testid="presences-vide">
          Il faut au moins un participant et une séance planifiée pour saisir les présences.
        </p>
      ) : (
        <>
          {/* Les trois états : « absent·e » et « pas encore saisi » ne sont pas la même chose. */}
          <ul className="m-0 flex list-none flex-wrap items-center gap-4 p-0 text-sm text-texte-discret" aria-label="Légende" data-testid="legende">
            {(["present", "absent", "unmarked"] as const).map((e) => (
              <li key={e} className="inline-flex items-center gap-1.5">
                <span aria-hidden="true" className={`inline-flex h-6 w-6 items-center justify-center rounded-md font-semibold ring-1 ring-inset ${TEINTE[e]}`}>
                  {GLYPHE[e]}
                </span>
                {LIBELLE_ETAT[e]}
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
                  {page.seances.map((s) => (
                    <th key={s.id} scope="col" className="whitespace-nowrap px-1 py-2.5 text-center font-semibold" data-testid="colonne-seance">
                      <span className="block text-encre-douce">{jourSeance(s.jour)}</span>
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
                    {page.seances.map((s, i) => {
                      const etat = p.cases[i] ?? "unmarked";
                      const nom = `${p.nom}, ${jourSeance(s.jour)}${s.heure ? ` ${s.heure}` : ""} : ${LIBELLE_ETAT[etat]}`;
                      return (
                        <td key={s.id} className="px-1 py-1 text-center align-middle" data-testid="case" data-etat={etat}>
                          {lecture ? (
                            <span role="img" aria-label={nom} className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-base font-semibold ring-1 ring-inset ${TEINTE[etat]}`}>
                              <span aria-hidden="true">{GLYPHE[etat]}</span>
                            </span>
                          ) : (
                            <button
                              type="button"
                              aria-label={nom}
                              onClick={() => cliquer(s, p, etat)}
                              className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-base font-semibold ring-1 ring-inset transition ${TEINTE[etat]} ${focus}`}
                            >
                              <span aria-hidden="true">{GLYPHE[etat]}</span>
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
