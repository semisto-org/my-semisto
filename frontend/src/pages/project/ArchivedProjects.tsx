import { useEffect, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMe } from "../../api/me";
import { useArchivedProjects, useUnarchive, type ProjectRow } from "../../api/projectTrash";
import { useAnnouncer } from "../../lib/announce";
import { button as buttonClass, card as cardClass, focus, useAlert } from "./editing";

// « Projets archivés » du hub, d'après projects#archives de la v1 : les projets
// rangés que je peux ouvrir (filtrables par dossier), « Désarchiver » pour qui
// gère le projet, et, pour les admins du hub seulement, les projets à la
// corbeille, qui se restaurent depuis la corbeille du hub.

const dayDate = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(new Date(iso));

export function ArchivedProjectsPage() {
  const [params] = useSearchParams();
  const folder = params.get("folder");
  const hubParam = Number(params.get("hub"));
  const hubRequest = Number.isInteger(hubParam) && hubParam > 0 ? hubParam : null;
  const query = useArchivedProjects(folder, hubRequest);
  const me = useMe();
  const d = query.data;
  const unarchive = useUnarchive(d?.hub.id ?? 0);
  const [announcement, announce] = useAnnouncer();
  const [alert, setAlert, nAlert] = useAlert();
  const h1 = useRef<HTMLHeadingElement>(null);
  const [after, setAfter] = useState(false);
  useEffect(() => h1.current?.focus(), []);
  useEffect(() => {
    if (after) {
      h1.current?.focus();
      setAfter(false);
    }
  }, [after, d]);
  const err = query.error instanceof ApiError ? query.error : null;

  const resume = (p: ProjectRow) => {
    if (unarchive.isPending) return;
    setAlert(null);
    unarchive.mutate(p.id, {
      onSuccess: () => {
        announce(`Projet « ${p.name} » désarchivé.`);
        setAfter(true);
      },
      onError: (e) =>
        setAlert(
          e instanceof ApiError && e.code === "project_admins_only"
            ? `Seuls les admins du projet « ${p.name} » ou du hub peuvent le désarchiver.`
            : `« ${p.name} » n'a pas pu être désarchivé. Réessaie.`,
        ),
    });
  };

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to="/projects" className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          Projets
        </Link>
        {d?.dossier && (
          <>
            <span aria-hidden="true" className="text-texte-discret">›</span>
            <Link
              to={`/projects/folders/${d.dossier.id}?hub=${d.hub.id}`}
              className={`inline-flex min-h-11 items-center font-bold text-prune no-underline hover:underline ${focus}`}
              data-testid="archives-dossier"
            >
              Dossier : {d.dossier.name}
            </Link>
          </>
        )}
      </nav>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre focus:outline-none">
        Projets archivés
      </h1>
      {d && <p className="m-0 text-sm font-bold text-encre-douce">{d.hub.name}</p>}
      <p className="m-0 max-w-xl text-sm text-encre-douce">Les projets rangés restent retrouvables et réversibles : on vient les chercher ici, pas y vivre.</p>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {alert && (
        <p key={nAlert} role="alert" className="m-0 text-sm font-bold text-alerte">
          {alert}
        </p>
      )}
      {err && [403, 404].includes(err.status) ? (
        <p className="m-0 text-encre-douce">
          Ce dossier est introuvable.{" "}
          <Link to="/projects/archives" className={`font-bold text-prune underline ${focus}`}>
            Voir tous les projets archivés
          </Link>
        </p>
      ) : query.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les projets archivés.</p>
          <button type="button" onClick={() => void query.refetch().finally(() => h1.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : !d ? (
        <p role="status" className="text-texte-discret">
          Chargement…
        </p>
      ) : (
        <>
          {d.archives.length === 0 ? (
            <div className={cardClass}>
              <p className="m-0 text-encre-douce">Aucun projet archivé.</p>
            </div>
          ) : (
            <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0">
              {d.archives.map((p) => (
                <li key={p.id} className="flex flex-wrap items-center gap-3 py-2" data-testid="archived-project-row">
                  <span aria-hidden="true" className="h-2.5 w-2.5 flex-none rounded-full" style={{ background: p.pole_color }} />
                  <div className="min-w-0 flex-1">
                    <Link to={`/projects/${p.id}`} className={`inline-flex min-h-11 items-center font-bold text-encre hover:text-encre ${focus}`}>
                      {p.name}
                    </Link>
                    {p.dossier && <span className="ml-2 text-xs text-texte-discret">{p.dossier}</span>}
                  </div>
                  {p.peut_desarchiver && (
                    <button
                      type="button"
                      onClick={() => resume(p)}
                      aria-disabled={unarchive.isPending || undefined}
                      aria-label={`Désarchiver ${p.name}`}
                      className={`${buttonClass} bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`}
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
              <h2 id="projets-corbeille" className="m-0 text-lg font-bold text-encre">
                Projets à la corbeille
              </h2>
              <p className="m-0 text-sm text-encre-douce">
                Réservé aux admins du hub. Un projet jeté est supprimé pour de bon après {d.corbeille_jours} jours ; d'ici là, il se restaure depuis la corbeille du hub.
              </p>
              <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0">
                {d.corbeille.map((p) => (
                  <li key={p.id} className="flex flex-wrap items-center gap-3 py-2" data-testid="trashed-project-row">
                    <span aria-hidden="true" className="h-2.5 w-2.5 flex-none rounded-full" style={{ background: p.pole_color }} />
                    <div className="min-w-0 flex-1">
                      <span className="font-bold text-encre-douce [overflow-wrap:anywhere]">{p.name}</span>
                      {p.trashed_at && (
                        <span className="ml-2 text-xs text-texte-discret">
                          jeté le <time dateTime={p.trashed_at}>{dayDate(p.trashed_at)}</time>
                        </span>
                      )}
                    </div>
                    {!me.data || me.data.current_hub?.id === d.hub.id ? (
                      <Link to="/hub/settings/trash" className={`${buttonClass} bg-white text-encre ring-1 ring-inset ring-prune/40`}>
                        Restaurer depuis la corbeille du hub
                      </Link>
                    ) : (
                      <span className="max-w-xs text-sm text-texte-discret">Pour le restaurer, passe sur le hub « {d.hub.name} » : la corbeille est celle du hub courant.</span>
                    )}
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
