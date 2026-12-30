import { useCallback, useEffect, useRef, useState } from "react";
import { useQueryClient, type QueryKey } from "@tanstack/react-query";
import { Link, useNavigate, useParams } from "react-router";
import { useMe } from "../../api/me";
import { readableSize } from "../../api/directUpload";
import {
  linkInLibrary,
  useConvertToPdf,
  useMoveItems,
  useLibraryDocument,
  useDiscardItems,
  useLibraryLink,
  useNewVersion,
  useRenameItem,
  useUploadLibrary,
  type DetailShared,
  type DetailFile,
  type LibraryItem,
} from "../../api/library";
import { Button, ButtonContent, IconButton, classesButton } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { MovePanel, RenamePanel, refusalReason } from "./LibraryActions";
import { kind as kindOf, meta as metaOf, Badge, whenReadable } from "./Library";

const kind_ = (f: DetailFile) => kindOf({ id: f.id, title: f.title, type: "upload", created_at: "", updated_at: "", file: f.file }).nom;
import { CollabEditor } from "../../collab/CollabEditor";
import { PageHeader } from "../../ui/PageHeader";
import { Skeleton } from "../../ui/Feedback";
import { AnnouncementBanner, useReceivedAnnouncement } from "./receivedAnnouncement";
import { Comments, richBody as richBodyClass } from "../project/RecordingThread";

type Kind = "document" | "fichier" | "lien";

export function DocumentViewer() {
  return <Viewer genre="document" />;
}
export function FileViewer() {
  return <Viewer genre="fichier" />;
}
export function LinkViewer() {
  return <Viewer genre="lien" />;
}

function Viewer({ genre: kind }: { genre: Kind }) {
  const { id } = useParams();
  const doc = useLibraryDocument(kind === "document" ? id : undefined);
  const file = useUploadLibrary(kind === "fichier" ? id : undefined);
  const link = useLibraryLink(kind === "lien" ? id : undefined);
  const query = kind === "document" ? doc : kind === "fichier" ? file : link;
  const [text, setText] = useState("");
  const receivedAnnouncement = useReceivedAnnouncement();
  const [announcement, setAnnouncement] = useState("");
  const timer = useRef<number | undefined>(undefined);
  // Emptied first, so that the same sentence twice in a row is read out again.
  const announce = useCallback((t: string) => {
    setAnnouncement("");
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setAnnouncement(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  // The key each viewer query is cached under (api/library.ts).
  const keys: readonly QueryKey[] = [[ "bibliotheque", kind === "fichier" ? "upload" : kind, id ?? "" ]];

  if (query.isLoading) {
    return (
      <div className="max-w-page">
        <Skeleton label="Chargement du contenu" lignes={8} />
      </div>
    );
  }
  if (query.error || !query.data) {
    return <p className="m-0 text-encre">Ce contenu est introuvable.</p>;
  }

  return <RecordView key={`${kind}-${id}`} genre={kind} data={query.data} cles={keys} receivedAnnouncement={receivedAnnouncement} annonce={announcement} announce={announce} texte={text} setText={setText} />;
}

function RecordView({
  genre: kind,
  data,
  cles: keys,
  receivedAnnouncement,
  annonce: announcement,
  announce,
  texte: text,
  setText,
}: {
  genre: Kind;
  data: DetailShared;
  cles: readonly QueryKey[];
  receivedAnnouncement: string | null;
  annonce: string;
  announce: (t: string) => void;
  texte: string;
  setText: (t: string) => void;
}) {
  const { data: me } = useMe();
  const navigate = useNavigate();
  const rename = useRenameItem();
  const move = useMoveItems();
  const discard = useDiscardItems();
  const newVersion = useNewVersion();
  const convert = useConvertToPdf();
  const versionRef = useRef<HTMLInputElement>(null);
  const [panel, setPanel] = useState<"renommer" | "deplacer" | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [review, setReview] = useState<string | null>(null);
  const [progress, setProgress] = useState(0);
  const parentId = data.parent_id;
  const file = kind === "fichier" ? (data as unknown as DetailFile) : null;
  const download = file?.file?.download_url ?? null;
  const openAPart = file?.file?.preview_url ?? null;

  // The conversion runs in the background: say so when the PDF has arrived, and
  // reread the folder, where the file changed name and type.
  const qc = useQueryClient();
  const conversion = file?.pdf_conversion?.state ?? null;
  const previousConversion = useRef(conversion);
  useEffect(() => {
    const before = previousConversion.current;
    previousConversion.current = conversion;
    if (before !== "pending" || conversion !== null) return;
    setReview("Converti en PDF. Le fichier Word reste dans les versions précédentes.");
    void qc.invalidateQueries({ queryKey: [ "bibliotheque" ] });
  }, [conversion, qc]);

  // ← et → passent au voisin, comme dans la visionneuse de Claudy (sauf en écrivant).
  useEffect(() => {
    const key = (e: KeyboardEvent) => {
      const target = e.target instanceof Element ? e.target : null;
      if (e.altKey || e.metaKey || e.ctrlKey || target?.closest("input, textarea, select, [contenteditable=true], [role=textbox]")) return;
      const neighbour = e.key === "ArrowLeft" ? data.previous : e.key === "ArrowRight" ? data.next : null;
      if (neighbour) navigate(linkInLibrary(neighbour));
    };
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  }, [data.previous, data.next, navigate]);

  const breadcrumb = data.breadcrumb
    ? [
        ...data.breadcrumb.map((m, i) => ({ libelle: m.title, to: i === 0 ? "/library" : `/library/folders/${m.id}` })),
        { libelle: data.title },
      ]
    : [];

  const putToTrash = () =>
    discard.mutate([ data.id ], {
      onSuccess: () => navigate(`/library/folders/${parentId}`, { state: { annonce: `« ${data.title} » mis à la corbeille.` } }),
      onError: (e) => setReview(refusalReason(e)),
    });

  const sendVersion = (f: File | undefined) => {
    if (!f || !me?.current_hub?.id) return;
    setReview(null);
    setProgress(0);
    newVersion.mutate(
      { id: data.id, hubId: me.current_hub.id, fichier: f, progres: setProgress },
      {
        onSuccess: () => setReview(`Nouvelle version envoyée : ${f.name}. L'ancienne reste dans l'historique.`),
        onError: (e) => setReview(refusalReason(e)),
      },
    );
  };

  const convertToPdf = () => {
    setReview(null);
    convert.mutate(data.id, { onError: (e) => setReview(refusalReason(e)) });
  };

  // La fiche se présente comme sa ligne dans le dossier : pastille de type et
  // « PDF · 2,4 Mo · ajouté par … ».
  const asItem = {
    id: data.id,
    title: data.title,
    type: kind === "document" ? "document" : kind === "lien" ? "cloud_link" : "upload",
    created_at: data.created_at ?? "",
    updated_at: (data as unknown as { updated_at?: string }).updated_at ?? data.created_at ?? "",
    creator: data.creator ?? null,
    file: file?.file ?? undefined,
  } as LibraryItem;

  return (
    <div className="flex max-w-page flex-col gap-sections pb-10 lg:flex-row">
      <section className="min-w-0 flex-1">
        <div>
          <AnnouncementBanner texte={receivedAnnouncement} />
          <PageHeader
            title={
              <span className="flex min-w-0 items-center gap-3">
                <Badge item={asItem} />
                <span className="min-w-0">{data.title}</span>
              </span>
            }
            breadcrumb={breadcrumb}
            meta={metaOf(asItem)}
            actions={
              <>
                {download && (
                  <a href={download} className={classesButton("primary", true)}>
                    <ButtonContent variant="primary" enTete icon={<Icon name="download" size={15} />}>
                      Télécharger
                    </ButtonContent>
                  </a>
                )}
                {openAPart && (
                  <a href={openAPart} target="_blank" rel="noreferrer" className={classesButton("secondary", true)}>
                    Ouvrir à part
                  </a>
                )}
                {data.position && data.position.total > 1 && (
                  <span className="flex items-center gap-2">
                    <IconButton
                      label="Élément précédent"
                      disabled={!data.previous}
                      onClick={() => data.previous && navigate(linkInLibrary(data.previous))}
                    >
                      <Icon name="chevronLeft" />
                    </IconButton>
                    <span className="sr-only">
                      {data.position.index} sur {data.position.total}
                    </span>
                    <IconButton label="Élément suivant" disabled={!data.next} onClick={() => data.next && navigate(linkInLibrary(data.next))}>
                      <Icon name="chevronRight" />
                    </IconButton>
                  </span>
                )}
              </>
            }
          />
        </div>
        {review && (
          <p role="status" className="mb-0 mt-4 rounded-xl bg-tuile-lavande px-4 py-3 text-sm font-semibold text-encre">
            {review}
          </p>
        )}
        {newVersion.isPending && <progress aria-label="Envoi de la nouvelle version" max={1} value={progress} className="mt-4 block h-2 w-full max-w-sm" />}
        {panel === "renommer" && (
          <div className="mt-4">
            <RenamePanel
              item={{ id: data.id, title: data.title, type: kind === "fichier" ? "upload" : kind }}
              envoi={rename.isPending}
              erreur={error}
              onCancel={() => setPanel(null)}
              onValidate={(t) =>
                rename.mutate(
                  { id: data.id, title: t },
                  { onSuccess: () => (setPanel(null), setReview(`Renommé en « ${t} ».`)), onError: (e) => setError(refusalReason(e)) },
                )
              }
            />
          </div>
        )}
        {panel === "deplacer" && (
          <div className="mt-4">
            <MovePanel
              nom={`« ${data.title} »`}
              ids={[ data.id ]}
              currentFolder={parentId}
              envoi={move.isPending}
              erreur={error}
              onCancel={() => setPanel(null)}
              onValidate={(folderId) =>
                move.mutate(
                  { ids: [ data.id ], folderId: folderId },
                  {
                    onSuccess: (r) => (setPanel(null), setReview(`Déplacé dans « ${r.folder.title} ».`)),
                    onError: (e) => setError(refusalReason(e)),
                  },
                )
              }
            />
          </div>
        )}

        <div className="mt-6">
          {kind === "document" && me && "subject_id" in data && (
            <CollabEditor
              subjectType="Document"
              subjectId={(data as unknown as { subject_id: number }).subject_id}
              recordingId={data.id}
              user={{ id: me.id, name: me.name }}
              writable={data.writable}
              initialHtml={(data as unknown as { body_html: string | null }).body_html}
              placeholder="Écrire le document…"
            />
          )}
          {file?.pdf_conversion?.available && data.writable ? (
            <WordFile state={conversion} busy={newVersion.isPending || convert.isPending} onConvert={convertToPdf} />
          ) : kind === "fichier" && <FrameFilePreview file={(data as unknown as { file: { preview_url?: string | null; content_type?: string; url?: string } | null }).file} title={data.title} />}
          {kind === "lien" && (
            <div className="rounded-2xl border border-encre/10 bg-white p-6">
              <p className="m-0 text-texte-discret">Lien {(data as unknown as { service: string | null }).service || "externe"}</p>
              <a href={(data as unknown as { url: string }).url} target="_blank" rel="noreferrer" className="mt-2 inline-block break-all font-semibold text-prune underline-offset-2 hover:underline">
                {(data as unknown as { url: string }).url}
              </a>
              {(data as unknown as { notes_html: string | null }).notes_html && (
                <div className={`${richBodyClass} mt-4`} dangerouslySetInnerHTML={{ __html: (data as unknown as { notes_html: string | null }).notes_html || "" }} />
              )}
            </div>
          )}
        </div>
      </section>

      <aside className="w-full lg:w-80">
        <div className="sticky top-0 flex max-h-screen flex-col gap-5 overflow-y-auto pt-5 lg:pt-0">
          <p role="status" className="sr-only">
            {announcement}
          </p>
          <Details
            genre={kind}
            data={data}
            fichier={file}
            onRename={() => (setError(null), setPanel("renommer"))}
            onMove={() => (setError(null), setPanel("deplacer"))}
            onNewVersion={file ? () => versionRef.current?.click() : undefined}
            onTrash={putToTrash}
            busy={discard.isPending || newVersion.isPending || convert.isPending || conversion === "pending"}
          />
          {file && (
            <input
              ref={versionRef}
              type="file"
              className="sr-only"
              aria-label="Fichier de la nouvelle version"
              onChange={(e) => {
                sendVersion(e.target.files?.[0]);
                e.target.value = "";
              }}
            />
          )}
          {me?.current_hub && (
            <section className="rounded-2xl border border-encre/10 bg-white p-4">
            <Comments
              cible={{
                ...data,
                projet: { hub_id: me.current_hub.id, writable: data.writable },
                recordingId: data.id,
                cles: keys,
                genre: kind,
              }}
              announce={announce}
              texte={text}
              setText={setText}
            />
            </section>
          )}
        </div>
      </aside>
    </div>
  );
}

// A Word file has no preview: its place offers to turn it into a PDF, which has one.
function WordFile({ state, busy, onConvert }: { state: "pending" | "failed" | null; busy: boolean; onConvert: () => void }) {
  const pending = state === "pending";
  return (
    <section aria-labelledby="word-title" className="flex flex-col items-start gap-4 rounded-2xl border border-encre/10 bg-white p-6">
      <div>
        <h2 id="word-title" className="m-0 text-lg font-black text-encre">
          Pas d'aperçu pour un fichier Word
        </h2>
        <p className="mb-0 mt-1 max-w-prose text-texte-discret">
          Convertis-le en PDF pour le lire ici. Le PDF prend sa place, et le fichier Word reste à télécharger dans les versions précédentes.
        </p>
      </div>
      {state === "failed" && (
        <p role="alert" className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm font-semibold text-encre">
          La conversion n'a pas abouti. Le fichier Word est intact.
        </p>
      )}
      <Button onClick={onConvert} disabled={busy || pending} icon={<Icon name="transfer" size={15} />}>
        {pending ? "Conversion en cours…" : state === "failed" ? "Réessayer la conversion" : "Convertir en PDF"}
      </Button>
    </section>
  );
}

// Une image, un PDF ou une vidéo se montrent sur un fond sombre, comme dans une
// visionneuse ; le reste garde la page claire.
function FrameFilePreview(props: { file: { preview_url?: string | null; content_type?: string; url?: string } | null; title: string }) {
  const type = props.file?.content_type ?? "";
  const dark = type.startsWith("image/") || type === "application/pdf" || type.startsWith("video/");
  if (!dark) return <FilePreview {...props} />;
  return (
    <div className="flex justify-center rounded-2xl bg-encre p-4">
      <FilePreview {...props} />
    </div>
  );
}

function FilePreview({ file, title }: { file: { preview_url?: string | null; content_type?: string; url?: string } | null; title: string }) {
  if (!file) return <p className="text-texte-discret">Aucun fichier.</p>;
  const type = file.content_type ?? "";
  const src = file.preview_url ?? file.url;
  if (!src) return <p className="text-texte-discret">Aperçu indisponible.</p>;
  if (type.startsWith("image/")) return <img src={src} alt={title} className="max-h-[70vh] w-auto max-w-full rounded-xl object-contain" />;
  if (type === "application/pdf") return <embed src={src} type="application/pdf" title={title} className="h-[70vh] w-full rounded-xl" />;
  if (type.startsWith("audio/")) return <audio controls src={src} className="w-full" />;
  if (type.startsWith("video/")) return <video controls src={src} className="max-h-[70vh] w-full rounded-xl" />;
  return (
    <a href={src} className="font-semibold text-prune underline-offset-2 hover:underline">
      Télécharger le fichier
    </a>
  );
}

// Le panneau « Détails » de Claudy : ce qu'est l'élément, où il vit, qui l'a
// ajouté et qui le voit, puis les gestes de qui peut écrire.
function Details({
  genre: kind,
  data,
  fichier: file,
  onRename,
  onMove,
  onNewVersion,
  onTrash,
  busy,
}: {
  genre: Kind;
  data: DetailShared;
  fichier: DetailFile | null;
  onRename: () => void;
  onMove: () => void;
  onNewVersion?: () => void;
  onTrash: () => void;
  busy: boolean;
}) {
  const f = file?.file;
  const type = kind === "document" ? "Document" : kind === "lien" ? "Lien" : file ? kind_(file) : "Fichier";
  const rows: [string, React.ReactNode][] = [ [ "Type", type ] ];
  if (f?.byte_size != null) rows.push([ "Taille", readableSize(f.byte_size) ]);
  if (data.folder)
    rows.push([
      "Dossier",
      <Link key="d" to={data.folder.path.length === 0 ? "/library" : `/library/folders/${data.folder.id}`} className="font-bold text-prune underline-offset-2 hover:underline">
        {[ ...data.folder.path.slice(1), data.folder.title ].join(" › ") || data.folder.title}
      </Link>,
    ]);
  if (data.created_at) rows.push([ "Ajouté", `${whenReadable(data.created_at)}${data.creator ? ` par ${data.creator.name}` : ""}` ]);
  if (f?.filename && f.filename !== data.title) rows.push([ "Nom d'origine", f.filename ]);
  rows.push([
    "Accès",
    data.access ? `réservé à ${data.access.groups.map((g) => g.name).join(", ")}` : "tous les membres actifs du collectif",
  ]);
  return (
    <section aria-labelledby="details-titre" className="rounded-2xl border border-encre/10 bg-white p-4">
      <h2 id="details-titre" className="m-0 mb-2 text-lg font-black text-encre">
        Détails
      </h2>
      <dl className="m-0 text-sm">
        {rows.map(([key, value]) => (
          <div key={key} className="grid grid-cols-[7rem_1fr] gap-x-3 border-t border-encre/10 py-2.5 first:border-t-0">
            <dt className="text-texte-discret">{key}</dt>
            <dd className="m-0 min-w-0 text-encre [overflow-wrap:anywhere]">{value}</dd>
          </div>
        ))}
      </dl>
      {file?.versions && file.versions.length > 0 && (
        <details className="mt-3 text-sm">
          <summary className="cursor-pointer font-bold text-encre">
            {file.versions.length === 1 ? "1 version précédente" : `${file.versions.length} versions précédentes`}
          </summary>
          <ul className="m-0 mt-2 list-none p-0 text-texte-discret">
            {file.versions.map((v) => (
              <li key={v.id} className="border-t border-encre/10 py-2.5 first:border-t-0">
                <span className="block text-encre [overflow-wrap:anywhere]">{v.filename}</span>
                <span className="block">
                  {whenReadable(v.created_at)}
                  {v.author ? ` par ${v.author}` : ""}
                </span>
                {v.download_url && (
                  <a href={v.download_url} className="inline-flex min-h-11 items-center font-bold text-prune underline-offset-2 hover:underline lg:min-h-0">
                    Télécharger<span className="sr-only"> {v.filename}</span>
                  </a>
                )}
              </li>
            ))}
          </ul>
        </details>
      )}
      {data.writable && (
        <div className="mt-4 flex flex-wrap gap-2 border-t border-encre/10 pt-4">
          <Button onClick={onRename} icon={<Icon name="pencil" size={15} />}>Renommer</Button>
          <Button onClick={onMove} icon={<Icon name="move" size={15} />}>Déplacer</Button>
          {onNewVersion && (
            <Button onClick={onNewVersion} disabled={busy} icon={<Icon name="send" size={15} />}>
              Nouvelle version
            </Button>
          )}
          <Button variant="danger" onClick={onTrash} disabled={busy} icon={<Icon name="trash" size={15} />}>
            Corbeille
          </Button>
        </div>
      )}
    </section>
  );
}
