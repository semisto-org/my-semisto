import { useEffect, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useArchivesDesProjets, useDesarchiver, type LigneProjet } from "../../api/projectTrash";
import { useAnnouncer } from "../../lib/announce";
import { bouton, carte, focus, useAlerte } from "./ecriture";

// « Projets archivés » du hub, d'après projects#archives de la v1 : les projets
// rangés que je peux ouvrir (filtrables par dossier), « Désarchiver » pour qui
// gère le projet, et, pour les admins du hub seulement, les projets à la
// corbeille, qui se restaurent depuis la corbeille du hub.

export function ProjetsArchives() {
  const [params] = useSearchParams();
  const dossier = params.get("dossier");
  const requete = useArchivesDesProjets(dossier);
  const d = requete.data;
  const desarchiver = useDesarchiver(d?.hub.id ?? 0);
  const [annonce, annoncer] = useAnnouncer();
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const h1 = useRef<HTMLHeadingElement>(null);
  const [apres, setApres] = useState(false);
  useEffect(() => h1.current?.focus(), []);
  useEffect(() => {
    if (apres) {
      h1.current?.focus();
      setApres(false);
    }
  }, [apres, d]);
  const err = requete.error instanceof ApiError ? requete.error : null;

  const reprendre = (p: LigneProjet) => {
    if (desarchiver.isPending) return;
    setAlerte(null);
    desarchiver.mutate(p.id, {
      onSuccess: () => {
        annoncer(`Projet « ${p.name} » désarchivé.`);
        setApres(true);
      },
      onError: () => setAlerte(`« ${p.name} » n'a pas pu être désarchivé. Réessaie.`),
    });
  };

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to="/projets" className={`inline-flex min-h-11 items-center gap-1 font-bold text-brand-700 no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          Projets
        </Link>
        {d?.dossier && <span className="text-loam-600">{d.dossier.name}</span>}
      </nav>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-brand-600 focus:outline-none">
        Projets archivés
      </h1>
      <p className="m-0 max-w-xl text-sm text-loam-700">Les projets rangés restent retrouvables et réversibles : on vient les chercher ici, pas y vivre.</p>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-red-700">
          {alerte}
        </p>
      )}
      {err && [403, 404].includes(err.status) ? (
        <p className="m-0 text-loam-700">
          Ce dossier est introuvable.{" "}
          <Link to="/projets/archives" className={`font-bold text-brand-700 underline ${focus}`}>
            Voir tous les projets archivés
          </Link>
        </p>
      ) : requete.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les projets archivés.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => h1.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : !d ? (
        <p role="status" className="text-loam-500">
          Chargement…
        </p>
      ) : (
        <>
          {d.archives.length === 0 ? (
            <div className={carte}>
              <p className="m-0 text-loam-700">Aucun projet archivé.</p>
            </div>
          ) : (
            <ul className="m-0 flex list-none flex-col divide-y divide-loam-100 p-0">
              {d.archives.map((p) => (
                <li key={p.id} className="flex flex-wrap items-center gap-3 py-2" data-testid="archived-project-row">
                  <div className="min-w-0 flex-1">
                    <Link to={`/projets/${p.id}`} className={`inline-flex min-h-11 items-center font-bold text-loam-900 hover:text-brand-700 ${focus}`}>
                      {p.name}
                    </Link>
                    {p.dossier && <span className="ml-2 text-xs text-loam-600">{p.dossier}</span>}
                  </div>
                  {p.peut_desarchiver && (
                    <button
                      type="button"
                      onClick={() => reprendre(p)}
                      aria-disabled={desarchiver.isPending || undefined}
                      aria-label={`Désarchiver ${p.name}`}
                      className={`${bouton} bg-white text-brand-800 ring-1 ring-inset ring-brand-300 aria-disabled:opacity-60`}
                    >
                      Désarchiver
                    </button>
                  )}
                </li>
              ))}
            </ul>
          )}
          {d.admin_du_hub && d.corbeille.length > 0 && (
            <section aria-labelledby="projets-corbeille" className="flex flex-col gap-2" data-testid="archives-trash-section">
              <h2 id="projets-corbeille" className="m-0 text-lg font-bold text-loam-900">
                Projets à la corbeille
              </h2>
              <p className="m-0 text-sm text-loam-700">
                Réservé aux admins du hub. Un projet jeté est supprimé pour de bon après {d.corbeille_jours} jours ; d'ici là, il se restaure depuis la corbeille du hub.
              </p>
              <ul className="m-0 flex list-none flex-col divide-y divide-loam-100 p-0">
                {d.corbeille.map((p) => (
                  <li key={p.id} className="flex flex-wrap items-center gap-3 py-2" data-testid="trashed-project-row">
                    <span className="min-w-0 flex-1 font-bold text-loam-700 [overflow-wrap:anywhere]">{p.name}</span>
                    <Link to="/hub/reglages/trash" className={`${bouton} bg-white text-brand-800 ring-1 ring-inset ring-brand-300`}>
                      Restaurer depuis la corbeille du hub
                    </Link>
                  </li>
                ))}
              </ul>
            </section>
          )}
        </>
      )}
    </div>
  );
}
