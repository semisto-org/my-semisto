import { useCallback, useEffect, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { readableSize } from "../../api/directUpload";
import {
  boxLink,
  transferLink,
  projectForwardKey,
  projectInboxKey,
  useProjectBox,
  useProjectTransfer,
  type ProjectBox,
  type ProjectTransfer,
} from "../../api/projectInbox";
import { RichText } from "../../components/RichText";
import { Avatar } from "../../ui/Avatar";
import { Failure, initialFailure } from "../../ui/Failure";
import { useArrivalAnnouncement, useFocusToArrival } from "./arrivalAnnouncement";
import { secondaryButton as secondaryButtonClass, focus } from "./editing";
import { ArchiveAndTrash } from "./ArchiveAndTrash";
import { ItemActions } from "./ItemActions";
import { ToolActions } from "./ToolActions";
import { Subscribers, Comments, dateAndHour, type Announce, type Target } from "./RecordingThread";

// Les « Transferts d'e-mails » d'un projet, d'après la v1 (#47, ISC-21) :
//   · la boîte (`inboxes/show`) : l'adresse de transfert du projet et son
//     bouton « Copier », puis les e-mails transférés, le plus récent d'abord ;
//   · le lecteur (`inbox_forwards/show`) : « Transféré par », l'expéditeur, le
//     corps, les pièces jointes, puis le fil standard, où un commentaire peut
//     partir en réponse à l'expéditeur quand son adresse est connue.

function useAnnouncement() {
  const [announcement, setAnnouncement] = useState("");
  const timer = useRef<number | undefined>(undefined);
  const announce: Announce = useCallback((t) => {
    setAnnouncement("");
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setAnnouncement(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  return [announcement, announce] as const;
}

const h1TitleClass = "m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none";

function Ariane({ to, libelle: label, projet: project }: { to: string; libelle: string; projet?: string }) {
  return (
    <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm print:hidden">
      <Link to={to} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
        <span aria-hidden="true">←</span>
        <span className="[overflow-wrap:anywhere]">{label}</span>
      </Link>
      {project && <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">{project}</span>}
    </nav>
  );
}

function NotFound({ titre: title, h1, sentence: sentence, projetId: projectId }: { titre: React.RefObject<HTMLHeadingElement | null>; h1: string; sentence: string; projetId: number | null }) {
  return (
    <>
      <h1 ref={title} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
        {h1}
      </h1>
      <p className="m-0 text-encre-douce">
        {sentence}{" "}
        <Link to={projectId ? `/projects/${projectId}` : "/projects"} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
          {projectId ? "Revenir au projet" : "Voir les projets"}
        </Link>
      </p>
    </>
  );
}

const isNotFound = (e: unknown) => e instanceof ApiError && [403, 404].includes(e.status);

// ── La boîte ────────────────────────────────────────────────────────────────

export function ProjectInboxPage() {
  const { id, inboxId } = useParams();
  const projectId = Number(id);
  const boxId = Number(inboxId);
  const valid = [projectId, boxId].every((n) => Number.isInteger(n) && n > 0);
  const query = useProjectBox(valid ? projectId : 0, valid ? boxId : 0);
  const data = query.data;
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, announce] = useAnnouncement();
  useArrivalAnnouncement(Boolean(data), title, announce);
  const notFound = !valid || (!data && isNotFound(query.error));
  const failure = !notFound && initialFailure(query);
  // Le titre prend le focus à l'arrivée, et quand un nouvel essai réussit
  // (le bouton « Réessayer » s'en va, le focus ne tombe pas sur la page).
  useFocusToArrival(data ? `boite-${data.inbox.id}` : notFound ? "introuvable" : failure ? "echec" : null, title);

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <Ariane to={valid ? `/projects/${projectId}` : "/projects"} libelle={data ? data.project.name : "Le projet"} />
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {notFound ? (
        <NotFound titre={title} h1="Transferts introuvables" sentence="Cette boîte est introuvable, ou tu n'y as pas accès." projetId={valid ? projectId : null} />
      ) : data ? (
        <Box data={data} titre={title} announce={announce} />
      ) : failure ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Transferts d'e-mails
          </h1>
          <Failure quoi="les e-mails transférés" query={query} testId="inbox-echec" />
        </>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement des e-mails transférés…
        </p>
      )}
    </div>
  );
}

function Box({ data, titre: title, announce }: { data: ProjectBox; titre: React.RefObject<HTMLHeadingElement | null>; announce: Announce }) {
  const { project, inbox, forwards } = data;
  const field = useRef<HTMLInputElement>(null);
  const [copied, setCopy] = useState(false);
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(inbox.address);
      setCopy(true);
      announce("Adresse copiée.");
    } catch {
      field.current?.focus();
      field.current?.select();
      announce("La copie automatique a échoué : l'adresse est sélectionnée, copie-la avec ton clavier.");
    }
  };
  return (
    <>
      <h1 ref={title} tabIndex={-1} className={h1TitleClass}>
        {inbox.title}
      </h1>
      <ToolActions recordingId={inbox.id} hubId={project.hub_id} announce={announce} />

      <section aria-labelledby="t-adresse" className="rounded-2xl border border-encre/10 bg-fond-vide p-4 sm:p-5">
        <h2 id="t-adresse" className="m-0 text-xs font-bold uppercase tracking-widest text-texte-discret">
          Adresse de transfert du projet
        </h2>
        <div className="mt-2 flex flex-wrap items-center gap-2">
          <input
            ref={field}
            type="text"
            readOnly
            value={inbox.address}
            aria-labelledby="t-adresse"
            aria-describedby="aide-adresse"
            data-testid="inbox-address"
            className={`min-h-11 min-w-0 flex-1 basis-56 rounded-lg border border-filet-champ bg-white px-3 font-mono text-sm text-encre ${focus}`}
          />
          <button type="button" onClick={() => void copy()} className={secondaryButtonClass}>
            {copied ? "Copiée" : "Copier"}
          </button>
        </div>
        <p id="aide-adresse" className="m-0 mt-2 text-xs text-texte-discret">
          Transfère un e-mail à cette adresse : il arrive ici, et l'équipe peut en discuter ou répondre à son expéditeur.
        </p>
      </section>

      {forwards.length === 0 ? (
        <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce">Aucun e-mail transféré pour l'instant.</p>
      ) : (
        <ul aria-label="E-mails transférés" className="m-0 flex list-none flex-col gap-2 p-0">
          {forwards.map((f) => {
            const de = f.from ?? "Expéditeur inconnu";
            return (
              <li key={f.id}>
                <Link
                  to={transferLink(project.id, f.id)}
                  className={`flex gap-3 rounded-xl border border-encre/10 bg-white p-4 text-encre no-underline hover:border-encre/30 hover:bg-survol-liste ${focus}`}
                >
                  <span aria-hidden="true" className="flex-none">
                    <Avatar name={de} src={null} size={36} />
                  </span>
                  <span className="flex min-w-0 flex-1 flex-col gap-0.5">
                    <span className="flex flex-wrap items-baseline justify-between gap-x-2">
                      <span className="min-w-0 font-bold [overflow-wrap:anywhere]">{f.title}</span>
                      <time dateTime={f.created_at} className="flex-none text-xs text-texte-discret">
                        {dateAndHour(f.created_at)}
                      </time>
                    </span>
                    <span className="text-sm text-encre-douce [overflow-wrap:anywhere]">De {de}</span>
                    {f.snippet && <span className="line-clamp-2 text-sm text-texte-discret [overflow-wrap:anywhere]">{f.snippet}</span>}
                    <span className="mt-1 flex flex-wrap gap-x-3 text-xs text-texte-discret">
                      {f.forwarded_by && <span>Transféré par {f.forwarded_by}</span>}
                      {f.comments_count > 0 && (
                        <span>
                          {f.comments_count} commentaire{f.comments_count > 1 ? "s" : ""}
                        </span>
                      )}
                    </span>
                  </span>
                </Link>
              </li>
            );
          })}
        </ul>
      )}
    </>
  );
}

// ── Le lecteur ──────────────────────────────────────────────────────────────

export function ProjectForwardPage() {
  const { id, forwardId } = useParams();
  const projectId = Number(id);
  const transferId = Number(forwardId);
  const valid = [projectId, transferId].every((n) => Number.isInteger(n) && n > 0);
  const query = useProjectTransfer(valid ? projectId : 0, valid ? transferId : 0);
  const data = query.data;
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, announce] = useAnnouncement();
  const [text, setText] = useState("");
  useArrivalAnnouncement(Boolean(data), title, announce);
  const notFound = !valid || (!data && isNotFound(query.error));
  const failure = !notFound && initialFailure(query);
  useFocusToArrival(data ? `transfert-${data.forward.id}` : notFound ? "introuvable" : failure ? "echec" : null, title);
  const back = data?.inbox ? boxLink(projectId, data.inbox.id) : valid ? `/projects/${projectId}` : "/projects";

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <Ariane to={back} libelle={data?.inbox?.title ?? "Le projet"} projet={data?.project.name} />
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {notFound ? (
        <NotFound titre={title} h1="E-mail introuvable" sentence="Cet e-mail transféré est introuvable, ou tu n'y as pas accès." projetId={valid ? projectId : null} />
      ) : data ? (
        <Reader data={data} titre={title} announce={announce} texte={text} setText={setText} />
      ) : failure ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            E-mail transféré
          </h1>
          <Failure quoi="l'e-mail" query={query} testId="forward-echec" />
        </>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement de l'e-mail…
        </p>
      )}
    </div>
  );
}

type ReaderProps = {
  data: ProjectTransfer;
  titre: React.RefObject<HTMLHeadingElement | null>;
  announce: Announce;
  texte: string;
  setText: (t: string) => void;
};

function Reader({ data, titre: title, announce, texte: text, setText }: ReaderProps) {
  const { forward, project } = data;
  const keys = [projectForwardKey(project.id, forward.id), ...(data.inbox ? [projectInboxKey(project.id, data.inbox.id)] : [])];
  const target: Target = { ...data, projet: project, genre: "e-mail", recordingId: forward.id, cles: keys };
  const de = forward.from_name ?? forward.from_email ?? "Expéditeur inconnu";
  return (
    <>
      <article className="rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
        {forward.forwarded_by && (
          <p className="m-0 mb-2">
            <span className="rounded-full bg-tuile-lavande px-3 py-1 text-xs font-bold text-encre-douce">Transféré par {forward.forwarded_by.name}</span>
          </p>
        )}
        <h1 ref={title} tabIndex={-1} className={h1TitleClass}>
          {forward.title}
        </h1>
        <div className="mt-3 flex items-center gap-3">
          <span aria-hidden="true" className="flex-none">
            <Avatar name={de} src={null} size={36} />
          </span>
          <p className="m-0 min-w-0 text-sm text-encre-douce">
            <span className="font-bold text-encre [overflow-wrap:anywhere]" data-testid="forward-from">
              {de}
              {forward.from_name && forward.from_email && <span className="font-normal text-texte-discret"> &lt;{forward.from_email}&gt;</span>}
            </span>
            <br />
            <time dateTime={forward.created_at} className="text-xs text-texte-discret">
              {dateAndHour(forward.created_at)}
            </time>
          </p>
        </div>
        {forward.body_html ? (
          <div className="mt-5 overflow-x-auto">
            <RichText html={forward.body_html} level={2} className="text-[15px] text-encre" data-testid="forward-body" />
          </div>
        ) : (
          <p className="m-0 mt-5 text-texte-discret">Cet e-mail n'a pas de texte.</p>
        )}
        {forward.attachments.length > 0 && (
          <section aria-labelledby="t-pieces" className="mt-5">
            <h2 id="t-pieces" className="m-0 text-xs font-bold uppercase tracking-widest text-texte-discret">
              Pièces jointes
            </h2>
            <ul className="m-0 mt-2 flex list-none flex-col gap-1.5 p-0">
              {forward.attachments.map((a) => (
                <li key={a.id}>
                  <a
                    href={a.url}
                    className={`inline-flex min-h-11 max-w-full items-center gap-2 rounded-lg border border-encre/10 px-3 text-sm text-encre no-underline hover:bg-survol-liste ${focus}`}
                  >
                    <span className="min-w-0 [overflow-wrap:anywhere]">{a.name}</span>
                    <span className="flex-none text-xs text-texte-discret">{readableSize(a.size)}</span>
                  </a>
                </li>
              ))}
            </ul>
          </section>
        )}
        <Subscribers cible={target} announce={announce} />
      </article>
      <ArchiveAndTrash
        recordingId={forward.id}
        hubId={project.hub_id}
        writable={project.writable}
        genre="e-mail"
        feminine={false}
        archive={forward.status === "archived"}
        page={projectForwardKey(project.id, forward.id)}
        lists={data.inbox ? [projectInboxKey(project.id, data.inbox.id)] : []}
        output={data.inbox ? boxLink(project.id, data.inbox.id) : `/projects/${project.id}`}
        announce={announce}
      />
      <ItemActions recordingId={forward.id} hubId={project.hub_id} announce={announce} nom="cet e-mail" />
      <Comments cible={target} announce={announce} texte={text} setText={setText} reponseA={data.can_reply ? forward.from_email : null} />
    </>
  );
}
