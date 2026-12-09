import { type RefObject, useRef } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useActiviteDuProjet, type ActiviteDuProjet } from "../../api/projectActivity";
import { ouvrirProjet } from "../../lib/v1";
import { bouton, FilDeJours, recoller } from "./filActivite";

// L'onglet « Activité » d'un projet, d'après le fil v1 du projet
// (projects/activity#feed et #page, rendu par activity/_days) : une section
// par journée, du plus récent au plus ancien, le silence entre deux journées,
// les personnes actives, l'encart de pointage, puis une ligne par objet touché
// (qui, quoi) avec son lien : la page React d'un message, la v1 sinon. « Voir
// plus » ramène la tranche suivante par curseur ; une journée coupée par la
// frontière se recolle à la précédente. Lecture seulement.

const pastille = "rounded-full px-2 py-0.5 text-xs font-bold";
const onglet =
  "inline-flex min-h-11 items-center border-b-2 px-3 text-[15px] font-bold no-underline [overflow-wrap:anywhere] focus-visible:outline-2 focus-visible:outline-brand-600";
const lienSouligne = "font-bold underline focus-visible:outline-2 focus-visible:outline-brand-600";

export function Activite() {
  const { id } = useParams();
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const requete = useActiviteDuProjet(projetId);
  const titre = useRef<HTMLHeadingElement>(null);
  const pages = requete.data?.pages ?? [];
  const premiere = pages[0];
  // 403 ou 404 sur la PREMIÈRE tranche : rien à réessayer, le projet est fermé
  // ou n'existe pas. Sur une tranche suivante, le fil déjà lu reste affiché et
  // l'échec se dit sous lui (`FilDeJours`).
  const introuvable =
    !valide || (!premiere && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));

  return (
    <div className="flex max-w-[1120px] flex-col gap-6 pb-10">
      <EnTeteActivite premiere={premiere} titre={titre} retourEssentiel />

      {introuvable ? (
        <p className="m-0 text-loam-700">
          Ce projet est introuvable, ou tu n'as pas accès à son activité.{" "}
          <Link to="/projets" className={`${lienSouligne} text-brand-700`}>
            Voir les projets
          </Link>
        </p>
      ) : requete.isPending ? (
        <p role="status" className="text-loam-500">
          Chargement de l'activité…
        </p>
      ) : requete.isError && !premiere ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger l'activité.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <FilDeJours
          etiquette="Activité du projet"
          vide={{
            titre: "Rien n'a encore bougé ici",
            texte: "Dès que quelqu'un écrira un message, cochera une tâche ou déposera un fichier dans ce projet, le fil le racontera ici, jour par jour.",
          }}
          jours={recoller(pages.flatMap((p) => p.jours))}
          suite={requete.hasNextPage}
          enCours={requete.isFetchingNextPage}
          echec={requete.isFetchNextPageError}
          voirPlus={() => requete.fetchNextPage().then((r) => (r.isFetchNextPageError ? null : recoller((r.data?.pages ?? []).flatMap((p) => p.jours)).length))}
        />
      )}
    </div>
  );
}

// L'en-tête commun à l'essentiel et au fil complet de l'onglet « Activité » :
// retour aux projets, pôle, titre, onglets du projet et lien vers la v1.
export function EnTeteActivite({
  premiere,
  titre,
  retourEssentiel,
}: {
  premiere: Pick<ActiviteDuProjet, "projet" | "onglets"> | undefined;
  titre: RefObject<HTMLHeadingElement | null>;
  // Sur le fil complet : un lien ramène à l'essentiel.
  retourEssentiel?: boolean;
}) {
  return (
  <header className="flex flex-col gap-2">
    <Link
      to="/projets"
      className="inline-flex min-h-11 w-fit items-center gap-1 text-sm font-bold text-brand-700 no-underline hover:underline focus-visible:outline-2 focus-visible:outline-brand-600"
    >
      <span aria-hidden="true">←</span>Projets
    </Link>
    {premiere && (
      <p className="m-0 flex items-center gap-2 text-xs font-semibold uppercase tracking-[0.13em] text-loam-500 [overflow-wrap:anywhere]">
        <span aria-hidden="true" className="h-2.5 w-2.5 flex-none rounded-full" style={{ background: premiere.projet.pole?.color ?? "#5b5781" }} />
        {premiere.projet.pole?.label ?? premiere.projet.kind}
      </p>
    )}
    <div className="flex flex-wrap items-center gap-3">
      <h1
        ref={titre}
        tabIndex={-1}
        className="m-0 min-w-0 text-[clamp(1.75rem,5vw,2.5rem)] font-black leading-tight text-brand-600 [overflow-wrap:anywhere] focus:outline-none"
      >
        {premiere?.projet.name ?? "Projet"}
      </h1>
      {premiere?.projet.archived && <span className={`${pastille} bg-loam-100 text-loam-700`}>Archivé</span>}
    </div>
    {premiere && <Onglets donnees={premiere} />}
    {premiere && retourEssentiel && (
      <p className="m-0">
        <Link to={`/projets/${premiere.projet.id}/activite`} className={`${lienSouligne} inline-flex min-h-11 items-center text-brand-700`}>
          <span aria-hidden="true">←</span>&nbsp;L'essentiel
        </Link>
      </p>
    )}
    {premiere && (
      <p className="m-0 flex justify-end">
        <a href={ouvrirProjet(premiere.projet.id)} className="inline-flex min-h-11 items-center px-2 text-sm text-loam-600 underline focus-visible:outline-2 focus-visible:outline-brand-600">
          Ouvrir dans l'ancienne version
        </a>
      </p>
    )}
  </header>
  );
}

// La barre d'onglets du projet, comme sur l'accueil : « Activité » est la page
// courante, juste après l'accueil (sa place en v1), puis les autres onglets
// React quand l'outil existe.
function Onglets({ donnees }: { donnees: Pick<ActiviteDuProjet, "projet" | "onglets"> }) {
  const base = `/projets/${donnees.projet.id}`;
  const autre = `${onglet} border-transparent text-loam-600 hover:text-brand-800`;
  return (
    <nav aria-label="Outils du projet" className="mt-2 flex flex-wrap items-end gap-1 border-b border-loam-900/10">
      <Link to={base} className={autre}>
        Accueil du projet
      </Link>
      <Link to={`${base}/activite`} aria-current="page" className={`${onglet} border-brand-600 text-brand-800`}>
        Activité
      </Link>
      {donnees.onglets.messages && (
        <Link to={`${base}/messages`} className={autre}>
          Messages
        </Link>
      )}
      {donnees.onglets.taches && (
        <Link to={`${base}/taches`} className={autre}>
          Tâches
        </Link>
      )}
      {donnees.onglets.documents && (
        <Link to={`${base}/documents`} className={autre}>
          Documents
        </Link>
      )}
    </nav>
  );
}
