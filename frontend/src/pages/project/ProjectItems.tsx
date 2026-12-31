import { useEffect, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useProjectArchives,
  useProjectTrash,
  useRestore,
  type ArchiveItem,
  type DiscardedItem,
} from "../../api/projectTrash";
import { useAnnouncer } from "../../lib/announce";
import { button as buttonClass, card as cardClass, focus, useAlert } from "./editing";

// « Corbeille » et « Éléments archivés » d'un projet, d'après projects#trash et
// projects#archived de la v1 :
//   · la corbeille liste ce qui a été jeté, du plus récent au plus ancien, et
//     annonce la purge automatique ; « Restaurer » remet l'élément dans son projet ;
//   · les archivés listent ce qui est rangé ; un élément parti avec son parent
//     (une carte avec sa colonne) est décalé, nomme son parent et ne porte pas de
//     bouton : « Restaurer » le parent le ramène avec lui.
// Pas de suppression définitive : la v1 n'en a pas à ce niveau (purge après le
// délai annoncé), donc l'écran n'en invente pas.

const dayDate = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(new Date(iso));

export function ProjectTrashPage() {
  const projectId = Number(useParams().id);
  const query = useProjectTrash(projectId);
  const d = query.data;
  return (
    <Frame
      projetId={projectId}
      nom={d?.projet.name}
      titre="Corbeille"
      erreur={query.error}
      inProgress={query.isPending}
      reload={() => query.refetch()}
    >
      {d && (
        <List
          projet={d.projet}
          elements={d.elements}
          intro={`Ce qui est jeté reste ici ${d.retention_days} jours, puis il est supprimé pour de bon${d.elements.some((e) => e.kept) ? ", sauf ce qui est marqué «\u00a0conservé\u00a0»" : ""}. D'ici là, tout se restaure.`}
          vide="La corbeille est vide."
          emptyHelp="Ce que tu mets à la corbeille depuis ce projet apparaît ici."
          truncated={d.truncated}
          ligne={(e) => {
            const j = e as DiscardedItem;
            return { under: j.kind, date: j.trashed_at ? { prefix: "jeté le", iso: j.trashed_at } : null, shifted: false, garde: j.kept };
          }}
          testId="trash"
        />
      )}
    </Frame>
  );
}

export function ProjectArchivedItemsPage() {
  const projectId = Number(useParams().id);
  const query = useProjectArchives(projectId);
  const d = query.data;
  return (
    <Frame
      projetId={projectId}
      nom={d?.projet.name}
      titre="Éléments archivés"
      erreur={query.error}
      inProgress={query.isPending}
      reload={() => query.refetch()}
    >
      {d && (
        <List
          projet={d.projet}
          elements={d.elements}
          intro="Ce qui est rangé hors de la vue quotidienne du projet. Rien n'est perdu : tout se restaure."
          vide="Aucun élément archivé."
          emptyHelp="Ce que tu archives depuis ce projet apparaît ici."
          truncated={d.truncated}
          ligne={(e) => {
            const a = e as ArchiveItem;
            return {
              under: a.with_parent ? `${a.kind}, archivé avec « ${a.with_parent} »` : a.kind,
              date: a.archived_at ? { prefix: "archivé le", iso: a.archived_at } : null,
              shifted: !!a.with_parent,
              garde: null,
            };
          }}
          testId="archived"
        />
      )}
    </Frame>
  );
}

function Frame({
  projetId: projectId,
  nom: name,
  titre: title,
  erreur: error,
  inProgress,
  reload,
  children,
}: {
  projetId: number;
  nom?: string;
  titre: string;
  erreur: unknown;
  inProgress: boolean;
  reload: () => unknown;
  children: React.ReactNode;
}) {
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const valid = Number.isInteger(projectId) && projectId > 0;
  const err = error instanceof ApiError ? error : null;
  const closed = !valid || (err && [403, 404].includes(err.status));
  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link
          to={valid ? `/projects/${projectId}` : "/projects"}
          className={`inline-flex min-h-11 min-w-0 items-center gap-1 font-bold text-prune no-underline [overflow-wrap:anywhere] hover:underline ${focus}`}
        >
          <span aria-hidden="true">←</span>
          {name ?? (valid ? "Le projet" : "Projets")}
        </Link>
      </nav>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre focus:outline-none">
        {title}
      </h1>
      {closed ? (
        <p className="m-0 text-encre-douce">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projects" className={`font-bold text-prune underline ${focus}`}>
            Voir les projets
          </Link>
        </p>
      ) : error ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger cet écran.</p>
          <button type="button" onClick={() => void Promise.resolve(reload()).finally(() => h1.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : inProgress ? (
        <p role="status" className="text-texte-discret">
          Chargement…
        </p>
      ) : (
        children
      )}
    </div>
  );
}

type Row = { under: string; date: { prefix: string; iso: string } | null; shifted: boolean; garde: string | null };

function List({
  projet: project,
  elements,
  intro,
  vide: empty,
  emptyHelp,
  truncated: truncated,
  ligne: row,
  testId,
}: {
  projet: { id: number; hub_id: number };
  elements: (DiscardedItem | ArchiveItem)[];
  intro: string;
  vide: string;
  emptyHelp: string;
  truncated: boolean;
  ligne: (e: DiscardedItem | ArchiveItem) => Row;
  testId: string;
}) {
  const restore = useRestore(project.id, project.hub_id);
  const [announcement, announce] = useAnnouncer();
  const [alert, setAlert, nAlert] = useAlert();
  const listTitle = useRef<HTMLHeadingElement>(null);
  const [after, setAfter] = useState<number | null>(null);
  // Le focus ne reste jamais sur le bouton disparu : il passe au titre de la liste.
  useEffect(() => {
    if (after !== null) {
      listTitle.current?.focus();
      setAfter(null);
    }
  }, [after, elements]);

  const restoreA = (e: DiscardedItem | ArchiveItem) => {
    if (restore.isPending) return;
    setAlert(null);
    restore.mutate(e.id, {
      onSuccess: () => {
        announce(`« ${e.title} » restauré.`);
        setAfter(e.id);
      },
      onError: (err) =>
        setAlert(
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
        {announcement}
      </p>
      {alert && (
        <p key={nAlert} role="alert" className="m-0 text-sm font-bold text-alerte">
          {alert}
        </p>
      )}
      <h2 ref={listTitle} tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
        Éléments <span className="font-normal text-texte-discret">({elements.length})</span>
      </h2>
      {elements.length === 0 ? (
        <div className={cardClass}>
          <p className="m-0 text-encre-douce">{empty}</p>
          <p className="m-0 mt-1 text-sm text-texte-discret">{emptyHelp}</p>
        </div>
      ) : (
        <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 overflow-hidden rounded-xl border border-encre/10 bg-white p-0" data-testid={`${testId}-list`}>
          {elements.map((e) => {
            const l = row(e);
            return (
              <li
                key={e.id}
                data-testid={l.shifted ? `${testId}-child` : `${testId}-item`}
                className={`flex items-center justify-between gap-x-3 py-3 pr-4 ${l.shifted ? "pl-10" : "pl-4"}`}
              >
                <div className="flex min-w-0 flex-1 flex-col">
                  <span className="font-bold text-encre [overflow-wrap:anywhere]">{e.title}</span>
                  <span className="text-sm text-texte-discret [overflow-wrap:anywhere]">
                    {l.under}
                    {l.date && (
                      <>
                        {" "}
                        · {l.date.prefix} <time dateTime={l.date.iso}>{dayDate(l.date.iso)}</time>
                      </>
                    )}
                  </span>
                  {l.garde && <span className="text-sm font-bold text-ton-attention [overflow-wrap:anywhere]">{l.garde}</span>}
                </div>
                {l.shifted ? (
                  <span className="max-w-32 shrink-0 text-right text-sm text-texte-discret">Revient avec son parent</span>
                ) : (
                  <button
                    type="button"
                    onClick={() => restoreA(e)}
                    aria-disabled={restore.isPending || undefined}
                    aria-label={`Restaurer ${e.title}`}
                    className={`${buttonClass} shrink-0 bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`}
                  >
                    Restaurer
                  </button>
                )}
              </li>
            );
          })}
        </ul>
      )}
      {truncated && <p className="m-0 text-sm text-texte-discret">Les 500 éléments les plus récents. Les plus anciens ne sont pas listés ici.</p>}
    </>
  );
}
