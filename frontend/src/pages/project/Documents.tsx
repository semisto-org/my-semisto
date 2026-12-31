import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { SearchInput, SegmentedControl } from "../../ui/Fields";
import { ApiError } from "../../api/client";
import {
  useDrafts,
  useFolder,
  useProjectRecord,
  useExpansionFolder,
  useBreadcrumb,
  useKeepOpen,
  useFileVault,
  type ArchiveFolder,
  type Draft,
  type FolderContent,
  type Folder,
  type VaultItem,
  type Crumb,
} from "../../api/documents";
import { useMyProjects } from "../../api/myProjects";
import { withAcademyBack, documentDraftLink, linkOfDocument, newDocumentLink } from "../../api/projectDocument";
import { cloudLink, cloudNewLink } from "../../api/projectCloudLink";
import { folderEditLink, newFolderLink } from "../../api/projectFolder";
import { linkOfFile, fileSendLink } from "../../api/projectUpload";
import { openRecording } from "../../lib/v1";
import { longDate, hour, itYa } from "../../lib/dates";
import { useArrivalAnnouncement } from "./arrivalAnnouncement";
import { UploadOnList, ROW_TYPE } from "./DropOnList";
import { HeaderDocuments } from "./DocumentsHeader";
import { SelectionBar } from "./VaultSelection";
import { FileInLibrary } from "./FileInLibrary";

// L'onglet Documents d'un projet : son coffre « Docs & fichiers », d'après
// l'écran v1 (vaults/show). Les dossiers s'ouvrent ici, un par un, comme les
// documents, les fichiers et les liens cloud (leur page, et les quatre entrées
// du menu « + Nouveau »). Un dossier qui n'est pas la racine se renomme et se
// déplace par « Renommer ou déplacer ». Les quatre tris de la v1, « Par type »
// par défaut : l'ordre rendu par le serveur. « Sélectionner » ouvre les gestes
// groupés de la v1 (déplacer, copier, renommer, colorer, archiver, corbeille).
// Le filtre par type (`?type=`) et par extension (`?extension=`), « Garder les
// dossiers ouverts » (avec l'ouverture des dossiers en place) et « Télécharger
// ce dossier » (le zip, fabriqué par la route v1 puis rendu ici) en font partie.
// « Rangés à la main » se range ici : glisser une ligne, ou « Monter » et
// « Descendre » au clavier (v1 `reorder_vault_path`). Des fichiers déposés sur
// la liste partent comme par « Envoyer des fichiers » (`UploadOnList`).

const buttonClass =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold no-underline focus-visible:outline-2 focus-visible:outline-prune md:min-h-9";

export type Sort = "type" | "name" | "recent" | "manual";
const SORTS: [Sort, string][] = [
  ["type", "Par type"],
  ["name", "Par nom"],
  ["recent", "Récents"],
  ["manual", "Rangés à la main"],
];

// Les types du filtre : la valeur de `?type=` et le genre d'élément qu'elle garde.
const TYPES: [string, string, VaultItem["recordable_type"] | "Vault" | null][] = [
  ["all", "Tout", null],
  ["folders", "Dossiers", "Vault"],
  ["documents", "Documents", "Document"],
  ["files", "Fichiers", "Upload"],
  ["links", "Liens cloud", "CloudLink"],
];

export const extensionOf = (name: string | null | undefined) => (name ? (/\.([a-z0-9]{1,12})$/i.exec(name)?.[1]?.toLowerCase() ?? null) : null);

type Row = { type: "dossier"; r: Folder } | { type: "element"; r: VaultItem };

const RANK = { Vault: 0, Document: 1, Upload: 2, CloudLink: 3 } as const;

const flat = (s: string) => s.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

// Comparaisons sans données de locale (l'ICU varie d'une machine à l'autre) :
// le nom sans accents ni casse, puis l'id pour départager.
const byName = (a: Row, b: Row) => {
  const x = flat(a.r.title);
  const y = flat(b.r.title);
  return x < y ? -1 : x > y ? 1 : a.r.id - b.r.id;
};
const byRank = (a: Row, b: Row) => RANK[a.r.recordable_type] - RANK[b.r.recordable_type];

// L'ordre d'affichage, d'après VaultOrdering v1. « Par type » garde l'ordre du
// serveur (dossiers, puis documents, fichiers et liens). « Rangés à la main »
// mêle les quatre types par position, comme la v1.
export function sortBy(rows: Row[], sort: Sort): Row[] {
  const copy = [...rows];
  if (sort === "type") return copy;
  if (sort === "manual")
    return copy.sort((a, b) => (a.r.position ?? Number.MAX_SAFE_INTEGER) - (b.r.position ?? Number.MAX_SAFE_INTEGER) || byName(a, b));
  if (sort === "name") return copy.sort((a, b) => byRank(a, b) || byName(a, b));
  return copy.sort((a, b) => byRank(a, b) || (a.r.created_at < b.r.created_at ? 1 : a.r.created_at > b.r.created_at ? -1 : b.r.id - a.r.id));
}

const number = new Intl.NumberFormat("fr-BE", { maximumFractionDigits: 1 });
export function size(bytes: number): string {
  if (bytes < 1024) return `${bytes} octet${bytes > 1 ? "s" : ""}`;
  if (bytes < 1024 ** 2) return `${number.format(bytes / 1024)} Ko`;
  if (bytes < 1024 ** 3) return `${number.format(bytes / 1024 ** 2)} Mo`;
  return `${number.format(bytes / 1024 ** 3)} Go`;
}

// Le type d'un fichier, d'après son extension. Sans extension : « Fichier » seul.
export function fileKind(name: string | null | undefined): string {
  const ext = name ? /\.([a-z0-9]{1,8})$/i.exec(name)?.[1] : undefined;
  return ext ? `Fichier ${ext.toUpperCase()}` : "Fichier";
}

// Seuls http(s) s'ouvrent depuis la liste : une autre URL (javascript:, data:)
// reste lisible sur la page v1 du lien, jamais cliquable ici.
function linkOn(url: string | null): URL | null {
  if (!url) return null;
  try {
    const u = new URL(url);
    return u.protocol === "https:" || u.protocol === "http:" ? u : null;
  } catch {
    return null;
  }
}

const elements = (n: number) => (n === 0 ? "Aucun élément." : `${n} élément${n > 1 ? "s" : ""}.`);

// L'onglet se monte aussi ailleurs (Academy › Documents) : le projet, le chemin
// des dossiers, l'en-tête et un avis propre à un dossier se passent alors en
// props ; sans elles, c'est l'onglet Documents du projet de l'URL.
export type DocumentsProps = {
  projetId?: number;
  base?: string;
  enTete?: ReactNode;
  review?: (folderId: number) => ReactNode;
};

export function Documents({ projetId: imposedProject, base, enTete: header, review: review }: DocumentsProps = {}) {
  const { id, folderId } = useParams();
  const projectId = imposedProject ?? Number(id);
  const request = folderId ? Number(folderId) : null;
  const [params, setParams] = useSearchParams();
  const requestSort = params.get("sort");
  const sort: Sort = SORTS.some(([t]) => t === requestSort) ? (requestSort as Sort) : "type";
  const requestType = params.get("type");
  const chosenType = TYPES.find(([t]) => t === requestType)?.[0] ?? "all";
  const requestFile = params.get("extension");
  const [filter, setFilter] = useState("");
  const [hasFilter, setToFilter] = useState(false);
  const title = useRef<HTMLHeadingElement>(null);
  const frame = useRef<HTMLDivElement>(null);
  const folderTitle = useRef<HTMLHeadingElement>(null);
  // La sélection des gestes groupés : null hors du mode « Sélectionner ».
  const [selection, setSelection] = useState<number[] | null>(null);
  // « Ranger dans la Bibliothèque » le dossier ouvert (pas la racine du coffre).
  const [fileFolder, setFileFolder] = useState(false);
  const navigate = useNavigate();
  const [actionBack, setActionBack] = useState("");
  const selectionTrigger = useRef<HTMLButtonElement>(null);
  const selectionBar = useRef<HTMLDivElement>(null);

  const projects = useMyProjects("all");
  const row = projects.data?.projets.find((p) => p.id === projectId) ?? null;
  const hubId = row?.hub_id ?? null;
  const record = useProjectRecord(projectId, hubId);
  const vaults = (record.data?.tools ?? []).filter((t) => t.kind === "vault" && t.root_recording_id !== null);
  const roots = vaults.map((t) => t.root_recording_id as number);
  const defaultValue = vaults.find((t) => t.enabled)?.root_recording_id ?? null;
  const target = request ?? defaultValue;

  const folder = useFolder(target, hubId, true);
  const raw: FolderContent | null = folder.data?.vault ?? null;
  const thread = useBreadcrumb(raw as Crumb | null, roots, projectId, hubId);
  const tool = thread.data ? (vaults.find((t) => t.root_recording_id === thread.data?.racine) ?? null) : null;
  const current = thread.data && tool?.enabled ? raw : null;
  const drafts = useDrafts(current ? hubId : null);

  const writable = record.data?.writable ?? false;
  const archive = (record.data?.status ?? (row?.archived ? "archived" : "")) === "archived";
  const singleReading = record.data ? !writable : !!row?.read_only;

  const inLoading =
    projects.isPending || (hubId !== null && record.isPending) || (target !== null && folder.isPending) || (raw !== null && thread.isPending);

  const changeParam = (key: string, value: string | null) => {
    const next = new URLSearchParams(params);
    if (value === null) next.delete(key);
    else next.set(key, value);
    setParams(next, { replace: true });
  };
  const changeSort = (t: Sort) => changeParam("sort", t === "type" ? null : t);

  const emptyFilter = () => {
    setFilter("");
    setToFilter(false);
  };

  // Un autre dossier : on repart sans filtre (déjà vidé au clic, ici pour le
  // retour arrière) et le focus va sur son titre une fois affiché. Jamais au
  // premier chargement ; et si rien ne s'affiche, on lâche la cible pour
  // qu'un rechargement plus tard ne vole pas le focus.
  const first = useRef(true);
  const focusTarget = useRef<number | null>(null);
  useEffect(() => {
    if (first.current) {
      first.current = false;
      return;
    }
    emptyFilter();
    focusTarget.current = target;
  }, [request]);
  const view = current?.id ?? null;
  // Un autre dossier repart sans sélection.
  useEffect(() => {
    setSelection(null);
    setActionBack("");
  }, [view]);

  // « Document mis à la corbeille. », « Brouillon enregistré. » : l'écran d'avant
  // laisse sa phrase, dite ici une fois le dossier affiché, focus au titre.
  const [arrival, setArrival] = useState("");
  const arrivalTitle = header === undefined ? title : folderTitle;
  useArrivalAnnouncement(Boolean(current) && !inLoading, arrivalTitle, setArrival);
  useEffect(() => {
    if (focusTarget.current === null || inLoading) return;
    if (view !== null && view === focusTarget.current) folderTitle.current?.focus();
    focusTarget.current = null;
  }, [request, view, inLoading]);

  const all = useMemo<Row[]>(
    () =>
      current
        ? [...current.folders.map((r) => ({ type: "dossier" as const, r })), ...current.items.map((r) => ({ type: "element" as const, r }))]
        : [],
    [current],
  );
  const reason = filter.trim();
  // Les extensions réellement présentes dans CE dossier (comme la v1) : une
  // extension demandée qui n'y est pas ne filtre rien.
  const extensions = useMemo(
    () => [...new Set(all.flatMap((l) => (l.r.recordable_type === "Upload" ? [extensionOf(l.r.file?.filename)] : [])).filter((e): e is string => !!e))].sort(),
    [all],
  );
  const fileItem = requestFile && extensions.includes(requestFile) ? requestFile : null;
  const guardKind = TYPES.find(([t]) => t === chosenType)?.[2] ?? null;
  const rows = useMemo(() => {
    const m = flat(reason);
    return sortBy(
      all.filter(
        (l) =>
          (!m || flat(l.r.title).includes(m)) &&
          (!guardKind || l.r.recordable_type === guardKind) &&
          (!fileItem || (l.r.recordable_type === "Upload" && extensionOf(l.r.file?.filename) === fileItem)),
      ),
      sort,
    );
  }, [all, reason, sort, guardKind, fileItem]);
  const activeFilter = reason !== "" || guardKind !== null || fileItem !== null;

  // Les dossiers ouverts en place et « garder ouverts » : lus du serveur, puis
  // tenus ici pour répondre au clic sans attendre l'aller-retour.
  const serverView = folder.data?.view;
  const viewKey = JSON.stringify([current?.id, serverView?.keep_folders_open, serverView?.open_folder_ids]);
  const [openIds, setOpen] = useState<number[]>([]);
  const [keep, setKeep] = useState(false);
  useEffect(() => {
    setOpen(serverView?.open_folder_ids ?? []);
    setKeep(serverView?.keep_folders_open ?? false);
  }, [viewKey]);
  // « Rangés à la main » : l'ordre complet du dossier (filtre ou non), et ce
  // qui se glisse. Le focus revient sur le bouton pressé une fois la ligne déplacée.
  const file = useFileVault();
  const dragged = useRef<number | null>(null);
  const focusAfter = useRef<string | null>(null);
  useEffect(() => {
    if (focusAfter.current === null) return;
    const button = frame.current?.querySelector<HTMLElement>(`[data-rank="${focusAfter.current}"]`);
    focusAfter.current = null;
    button?.focus();
  }, [rows]);
  const canFile = writable && sort === "manual" && hubId !== null && current !== null;
  const move = (id: number, targetId: number, button: string | null) => {
    if (!canFile || !current || id === targetId || file.isPending) return;
    const order = sortBy(all, "manual").map((l) => l.r.id);
    const de = order.indexOf(id);
    const to = order.indexOf(targetId);
    if (de < 0 || to < 0) return;
    order.splice(to, 0, ...order.splice(de, 1));
    const title = all.find((l) => l.r.id === id)?.r.title ?? "";
    const position = rows.map((l) => l.r.id).indexOf(targetId) + 1;
    if (button) focusAfter.current = button;
    file.mutate(
      { vaultId: current.id, hubId: hubId as number, ids: order },
      {
        onSuccess: () => setActionBack(`« ${title} » rangé en position ${position} sur ${rows.length}.`),
        onError: () => setActionBack(`Impossible de ranger « ${title} ». L'ordre n'a pas changé.`),
      },
    );
  };
  const neighbour = (id: number, direction: -1 | 1) => rows[rows.findIndex((l) => l.r.id === id) + direction]?.r.id ?? null;
  const rankOf = (id: number): Rank | null =>
    !canFile
      ? null
      : {
          moveUp: () => {
            const v = neighbour(id, -1);
            if (v !== null) move(id, v, `${id}-monter`);
          },
          moveDown: () => {
            const v = neighbour(id, 1);
            if (v !== null) move(id, v, `${id}-descendre`);
          },
          premier: neighbour(id, -1) === null,
          latest: neighbour(id, 1) === null,
          dragged: {
            debut: () => {
              dragged.current = id;
            },
            fin: () => {
              dragged.current = null;
            },
            survole: () => dragged.current !== null && dragged.current !== id,
            depose: () => {
              if (dragged.current !== null) move(dragged.current, id, null);
              dragged.current = null;
            },
          },
        };

  const expansion = useExpansionFolder(hubId ?? 0);
  const keepOpen = useKeepOpen(hubId ?? 0);
  const toggle = (d: Folder, open: boolean) => {
    setOpen((cur) => (open ? [...cur, d.id] : cur.filter((x) => x !== d.id)));
    // Replier alors que « garder ouverts » est actif : le serveur fige les autres et éteint le réglage.
    if (!open && keep) {
      setOpen(current!.folders.map((f) => f.id).filter((x) => x !== d.id));
      setKeep(false);
    }
    expansion.mutate(
      { id: d.id, ouvert: open },
      {
        onError: () => setActionBack(`Impossible ${open ? "d'ouvrir" : "de replier"} « ${d.title} ».`),
        onSuccess: () => setActionBack(`« ${d.title} » ${open ? "ouvert" : "replié"}.`),
      },
    );
  };
  const changeKeep = (v: boolean) => {
    setKeep(v);
    if (v) setOpen(current!.folders.map((f) => f.id));
    keepOpen.mutate(v, {
      onError: () => {
        setKeep(!v);
        setActionBack("Impossible de changer ce réglage.");
      },
      onSuccess: () => setActionBack(v ? "Les dossiers restent ouverts." : "Les dossiers ne restent plus ouverts."),
    });
  };

  const announcement = !current
    ? ""
    : activeFilter
      ? rows.length === 0
        ? reason
          ? `Aucun élément ne correspond à « ${reason} ».`
          : "Aucun élément ne correspond à ce filtre."
        : elements(rows.length)
      : hasFilter
        ? elements(all.length)
        : "";

  const queries = [projects, record, folder, thread];
  const inFailure = queries.filter((q) => q.isError);
  const notFound = (e: unknown) => e instanceof ApiError && (e.status === 404 || e.status === 403);
  // Le focus revient au titre de l'onglet ; monté sans en-tête (Academy ›
  // Documents, `enTete={null}`), il n'y a pas de titre ici : la page elle-même
  // le reçoit, jamais le document entier.
  const retry = () => void Promise.all(inFailure.map((q) => q.refetch())).finally(() => (title.current ?? frame.current)?.focus());

  const suffix = params.toString() ? `?${params}` : "";
  const linkRoot = base ?? `/projects/${projectId}/documents`;
  const documentLink = `${linkRoot}${suffix}`;
  const folderLink = (d: { id: number }) => (d.id === defaultValue ? documentLink : `${linkRoot}/${d.id}${suffix}`);

  let content: ReactNode;
  if (inLoading) {
    content = (
      <p role="status" className="m-0 text-texte-discret">
        Chargement des documents…
      </p>
    );
  } else if (inFailure.length > 0 && !inFailure.every((q) => notFound(q.error))) {
    content = (
      <div role="alert" className="flex flex-wrap items-center gap-3">
        <p className="m-0">Impossible de charger les documents.</p>
        <button type="button" onClick={retry} className={`${buttonClass} bg-vert-action px-4 text-white`}>
          Réessayer
        </button>
      </div>
    );
  } else if (!row || record.isError) {
    content = <p className="m-0 text-encre-douce">Ce projet est introuvable, ou tu n'y as pas accès.</p>;
  } else if (vaults.length === 0) {
    content = (
      <p className="m-0 text-encre-douce">
        Ce projet n'a pas d'outil Documents.{" "}
        <Link to={`/projects/${projectId}`} className="font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune">
          Retour au projet
        </Link>
      </p>
    );
  } else if (target === null || (tool && !tool.enabled)) {
    content = <p className="m-0 text-encre-douce">Cet outil est désactivé.</p>;
  } else if (!current) {
    content = (
      <div className="flex flex-wrap items-center gap-3">
        <p className="m-0 text-encre-douce">Ce dossier est introuvable, ou tu n'y as pas accès.</p>
        {defaultValue !== null && (
          <Link to={documentLink} onClick={emptyFilter} className={`${buttonClass} border border-encre/14 bg-white text-encre`}>
            Revenir aux documents
          </Link>
        )}
      </div>
    );
  } else {
    const path: Crumb[] = [...(thread.data?.ancetres ?? []), current];
    const mine = (drafts.data ?? []).filter((b) => b.kind === "document" && b.destination_id === current.id);
    content = (
      <section aria-labelledby="t-dossier" className="flex flex-col gap-4">
        {path.length > 1 && (
          <nav aria-label="Dossiers">
            <ol className="m-0 flex list-none flex-wrap items-center gap-x-1 p-0 text-sm">
              {path.map((d, i) => {
                const last = i === path.length - 1;
                return (
                  <li key={d.id} className="flex min-w-0 items-center gap-1">
                    {last ? (
                      <span aria-current="page" className="font-bold text-encre [overflow-wrap:anywhere]">
                        {d.title}
                      </span>
                    ) : (
                      <Link
                        to={folderLink(d)}
                        onClick={emptyFilter}
                        className="inline-flex min-h-11 items-center font-bold text-prune [overflow-wrap:anywhere] hover:underline focus-visible:outline-2 focus-visible:outline-prune"
                      >
                        {d.title}
                      </Link>
                    )}
                    {!last && (
                      <span aria-hidden="true" className="text-texte-discret">
                        ›
                      </span>
                    )}
                  </li>
                );
              })}
            </ol>
          </nav>
        )}

        <div className="flex flex-wrap items-center justify-between gap-3">
          <h2 id="t-dossier" ref={folderTitle} tabIndex={-1} className="m-0 min-w-0 text-xl font-black text-encre [overflow-wrap:anywhere] focus:outline-none">
            {current.title}
          </h2>
          {writable && (
            <div className="flex w-full flex-wrap items-start gap-2 sm:w-auto">
              {!roots.includes(current.id) && (
                <Link to={folderEditLink(projectId, current.id)} className={`${buttonClass} border border-encre/14 bg-white text-encre`}>
                  Renommer ou déplacer <span className="sr-only">ce dossier</span>
                </Link>
              )}
              {!roots.includes(current.id) && (
                <button
                  type="button"
                  aria-expanded={fileFolder}
                  onClick={() => setFileFolder((v) => !v)}
                  className={`${buttonClass} border border-encre/14 bg-white text-encre`}
                >
                  Ranger dans la Bibliothèque
                </button>
              )}
              {all.length > 0 && (
                <button
                  ref={selectionTrigger}
                  type="button"
                  aria-pressed={selection !== null}
                  onClick={() => {
                    if (selection === null) {
                      setSelection([]);
                      setActionBack("Sélection ouverte : coche des éléments, puis choisis un geste.");
                      window.setTimeout(() => selectionBar.current?.focus());
                    } else {
                      setSelection(null);
                      setActionBack("Sélection fermée.");
                    }
                  }}
                  className={`${buttonClass} border border-encre/14 bg-white text-encre`}
                >
                  Sélectionner
                </button>
              )}
              <NewMenu projetId={projectId} dossierId={current.id} inLens={base !== undefined} />
            </div>
          )}
        </div>

        {fileFolder && writable && !roots.includes(current.id) && (
          <FileInLibrary
            ids={[current.id]}
            nom={`le dossier « ${current.title} »`}
            onCancel={() => setFileFolder(false)}
            onFinished={(ranges, folder) => {
              setFileFolder(false);
              const item = ranges[0];
              if (item) navigate(`/library/folders/${item.id}`, { state: { annonce: `Dossier rangé dans la Bibliothèque : ${folder.chemin}.` } });
            }}
          />
        )}

        {review?.(current.id)}

        {mine.length > 0 && <ContinueWriting brouillons={mine} lien={(b) => withAcademyBack(documentDraftLink(projectId, current.id, b), base !== undefined)} />}

        <div className="flex flex-wrap items-center gap-3">
          <SearchInput
            label="Filtrer par nom"
            className="min-w-0 flex-1 basis-56"
            value={filter}
            onChange={(e) => {
              setFilter(e.target.value);
              setToFilter(true);
            }}
            placeholder="Filtrer par nom"
          />
          <SegmentedControl label="Trier" valeur={sort} onChange={changeSort} choix={SORTS.map(([t, label]) => ({ valeur: t, libelle: label }))} />
        </div>

        <div className="flex flex-wrap items-center gap-3">
          <SegmentedControl
            label="Afficher"
            valeur={chosenType}
            onChange={(t) => changeParam("type", t === "all" ? null : t)}
            choix={TYPES.map(([t, label]) => ({ valeur: t, libelle: label }))}
          />
          {extensions.length > 0 && (
            <label className="flex items-center gap-2 text-[15px] font-bold text-encre">
              Type de fichier
              <select
                value={fileItem ?? ""}
                onChange={(e) => changeParam("extension", e.target.value || null)}
                className="min-h-11 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre focus-visible:outline-2 focus-visible:outline-prune"
              >
                <option value="">Tous les types</option>
                {extensions.map((e) => (
                  <option key={e} value={e}>
                    {e.toUpperCase()}
                  </option>
                ))}
              </select>
            </label>
          )}
          {current.folders.length > 0 && hubId !== null && (
            <label className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-[15px] text-encre">
              <input
                type="checkbox"
                checked={keep}
                onChange={(e) => changeKeep(e.target.checked)}
                className="h-5 w-5 accent-prune focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
              />
              Garder les dossiers ouverts
            </label>
          )}
          {/* La v1 refuse la DEMANDE de zip au lecteur (`vaults#download` est gardé par l'écriture) : seule la demande lui est cachée, il garde l'archive prête et l'état. */}
          <DownloadFolder dossierId={current.id} archive={serverView?.archive ?? null} writable={writable} />
        </div>

        {folder.data?.truncated && (
          <div className="rounded-lg bg-tuile-ble px-3 py-2 text-sm text-encre">
            <p className="m-0">La liste est coupée : ce dossier compte plus d'éléments que cet écran n'en affiche.</p>
          </div>
        )}

        {selection !== null && writable && hubId !== null && (
          <div ref={selectionBar} tabIndex={-1} className="focus:outline-none">
            <SelectionBar
              projetId={projectId}
              vaultId={current.id}
              hubId={hubId}
              ids={selection}
              nbFolders={rows.filter((l) => selection.includes(l.r.id) && l.type === "dossier").length}
              nom={selection.length === 1 ? (all.find((l) => l.r.id === selection[0])?.r.title ?? null) : null}
              subfolders={current.folders.filter((d) => !selection.includes(d.id)).map((d) => ({ id: d.id, title: d.title }))}
              parent={path.length > 1 ? { id: path[path.length - 2]!.id, title: path[path.length - 2]!.title } : null}
              tout={rows.length > 0 && rows.every((l) => selection.includes(l.r.id))}
              onAll={() => setSelection(rows.every((l) => selection.includes(l.r.id)) ? [] : rows.map((l) => l.r.id))}
              onFinished={(sentence) => {
                setSelection([]);
                setActionBack(sentence);
                window.setTimeout(() => selectionBar.current?.focus());
              }}
              onCancel={() => {
                setSelection(null);
                setActionBack("Sélection fermée.");
                window.setTimeout(() => selectionTrigger.current?.focus());
              }}
              announce={setActionBack}
            />
          </div>
        )}

        <UploadOnList projetId={projectId} vaultId={current.id} hubId={hubId ?? 0} actif={writable && hubId !== null} announce={setActionBack}>
        {rows.length === 0 ? (
          <p className="m-0 text-encre-douce">
            {reason ? (
              <>
                Aucun élément ne correspond à «{" "}<span className="[overflow-wrap:anywhere]">{reason}</span>{" "}».
              </>
            ) : activeFilter ? (
              "Aucun élément ne correspond à ce filtre."
            ) : (
              "Ce dossier est vide."
            )}
          </p>
        ) : (
          <ul className="m-0 list-none border-t border-encre/10 p-0">
            {rows.map((l) => (
              <VaultRow
                key={l.r.id}
                ligne={l}
                folderLink={folderLink}
                documentLink={(d) => linkOfDocument(projectId, d)}
                fileLink={(f) => linkOfFile(projectId, f)}
                link={(x) => cloudLink(projectId, x)}
                openFolder={emptyFilter}
                checkmark={selection === null ? null : selection.includes(l.r.id)}
                onCheck={(v) => setSelection((cur) => (cur ?? []).filter((x) => x !== l.r.id).concat(v ? [l.r.id] : []))}
                ouvert={l.type === "dossier" ? openIds.includes(l.r.id) : null}
                onToggle={(o) => toggle(l.r as Folder, o)}
                rang={rankOf(l.r.id)}
                apercu={
                  l.type === "dossier" && openIds.includes(l.r.id) && hubId !== null ? (
                    <FolderPreview
                      id={l.r.id}
                      hubId={hubId}
                      render={(x) => (
                        <VaultRow
                          key={x.r.id}
                          ligne={x}
                          folderLink={folderLink}
                          documentLink={(d) => linkOfDocument(projectId, d)}
                          fileLink={(f) => linkOfFile(projectId, f)}
                          link={(y) => cloudLink(projectId, y)}
                          openFolder={emptyFilter}
                          checkmark={null}
                          onCheck={() => undefined}
                          ouvert={null}
                          onToggle={() => undefined}
                          rang={null}
                          apercu={null}
                        />
                      )}
                    />
                  ) : null
                }
              />
            ))}
          </ul>
        )}
        </UploadOnList>
      </section>
    );
  }

  return (
    <div ref={frame} tabIndex={-1} className="flex max-w-page flex-col gap-5 pb-10 focus:outline-none">
      {header !== undefined ? (
        header
      ) : (
        <HeaderDocuments
          nom={record.data?.name ?? row?.name ?? null}
          outils={record.data?.tools ?? []}
          documentName={tool?.name ?? vaults.find((t) => t.enabled)?.name ?? "Documents"}
          singleReading={singleReading}
          archive={archive}
          titre={title}
        />
      )}
      <p role="status" className="sr-only">
        {actionBack || arrival || announcement}
      </p>
      {content}
    </div>
  );
}

// Le menu « + Nouveau » de la v1 : ses quatre entrées ouvrent leurs écrans v2
// dans ce dossier.
// Sous sm, le panneau s'insère dans la page (jamais hors écran à 320 px) ;
// au-dessus, il flotte sous le bouton. Il se ferme à Échap (focus rendu au
// bouton), à un clic dehors, et dès que le focus quitte le menu : il ne
// recouvre jamais les contrôles qu'on atteint ensuite.
function NewMenu({ projetId: projectId, dossierId: folderId, inLens }: { projetId: number; dossierId: number; inLens: boolean }) {
  const menu = useRef<HTMLDetailsElement>(null);
  const toggle = useRef<HTMLElement>(null);
  const entry =
    "flex min-h-11 items-center rounded-lg px-3 text-[15px] font-bold text-encre no-underline hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune";

  useEffect(() => {
    const outside = (e: MouseEvent) => {
      if (menu.current?.open && !menu.current.contains(e.target as Node)) menu.current.open = false;
    };
    document.addEventListener("mousedown", outside);
    return () => document.removeEventListener("mousedown", outside);
  }, []);

  return (
    <details
      ref={menu}
      className="relative w-full sm:w-auto"
      onKeyDown={(e) => {
        if (e.key !== "Escape" || !menu.current?.open) return;
        e.preventDefault();
        menu.current.open = false;
        toggle.current?.focus();
      }}
      onBlur={(e) => {
        if (menu.current?.open && !e.currentTarget.contains(e.relatedTarget as Node | null)) menu.current.open = false;
      }}
    >
      <summary ref={toggle} className={`${buttonClass.replace("rounded-full", "rounded-icone")} cursor-pointer list-none bg-vert-action px-4 text-white hover:bg-vert-action-fort [&::-webkit-details-marker]:hidden`}>
        <span aria-hidden="true" className="mr-1">
          +
        </span>
        Nouveau{" "}
        <span className="sr-only">dans ce dossier</span>
      </summary>
      <ul className="static m-0 mt-2 w-full list-none rounded-xl border border-encre/10 bg-white p-2 shadow-lg sm:absolute sm:right-0 sm:top-full sm:z-20 sm:w-60">
        <li>
          <Link to={withAcademyBack(newDocumentLink(projectId, folderId), inLens)} className={entry}>
            Document
          </Link>
        </li>
        <li>
          <Link to={withAcademyBack(fileSendLink(projectId, folderId), inLens)} className={entry}>
            Fichiers
          </Link>
        </li>
        <li>
          <Link to={withAcademyBack(cloudNewLink(projectId, folderId), inLens)} className={entry}>
            Lien cloud
          </Link>
        </li>
        <li>
          <Link to={withAcademyBack(newFolderLink(projectId, folderId), inLens)} className={entry}>
            Dossier
          </Link>
        </li>
      </ul>
    </details>
  );
}

const singleText = (html: string) => {
  const t = new DOMParser().parseFromString(html, "text/html").body.textContent ?? "";
  const net = t.replace(/\s+/g, " ").trim();
  return net.length > 90 ? `${net.slice(0, 89)}…` : net;
};

// « Continuer la rédaction… » : mes brouillons de ce dossier, comme en v1.
function ContinueWriting({ brouillons: drafts, lien: link }: { brouillons: Draft[]; lien: (id: number) => string }) {
  return (
    <section aria-labelledby="t-brouillons" className="rounded-xl border border-prune/20 bg-tuile-lavande p-4">
      <h3 id="t-brouillons" className="m-0 text-sm font-bold text-encre">
        Continuer la rédaction…
      </h3>
      <ul className="m-0 mt-2 flex list-none flex-col gap-1 p-0">
        {drafts.map((b) => (
          <li key={b.id} className="flex flex-wrap items-baseline gap-x-2">
            <Link
              to={link(b.id)}
              className="inline-flex min-h-11 items-center font-bold text-encre [overflow-wrap:anywhere] hover:underline focus-visible:outline-2 focus-visible:outline-prune"
            >
              {b.title?.trim() || "Sans titre"}
            </Link>
            {b.scheduled && b.publish_at && (
              <span className="text-sm text-prune">
                Publication le {longDate(b.publish_at).toLowerCase()} à {hour(b.publish_at)}
              </span>
            )}
            <span className="min-w-0 text-sm text-texte-discret [overflow-wrap:anywhere]">{singleText(b.body)}</span>
          </li>
        ))}
      </ul>
    </section>
  );
}

const stretchedClass =
  "text-encre no-underline after:absolute after:inset-0 after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune";

type RowProps = {
  ligne: Row;
  folderLink: (d: Folder) => string;
  documentLink: (id: number) => string;
  fileLink: (id: number) => string;
  link: (id: number) => string;
  openFolder: () => void;
  // En mode « Sélectionner » : la case de la ligne (null hors du mode).
  checkmark: boolean | null;
  onCheck: (v: boolean) => void;
  // Un dossier se déplie en place : null pour tout autre élément.
  ouvert: boolean | null;
  onToggle: (open: boolean) => void;
  // « Rangés à la main » : monter, descendre, glisser (null hors de ce tri, ou en lecture seule).
  rang: Rank | null;
  apercu: ReactNode;
};

type Rank = {
  moveUp: () => void;
  moveDown: () => void;
  premier: boolean;
  latest: boolean;
  dragged: { debut: () => void; fin: () => void; survole: () => boolean; depose: () => void };
};

function VaultRow({ ligne: row, folderLink, documentLink, fileLink, link, openFolder, checkmark: checkmark, onCheck, ouvert: open, onToggle, rang: rank, apercu: preview }: RowProps) {
  const r = row.r;
  let kind: string;
  let detail: string | null = null;
  let caption: string | null = null;
  let externalLink: URL | null = null;
  if (row.type === "dossier") {
    kind = "Dossier";
  } else if (row.r.recordable_type === "Document") {
    kind = "Document";
  } else if (row.r.recordable_type === "Upload") {
    const f = row.r.file;
    kind = fileKind(f?.filename);
    detail = f ? size(f.byte_size) : null;
    caption = row.r.caption;
  } else {
    kind = "Lien cloud";
    externalLink = linkOn(row.r.cloud_link.url);
    detail = externalLink?.hostname ?? null;
  }

  return (
    <li
      className="relative flex min-h-16 flex-wrap items-center gap-x-3 gap-y-1 border-b border-encre/10 py-3 hover:bg-survol-liste"
      data-type={r.recordable_type}
      draggable={rank ? true : undefined}
      onDragStart={
        rank
          ? (e) => {
              e.dataTransfer.setData(ROW_TYPE, String(r.id));
              e.dataTransfer.effectAllowed = "move";
              rank.dragged.debut();
            }
          : undefined
      }
      onDragEnd={rank ? rank.dragged.fin : undefined}
      onDragOver={
        rank
          ? (e) => {
              if (rank.dragged.survole()) {
                e.preventDefault();
                e.dataTransfer.dropEffect = "move";
              }
            }
          : undefined
      }
      onDrop={
        rank
          ? (e) => {
              if (!rank.dragged.survole()) return;
              e.preventDefault();
              e.stopPropagation();
              rank.dragged.depose();
            }
          : undefined
      }
    >
      {checkmark !== null && (
        <label className="relative z-10 inline-flex h-11 w-11 flex-none cursor-pointer items-center justify-center">
          <input
            type="checkbox"
            checked={checkmark}
            onChange={(e) => onCheck(e.target.checked)}
            aria-label={`Sélectionner ${r.title}`}
            className="h-5 w-5 accent-prune focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
          />
        </label>
      )}
      {open !== null && (
        <button
          type="button"
          aria-expanded={open}
          aria-label={`${open ? "Replier" : "Ouvrir"} le dossier ${r.title}`}
          onClick={() => onToggle(!open)}
          className="relative z-10 inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-encre-douce hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune"
        >
          <span aria-hidden="true">{open ? "▾" : "▸"}</span>
        </button>
      )}
      <IconType type={r.recordable_type} />
      <div className="min-w-0 flex-1">
        <p className="m-0 font-bold leading-snug [overflow-wrap:anywhere]">
          {row.type === "dossier" ? (
            <Link to={folderLink(row.r)} onClick={openFolder} className={stretchedClass}>
              {r.title}
            </Link>
          ) : (
            <Link to={r.recordable_type === "Document" ? documentLink(r.id) : r.recordable_type === "Upload" ? fileLink(r.id) : link(r.id)} className={stretchedClass}>
              {r.title}
            </Link>
          )}
        </p>
        <p className="m-0 text-sm text-texte-discret [overflow-wrap:anywhere]">
          {kind}
          {detail && ` · ${detail}`}
          <span className="sm:hidden"> · ajouté {itYa(r.created_at)}</span>
        </p>
        {caption && <p className="m-0 text-sm text-encre-douce [overflow-wrap:anywhere]">{caption}</p>}
      </div>
      <span className="hidden flex-none text-xs text-texte-discret sm:inline">Ajouté {itYa(r.created_at)}</span>
      {rank && (
        <span className="relative z-10 flex flex-none items-center gap-1">
          <button
            type="button"
            data-rank={`${r.id}-monter`}
            aria-label={`Monter ${r.title}`}
            aria-disabled={rank.premier || undefined}
            onClick={rank.moveUp}
            className="inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg border border-encre/14 bg-white text-encre hover:bg-survol-liste aria-disabled:opacity-40 focus-visible:outline-2 focus-visible:outline-prune"
          >
            <span aria-hidden="true">▲</span>
          </button>
          <button
            type="button"
            data-rank={`${r.id}-descendre`}
            aria-label={`Descendre ${r.title}`}
            aria-disabled={rank.latest || undefined}
            onClick={rank.moveDown}
            className="inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg border border-encre/14 bg-white text-encre hover:bg-survol-liste aria-disabled:opacity-40 focus-visible:outline-2 focus-visible:outline-prune"
          >
            <span aria-hidden="true">▼</span>
          </button>
        </span>
      )}
      {externalLink && (
        <a
          href={externalLink.href}
          target="_blank"
          rel="noopener noreferrer"
          aria-label={`Ouvrir le lien ${r.title} (nouvel onglet)`}
          className="relative z-10 ml-14 inline-flex min-h-11 basis-full items-center gap-1 self-start rounded-lg px-2 text-sm font-bold text-prune hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune sm:ml-0 sm:basis-auto sm:self-center"
        >
          Ouvrir le lien
          <span aria-hidden="true">↗</span>
        </a>
      )}
      {preview}
    </li>
  );
}

// Le contenu d'un dossier ouvert en place : ses sous-dossiers et ses éléments,
// lus comme le dossier lui-même (même requête, donc partagée avec son écran).
function FolderPreview({ id, hubId, render }: { id: number; hubId: number; render: (l: Row) => ReactNode }) {
  const q = useFolder(id, hubId);
  const v = q.data?.vault;
  const rows: Row[] = v ? [...v.folders.map((r) => ({ type: "dossier" as const, r })), ...v.items.map((r) => ({ type: "element" as const, r }))] : [];
  return (
    <div className="relative ml-6 basis-full border-l border-encre/10 pl-3">
      {q.isPending ? (
        <p role="status" className="m-0 py-2 text-sm text-texte-discret">
          Chargement du dossier…
        </p>
      ) : q.isError ? (
        <p role="alert" className="m-0 py-2 text-sm text-encre-douce">
          Impossible de charger ce dossier.
        </p>
      ) : rows.length === 0 ? (
        <p className="m-0 py-2 text-sm text-encre-douce">Ce dossier est vide.</p>
      ) : (
        <ul className="m-0 list-none p-0">{rows.map(render)}</ul>
      )}
    </div>
  );
}

// « Télécharger ce dossier » : le zip se fabrique par la route v1 (la porte
// /ouvrir pose le hub du dossier, puis ramène ici avec son message). Prête,
// l'archive se télécharge directement ; en préparation, on le dit et on relit.
function DownloadFolder({ dossierId: folderId, archive, writable }: { dossierId: number; archive: ArchiveFolder | null; writable: boolean }) {
  if (!archive) return null;
  const link = "inline-flex min-h-11 items-center rounded-lg px-2 text-[15px] font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune";
  const request = `${openRecording(folderId)}?intent=download`;
  // En préparation : l'état se dit à tous ; « Télécharger ce dossier » reste là à côté pour qui écrit (comme la v1).
  if (archive.state === "preparing")
    return (
      <span className="inline-flex flex-wrap items-center gap-2">
        <span role="status" className="inline-flex min-h-11 items-center text-[15px] text-encre-douce">
          L'archive de ce dossier est en préparation…
        </span>
        {writable && (
          <a href={request} className={link}>
            Télécharger ce dossier
          </a>
        )}
      </span>
    );
  if (archive.state === "ready" && archive.file?.download_url)
    return (
      <span className="inline-flex flex-wrap items-center gap-2">
        <a href={archive.file.download_url} className={link}>
          Télécharger l'archive ({size(archive.file.byte_size)})
        </a>
        {writable && (
          <a href={request} className={`${link} font-normal`}>
            Préparer une nouvelle archive
          </a>
        )}
      </span>
    );
  // Ni prête ni en préparation (aucune, ou disparue) : seule la demande reste, donc rien pour le lecteur.
  if (!writable) return null;
  return (
    <a href={request} className={link}>
      {archive.state === "missing" ? "Préparer à nouveau l'archive de ce dossier" : "Télécharger ce dossier"}
    </a>
  );
}

const ICONS = {
  Vault: "M4 7a1 1 0 0 1 1-1h4l2 2h8a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1z",
  Document: "M7 3h7l4 4v13a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1zM14 3v4h4M9 12h6M9 16h6",
  Upload: "M16.5 6.5 9 14a2 2 0 0 0 2.8 2.8l7.6-7.6a4 4 0 0 0-5.7-5.7L6 11.2a6 6 0 0 0 8.5 8.5L20 14",
  CloudLink: "M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1",
} as const;

function IconType({ type }: { type: keyof typeof ICONS }) {
  return (
    <span aria-hidden="true" className="inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg border border-encre/10 bg-fond-vide text-texte-discret">
      <svg width={20} height={20} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={1.75} strokeLinecap="round" strokeLinejoin="round">
        <path d={ICONS[type]} />
      </svg>
    </span>
  );
}
