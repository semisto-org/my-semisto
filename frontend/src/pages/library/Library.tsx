import { FormEvent, useEffect, useMemo, useRef, useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { readableSize } from "../../api/directUpload";
import { useMe } from "../../api/me";
import { PROJECT_FILE_MAX_SIZE } from "../../api/projectUpload";
import {
  useLibrary,
  useCreateDocument,
  useCreateFolder,
  useCreateLink,
  useDropLibraryFiles,
  useFoldersOrFile,
  useArchiveSelection,
  useMoveItems,
  useDiscardItems,
  useRenameItem,
  useLibrarySearch,
  type LibraryFolder,
  type LibraryItem,
} from "../../api/library";
import { Button } from "../../ui/Button";
import { SearchInput, SegmentedControl } from "../../ui/Fields";
import { Icon } from "../../ui/Icon";
import { PageHeader } from "../../ui/PageHeader";
import { Skeleton } from "../../ui/Feedback";
import { FolderAccess } from "./FolderAccess";
import { LibraryTree } from "./LibraryTree";
import { AnnouncementBanner, useReceivedAnnouncement } from "./receivedAnnouncement";
import { useFileDrop } from "./fileDrop";
import { api } from "../../api/client";
import {
  SelectionBar,
  ChoiceCheckbox,
  ItemMenu,
  MovePanel,
  RenamePanel,
  refusalReason,
  DRAGGED_TYPE,
  useDragToFolder,
  type Action,
} from "./LibraryActions";

const fileCount = (n: number) => (n === 1 ? "1 fichier" : `${n} fichiers`);
const failureReason = (code: string) =>
  code === "too_large"
    ? `plus de ${readableSize(PROJECT_FILE_MAX_SIZE)}`
    : code === "directory"
      ? "un dossier ne s'envoie pas, dépose ses fichiers"
      : code === "bibliotheque_forbidden"
        ? "tu n'as pas accès à ce dossier"
        : "envoi interrompu, réessaie";

type Sort = "nom" | "recents" | "taille";
const SORTS: { valeur: Sort; libelle: string }[] = [
  { valeur: "nom", libelle: "Nom" },
  { valeur: "recents", libelle: "Récents" },
  { valeur: "taille", libelle: "Taille" },
];

export function Library() {
  const { folderId } = useParams();
  const { data, isLoading, error } = useLibrary(folderId);

  if (isLoading) {
    return (
      <div className="max-w-page">
        <Skeleton label="Chargement de la Bibliothèque" lignes={6} />
      </div>
    );
  }
  if (error || !data) {
    const code = error instanceof ApiError ? error.code : "unknown";
    return (
      <p className="m-0 text-encre">
        {code === "bibliotheque_forbidden"
          ? "La Bibliothèque est réservée aux membres actifs du collectif."
          : "Ce dossier est introuvable."}
      </p>
    );
  }
  return <FolderPage key={data.id} data={data} />;
}

function FolderPage({ data }: { data: LibraryFolder }) {
  const navigate = useNavigate();
  const { data: me } = useMe();
  const qc = useQueryClient();
  const createFolder = useCreateFolder();
  const createDocument = useCreateDocument();
  const createLink = useCreateLink();
  const drop = useDropLibraryFiles();
  const fileRef = useRef<HTMLInputElement>(null);
  const [newMenu, setNewMenu] = useState(false);
  const [menu, setMenu] = useState<"dossier" | "document" | "lien" | null>(null);
  const [title, setTitle] = useState("");
  const [url, setUrl] = useState("");
  const [refusal, setRefusal] = useState<string | null>(null);
  const [fresh, setNew] = useState<Set<number>>(new Set());
  const [params, setParams] = useSearchParams();
  const sort: Sort = SORTS.some((t) => t.valeur === params.get("sort")) ? (params.get("sort") as Sort) : "nom";
  const [term, setTerm] = useState("");
  const [deferredTerm, setDeferredTerm] = useState("");
  const announcement = useReceivedAnnouncement();
  const [progress, setProgress] = useState(0);
  const [sending, setSending] = useState("");
  const [sent, setSent] = useState("");
  const [failure, setFailure] = useState<string | null>(null);

  const hubId = me?.current_hub?.id ?? null;
  const { data: tree } = useFoldersOrFile();
  const folderName = (id: number) =>
    id === data.id ? data.title : (data.items.find((i) => i.id === id)?.title ?? tree?.find((d) => d.id === id)?.title ?? "ce dossier");

  // Les fichiers arrivent par « Envoyer des fichiers » ou glissés depuis l'ordinateur :
  // dans le dossier ouvert, ou dans celui dont on survole la rangée.
  const sendFiles = (parentId: number, files: File[], directories: string[] = []) => {
    if (hubId === null || (files.length === 0 && directories.length === 0)) return;
    if (drop.isPending) {
      setFailure("Un envoi est déjà en cours. Attends qu'il se termine pour en déposer d'autres.");
      return;
    }
    const refused = directories.map((name) => ({ nom: name, code: "directory" }));
    const report = (failures: { nom: string; code: string }[]) =>
      setFailure(failures.length === 0 ? null : `Pas envoyé : ${failures.map((f) => `${f.nom} (${failureReason(f.code)})`).join(", ")}.`);
    setSent("");
    report(refused);
    if (files.length === 0) return;
    const name = folderName(parentId);
    setProgress(0);
    setSending(`Envoi de ${fileCount(files.length)} dans « ${name} »…`);
    drop.mutate(
      { parentId, hubId, fichiers: files, progres: setProgress },
      {
        onSuccess: (r) => {
          if (r.poses.length > 0) setSent(`${fileCount(r.poses.length)} ${r.poses.length === 1 ? "ajouté" : "ajoutés"} dans « ${name} ».`);
          if (parentId === data.id) setNew(new Set(r.poses.map((p) => p.id)));
          report([...refused, ...r.echecs]);
        },
        onError: () => setFailure("Les fichiers n'ont pas pu être envoyés. Réessaie."),
      },
    );
  };

  const dropTarget = useFileDrop(data.writable && hubId !== null, (target, { files, directories }) => {
    sendFiles(target.folderId ?? data.id, files, directories);
  });

  useEffect(() => {
    const t = setTimeout(() => setDeferredTerm(term), 250);
    return () => clearTimeout(t);
  }, [term]);
  const inSearch = deferredTerm.trim().length >= 2;
  const search = useLibrarySearch(deferredTerm, data.root ? undefined : data.id);

  const changeSort = (t: Sort) => {
    const continuation = new URLSearchParams(params);
    if (t === "nom") continuation.delete("sort");
    else continuation.set("sort", t);
    setParams(continuation, { replace: true });
  };

  const folders = useMemo(() => sortBy(data.items.filter((i) => i.type === "vault"), sort), [data.items, sort]);
  const fileItems = useMemo(() => sortBy(data.items.filter((i) => i.type !== "vault"), sort), [data.items, sort]);
  const results = useMemo(() => sortBy(search.data ?? [], sort), [search.data, sort]);

  const submit = (e: FormEvent) => {
    e.preventDefault();
    setRefusal(null);
    const parent_id = data.id;
    const end = () => {
      setMenu(null);
      setTitle("");
      setUrl("");
    };
    const failure = (err: unknown) => setRefusal(err instanceof ApiError ? err.code : "Erreur");
    if (menu === "dossier") {
      createFolder.mutate({ title: title, parent_id }, { onSuccess: end, onError: failure });
    } else if (menu === "document") {
      createDocument.mutate(
        { parent_id, title: title, body: "<p></p>" },
        {
          onSuccess: (r) => {
            end();
            navigate(`/library/documents/${r.document.id}`);
          },
          onError: failure,
        },
      );
    } else if (menu === "lien") {
      createLink.mutate({ parent_id, url, title: title || undefined }, { onSuccess: end, onError: failure });
    }
  };

  const open = (what: "dossier" | "document" | "lien") => {
    setNewMenu(false);
    setPanel(null);
    setMenu(what);
  };

  // ── Les gestes : sélection, menu ⋯, renommer, déplacer, corbeille, zip ──
  const rename = useRenameItem();
  const move = useMoveItems();
  const discard = useDiscardItems();
  const archive = useArchiveSelection();
  const [chosen, setChosen] = useState<Set<number>>(new Set());
  const [panel, setPanel] = useState<
    { quoi: "renommer"; item: { id: number; title: string; type?: string } } | { quoi: "deplacer"; ids: number[]; nom: string } | null
  >(null);
  const [actionError, setActionError] = useState<string | null>(null);
  const [review, setReview] = useState<{ texte: string; render?: number[] } | null>(null);
  const busy = rename.isPending || move.isPending || discard.isPending || archive.isPending;

  const toggle = (id: number) =>
    setChosen((before) => {
      const continuation = new Set(before);
      if (continuation.has(id)) continuation.delete(id);
      else continuation.add(id);
      return continuation;
    });
  const nameOf = (ids: number[]) =>
    ids.length === 1 ? `« ${data.items.find((i) => i.id === ids[0])?.title ?? "cet élément"} »` : `${ids.length} éléments`;

  const openPanel = (p: NonNullable<typeof panel>) => {
    setMenu(null);
    setActionError(null);
    setPanel(p);
  };

  const moveTo = (ids: number[], folderId: number) => {
    setActionError(null);
    move.mutate(
      { ids, folderId: folderId },
      {
        onSuccess: (r) => {
          setPanel(null);
          setChosen(new Set());
          const nb = r.moved.length;
          const refusal = r.failures.filter((f) => f.code !== "already_there").length;
          setReview({
            texte:
              (nb ? `${nb === 1 ? "1 élément déplacé" : `${nb} éléments déplacés`} dans « ${r.folder.title} ».` : "Rien n'a été déplacé.") +
              (refusal ? ` ${refusal} n'${refusal > 1 ? "ont" : "a"} pas pu l'être (un dossier ne va pas dans lui-même).` : ""),
          });
        },
        onError: (e) => setActionError(refusalReason(e)),
      },
    );
  };

  const discardIds = (ids: number[]) => {
    discard.mutate(ids, {
      onSuccess: (r) => {
        setChosen(new Set());
        setReview(
          r.trashed.length
            ? { texte: `${nameOf(r.trashed)} mis à la corbeille.`, render: r.trashed }
            : { texte: "Rien n'a été mis à la corbeille." },
        );
      },
      onError: (e) => setReview({ texte: refusalReason(e) }),
    });
  };

  const render = async (ids: number[]) => {
    await api("/my/library/restore", { method: "POST", body: { ids } });
    setReview({ texte: ids.length > 1 ? "Les éléments sont revenus." : "L'élément est revenu." });
    await qc.invalidateQueries({ queryKey: [ "bibliotheque" ] });
  };

  const downloadSelection = (ids: number[]) => {
    archive.mutate(
      { folderId: data.id, ids },
      {
        onSuccess: (r) => {
          setChosen(new Set());
          setReview({ texte: `Archive de ${r.count === 1 ? "1 élément" : `${r.count} éléments`} en préparation. Le lien apparaît ici dès qu'elle est prête.` });
        },
        onError: (e) => setReview({ texte: refusalReason(e) }),
      },
    );
  };

  const action = (g: Action, item: LibraryItem) => {
    if (g === "renommer") openPanel({ quoi: "renommer", item });
    else if (g === "deplacer") openPanel({ quoi: "deplacer", ids: [ item.id ], nom: `« ${item.title} »` });
    else if (g === "corbeille") discardIds([ item.id ]);
    else if (g === "lien") {
      const address = `${window.location.origin}/app${linkOf(item)}`;
      void navigator.clipboard?.writeText(address).then(
        () => setReview({ texte: `Lien de « ${item.title} » copié.` }),
        () => setReview({ texte: `Lien : ${address}` }),
      );
    }
  };

  const dragged = useRef<number[]>([]);
  // Glisser des éléments sur un dossier de l'arbre ou de la liste : jamais sur lui-même, ni sur le dossier ouvert.
  const draggedTo = useDragToFolder(
    data.writable,
    (id) => id === data.id || dragged.current.includes(id),
    (folderId, ids) => moveTo(ids, folderId),
  );
  const startDragged = (item: LibraryItem) => (e: React.DragEvent) => {
    const ids = chosen.has(item.id) ? [ ...chosen ] : [ item.id ];
    dragged.current = ids;
    e.dataTransfer.setData(DRAGGED_TYPE, JSON.stringify(ids));
    e.dataTransfer.effectAllowed = "move";
  };
  const targetItem = dropTarget?.folderId ?? draggedTo;
  const visible = [ ...folders, ...fileItems ];
  const allChosen = visible.length > 0 && visible.every((i) => chosen.has(i.id));

  return (
    <div className="max-w-page pb-10">
      <div className="mb-sections">
        <PageHeader
          title={
            !data.root && data.writable ? (
              <span className="inline-flex items-center gap-2">
                {data.title}
                <button
                  type="button"
                  aria-label={`Renommer le dossier ${data.title}`}
                  onClick={() => openPanel({ quoi: "renommer", item: { id: data.id, title: data.title, type: "vault" } })}
                  className="inline-flex h-10 w-10 items-center justify-center rounded-full text-texte-discret hover:bg-canevas hover:text-encre focus-visible:outline-2 focus-visible:outline-prune"
                >
                  <Icon name="pencil" size={20} />
                </button>
              </span>
            ) : (
              data.title
            )
          }
          // À la racine, le fil ne dirait que le titre de la page.
          breadcrumb={data.root ? [] : data.breadcrumb.map((m, i) => ({ libelle: m.title, to: i === 0 ? "/library" : `/library/folders/${m.id}` }))}
          meta={summary(data.items)}
          actions={
            data.writable && (
              <>
                <Button variant="primary" onClick={() => fileRef.current?.click()} disabled={drop.isPending} icon={<Icon name="send" size={15} />}>
                  {drop.isPending ? "Envoi…" : "Envoyer des fichiers"}
                </Button>
                {/* Création à droite, au format des « + Nouveau » (Michael, 2026-12-16). */}
                <span className="relative">
                  <Button variant="create" aria-expanded={newMenu} aria-haspopup="menu" onClick={() => setNewMenu((v) => !v)}>
                    Nouveau
                  </Button>
                  {newMenu && (
                    <span role="menu" className="absolute right-0 top-11 z-20 block w-60 rounded-2xl border border-encre/10 bg-white p-1.5 shadow-lg">
                      <MenuItem onClick={() => open("dossier")} icon="folder">Nouveau dossier</MenuItem>
                      <MenuItem onClick={() => open("document")} icon="notes">Nouveau document</MenuItem>
                      <MenuItem onClick={() => open("lien")} icon="link">Lien Google Drive</MenuItem>
                    </span>
                  )}
                </span>
                <input
                  ref={fileRef}
                  type="file"
                  className="sr-only"
                  multiple
                  aria-label="Fichiers à envoyer"
                  onChange={(e) => {
                    sendFiles(data.id, Array.from(e.target.files ?? []));
                    e.target.value = "";
                  }}
                />
              </>
            )
          }
        />
      </div>

      <AnnouncementBanner texte={announcement} />

      <div className="flex flex-col gap-6 md:flex-row md:items-start">
        <LibraryTree currentId={data.id} cible={targetItem} />

        <section className="min-w-0 flex-1">
          {!data.root && <FolderAccess key={data.id} dossier={data} />}
          <p role="status" className={drop.isPending || sent ? "m-0 mb-4 text-sm font-semibold text-encre" : "sr-only"}>
            {drop.isPending ? sending : sent}
          </p>
          {drop.isPending && <progress aria-label="Envoi des fichiers" max={1} value={progress} className="mb-4 block h-2 w-full max-w-sm" />}
          {failure && (
            <p role="alert" className="m-0 mb-4 text-sm font-bold text-alerte [overflow-wrap:anywhere]">
              {failure}
            </p>
          )}
          {dropTarget && (
            <>
              {dropTarget.folderId === null && (
                <div aria-hidden="true" className="pointer-events-none fixed inset-2 z-30 rounded-2xl border-2 border-dashed border-prune md:left-[88px]" />
              )}
              <p aria-hidden="true" className="pointer-events-none fixed bottom-24 left-1/2 z-40 m-0 max-w-[90vw] -translate-x-1/2 truncate rounded-full bg-encre px-5 py-3 text-sm font-bold text-white shadow-lg">
                Dépose pour envoyer dans « {folderName(dropTarget.folderId ?? data.id)} »
              </p>
            </>
          )}

          {menu && (
            <form onSubmit={submit} className="mb-6 rounded-2xl border border-encre/10 bg-white p-4 shadow-sm">
              <p className="m-0 mb-3 font-bold text-encre">
                {menu === "dossier" ? "Nouveau dossier" : menu === "document" ? "Nouveau document" : "Lien Google Drive"}
              </p>
              <label className="mb-3 block text-sm font-medium text-encre">
                Titre
                <input className="mt-1 w-full rounded-lg border border-encre/20 px-3 py-2" value={title} onChange={(e) => setTitle(e.target.value)} required={menu !== "lien"} autoFocus />
              </label>
              {menu === "lien" && (
                <label className="mb-3 block text-sm font-medium text-encre">
                  Adresse
                  <input className="mt-1 w-full rounded-lg border border-encre/20 px-3 py-2" value={url} onChange={(e) => setUrl(e.target.value)} required type="url" placeholder="https://drive.google.com/…" />
                </label>
              )}
              <div className="flex gap-2">
                <Button type="submit" variant="primary">
                  Créer
                </Button>
                <Button onClick={() => setMenu(null)}>Annuler</Button>
              </div>
            </form>
          )}
          {refusal && (
            <p role="alert" className="mb-4 rounded-xl bg-white px-4 py-3 text-sm text-rouge">
              {refusal}
            </p>
          )}
          {panel?.quoi === "renommer" && (
            <RenamePanel
              key={panel.item.id}
              item={panel.item}
              envoi={rename.isPending}
              erreur={actionError}
              onCancel={() => setPanel(null)}
              onValidate={(t) =>
                rename.mutate(
                  { id: panel.item.id, title: t },
                  { onSuccess: () => (setPanel(null), setReview({ texte: `Renommé en « ${t} ».` })), onError: (e) => setActionError(refusalReason(e)) },
                )
              }
            />
          )}
          {panel?.quoi === "deplacer" && (
            <MovePanel
              nom={panel.nom}
              ids={panel.ids}
              currentFolder={data.id}
              envoi={move.isPending}
              erreur={actionError}
              onCancel={() => setPanel(null)}
              onValidate={(id) => moveTo(panel.ids, id)}
            />
          )}
          {review && (
            <p role="status" className="mb-4 flex flex-wrap items-center gap-3 rounded-xl bg-tuile-lavande px-4 py-3 text-sm font-semibold text-encre">
              <span>{review.texte}</span>
              {review.render && review.render.length > 0 && (
                <button type="button" onClick={() => void render(review.render!)} className="font-bold text-prune underline underline-offset-2">
                  Annuler
                </button>
              )}
              <button type="button" aria-label="Fermer ce message" onClick={() => setReview(null)} className="ml-auto text-texte-discret hover:text-encre">
                <Icon name="close" size={16} />
              </button>
            </p>
          )}
          {data.archive?.state === "preparing" && <p className="mb-4 text-sm font-semibold text-texte-discret">Archive en préparation…</p>}
          {data.archive?.state === "ready" && (
            <p className="mb-4 flex flex-wrap items-center gap-3 rounded-xl border border-encre/10 bg-white px-4 py-3 text-sm text-encre">
              <Icon name="download" size={17} />
              <span>
                Archive prête : <strong>{data.archive.filename}</strong> ({readableSize(data.archive.byte_size)}, {whenReadable(data.archive.created_at)})
              </span>
              <a href={data.archive.url} className="font-bold text-prune underline underline-offset-2">
                Télécharger l'archive
              </a>
            </p>
          )}

          <div className="mb-6 flex flex-wrap items-center gap-3" data-help="library-search">
            <SearchInput
              label="Chercher un élément par son nom"
              placeholder={data.root ? "Chercher dans toute la Bibliothèque…" : "Chercher dans ce dossier et ses sous-dossiers…"}
              value={term}
              onChange={(e) => setTerm(e.target.value)}
              className="min-w-0 flex-[1_1_20rem]"
            />
            <SegmentedControl label="Trier" valeur={sort} onChange={changeSort} choix={SORTS} />
          </div>

          {inSearch ? (
            <Results term={deferredTerm.trim()} items={results} chargement={search.isLoading} />
          ) : data.items.length === 0 ? (
            <UploadZone ecriture={data.writable} hover={dropTarget?.folderId === null} onChoose={() => fileRef.current?.click()} onCreate={open} />
          ) : (
            <>
              {chosen.size > 0 && !inSearch && (
                <SelectionBar
                  nombre={chosen.size}
                  busy={busy}
                  onMove={() => openPanel({ quoi: "deplacer", ids: [ ...chosen ], nom: nameOf([ ...chosen ]) })}
                  onDownload={() => downloadSelection([ ...chosen ])}
                  onDiscard={() => discardIds([ ...chosen ])}
                  onEmpty={() => setChosen(new Set())}
                />
              )}
              {folders.length > 0 && (
                <>
                  <h2 className="m-0 mb-3 text-secondaire font-black uppercase tracking-widest text-texte-discret">Dossiers</h2>
                  <ul className={`${LIST_CLASS} mb-8`} data-help="library-folders">
                    {folders.map((d) => (
                      <li
                        key={d.id}
                        data-drop-folder={d.id}
                        className={`${ROW_CLASS} ${targetItem === d.id ? "relative z-10 outline-2 outline-prune" : ""}`}
                      >
                        <FolderRow
                          item={d}
                          gestes={data.writable ? { choisi: chosen.has(d.id), onToggle: toggle, onAction: action, onDrag: startDragged(d) } : undefined}
                        />
                      </li>
                    ))}
                  </ul>
                </>
              )}
              {fileItems.length > 0 && (
                <>
                  <div className="mb-3 flex items-center justify-between gap-3">
                    <h2 className="m-0 text-secondaire font-black uppercase tracking-widest text-texte-discret">Fichiers</h2>
                    {data.writable && (
                      <label className="flex cursor-pointer items-center gap-2 text-sm font-bold text-encre">
                        <input
                          type="checkbox"
                          className="h-5 w-5 accent-prune"
                          checked={allChosen}
                          onChange={() => setChosen(allChosen ? new Set() : new Set(visible.map((i) => i.id)))}
                        />
                        Tout choisir
                      </label>
                    )}
                  </div>
                  <ul className={LIST_CLASS} data-help="library-files">
                    {fileItems.map((f) => (
                      <li key={f.id} className={ROW_CLASS}>
                        <FileRow
                          item={f}
                          nouveau={fresh.has(f.id)}
                          gestes={data.writable ? { choisi: chosen.has(f.id), onToggle: toggle, onAction: action, onDrag: startDragged(f) } : undefined}
                        />
                      </li>
                    ))}
                  </ul>
                </>
              )}
            </>
          )}
        </section>
      </div>
    </div>
  );
}

function MenuItem({ onClick, icon, children }: { onClick: () => void; icon: "folder" | "notes" | "link"; children: string }) {
  return (
    <button
      type="button"
      role="menuitem"
      onClick={onClick}
      className="flex min-h-10 w-full items-center gap-2.5 rounded-xl px-3 text-left text-[15px] text-encre hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune"
    >
      <Icon name={icon} size={17} />
      {children}
    </button>
  );
}

type RowActions = { choisi: boolean; onToggle: (id: number) => void; onAction: (g: Action, item: LibraryItem) => void; onDrag: (e: React.DragEvent) => void };

// Dossiers et fichiers partagent la même liste. Pas d'overflow-hidden : il
// couperait le menu « ··· » des dernières rangées ; ce sont elles qui s'arrondissent.
const LIST_CLASS = "m-0 list-none rounded-2xl border border-encre/10 bg-white p-0";
const ROW_CLASS = "border-t border-encre/10 first:rounded-t-2xl first:border-t-0 last:rounded-b-2xl *:rounded-[inherit]";

function FolderRow({ item, gestes: actions }: { item: LibraryItem; gestes?: RowActions }) {
  return (
    <div
      draggable={!!actions}
      onDragStart={actions?.onDrag}
      className={`flex items-center gap-3 px-4 py-2 transition-colors ${actions?.choisi ? "bg-tuile-lavande" : "hover:bg-canevas/60"}`}
    >
      {actions && <ChoiceCheckbox item={item} choisi={actions.choisi} onToggle={actions.onToggle} />}
      <Link
        to={`/library/folders/${item.id}`}
        draggable={false}
        className="group flex min-h-11 min-w-0 flex-1 items-center gap-3 text-encre no-underline focus-visible:outline-2 focus-visible:outline-prune"
      >
        {/* Même largeur que la pastille d'un fichier : les titres des deux listes s'alignent. */}
        <span className="flex w-11 shrink-0 justify-center">
          <YellowFolder />
        </span>
        <span className="flex min-w-0 flex-1 flex-col sm:flex-row sm:items-center sm:gap-4">
          <span className="flex min-w-0 items-center gap-1.5 font-bold sm:flex-1">
            <span className="truncate group-hover:underline">{item.title}</span>
            {item.restricted && (
              <span className="shrink-0 text-texte-discret">
                <Icon name="cadenas" size={14} label="Accès restreint" />
              </span>
            )}
          </span>
          <span className="shrink-0 text-sm text-texte-discret">{content(item.contents)}</span>
        </span>
      </Link>
      {actions && <ItemMenu item={item} onAction={actions.onAction} />}
    </div>
  );
}

export function YellowFolder() {
  return (
    <svg width="34" height="34" viewBox="0 0 24 24" aria-hidden className="shrink-0">
      <path d="M3 6.5A1.5 1.5 0 0 1 4.5 5H9l2 2h8.5A1.5 1.5 0 0 1 21 8.5v9a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5z" fill="var(--color-point-miel)" stroke="var(--color-data-depenses)" strokeWidth="1.2" strokeLinejoin="round" />
    </svg>
  );
}

const linkOf = (item: LibraryItem) =>
  item.type === "vault"
    ? `/library/folders/${item.id}`
    : item.type === "document"
      ? `/library/documents/${item.id}`
      : item.type === "upload"
        ? `/library/files/${item.id}`
        : `/library/links/${item.id}`;

function FileRow({
  item,
  nouveau: fresh = false,
  withFolder = false,
  gestes: actions,
}: {
  item: LibraryItem;
  nouveau?: boolean;
  withFolder?: boolean;
  gestes?: RowActions;
}) {
  const bytes = item.file?.byte_size;
  const download = item.type === "upload" ? item.file?.download_url : null;
  return (
    <div
      draggable={!!actions}
      onDragStart={actions?.onDrag}
      className={`flex items-center gap-3 px-4 py-3 ${actions?.choisi ? "bg-tuile-lavande" : fresh ? "bg-carte-journee" : ""}`}
    >
      {actions && <ChoiceCheckbox item={item} choisi={actions.choisi} onToggle={actions.onToggle} />}
      {item.type === "vault" ? <YellowFolder /> : <Badge item={item} />}
      <Link to={linkOf(item)} draggable={false} className="min-w-0 flex-1 text-encre no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune">
        <span className="block truncate font-bold">{item.title}</span>
        <span className="block truncate text-sm text-texte-discret">
          {withFolder && item.folder ? `Dans ${[ ...item.folder.path.slice(1), item.folder.title ].join(" › ") || item.folder.title} · ` : ""}
          {meta(item)}
        </span>
      </Link>
      {bytes != null && <span className="hidden w-20 shrink-0 text-right text-sm text-texte-discret sm:block">{readableSize(bytes)}</span>}
      {download && (
        <a
          href={download}
          className="inline-flex h-10 w-10 shrink-0 items-center justify-center rounded-full text-encre hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune"
          aria-label={`Télécharger ${item.title}`}
          title="Télécharger"
        >
          <Icon name="download" size={18} />
        </a>
      )}
      {actions && <ItemMenu item={item} onAction={actions.onAction} />}
    </div>
  );
}

// Le type d'un élément, en pastille de couleur : PDF, image, tableur, Drive…
export function Badge({ item }: { item: LibraryItem }) {
  const { libelle: label, couleur: color } = kind(item);
  const [broken, setBroken] = useState(false);
  // Une image se montre en vignette ; tout le reste (et une vignette qui ne
  // charge pas) garde sa pastille de type, plus lisible qu'une page de PDF réduite.
  const thumbnail = item.file?.content_type?.startsWith("image/") ? item.file.thumbnail_url : null;
  if (thumbnail && !broken)
    return <img src={thumbnail} alt="" onError={() => setBroken(true)} className="h-12 w-11 shrink-0 rounded-lg border border-encre/10 object-cover" />;
  return (
    <span className="flex h-12 w-11 shrink-0 items-end justify-center rounded-lg border-[1.5px] bg-white pb-1.5" style={{ borderColor: color }}>
      <span className="rounded px-1 text-[10px] font-black leading-4 text-white" style={{ background: color }}>
        {label}
      </span>
    </span>
  );
}

export function kind(item: LibraryItem): { libelle: string; couleur: string; nom: string } {
  if (item.type === "document") return { libelle: "Doc", couleur: "var(--color-prune)", nom: "Document" };
  if (item.type === "cloud_link") return { libelle: "Drive", couleur: "#1a73e8", nom: "Lien Google Drive" };
  const type = item.file?.content_type ?? "";
  const ext = /\.([a-z0-9]{1,5})$/i.exec(item.file?.filename ?? item.title)?.[1]?.toUpperCase();
  if (type === "application/pdf") return { libelle: "PDF", couleur: "#a3271f", nom: "PDF" };
  if (type.startsWith("image/")) return { libelle: ext ?? "IMG", couleur: "var(--color-vert-action)", nom: "Image" };
  if (/sheet|excel|csv/.test(type)) return { libelle: ext ?? "XLS", couleur: "var(--color-vert-action-fort)", nom: "Tableur" };
  if (/word|opendocument\.text/.test(type)) return { libelle: ext ?? "DOC", couleur: "#234766", nom: "Texte" };
  if (type.startsWith("video/")) return { libelle: ext ?? "VID", couleur: "#234766", nom: "Vidéo" };
  if (type.startsWith("audio/")) return { libelle: ext ?? "SON", couleur: "#234766", nom: "Son" };
  return { libelle: ext ?? "FIC", couleur: "var(--color-texte-discret)", nom: ext ? `Fichier ${ext}` : "Fichier" };
}

export function meta(item: LibraryItem): string {
  const chunks = [ item.type === "vault" ? "Dossier" : kind(item).nom ];
  if (item.file?.byte_size != null) chunks.push(readableSize(item.file.byte_size));
  const when = whenReadable(item.type === "document" ? item.updated_at : item.created_at);
  const verb = item.type === "document" ? "modifié" : "ajouté";
  const who = item.creator?.name ? ` par ${item.creator.name}` : "";
  if (when) chunks.push(`${verb}${who} ${when}`);
  return chunks.join(" · ");
}

// « aujourd'hui à 16:37 », « hier à 9:05 », « le 16 nov. », « le 3 mars 2025 ».
export function whenReadable(iso: string, currentNow = new Date()): string {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "";
  const hour = d.toLocaleTimeString("fr-BE", { hour: "2-digit", minute: "2-digit" });
  const day = (x: Date) => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
  const gap = Math.round((day(currentNow) - day(d)) / 86_400_000);
  if (gap === 0) return `aujourd’hui à ${hour}`;
  if (gap === 1) return `hier à ${hour}`;
  const options: Intl.DateTimeFormatOptions =
    d.getFullYear() === currentNow.getFullYear() ? { day: "numeric", month: "short" } : { day: "numeric", month: "short", year: "numeric" };
  return `le ${d.toLocaleDateString("fr-BE", options)}`;
}

function content(c?: { folders: number; files: number }): string {
  if (!c || (c.folders === 0 && c.files === 0)) return "Vide";
  const parts = [];
  if (c.folders) parts.push(`${c.folders} dossier${c.folders > 1 ? "s" : ""}`);
  if (c.files) parts.push(`${c.files} fichier${c.files > 1 ? "s" : ""}`);
  return parts.join(" · ");
}

// Sous le titre : « 4 dossiers · 8 fichiers (7,7 Mo) », ou « Ce dossier est vide. »
export function summary(items: LibraryItem[]): string {
  const nbFolders = items.filter((i) => i.type === "vault").length;
  const other = items.filter((i) => i.type !== "vault");
  if (nbFolders === 0 && other.length === 0) return "Ce dossier est vide.";
  const bytes = other.reduce((s, i) => s + (i.file?.byte_size ?? 0), 0);
  const parts = [];
  if (nbFolders) parts.push(`${nbFolders} dossier${nbFolders > 1 ? "s" : ""}`);
  if (other.length) parts.push(`${other.length} fichier${other.length > 1 ? "s" : ""}${bytes ? ` (${readableSize(bytes)})` : ""}`);
  return parts.join(" · ");
}

const weight = (i: LibraryItem) => i.file?.byte_size ?? (i.contents ? i.contents.files + i.contents.folders : 0);

export function sortBy(items: LibraryItem[], sort: Sort): LibraryItem[] {
  const byName = (a: LibraryItem, b: LibraryItem) => a.title.localeCompare(b.title, "fr", { sensitivity: "base", numeric: true });
  const copy = [ ...items ];
  if (sort === "recents") return copy.sort((a, b) => (a.updated_at < b.updated_at ? 1 : a.updated_at > b.updated_at ? -1 : byName(a, b)));
  if (sort === "taille") return copy.sort((a, b) => weight(b) - weight(a) || byName(a, b));
  return copy.sort(byName);
}

function Results({ term, items, chargement: loading }: { term: string; items: LibraryItem[]; chargement: boolean }) {
  if (loading) return <Skeleton label="Recherche en cours" lignes={3} />;
  if (items.length === 0)
    return (
      <p className="rounded-2xl border border-dashed border-encre/20 bg-fond-vide p-8 text-center text-texte-discret">
        Rien ne s’appelle « {term} » ici.
      </p>
    );
  return (
    <>
      <h2 className="m-0 mb-3 text-secondaire font-black uppercase tracking-widest text-texte-discret">
        {items.length} résultat{items.length > 1 ? "s" : ""}
      </h2>
      <ul className="m-0 list-none overflow-hidden rounded-2xl border border-encre/10 bg-white p-0">
        {items.map((i) => (
          <li key={i.id} className="border-t border-encre/10 first:border-t-0">
            <FileRow item={i} withFolder />
          </li>
        ))}
      </ul>
    </>
  );
}

// Un dossier vide : une grande zone où glisser des fichiers depuis l'ordinateur
// (le dépôt lui-même est pris par toute la fenêtre, `useFileDrop`).
function UploadZone({
  ecriture: writing,
  hover,
  onChoose,
  onCreate,
}: {
  ecriture: boolean;
  hover: boolean;
  onChoose: () => void;
  onCreate: (what: "document" | "lien") => void;
}) {
  if (!writing)
    return <p className="rounded-2xl border border-dashed border-encre/20 bg-fond-vide p-8 text-center text-texte-discret">Ce dossier est vide.</p>;
  return (
    <div
      data-help="library-drop-zone"
      className={`flex min-h-80 flex-col items-center justify-center rounded-3xl border-2 border-dashed p-8 text-center ${hover ? "border-prune bg-tuile-lavande" : "border-encre/15 bg-fond-vide"}`}
    >
      <span className="text-prune">
        <Icon name="send" size={40} />
      </span>
      <h2 className="m-0 mt-3 text-h3 font-black text-encre">Glisse des fichiers ici</h2>
      <p className="m-0 mt-2 max-w-md text-texte-discret">
        ou{" "}
        <button type="button" onClick={onChoose} className="font-bold text-prune underline underline-offset-2">
          choisis-les sur ton ordinateur
        </button>
        . PDF, photos, tableurs : tout passe.
      </p>
      <p className="m-0 mt-3 text-sm text-texte-discret">
        Tu peux aussi créer un{" "}
        <button type="button" onClick={() => onCreate("document")} className="font-bold text-prune underline underline-offset-2">
          document
        </button>{" "}
        ou ajouter un{" "}
        <button type="button" onClick={() => onCreate("lien")} className="font-bold text-prune underline underline-offset-2">
          lien Google Drive
        </button>
        .
      </p>
    </div>
  );
}
