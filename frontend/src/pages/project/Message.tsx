import { useCallback, useEffect, useRef, useState } from "react";
import { VoiceNoteReader } from "../messaging/Records";
import { ItemActions } from "./ItemActions";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useFileInMessages } from "../../api/hubMessages";
import {
  projectMessageKey,
  useArchive,
  usePin,
  useMarkRead,
  useProjectMessage,
  usePutToTrash,
  type ProjectMessage,
} from "../../api/projectMessage";
import { TrashLink } from "./TrashLink";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { useArrivalAnnouncement } from "./arrivalAnnouncement";
import { Subscribers, Comments, Readers, richBody as richBodyClass, dateAndHour, type Announce, type Target } from "./RecordingThread";

// La page d'un message, d'après la v1 (messages/show) : la catégorie, le titre,
// l'auteur et la date, le corps riche (pièces jointes comprises),
// les abonnés et le fil de commentaires. Ici on lit, on commente, on suit, et,
// dans un projet où l'on écrit, on modifie (auteur ou admin du hub), épingle,
// archive ou met à la corbeille, comme le menu ••• de la v1. Déplacer, copier, mettre en
// avant, lien public et historique viennent de `ItemActions` (partagé) ;
// « Vu par » se lit ici ; chaque commentaire a son menu ••• (modifier, réagir, signet, lien,
// corbeille). Enregistrer une note vocale vient du fil.

const buttonClass =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton focus-visible:outline-2 focus-visible:outline-prune";

// Le HTML rendu par ActionText, à la typographie de l'app. Ses titres arrivent
// déjà abaissés sous ceux de la page (h2 dans le corps, h3 dans un commentaire).
export function Message() {
  const { id, messageId } = useParams();
  const projectId = Number(id);
  const msgId = Number(messageId);
  const valid = [projectId, msgId].every((n) => Number.isInteger(n) && n > 0);
  const query = useProjectMessage(projectId, msgId);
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
  // « Message publié. », « Message mis à jour. » : dit à l'arrivée, focus au titre.
  useArrivalAnnouncement(Boolean(data), title, announce);

  // Ouvrir le message le marque lu, une fois par message affiché.
  const markRead = useMarkRead(projectId);
  const mark = useRef<number | null>(null);
  useEffect(() => {
    if (!data || mark.current === data.message.id) return;
    mark.current = data.message.id;
    markRead.mutate({ id: data.message.id, hubId: data.projet.hub_id });
  }, [data, markRead]);

  // Un message rangé dans la section Discussions du collectif : l'ancien lien y mène.
  const browser = useNavigate();
  const range = query.error instanceof ApiError && query.error.code === "moved_to_hub_messages" ? (query.error.details as { error?: { hub_message_id?: number } }).error?.hub_message_id : undefined;
  useEffect(() => {
    if (range) browser(`/messages/${range}`, { replace: true });
  }, [range, browser]);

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
  const back = data && !data.tableau.premier ? `/projects/${projectId}/messages?board=${data.tableau.id}` : `/projects/${projectId}/messages`;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm print:hidden">
        <Link to={back} className="inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune">
          <span aria-hidden="true">←</span>
          {data ? data.tableau.title : "Messages"}
        </Link>
        {data && <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">{data.projet.name}</span>}
      </nav>

      <p role="status" className="sr-only">
        {announcement}
      </p>

      {notFound ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Message introuvable
          </h1>
          <p className="m-0 text-encre-douce">
            Ce message est introuvable, ou tu n'y as pas accès.{" "}
            <Link
              to={valid ? `/projects/${projectId}/messages` : "/projects"}
              className="font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune"
            >
              {valid ? "Voir les messages du projet" : "Voir les projets"}
            </Link>
          </p>
          {valid && <TrashLink projetId={projectId} classe="font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune" />}
        </>
      ) : data ? (
        <Page data={data} titre={title} announce={announce} texte={text} setText={setText} />
      ) : query.isError ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Message
          </h1>
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le message.</p>
            <button type="button" onClick={() => void query.refetch().finally(() => title.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        </>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement du message…
        </p>
      )}
    </div>
  );
}

type PropsPage = {
  data: ProjectMessage;
  titre: React.RefObject<HTMLHeadingElement | null>;
  announce: Announce;
  texte: string;
  setText: (t: string) => void;
};

function Page({ data, titre: title, announce, texte: text, setText }: PropsPage) {
  const { message } = data;
  const author = message.auteur?.name ?? "Quelqu'un";
  const target: Target = {
    ...data,
    genre: "message",
    recordingId: message.id,
    cles: [["project-messages", data.projet.id], projectMessageKey(data.projet.id, message.id)],
  };
  return (
    <>
      <article className="rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
        <div className="flex flex-wrap items-center gap-2">
          {message.category && (
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune [overflow-wrap:anywhere]">{message.category.label}</span>
          )}
          {message.epingle && <span className="rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-bold text-ton-attention">Épinglé</span>}
          {message.status === "archived" && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Archivé</span>}
        </div>
        <h1 ref={title} tabIndex={-1} className="m-0 mt-2 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none">
          {message.title}
        </h1>
        <p className="m-0 mt-2 flex flex-wrap items-center gap-2 text-sm text-texte-discret">
          <span aria-hidden="true">
            <Avatar name={author} size={28} />
          </span>
          <span className="[overflow-wrap:anywhere]">
            <span className="font-bold text-encre">{author}</span> · <time dateTime={message.created_at}>{dateAndHour(message.created_at)}</time>
          </span>
        </p>

        {message.body_html ? (
          <div className={`${richBodyClass} mt-4`} dangerouslySetInnerHTML={{ __html: message.body_html }} />
        ) : (
          <p className="m-0 mt-4 italic text-texte-discret">Ce message n'a pas de texte.</p>
        )}
        {message.note_vocale && <VoiceNoteReader note={message.note_vocale} />}

        <Subscribers cible={target} announce={announce} />

        <Readers lecteurs={data.lecteurs} />
      </article>

      {data.projet.writable && <Actions data={data} titre={title} announce={announce} />}

      <ItemActions recordingId={message.id} hubId={data.projet.hub_id} announce={announce} nom="ce message" />

      <Comments cible={target} announce={announce} texte={text} setText={setText} />
    </>
  );
}

const PIN_CAP = "Dix messages épinglés au maximum par tableau : désépingle d'abord.";

// Les gestes du menu ••• de la v1, à plat : chacun dit son résultat au lecteur
// d'écran. Un refus qui retire les gestes (projet passé en lecture seule entre
// deux clics) rend le focus au titre du message.
function Actions({ data, titre: title, announce }: { data: ProjectMessage; titre: React.RefObject<HTMLHeadingElement | null>; announce: Announce }) {
  const { projet: project, message, tableau: table } = data;
  const navigate = useNavigate();
  const pin = usePin(project.id, message.id);
  const archiveIt = useArchive(project.id, message.id);
  const trash = usePutToTrash(project.id, message.id);
  const file = useFileInMessages(project.id);
  const [move, setMove] = useState(false);
  const moveTrigger = useRef<HTMLButtonElement>(null);
  const [confirm, setConfirm] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  const trigger = useRef<HTMLButtonElement>(null);
  const busy = pin.isPending || archiveIt.isPending || trash.isPending || file.isPending;
  const archive = message.status === "archived";
  const back = table.premier ? `/projects/${project.id}/messages` : `/projects/${project.id}/messages?board=${table.id}`;

  const failure = (e: unknown, defaultValue: string) => {
    const text =
      e instanceof ApiError && e.code === "read_only_project"
        ? "Tu lis ce projet sans pouvoir y écrire."
        : e instanceof ApiError && e.code === "pin_cap"
          ? PIN_CAP
          : defaultValue;
    if (e instanceof ApiError && e.code === "read_only_project") {
      // La page rechargée n'a plus de gestes (ni d'alerte ici) : la phrase passe
      // par la zone d'annonce, et le focus ne reste pas sur un bouton parti.
      announce(text);
      window.setTimeout(() => title.current?.focus());
      return;
    }
    setError(text);
    setNError((n) => n + 1);
  };
  const successful = (t: string) => {
    setError(null);
    announce(t);
  };

  return (
    <div className="flex flex-col gap-2 print:hidden">
      <ul aria-label="Gestes sur le message" className="m-0 flex list-none flex-wrap items-center gap-2 p-0">
        {data.edit && (
          <li>
            <Link to={`/projects/${project.id}/messages/${message.id}/edit`} className={`${buttonClass} bg-white text-encre no-underline ring-1 ring-inset ring-prune/40`}>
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
              const wanted = !message.epingle;
              pin.mutate(wanted, {
                onSuccess: () => successful(wanted ? "Message épinglé en tête du tableau." : "Message désépinglé."),
                onError: (e) => failure(e, "L'épinglage n'a pas pu être enregistré."),
              });
            }}
            className={`${buttonClass} bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`}
          >
            {message.epingle ? "Désépingler" : "Épingler"}
          </button>
        </li>
        <li>
          <button
            type="button"
            aria-disabled={busy || undefined}
            onClick={() => {
              if (busy) return;
              archiveIt.mutate(
                { hubId: project.hub_id, archiver: !archive },
                {
                  onSuccess: () => successful(archive ? "Message restauré." : "Message archivé."),
                  onError: (e) => failure(e, archive ? "Le message n'a pas pu être restauré." : "Le message n'a pas pu être archivé."),
                },
              );
            }}
            className={`${buttonClass} bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`}
          >
            {archive ? "Restaurer" : "Archiver"}
          </button>
        </li>
        <li>
          <button
            ref={moveTrigger}
            type="button"
            aria-expanded={move}
            onClick={() => setMove(true)}
            className={`${buttonClass} bg-white text-encre ring-1 ring-inset ring-prune/40`}
          >
            Déplacer vers Discussions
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
      {move && (
        <ConfirmationOnline
          texte="Déplacer ce message vers la section Discussions du collectif ? Il y sera visible par tous les membres actifs, avec ses commentaires. L'ancien lien y mènera."
          libelle="Déplacer vers Discussions"
          namedByQuestion
          envoi={file.isPending}
          onConfirm={() =>
            file.mutate(
              { recordingIds: [message.id], hubId: project.hub_id },
              {
                onSuccess: () => navigate(`/messages/${message.id}`, { state: { annonce: "Message déplacé vers la section Discussions." } }),
                onError: (e) => {
                  setMove(false);
                  failure(e, "Le message n'a pas pu être déplacé.");
                  window.setTimeout(() => moveTrigger.current?.focus());
                },
              },
            )
          }
          onCancel={() => {
            setMove(false);
            window.setTimeout(() => moveTrigger.current?.focus());
          }}
        />
      )}
      {confirm && (
        <ConfirmationOnline
          texte="Mettre ce message à la corbeille ?"
          libelle="Mettre à la corbeille"
          namedByQuestion
          danger
          envoi={trash.isPending}
          onConfirm={() =>
            trash.mutate(project.hub_id, {
              onSuccess: () => navigate(back, { state: { annonce: "Message mis à la corbeille." } }),
              onError: (e) => {
                setConfirm(false);
                failure(e, "Le message n'a pas pu être mis à la corbeille.");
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

