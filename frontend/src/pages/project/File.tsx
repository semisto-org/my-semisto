import { useCallback, useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { folderLink, DOCUMENTS_LISTS, useMarkReadDocument } from "../../api/projectDocument";
import {
  linkOfFile,
  projectUploadKey,
  PROJECT_FILE_MAX_SIZE,
  useProjectFile,
  useEditFile,
  useReplaceFile,
  type ProjectFile,
} from "../../api/projectUpload";
import { useArchiveRecording, useRecordingTrash } from "../../api/recordingThread";
import { readableSize } from "../../api/directUpload";
import { TrashLink } from "./TrashLink";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { type EditorHandle } from "../messaging/RichEditor";
import { textOf } from "../messaging/rich";
import { useArrivalAnnouncement } from "./arrivalAnnouncement";
import { useFocusAfter } from "../hub/SettingsLayout";
import { help as helpClass, button as buttonClass, secondaryButton as secondaryButtonClass, field as fieldClass, TitleField, Body, label as labelClass, focus, subtleLink as subtleLinkClass, useAlert } from "./editing";
import { ItemActions } from "./ItemActions";
import { SendingBar } from "./SendingBar";
import { FileTranscription } from "./FileTranscription";
import { Subscribers, Comments, richBody as richBodyClass, dateAndHour, type Announce, type Target } from "./RecordingThread";

// La page d'un fichier d'un coffre « Docs & fichiers », d'après la v1
// (uploads/show) : les fichiers voisins du dossier, le nom, l'auteur et la
// date, « Télécharger », l'aperçu (image, PDF, audio, vidéo), le type, la
// taille, la légende et les notes, « Renommer ou annoter », « Remplacer par
// une nouvelle version », les versions d'avant, les abonnés et le
// fil. Les liens de fichier sont signés et expirent : la page les relit.
// Chaque commentaire a son menu ••• (modifier, réagir, signet, lien, corbeille).
// La transcription d'un fichier audio (lancer, suivre, relancer, retranscrire) a son
// bloc. Déplacer, copier, lien public et historique viennent de `ItemActions`.

const MISSING_NAME = "Donne un nom à ce fichier.";
const fileRefusal = (e: unknown, defaultValue: string) => {
  if (!(e instanceof ApiError)) return defaultValue;
  switch (e.code) {
    case "read_only_project":
      return "Tu lis ce projet sans pouvoir y écrire.";
    case "title_required":
      return MISSING_NAME;
    case "notes_not_editable":
      return "Les notes de ce fichier portent un élément que cet éditeur ne sait pas garder (une vidéo ou un cadre intégré) : elles restent telles quelles.";
    case "too_large":
      return `Ce fichier dépasse ${readableSize(PROJECT_FILE_MAX_SIZE)}, le maximum pour un fichier du projet. Choisis-en un plus léger.`;
    case "upload_failed":
    case "upload_incomplete":
      return "L'envoi du fichier a échoué. Réessaie.";
    default:
      return defaultValue;
  }
};

export function FileItem() {
  const { id, uploadId } = useParams();
  const projectId = Number(id);
  const fileId = Number(uploadId);
  const valid = [projectId, fileId].every((n) => Number.isInteger(n) && n > 0);
  const query = useProjectFile(projectId, fileId);
  const title = useRef<HTMLHeadingElement>(null);
  const data = query.data;
  const [announcement, setAnnouncement] = useState("");
  const [text, setText] = useState("");
  // Le commentaire en cours appartient à CE fichier : passer au voisin le vide.
  useEffect(() => setText(""), [fileId]);

  const timer = useRef<number | undefined>(undefined);
  const announce: Announce = useCallback((t) => {
    setAnnouncement("");
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setAnnouncement(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  useArrivalAnnouncement(Boolean(data), title, announce);

  const markRead = useMarkReadDocument();
  const mark = useRef<number | null>(null);
  useEffect(() => {
    if (!data || mark.current === data.fichier.id) return;
    mark.current = data.fichier.id;
    markRead.mutate({ id: data.fichier.id, hubId: data.projet.hub_id });
  }, [data, markRead]);

  const notFound = !valid || (!data && query.error instanceof ApiError && [403, 404].includes(query.error.status));
  // Arriver sur un fichier, par un lien, par l'adresse ou par la flèche d'un
  // voisin, pose le focus sur son titre dès qu'il est là, une fois par fichier.
  const ready = data?.fichier.id === fileId || notFound || query.isError;
  const focusSet = useRef<number | null>(null);
  useEffect(() => {
    if (!ready || focusSet.current === fileId) return;
    focusSet.current = fileId;
    title.current?.focus();
  }, [ready, fileId]);
  const back = data ? folderLink(projectId, data.dossier.id) : `/projects/${projectId}/documents`;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm print:hidden">
        <Link to={back} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          <span className="[overflow-wrap:anywhere]">{data ? data.dossier.title : "Documents"}</span>
        </Link>
        {data && <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">{data.projet.name}</span>}
      </nav>

      <p role="status" className="sr-only">
        {announcement}
      </p>

      {notFound ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Fichier introuvable
          </h1>
          <p className="m-0 text-encre-douce">
            Ce fichier est introuvable, ou tu n'y as pas accès.{" "}
            <Link to={valid ? `/projects/${projectId}/documents` : "/projects"} className={`font-bold text-prune underline ${focus}`}>
              {valid ? "Voir les documents du projet" : "Voir les projets"}
            </Link>
          </p>
          {valid && <TrashLink projetId={projectId} classe={`font-bold text-prune underline ${focus}`} />}
        </>
      ) : data ? (
        <Page key={data.fichier.id} data={data} titre={title} announce={announce} texte={text} setText={setText} />
      ) : query.isError ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Fichier
          </h1>
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le fichier.</p>
            <button type="button" onClick={() => void query.refetch().finally(() => title.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        </>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement du fichier…
        </p>
      )}
    </div>
  );
}

type PropsPage = {
  data: ProjectFile;
  titre: React.RefObject<HTMLHeadingElement | null>;
  announce: Announce;
  texte: string;
  setText: (t: string) => void;
};

function Page({ data, titre: title, announce, texte: text, setText }: PropsPage) {
  const { fichier: file, projet: project, neighbours: neighbours } = data;
  const author = file.author?.name ?? "Quelqu'un";
  const target: Target = {
    ...data,
    genre: "fichier",
    recordingId: file.id,
    cles: [projectUploadKey(project.id, file.id), ...DOCUMENTS_LISTS],
  };
  return (
    <>
      {(neighbours.previous || neighbours.following) && (
        <nav aria-label="Fichiers voisins du dossier" className="flex flex-wrap items-center justify-between gap-2 text-sm">
          {neighbours.previous ? (
            <Link
              to={linkOfFile(project.id, neighbours.previous.id)}
              className={`inline-flex min-h-11 min-w-0 items-center gap-1 text-encre-douce hover:text-encre ${focus}`}
            >
              <span aria-hidden="true">‹</span>
              <span className="font-bold">Précédent</span>
              <span className="min-w-0 truncate text-texte-discret">{neighbours.previous.title}</span>
            </Link>
          ) : (
            <span />
          )}
          {neighbours.following && (
            <Link
              to={linkOfFile(project.id, neighbours.following.id)}
              className={`inline-flex min-h-11 min-w-0 items-center gap-1 text-encre-douce hover:text-encre ${focus}`}
            >
              <span className="min-w-0 truncate text-texte-discret">{neighbours.following.title}</span>
              <span className="font-bold">Suivant</span>
              <span aria-hidden="true">›</span>
            </Link>
          )}
        </nav>
      )}

      <article className="rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
        {file.status === "archived" && (
          <p className="m-0 mb-2">
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Archivé</span>
          </p>
        )}
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="min-w-0 flex-1 basis-60">
            <h1
              ref={title}
              tabIndex={-1}
              className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none"
            >
              {file.title}
            </h1>
            <p className="m-0 mt-2 flex flex-wrap items-center gap-2 text-sm text-texte-discret">
              <span aria-hidden="true">
                <Avatar name={author} size={28} />
              </span>
              <span className="[overflow-wrap:anywhere]">
                Envoyé par <span className="font-bold text-encre">{author}</span> ·{" "}
                <time dateTime={file.created_at}>{dateAndHour(file.created_at)}</time>
              </span>
            </p>
          </div>
          {file.file?.download_url && (
            <a href={file.file.download_url} download={file.file.filename} className={`${buttonClass} bg-encre text-white`}>
              Télécharger <span className="sr-only">{file.file.filename}</span>
            </a>
          )}
        </div>

        <Preview fichier={file} />

        {file.file && (
          <dl className="m-0 mt-4 grid grid-cols-1 gap-x-6 text-sm sm:grid-cols-2">
            <div className="flex justify-between gap-2 border-b border-encre/7 py-2">
              <dt className="text-texte-discret">Type</dt>
              <dd className="m-0 min-w-0 font-bold text-encre [overflow-wrap:anywhere]">{file.file.content_type}</dd>
            </div>
            <div className="flex justify-between gap-2 border-b border-encre/7 py-2">
              <dt className="text-texte-discret">Taille</dt>
              <dd className="m-0 font-bold text-encre">{readableSize(file.file.byte_size)}</dd>
            </div>
            {file.caption && (
              <div className="flex justify-between gap-2 border-b border-encre/7 py-2 sm:col-span-2">
                <dt className="text-texte-discret">Légende</dt>
                <dd className="m-0 min-w-0 font-bold text-encre [overflow-wrap:anywhere]">{file.caption}</dd>
              </div>
            )}
          </dl>
        )}

        {file.notes_html && <div className={`${richBodyClass} mt-4`} dangerouslySetInnerHTML={{ __html: file.notes_html }} />}

        {file.transcribable && (
          <FileTranscription projetId={project.id} uploadId={file.id} hubId={project.hub_id} writable={project.writable} announce={announce} />
        )}

        <Subscribers cible={target} announce={announce} />
      </article>

      {project.writable && <Actions data={data} titre={title} announce={announce} />}

      {project.writable && data.edit && <Annotate data={data} edit={data.edit} announce={announce} />}

      {project.writable && <Replace data={data} announce={announce} />}

      <Versions versions={data.versions} />

      <ItemActions recordingId={file.id} hubId={project.hub_id} announce={announce} nom="ce fichier" />

      <Comments cible={target} announce={announce} texte={text} setText={setText} />
    </>
  );
}

// L'aperçu de la v1 : une image, un PDF, un lecteur audio ou vidéo ; sinon
// « Aperçu indisponible ». Le lien inline est signé comme le téléchargement.
function Preview({ fichier: file }: { fichier: ProjectFile["fichier"] }) {
  const frame = "mt-5 flex min-h-48 items-center justify-center overflow-hidden rounded-xl border border-encre/10 bg-fond-vide p-3";
  const f = file.file;
  const src = f?.preview_url ?? null;
  const type = f?.content_type ?? "";
  if (!f) return <p className={`${frame} m-0 text-texte-discret`}>Aucun fichier.</p>;
  if (!src) return <p className={`${frame} m-0 text-texte-discret`}>Aperçu indisponible.</p>;
  if (type.startsWith("image/"))
    return (
      <div className={frame}>
        <img src={src} alt={file.title} className="h-auto max-h-[32rem] w-auto max-w-full rounded-lg object-contain" />
      </div>
    );
  if (type === "application/pdf")
    return (
      <div className={frame}>
        <embed src={src} type="application/pdf" title={file.title} className="h-[32rem] w-full" />
      </div>
    );
  if (type.startsWith("audio/") || type.startsWith("video/"))
    return (
      <div className={frame}>
        <MediaReader genre={type.startsWith("audio/") ? "audio" : "video"} src={src} titre={file.title} />
      </div>
    );
  return <p className={`${frame} m-0 text-texte-discret`}>Aperçu indisponible.</p>;
}

// La vitesse de lecture de la v1 (#1260) : ×1, ×1,5 ou ×2, posée sur l'élément vivant sans couper le son,
// et gardée pour toute l'app (une seule clé : qui écoute ses notes vocales à ×2 les écoute toutes à ×2).
// `localStorage` est toujours sous try/catch : en navigation privée, il peut jeter.
const SPEED_KEY = "terranova:playback-rate";
const SPEEDS = [
  { rate: 1, libelle: "×1", nom: "Vitesse 1 fois" },
  { rate: 1.5, libelle: "×1,5", nom: "Vitesse 1,5 fois" },
  { rate: 2, libelle: "×2", nom: "Vitesse 2 fois" },
];
function rememberedSpeed(): number {
  try {
    const rate = parseFloat(window.localStorage.getItem(SPEED_KEY) ?? "");
    return SPEEDS.some((v) => v.rate === rate) ? rate : 1;
  } catch {
    return 1;
  }
}

function MediaReader({ genre: kind, src, titre: title }: { genre: "audio" | "video"; src: string; titre: string }) {
  const media = useRef<HTMLMediaElement>(null);
  const [rate, setRate] = useState(rememberedSpeed);
  useEffect(() => {
    if (!media.current) return;
    media.current.playbackRate = rate;
    // `defaultPlaybackRate` tient le cap si le navigateur recharge la source.
    media.current.defaultPlaybackRate = rate;
  }, [rate, src]);
  const choose = (t: number) => {
    setRate(t);
    try {
      window.localStorage.setItem(SPEED_KEY, String(t));
    } catch {
      // Navigation privée : la vitesse vaut pour cette page, et c'est tout.
    }
  };
  return (
    <div className="w-full">
      {kind === "audio" ? (
        <audio ref={media as React.RefObject<HTMLAudioElement>} controls preload="metadata" src={src} aria-label={`Écouter ${title}`} className="w-full" />
      ) : (
        <video
          ref={media as React.RefObject<HTMLVideoElement>}
          controls
          playsInline
          preload="metadata"
          src={src}
          aria-label={`Regarder ${title}`}
          className="mx-auto max-h-[32rem] w-full rounded-lg bg-black"
        />
      )}
      <div role="group" aria-label="Vitesse de lecture" className="mt-3 flex flex-wrap items-center justify-center gap-2 print:hidden">
        <span className="text-sm text-texte-discret" aria-hidden="true">
          Vitesse de lecture
        </span>
        <div className="inline-flex items-center overflow-hidden rounded-full border border-encre/10 bg-white">
          {SPEEDS.map((v) => (
            <button
              key={v.rate}
              type="button"
              aria-pressed={rate === v.rate}
              aria-label={v.nom}
              onClick={() => choose(v.rate)}
              className={`inline-flex min-h-11 min-w-11 items-center justify-center px-3 text-sm font-semibold hover:bg-survol-liste focus-visible:outline-offset-[-3px] ${
                rate === v.rate
                  ? "bg-encre text-white hover:bg-encre-douce focus-visible:outline-2 focus-visible:outline-white"
                  : `text-encre-douce ${focus}`
              }`}
            >
              {v.libelle}
            </button>
          ))}
        </div>
      </div>
    </div>
  );
}

// « Renommer ou annoter » : le nom, la légende et les notes, en place. Le
// formulaire se replie ; il s'ouvre au bouton, focus sur le nom.
function Annotate({ data, edit, announce }: { data: ProjectFile; edit: NonNullable<ProjectFile["edit"]>; announce: Announce }) {
  const ids = useId();
  const { projet: project, fichier: file } = data;
  const applyEdit = useEditFile(project.id, file.id);
  const [isOpen, setOpen] = useState(false);
  const [name, setName] = useState(file.title);
  const [caption, setCaption] = useState(file.caption ?? "");
  const [initial, setInitial] = useState(edit.notes_source_html ?? "");
  const [error, setError] = useState<string | undefined>();
  const [nError, setNError] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const editor = useRef<EditorHandle>(null);
  const nameField = useRef<HTMLInputElement>(null);
  const toggle = useRef<HTMLButtonElement>(null);
  // Le focus part après le rendu qui monte sa cible (le champ à l'ouverture, le
  // bouton « Renommer ou annoter » à la fermeture) : un minuteur partait avant
  // que React ait remonté le bouton, et le focus tombait sur BODY.
  const renderFocus = useFocusAfter();
  const busy = applyEdit.isPending;

  const open = () => {
    setName(file.title);
    setCaption(file.caption ?? "");
    setInitial(edit.notes_source_html ?? "");
    setError(undefined);
    setAlert(null);
    setOpen(true);
    renderFocus(() => nameField.current);
  };
  const close = () => {
    setOpen(false);
    renderFocus(() => toggle.current);
  };

  const save = (e: React.FormEvent) => {
    e.preventDefault();
    if (busy) return;
    if (!name.trim()) {
      setError(MISSING_NAME);
      setNError((n) => n + 1);
      setAlert(null);
      nameField.current?.focus();
      return;
    }
    setError(undefined);
    setAlert(null);
    const html = edit.notes_editable ? (editor.current?.html() ?? initial) : undefined;
    applyEdit.mutate(
      { title: name.trim(), caption: caption.trim(), notes: html === undefined ? undefined : textOf(html) ? html : "" },
      {
        onSuccess: () => {
          announce("Fichier mis à jour.");
          close();
        },
        onError: (err) => setAlert(fileRefusal(err, "Le fichier n'a pas pu être enregistré. Ta saisie est gardée.")),
      },
    );
  };

  return (
    <section aria-labelledby={`${ids}-t`} className="flex flex-col gap-3 print:hidden">
      <h2 id={`${ids}-t`} className="sr-only">
        Renommer ou annoter
      </h2>
      {!isOpen ? (
        <p className="m-0">
          <button ref={toggle} type="button" aria-expanded={false} onClick={open} className={secondaryButtonClass}>
            Renommer ou annoter
          </button>
        </p>
      ) : (
        <form noValidate onSubmit={save} className="flex flex-col gap-4 rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
          <TitleField ids={ids} libelle="Nom" titre={name} setTitle={setName} erreur={error} cle={nError} busy={busy} titleField={nameField} />
          <div className="flex flex-col gap-1">
            <label htmlFor={`${ids}-legende`} className={labelClass}>
              Légende
            </label>
            <input id={`${ids}-legende`} type="text" value={caption} onChange={(e) => setCaption(e.target.value)} readOnly={busy} className={fieldClass} />
          </div>
          {edit.notes_editable ? (
            <Body ids={ids} editor={editor} initial={initial} libelle="Notes" />
          ) : (
            <p className="m-0 rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre-douce">
              Les notes de ce fichier portent un élément que cet éditeur ne sait pas garder (une vidéo ou un cadre intégré) : elles restent telles quelles.
            </p>
          )}
          <div className="flex flex-wrap items-center gap-3">
            <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
              {busy ? "Enregistrement…" : "Enregistrer"}
            </button>
            <button type="button" onClick={close} className={subtleLinkClass}>
              Annuler
            </button>
          </div>
          {alert && (
            <p key={nAlert} role="alert" className="m-0 text-sm font-bold text-alerte">
              {alert}
            </p>
          )}
        </form>
      )}
    </section>
  );
}

// « Remplacer par une nouvelle version » : le fichier actuel passe dans les
// versions, le nouveau prend sa place. L'envoi dit sa progression.
function Replace({ data, announce }: { data: ProjectFile; announce: Announce }) {
  const ids = useId();
  const { projet: project, fichier: file } = data;
  const replace = useReplaceFile(project.id, file.id);
  const fileField = useRef<HTMLInputElement>(null);
  const [chosen, setChosen] = useState<File | null>(null);
  const [progress, setProgress] = useState(0);
  const [preparation, setPreparation] = useState(false);
  const stop = useRef<AbortController | null>(null);
  const [error, setError] = useState<string | null>(null);
  // Le champ n'est marqué invalide que quand le refus le vise (aucun fichier
  // choisi, fichier trop lourd), pas pour une panne d'envoi ou du serveur.
  const [invalid, setInvalid] = useState(false);
  const [nError, setNError] = useState(0);
  const renderFocus = useFocusAfter();
  const busy = replace.isPending;

  const fail = (t: string, field: boolean) => {
    setError(t);
    setInvalid(field);
    setNError((n) => n + 1);
    renderFocus(() => fileField.current);
  };

  const send = (e: React.FormEvent) => {
    e.preventDefault();
    if (busy) return;
    if (!chosen) return fail("Choisis le fichier qui remplace celui-ci.", true);
    if (chosen.size > PROJECT_FILE_MAX_SIZE) return fail(fileRefusal(new ApiError(422, "too_large"), ""), true);
    setError(null);
    setInvalid(false);
    setProgress(0);
    setPreparation(true);
    const check = new AbortController();
    stop.current = check;
    replace.mutate(
      { fichier: chosen, hubId: project.hub_id, progres: setProgress, etape: (t) => setPreparation(t === "empreinte"), signal: check.signal },
      {
        onSuccess: () => {
          setChosen(null);
          if (fileField.current) fileField.current.value = "";
          announce("Nouvelle version enregistrée. L'ancienne est gardée dans les versions.");
        },
        onError: (err) => {
          if (check.signal.aborted) {
            announce("Envoi annulé. Le fichier actuel n'a pas changé.");
            return renderFocus(() => fileField.current);
          }
          fail(fileRefusal(err, "La nouvelle version n'a pas pu être enregistrée."), err instanceof ApiError && err.code === "too_large");
        },
      },
    );
  };

  return (
    <section aria-labelledby={`${ids}-t`} className="flex flex-col gap-2 print:hidden rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
      <h2 id={`${ids}-t`} className="m-0 text-lg font-black text-encre">
        Remplacer par une nouvelle version
      </h2>
      <p id={`${ids}-aide`} className={helpClass}>
        Le fichier actuel reste téléchargeable dans les versions. {readableSize(PROJECT_FILE_MAX_SIZE)} au plus.
      </p>
      <form noValidate onSubmit={send} className="flex flex-wrap items-center gap-3">
        <label htmlFor={`${ids}-fichier`} className="sr-only">
          Nouvelle version
        </label>
        <input
          ref={fileField}
          id={`${ids}-fichier`}
          type="file"
          // aria-disabled plutôt que disabled : le champ reste focalisable et
          // lu pendant l'envoi ; la garde empêche d'ouvrir le sélecteur.
          aria-disabled={busy || undefined}
          onClick={(e) => {
            if (busy) e.preventDefault();
          }}
          onDrop={(e) => {
            if (busy) e.preventDefault();
          }}
          onChange={(e) => {
            if (busy) return;
            setChosen(e.target.files?.[0] ?? null);
          }}
          aria-invalid={error && invalid ? true : undefined}
          aria-describedby={error ? `${ids}-erreur ${ids}-aide` : `${ids}-aide`}
          className={`min-h-11 max-w-full text-sm ${focus}`}
        />
        <button type="submit" aria-disabled={busy || undefined} className={secondaryButtonClass}>
          {busy ? "Envoi…" : "Remplacer"}
        </button>
        {busy && (
          <button type="button" onClick={() => stop.current?.abort()} className={secondaryButtonClass}>
            Annuler l'envoi
          </button>
        )}
      </form>
      {busy && chosen && <SendingBar nom={chosen.name} fraction={progress} preparation={preparation} announce={announce} />}
      {error && (
        <p key={nError} id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </section>
  );
}

function Versions({ versions }: { versions: ProjectFile["versions"] }) {
  return (
    <section aria-labelledby="t-versions" className="flex flex-col gap-2">
      <h2 id="t-versions" className="m-0 text-lg font-black text-encre">
        Versions d'avant ({versions.length})
      </h2>
      {versions.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Aucune version antérieure.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {versions.map((v) => (
            <li key={v.id} className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-encre/10 bg-white px-4 py-2 text-sm">
              <span className="min-w-0 text-encre-douce [overflow-wrap:anywhere]">
                <span className="font-bold text-encre">{v.filename ?? "Sans nom"}</span> · {v.author?.name ?? "quelqu'un"} ·{" "}
                <time dateTime={v.created_at}>{dateAndHour(v.created_at)}</time>
              </span>
              {v.file?.download_url && (
                <a
                  href={v.file.download_url}
                  download={v.file.filename}
                  className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}
                >
                  Télécharger <span className="sr-only">la version {v.filename}</span>
                </a>
              )}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

// Archiver, restaurer, mettre à la corbeille : le menu ••• de la v1, à plat.
function Actions({ data, titre: title, announce }: { data: ProjectFile; titre: React.RefObject<HTMLHeadingElement | null>; announce: Announce }) {
  const { projet: project, fichier: file, dossier: folder } = data;
  const navigate = useNavigate();
  const keys = [projectUploadKey(project.id, file.id), ...DOCUMENTS_LISTS];
  const archiveIt = useArchiveRecording(file.id, keys);
  const trash = useRecordingTrash(file.id, projectUploadKey(project.id, file.id), DOCUMENTS_LISTS);
  const [confirm, setConfirm] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  const trigger = useRef<HTMLButtonElement>(null);
  const renderFocus = useFocusAfter();
  const busy = archiveIt.isPending || trash.isPending;
  const archive = file.status === "archived";

  const failure = (e: unknown, defaultValue: string) => {
    if (e instanceof ApiError && e.code === "read_only_project") {
      announce("Tu lis ce projet sans pouvoir y écrire.");
      renderFocus(() => title.current);
      return;
    }
    setError(defaultValue);
    setNError((n) => n + 1);
  };

  return (
    <div className="flex flex-col gap-2">
      <ul aria-label="Gestes sur le fichier" className="print:hidden m-0 flex list-none flex-wrap items-center gap-2 p-0">
        <li>
          <button
            type="button"
            aria-disabled={busy || undefined}
            onClick={() => {
              if (busy) return;
              archiveIt.mutate(
                { hubId: project.hub_id, archiver: !archive },
                {
                  onSuccess: () => {
                    setError(null);
                    announce(archive ? "Fichier restauré." : "Fichier archivé.");
                  },
                  onError: (e) => failure(e, archive ? "Le fichier n'a pas pu être restauré." : "Le fichier n'a pas pu être archivé."),
                },
              );
            }}
            className={secondaryButtonClass}
          >
            {archive ? "Restaurer" : "Archiver"}
          </button>
        </li>
        <li>
          <button
            ref={trigger}
            type="button"
            aria-expanded={confirm}
            onClick={() => setConfirm(true)}
            className={`${buttonClass} bg-white text-alerte ring-2 ring-inset ring-alerte`}
          >
            Mettre à la corbeille
          </button>
        </li>
      </ul>
      {confirm && (
        <ConfirmationOnline
          texte="Mettre ce fichier à la corbeille ?"
          libelle="Mettre à la corbeille"
          namedByQuestion
          danger
          envoi={trash.isPending}
          onConfirm={() =>
            trash.mutate(project.hub_id, {
              onSuccess: () => navigate(folderLink(project.id, folder.id), { state: { annonce: "Fichier mis à la corbeille." } }),
              onError: (e) => {
                setConfirm(false);
                failure(e, "Le fichier n'a pas pu être mis à la corbeille.");
                renderFocus(() => trigger.current);
              },
            })
          }
          onCancel={() => {
            setConfirm(false);
            renderFocus(() => trigger.current);
          }}
        />
      )}
      {error && (
        <p key={nError} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}
