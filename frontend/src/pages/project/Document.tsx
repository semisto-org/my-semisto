import { useCallback, useEffect, useRef, useState } from "react";
import { VoiceNoteReader } from "../messaging/Records";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  DOCUMENTS_LISTS,
  linkOfDocument,
  folderLink,
  projectDocumentKey,
  useProjectDocument,
  useMarkReadDocument,
  type ProjectDocument,
} from "../../api/projectDocument";
import { useArchiveRecording, useRecordingTrash } from "../../api/recordingThread";
import { TrashLink } from "./TrashLink";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { useArrivalAnnouncement } from "./arrivalAnnouncement";
import { secondaryButton as secondaryButtonClass, button as buttonClass, focus } from "./editing";
import { ItemActions } from "./ItemActions";
import { Subscribers, Comments, richBody as richBodyClass, dateAndHour, type Announce, type Target } from "./RecordingThread";

// La page d'un document d'un coffre « Docs & fichiers », d'après la v1
// (documents/show) : le titre, l'auteur et la date, le corps riche, l'historique
// des versions, les abonnés et le fil de commentaires. Dans un
// projet où l'on écrit, tout le monde peut le modifier (un document se corrige
// à plusieurs, comme en v1), l'archiver ou le mettre à la corbeille. Déplacer,
// copier, mettre en avant, lien public et historique viennent de
// `ItemActions` (partagé),
// et chaque commentaire a son menu ••• (modifier, réagir, signet, lien, corbeille).

export function Document() {
  const { id, documentId } = useParams();
  const projectId = Number(id);
  const docId = Number(documentId);
  const valid = [projectId, docId].every((n) => Number.isInteger(n) && n > 0);
  const query = useProjectDocument(projectId, docId);
  const title = useRef<HTMLHeadingElement>(null);
  const data = query.data;
  const [announcement, setAnnouncement] = useState("");
  // Le commentaire en cours vit ici : un rechargement raté ne l'efface pas.
  const [text, setText] = useState("");

  // Vider avant de reposer : la même phrase deux fois de suite est relue.
  const timer = useRef<number | undefined>(undefined);
  const announce: Announce = useCallback((t) => {
    setAnnouncement("");
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setAnnouncement(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  // « Document publié. », « Document mis à jour. » : dit à l'arrivée, focus au titre.
  useArrivalAnnouncement(Boolean(data), title, announce);

  // Ouvrir le document le marque lu, une fois par document affiché.
  const markRead = useMarkReadDocument();
  const mark = useRef<number | null>(null);
  useEffect(() => {
    if (!data || mark.current === data.document.id) return;
    mark.current = data.document.id;
    markRead.mutate({ id: data.document.id, hubId: data.projet.hub_id });
  }, [data, markRead]);

  // Des données déjà là restent affichées si un rechargement échoue.
  const notFound = !valid || (!data && query.error instanceof ApiError && [403, 404].includes(query.error.status));
  // Arriver sur la page, par un lien comme par l'adresse, pose le focus sur
  // son titre dès qu'il est là (chargé, introuvable ou en échec), une fois.
  const ready = Boolean(data) || notFound || query.isError;
  const focusSet = useRef(false);
  useEffect(() => {
    if (!ready || focusSet.current) return;
    focusSet.current = true;
    title.current?.focus();
  }, [ready]);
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
            Document introuvable
          </h1>
          <p className="m-0 text-encre-douce">
            Ce document est introuvable, ou tu n'y as pas accès.{" "}
            <Link to={valid ? `/projects/${projectId}/documents` : "/projects"} className={`font-bold text-prune underline ${focus}`}>
              {valid ? "Voir les documents du projet" : "Voir les projets"}
            </Link>
          </p>
          {valid && <TrashLink projetId={projectId} classe={`font-bold text-prune underline ${focus}`} />}
        </>
      ) : data ? (
        <Page data={data} titre={title} announce={announce} texte={text} setText={setText} />
      ) : query.isError ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Document
          </h1>
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le document.</p>
            <button type="button" onClick={() => void query.refetch().finally(() => title.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        </>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement du document…
        </p>
      )}
    </div>
  );
}

type PropsPage = {
  data: ProjectDocument;
  titre: React.RefObject<HTMLHeadingElement | null>;
  announce: Announce;
  texte: string;
  setText: (t: string) => void;
};

function Page({ data, titre: title, announce, texte: text, setText }: PropsPage) {
  const { document: doc } = data;
  const author = doc.auteur?.name ?? "Quelqu'un";
  const target: Target = {
    ...data,
    genre: "document",
    recordingId: doc.id,
    cles: [projectDocumentKey(data.projet.id, doc.id), ...DOCUMENTS_LISTS],
  };
  return (
    <>
      <article className="rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
        {doc.status === "archived" && (
          <p className="m-0 mb-2">
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Archivé</span>
          </p>
        )}
        <h1
          ref={title}
          tabIndex={-1}
          className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none"
        >
          {doc.title}
        </h1>
        <p className="m-0 mt-2 flex flex-wrap items-center gap-2 text-sm text-texte-discret">
          <span aria-hidden="true">
            <Avatar name={author} size={28} />
          </span>
          <span className="[overflow-wrap:anywhere]">
            <span className="font-bold text-encre">{author}</span> · <time dateTime={doc.created_at}>{dateAndHour(doc.created_at)}</time>
          </span>
        </p>

        {doc.body_html ? (
          <div className={`${richBodyClass} mt-4`} dangerouslySetInnerHTML={{ __html: doc.body_html }} />
        ) : (
          <p className="m-0 mt-4 italic text-texte-discret">Ce document n'a pas de texte.</p>
        )}
        {doc.note_vocale && <VoiceNoteReader note={doc.note_vocale} />}

        <Subscribers cible={target} announce={announce} />
      </article>

      {data.projet.writable && <Actions data={data} titre={title} announce={announce} />}

      {data.versions.length > 0 && <History versions={data.versions} />}

      <ItemActions recordingId={doc.id} hubId={data.projet.hub_id} announce={announce} nom="ce document" />

      <Comments cible={target} announce={announce} texte={text} setText={setText} />
    </>
  );
}

// « Historique » de la v1 : les versions d'avant, la plus récente d'abord, chacune
// repliée sous son auteur et sa date.
function History({ versions }: { versions: ProjectDocument["versions"] }) {
  return (
    <section aria-labelledby="t-historique" className="flex flex-col gap-2">
      <h2 id="t-historique" className="m-0 text-lg font-black text-encre">
        Historique ({versions.length})
      </h2>
      <ul className="m-0 flex list-none flex-col gap-2 p-0">
        {versions.map((v) => (
          <li key={v.id}>
            <details className="rounded-xl border border-encre/10 bg-white">
              <summary className={`flex min-h-11 cursor-pointer flex-wrap items-center gap-x-2 px-4 py-2 text-sm text-encre-douce ${focus}`}>
                <span>
                  Version de <span className="font-bold text-encre [overflow-wrap:anywhere]">{v.auteur?.name ?? "quelqu'un"}</span>, le{" "}
                  <time dateTime={v.created_at}>{dateAndHour(v.created_at)}</time>
                </span>
              </summary>
              <div className={`${richBodyClass} border-t border-encre/10 px-4 pb-3`} dangerouslySetInnerHTML={{ __html: v.body_html }} />
            </details>
          </li>
        ))}
      </ul>
    </section>
  );
}

// Les gestes du menu ••• de la v1, à plat : chacun dit son résultat au lecteur
// d'écran. Un refus qui retire les gestes (projet passé en lecture seule entre
// deux clics) rend le focus au titre du document.
function Actions({ data, titre: title, announce }: { data: ProjectDocument; titre: React.RefObject<HTMLHeadingElement | null>; announce: Announce }) {
  const { projet: project, document: doc, dossier: folder } = data;
  const navigate = useNavigate();
  const keys = [projectDocumentKey(project.id, doc.id), ...DOCUMENTS_LISTS];
  const archiveIt = useArchiveRecording(doc.id, keys);
  const trash = useRecordingTrash(doc.id, projectDocumentKey(project.id, doc.id), DOCUMENTS_LISTS);
  const [confirm, setConfirm] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  const trigger = useRef<HTMLButtonElement>(null);
  const busy = archiveIt.isPending || trash.isPending;
  const archive = doc.status === "archived";

  const failure = (e: unknown, defaultValue: string) => {
    if (e instanceof ApiError && e.code === "read_only_project") {
      // La page rechargée n'a plus de gestes (ni d'alerte ici) : la phrase passe
      // par la zone d'annonce, et le focus ne reste pas sur un bouton parti.
      announce("Tu lis ce projet sans pouvoir y écrire.");
      window.setTimeout(() => title.current?.focus());
      return;
    }
    setError(defaultValue);
    setNError((n) => n + 1);
  };
  const successful = (t: string) => {
    setError(null);
    announce(t);
  };

  return (
    <div className="flex flex-col gap-2">
      <ul aria-label="Gestes sur le document" className="m-0 flex list-none flex-wrap items-center gap-2 p-0 print:hidden">
        {data.edit && (
          <li>
            <Link to={`${linkOfDocument(project.id, doc.id)}/edit`} className={secondaryButtonClass}>
              Modifier
            </Link>
          </li>
        )}
        <li>
          <button
            type="button"
            aria-disabled={busy || undefined}
            onClick={() => {
              if (busy) return;
              archiveIt.mutate(
                { hubId: project.hub_id, archiver: !archive },
                {
                  onSuccess: () => successful(archive ? "Document restauré." : "Document archivé."),
                  onError: (e) => failure(e, archive ? "Le document n'a pas pu être restauré." : "Le document n'a pas pu être archivé."),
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
          texte="Mettre ce document à la corbeille ?"
          libelle="Mettre à la corbeille"
          namedByQuestion
          danger
          envoi={trash.isPending}
          onConfirm={() =>
            trash.mutate(project.hub_id, {
              onSuccess: () => navigate(folderLink(project.id, folder.id), { state: { annonce: "Document mis à la corbeille." } }),
              onError: (e) => {
                setConfirm(false);
                failure(e, "Le document n'a pas pu être mis à la corbeille.");
                window.setTimeout(() => trigger.current?.focus());
              },
            })
          }
          onCancel={() => {
            setConfirm(false);
            window.setTimeout(() => trigger.current?.focus());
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
