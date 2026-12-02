import { type ReactNode, useEffect, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useActiviteDuProjet,
  type ActiviteDuProjet,
  type JourActivite,
  type LienActivite,
  type LigneActivite,
  type PointageDuJour,
} from "../../api/projectActivity";
import { ouvrirProjet } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";

// L'onglet « Activité » d'un projet, d'après le fil v1 du projet
// (projects/activity#feed et #page, rendu par activity/_days) : une section
// par journée, du plus récent au plus ancien, le silence entre deux journées,
// les personnes actives, l'encart de pointage, puis une ligne par objet touché
// (qui, quoi) avec son lien : la page React d'un message, la v1 sinon. « Voir
// plus » ramène la tranche suivante par curseur ; une journée coupée par la
// frontière se recolle à la précédente. Lecture seulement.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-4 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";
const pastille = "rounded-full px-2 py-0.5 text-xs font-bold";
const onglet =
  "inline-flex min-h-11 items-center border-b-2 px-3 text-[15px] font-bold no-underline [overflow-wrap:anywhere] focus-visible:outline-2 focus-visible:outline-brand-600";
const lienSouligne = "font-bold underline focus-visible:outline-2 focus-visible:outline-brand-600";
const lienLigne =
  "flex min-h-11 min-w-0 flex-col justify-center rounded-lg px-2 py-1.5 no-underline hover:bg-loam-50 focus-visible:outline-2 focus-visible:outline-brand-600";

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
  // l'échec se dit sous lui (`Fil`).
  const introuvable =
    !valide || (!premiere && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));

  return (
    <div className="flex max-w-[1120px] flex-col gap-6 pb-10">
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
        {premiere && (
          <p className="m-0 flex justify-end">
            <a href={ouvrirProjet(premiere.projet.id)} className="inline-flex min-h-11 items-center px-2 text-sm text-loam-600 underline focus-visible:outline-2 focus-visible:outline-brand-600">
              Ouvrir dans l'ancienne version
            </a>
          </p>
        )}
      </header>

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
        <Fil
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

// Une journée coupée par la frontière de tranche revient en « suite » : ses
// lignes rejoignent la journée déjà affichée, qui ne s'annonce qu'une fois. Un
// objet touché des deux côtés de la frontière revient avec le même id : on
// garde sa première occurrence.
function recoller(jours: JourActivite[]): JourActivite[] {
  const resultat: JourActivite[] = [];
  for (const jour of jours) {
    const precedent = resultat[resultat.length - 1];
    if (jour.suite && precedent && precedent.date === jour.date) {
      const vus = new Set(precedent.lignes.map((l) => l.id));
      resultat[resultat.length - 1] = { ...precedent, lignes: [...precedent.lignes, ...jour.lignes.filter((l) => !vus.has(l.id))] };
    } else {
      resultat.push(jour);
    }
  }
  return resultat;
}

function Fil({
  jours,
  suite,
  enCours,
  echec,
  voirPlus,
}: {
  jours: JourActivite[];
  suite: boolean;
  enCours: boolean;
  echec: boolean;
  voirPlus: () => Promise<number | null>; // le nombre de journées une fois la tranche arrivée, null en cas d'échec
}) {
  const liste = useRef<HTMLDivElement>(null);
  // Après « Voir plus », le focus va à la première journée arrivée (ou reste
  // sur la dernière si la tranche n'a fait que la prolonger), une fois la
  // liste rendue avec la tranche.
  const [aFocaliser, setAFocaliser] = useState<{ rang: number; attendu: number } | null>(null);
  useEffect(() => {
    if (aFocaliser === null || jours.length !== aFocaliser.attendu) return;
    const titres = liste.current?.querySelectorAll<HTMLElement>("h2[data-jour]");
    titres?.[Math.min(aFocaliser.rang, titres.length - 1)]?.focus();
    setAFocaliser(null);
  }, [aFocaliser, jours.length]);

  if (jours.length === 0) {
    return (
      <section aria-label="Activité du projet" className="rounded-2xl border border-loam-200 bg-white px-5 py-6">
        <h2 className="m-0 text-base font-bold text-loam-900">Rien n'a encore bougé ici</h2>
        <p className="m-0 mt-1 text-sm text-loam-600">
          Dès que quelqu'un écrira un message, cochera une tâche ou déposera un fichier dans ce projet, le fil le racontera ici, jour par jour.
        </p>
      </section>
    );
  }

  return (
    <section aria-label="Activité du projet" className="flex flex-col gap-8">
      <div ref={liste} className="flex flex-col gap-8">
        {jours.map((j) => (
          <Jour key={j.date} jour={j} />
        ))}
      </div>
      {echec && (
        <p role="alert" className="m-0 text-loam-700">
          Impossible de charger la suite du fil.
        </p>
      )}
      {suite && (
        <p className="m-0">
          <button
            type="button"
            aria-disabled={enCours}
            onClick={() => {
              if (enCours) return;
              const avant = jours.length;
              // En cas d'échec, le focus reste sur « Voir plus ».
              void voirPlus().then((attendu) => attendu !== null && setAFocaliser({ rang: avant, attendu }));
            }}
            className={`${bouton} border border-loam-900/15 bg-white text-brand-700 aria-disabled:cursor-wait`}
          >
            Voir plus
          </button>
        </p>
      )}
      <p role="status" className="sr-only">
        {enCours ? "Chargement de la suite du fil…" : ""}
      </p>
    </section>
  );
}

const dateLongue = (iso: string) =>
  new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", { weekday: "long", day: "numeric", month: "long", year: "numeric" });

function Jour({ jour }: { jour: JourActivite }) {
  return (
    <div className="flex flex-col gap-3" data-testid="jour">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <h2 data-jour tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 first-letter:uppercase focus-visible:outline-2 focus-visible:outline-brand-600">
          {dateLongue(jour.date)}
        </h2>
        {jour.silence > 0 && (
          <span className="text-sm text-loam-500">
            Aucune activité pendant {jour.silence} jour{jour.silence > 1 ? "s" : ""}
          </span>
        )}
        {jour.actifs > 0 && (
          <span className="ml-auto flex items-center gap-2">
            <span className="text-sm text-loam-500">
              {jour.actifs} personne{jour.actifs > 1 ? "s" : ""} active{jour.actifs > 1 ? "s" : ""}
            </span>
            <span aria-hidden="true" className="flex -space-x-1.5">
              {jour.personnes.map((p) => (
                <Avatar key={p.id} name={p.name} size={24} />
              ))}
            </span>
          </span>
        )}
      </div>

      {jour.pointage && <Pointage pointage={jour.pointage} />}

      {jour.lignes.length === 0 ? (
        <p className="m-0 text-sm text-loam-500">Rien d'autre n'a bougé dans My Semisto ce jour-là.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-1 rounded-xl border border-loam-200 bg-white p-2">
          {jour.lignes.map((l) => (
            <li key={l.id}>
              <Ligne ligne={l} />
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

function Pointage({ pointage }: { pointage: PointageDuJour }) {
  return (
    <div className="flex flex-wrap items-center gap-x-4 gap-y-2 rounded-2xl border border-humus-200/70 bg-humus-50/60 px-4 py-3">
      <span className="text-xs font-bold uppercase tracking-[0.12em] text-humus-700">Pointage</span>
      <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
        {pointage.lignes.map((l) => (
          <li key={l.id} title={l.name} className="inline-flex items-center gap-1.5 rounded-full bg-white/80 py-1 pl-1 pr-2.5 text-sm ring-1 ring-inset ring-humus-200/80">
            <span aria-hidden="true">
              <Avatar name={l.name} size={24} />
            </span>
            <span className="font-medium text-loam-700 [overflow-wrap:anywhere]">{l.first_name}</span>
            <span className="font-bold text-humus-700">{l.heures_label}</span>
          </li>
        ))}
      </ul>
      <p className="m-0 flex items-baseline gap-1.5 sm:ml-auto">
        <span className="text-2xl font-bold leading-none text-humus-700">{pointage.total_label}</span>
        <span className="text-xs font-semibold uppercase tracking-[0.1em] text-loam-500">au total</span>
      </p>
    </div>
  );
}

function Lien({ lien, children }: { lien: LienActivite; children: ReactNode }) {
  return "app" in lien ? (
    <Link to={lien.app} className={lienLigne}>
      {children}
    </Link>
  ) : (
    <a href={lien.v1} className={lienLigne}>
      {children}
    </a>
  );
}

function Ligne({ ligne }: { ligne: LigneActivite }) {
  if (ligne.genre === "geste") {
    return (
      <p className="m-0 flex min-h-11 items-center px-2 py-1.5 text-sm text-loam-800 [overflow-wrap:anywhere]">
        <span>
          {ligne.acteur && <strong className="font-semibold">{ligne.acteur} </strong>}
          {ligne.texte}
        </span>
      </p>
    );
  }
  if (ligne.genre === "repli") {
    return (
      <Lien lien={ligne.lien}>
        <span className="text-sm font-bold text-loam-900 [overflow-wrap:anywhere]">{ligne.texte}</span>
        <span className="text-xs text-loam-500 [overflow-wrap:anywhere]">{ligne.acteurs}</span>
      </Lien>
    );
  }
  const detail = [ligne.resume, ligne.acteurs && `par ${ligne.acteurs}`].filter(Boolean).join(", ");
  return (
    <Lien lien={ligne.lien}>
      <span className="text-sm [overflow-wrap:anywhere]">
        <span className="font-bold text-loam-900">{ligne.titre ?? ligne.type}</span>
        {ligne.titre && (
          <>
            {" "}
            <span className="text-xs text-loam-500">· {ligne.type}</span>
          </>
        )}
      </span>
      {detail && <span className="text-xs text-loam-600 [overflow-wrap:anywhere]">{detail}</span>}
    </Lien>
  );
}

// La barre d'onglets du projet, comme sur l'accueil : « Activité » est la page
// courante, juste après l'accueil (sa place en v1), puis les autres onglets
// React quand l'outil existe.
function Onglets({ donnees }: { donnees: ActiviteDuProjet }) {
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
