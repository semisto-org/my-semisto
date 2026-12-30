import { useEffect, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useArchivesDuProjet,
  useCorbeilleDuProjet,
  useRestaurer,
  type ElementArchive,
  type ElementJete,
} from "../../api/projectTrash";
import { useAnnouncer } from "../../lib/announce";
import { bouton, carte, focus, useAlerte } from "./ecriture";

// « Corbeille » et « Éléments archivés » d'un projet, d'après projects#trash et
// projects#archived de la v1 :
//   · la corbeille liste ce qui a été jeté, du plus récent au plus ancien, et
//     annonce la purge automatique ; « Restaurer » remet l'élément dans son projet ;
//   · les archivés listent ce qui est rangé ; un élément parti avec son parent
//     (une carte avec sa colonne) est décalé, nomme son parent et ne porte pas de
//     bouton : « Restaurer » le parent le ramène avec lui.
// Pas de suppression définitive : la v1 n'en a pas à ce niveau (purge après le
// délai annoncé), donc l'écran n'en invente pas.

const dateJour = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(new Date(iso));

export function CorbeilleDuProjetPage() {
  const projetId = Number(useParams().id);
  const requete = useCorbeilleDuProjet(projetId);
  const d = requete.data;
  return (
    <Cadre
      projetId={projetId}
      nom={d?.projet.name}
      titre="Corbeille"
      erreur={requete.error}
      enCours={requete.isPending}
      recharger={() => requete.refetch()}
    >
      {d && (
        <Liste
          projet={d.projet}
          elements={d.elements}
          intro={`Ce qui est jeté reste ici ${d.retention_jours} jours, puis il est supprimé pour de bon${d.elements.some((e) => e.kept) ? ", sauf ce qui est marqué «\u00a0conservé\u00a0»" : ""}. D'ici là, tout se restaure.`}
          vide="La corbeille est vide."
          videAide="Ce que tu mets à la corbeille depuis ce projet apparaît ici."
          tronque={d.tronque}
          ligne={(e) => {
            const j = e as ElementJete;
            return { sous: j.kind, date: j.trashed_at ? { prefixe: "jeté le", iso: j.trashed_at } : null, decale: false, garde: j.kept };
          }}
          testId="trash"
        />
      )}
    </Cadre>
  );
}

export function ElementsArchivesDuProjetPage() {
  const projetId = Number(useParams().id);
  const requete = useArchivesDuProjet(projetId);
  const d = requete.data;
  return (
    <Cadre
      projetId={projetId}
      nom={d?.projet.name}
      titre="Éléments archivés"
      erreur={requete.error}
      enCours={requete.isPending}
      recharger={() => requete.refetch()}
    >
      {d && (
        <Liste
          projet={d.projet}
          elements={d.elements}
          intro="Ce qui est rangé hors de la vue quotidienne du projet. Rien n'est perdu : tout se restaure."
          vide="Aucun élément archivé."
          videAide="Ce que tu archives depuis ce projet apparaît ici."
          tronque={d.tronque}
          ligne={(e) => {
            const a = e as ElementArchive;
            return {
              sous: a.avec_parent ? `${a.kind}, archivé avec « ${a.avec_parent} »` : a.kind,
              date: a.archived_at ? { prefixe: "archivé le", iso: a.archived_at } : null,
              decale: !!a.avec_parent,
              garde: null,
            };
          }}
          testId="archived"
        />
      )}
    </Cadre>
  );
}

function Cadre({
  projetId,
  nom,
  titre,
  erreur,
  enCours,
  recharger,
  children,
}: {
  projetId: number;
  nom?: string;
  titre: string;
  erreur: unknown;
  enCours: boolean;
  recharger: () => unknown;
  children: React.ReactNode;
}) {
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const err = erreur instanceof ApiError ? erreur : null;
  const ferme = !valide || (err && [403, 404].includes(err.status));
  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link
          to={valide ? `/projects/${projetId}` : "/projects"}
          className={`inline-flex min-h-11 min-w-0 items-center gap-1 font-bold text-prune no-underline [overflow-wrap:anywhere] hover:underline ${focus}`}
        >
          <span aria-hidden="true">←</span>
          {nom ?? (valide ? "Le projet" : "Projets")}
        </Link>
      </nav>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre focus:outline-none">
        {titre}
      </h1>
      {ferme ? (
        <p className="m-0 text-encre-douce">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projects" className={`font-bold text-prune underline ${focus}`}>
            Voir les projets
          </Link>
        </p>
      ) : erreur ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger cet écran.</p>
          <button type="button" onClick={() => void Promise.resolve(recharger()).finally(() => h1.current?.focus())} className={`${bouton} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : enCours ? (
        <p role="status" className="text-texte-discret">
          Chargement…
        </p>
      ) : (
        children
      )}
    </div>
  );
}

type Ligne = { sous: string; date: { prefixe: string; iso: string } | null; decale: boolean; garde: string | null };

function Liste({
  projet,
  elements,
  intro,
  vide,
  videAide,
  tronque,
  ligne,
  testId,
}: {
  projet: { id: number; hub_id: number };
  elements: (ElementJete | ElementArchive)[];
  intro: string;
  vide: string;
  videAide: string;
  tronque: boolean;
  ligne: (e: ElementJete | ElementArchive) => Ligne;
  testId: string;
}) {
  const restaurer = useRestaurer(projet.id, projet.hub_id);
  const [annonce, annoncer] = useAnnouncer();
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const titreListe = useRef<HTMLHeadingElement>(null);
  const [apres, setApres] = useState<number | null>(null);
  // Le focus ne reste jamais sur le bouton disparu : il passe au titre de la liste.
  useEffect(() => {
    if (apres !== null) {
      titreListe.current?.focus();
      setApres(null);
    }
  }, [apres, elements]);

  const restaurerUn = (e: ElementJete | ElementArchive) => {
    if (restaurer.isPending) return;
    setAlerte(null);
    restaurer.mutate(e.id, {
      onSuccess: () => {
        annoncer(`« ${e.title} » restauré.`);
        setApres(e.id);
      },
      onError: (err) =>
        setAlerte(
          err instanceof ApiError && err.code === "read_only_project"
            ? "Tu lis ce projet sans pouvoir y écrire."
            : `« ${e.title} » n'a pas pu être restauré. Réessaie.`,
        ),
    });
  };

  return (
    <>
      <p className="m-0 max-w-2xl text-encre-douce">{intro}</p>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-alerte">
          {alerte}
        </p>
      )}
      <h2 ref={titreListe} tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
        Éléments <span className="font-normal text-texte-discret">({elements.length})</span>
      </h2>
      {elements.length === 0 ? (
        <div className={carte}>
          <p className="m-0 text-encre-douce">{vide}</p>
          <p className="m-0 mt-1 text-sm text-texte-discret">{videAide}</p>
        </div>
      ) : (
        <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 overflow-hidden rounded-xl border border-encre/10 bg-white p-0" data-testid={`${testId}-list`}>
          {elements.map((e) => {
            const l = ligne(e);
            return (
              <li
                key={e.id}
                data-testid={l.decale ? `${testId}-child` : `${testId}-item`}
                className={`flex items-center justify-between gap-x-3 py-3 pr-4 ${l.decale ? "pl-10" : "pl-4"}`}
              >
                <div className="flex min-w-0 flex-1 flex-col">
                  <span className="font-bold text-encre [overflow-wrap:anywhere]">{e.title}</span>
                  <span className="text-sm text-texte-discret [overflow-wrap:anywhere]">
                    {l.sous}
                    {l.date && (
                      <>
                        {" "}
                        · {l.date.prefixe} <time dateTime={l.date.iso}>{dateJour(l.date.iso)}</time>
                      </>
                    )}
                  </span>
                  {l.garde && <span className="text-sm font-bold text-ton-attention [overflow-wrap:anywhere]">{l.garde}</span>}
                </div>
                {l.decale ? (
                  <span className="max-w-32 shrink-0 text-right text-sm text-texte-discret">Revient avec son parent</span>
                ) : (
                  <button
                    type="button"
                    onClick={() => restaurerUn(e)}
                    aria-disabled={restaurer.isPending || undefined}
                    aria-label={`Restaurer ${e.title}`}
                    className={`${bouton} shrink-0 bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`}
                  >
                    Restaurer
                  </button>
                )}
              </li>
            );
          })}
        </ul>
      )}
      {tronque && <p className="m-0 text-sm text-texte-discret">Les 500 éléments les plus récents. Les plus anciens ne sont pas listés ici.</p>}
    </>
  );
}
