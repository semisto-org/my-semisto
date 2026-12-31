import { useCallback, useEffect, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { ApiError, api } from "../../api/client";
import { hubMessageKey, hubMessagesKey, usePinInCollective, useCollectiveMessage, type CollectiveMessage as Data } from "../../api/hubMessages";
import { Avatar, AvatarStack } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { useFollowRecording, type RecordingReaders } from "../../api/recordingThread";
import { useArrivalAnnouncement } from "../project/arrivalAnnouncement";
import { ItemActions } from "../project/ItemActions";
import { Comments, richBody as richBodyClass, dateAndHour, type Announce, type Target } from "../project/RecordingThread";

// La page d'un message de la section « Discussions » du collectif : la page d'un
// message de projet, hors projet. « Lu par » se lit par tous. Un message réservé à
// des groupes le dit en tête, en clair. Modifier : l'auteur ou un admin du hub ;
// épingler : les admins ; archiver : qui peut modifier.
//
// Mise en page (référence de design du 2026-12-16) : une colonne de lecture
// étroite, et à droite la restriction (dite une seule fois), « Lu par », les
// abonnés et tous les gestes en une liste.

const buttonClass =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton focus-visible:outline-2 focus-visible:outline-prune";

export function CollectiveMessage() {
  const { messageId } = useParams();
  const id = Number(messageId);
  const valid = Number.isInteger(id) && id > 0;
  const query = useCollectiveMessage(id);
  const title = useRef<HTMLHeadingElement>(null);
  const data = query.data;
  const [announcement, setAnnouncement] = useState("");
  const [text, setText] = useState("");
  const timer = useRef<number | undefined>(undefined);
  const announce: Announce = useCallback((t) => {
    setAnnouncement("");
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setAnnouncement(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  useArrivalAnnouncement(Boolean(data), title, announce);

  // Ouvrir le message le marque lu, une fois par message affiché.
  const client = useQueryClient();
  const markRead = useMutation({
    mutationFn: (m: { id: number; hubId: number }) => api(`/recordings/${m.id}/read`, { method: "POST", hubId: m.hubId }),
    onSuccess: (_r, m) =>
      Promise.all([client.invalidateQueries({ queryKey: hubMessagesKey }), client.invalidateQueries({ queryKey: hubMessageKey(m.id) })]),
  });
  const mark = useRef<number | null>(null);
  useEffect(() => {
    if (!data || mark.current === data.message.id) return;
    mark.current = data.message.id;
    markRead.mutate({ id: data.message.id, hubId: data.projet.hub_id });
  }, [data, markRead]);

  const notFound = !valid || (!data && query.error instanceof ApiError && [403, 404].includes(query.error.status));
  const ready = Boolean(data) || notFound || query.isError;
  const focusSet = useRef(false);
  useEffect(() => {
    if (!ready || focusSet.current) return;
    focusSet.current = true;
    title.current?.focus();
  }, [ready]);

  return (
    <div className="flex max-w-page flex-col gap-sections pb-reserve-bas pt-page-haut">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm print:hidden">
        <Link to="/messages" className="inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune">
          <span aria-hidden="true">←</span>
          Discussions
        </Link>
      </nav>

      <p role="status" className="sr-only">
        {announcement}
      </p>

      {notFound ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-h1-mobile font-black leading-[1.1] text-encre focus:outline-none md:text-h1 md:leading-[1.08] md:tracking-[-.02em]">
            Message introuvable
          </h1>
          <p className="m-0 text-encre-douce">
            Ce message est introuvable, ou il est réservé à des groupes dont tu ne fais pas partie.{" "}
            <Link to="/messages" className="font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune">
              Voir les discussions
            </Link>
          </p>
        </>
      ) : data ? (
        <Page data={data} titre={title} announce={announce} texte={text} setText={setText} />
      ) : query.isError ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-h1-mobile font-black leading-[1.1] text-encre focus:outline-none md:text-h1 md:leading-[1.08] md:tracking-[-.02em]">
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

type PropsPage = { data: Data; titre: React.RefObject<HTMLHeadingElement | null>; announce: Announce; texte: string; setText: (t: string) => void };

function Page({ data, titre: title, announce, texte: text, setText }: PropsPage) {
  const { message } = data;
  const author = message.author?.name ?? "Quelqu'un";
  const target: Target = {
    ...data,
    genre: "message",
    recordingId: message.id,
    cles: [hubMessagesKey, hubMessageKey(message.id)],
  };
  return (
    <div className="flex flex-col gap-8 lg:flex-row lg:items-start lg:gap-10">
      <div className="flex min-w-0 max-w-[740px] flex-1 flex-col gap-8">
        <article className="rounded-carte bg-white p-6 shadow-card sm:px-11 sm:py-10">
          {(message.category || message.pinned || message.status === "archived") && (
            <div className="mb-3.5 flex flex-wrap items-center gap-2">
              {message.category && (
                <span className="rounded-full bg-tuile-lavande px-2.5 py-0.5 text-[12px] font-bold text-prune [overflow-wrap:anywhere]">{message.category.label}</span>
              )}
              {message.pinned && <span className="rounded-full bg-fond-vide px-2.5 py-0.5 text-[12px] font-bold text-encre-douce ring-1 ring-inset ring-encre/10">Épinglé</span>}
              {message.status === "archived" && <span className="rounded-full bg-fond-vide px-2.5 py-0.5 text-[12px] font-bold text-encre-douce ring-1 ring-inset ring-encre/10">Archivé</span>}
            </div>
          )}
          <h1 ref={title} tabIndex={-1} data-free-title className="m-0 text-[30px] font-black leading-[1.12] tracking-[-.015em] text-encre [overflow-wrap:anywhere] focus:outline-none md:text-[38px]">
            {message.title}
          </h1>
          <p className="m-0 mt-4 flex flex-wrap items-center gap-2.5 text-sm text-texte-discret">
            <span aria-hidden="true">
              <Avatar name={author} size={32} />
            </span>
            <span className="[overflow-wrap:anywhere]">
              <span className="font-bold text-encre">{author}</span> · <time dateTime={message.created_at}>{dateAndHour(message.created_at)}</time>
            </span>
          </p>

          {message.body_html ? (
            <div className={`${richBodyClass} mt-7 md:text-[17px] md:leading-[1.7]`} dangerouslySetInnerHTML={{ __html: message.body_html }} />
          ) : (
            <p className="m-0 mt-7 italic text-texte-discret">Ce message n'a pas de texte.</p>
          )}
        </article>

        <Comments cible={target} announce={announce} texte={text} setText={setText} compact />
      </div>

      <aside aria-label="À propos de ce message" className="flex w-full flex-col gap-4 lg:sticky lg:top-6 lg:w-[300px] lg:flex-none">
        {message.groupes.length > 0 && (
          <div role="note" className={`flex gap-2.5 px-4 py-3.5 ${calloutClass}`}>
            <span className="mt-0.5 flex-none text-encre-douce">
              <Icon name="cadenas" size={18} />
            </span>
            <p className="m-0 text-sm leading-normal text-encre-douce [overflow-wrap:anywhere]">
              <span className="font-bold text-encre">Réservé {message.groupes.length > 1 ? "aux groupes" : "au groupe"} {message.groupes.map((g) => g.name).join(", ")}.</span>{" "}
              Seuls {message.groupes.length > 1 ? "leurs" : "ses"} membres le lisent.
            </p>
          </div>
        )}

        <div className={`flex flex-col gap-3.5 p-4 ${calloutClass}`}>
          <ReadBy lecteurs={data.lecteurs} />
          <Follow cible={target} announce={announce} />
        </div>

        <div className={`flex flex-col p-1.5 ${calloutClass}`}>
          <Actions data={data} announce={announce} />
          <ItemActions recordingId={message.id} hubId={data.projet.hub_id} announce={announce} nom="ce message" colonne />
        </div>
      </aside>
    </div>
  );
}

const calloutClass = "rounded-2xl bg-white ring-1 ring-inset ring-encre/10";
const onTitleClass = "m-0 text-[12px] font-black uppercase tracking-[.1em] text-texte-discret";

// « Lu par 3 sur 4 » : les visages de qui l'a vu, et le détail en dépliant.
function ReadBy({ lecteurs: readers }: { lecteurs: RecordingReaders | undefined }) {
  if (!readers || (readers.seen.length === 0 && readers.not_seen.length === 0)) return null;
  const { seen: seen, not_seen: notSeen } = readers;
  const total = seen.length + notSeen.length;
  return (
    <section aria-labelledby="t-lu-par" data-testid="lecteurs" className="flex flex-col gap-2 border-b border-encre/10 pb-3.5">
      <h2 id="t-lu-par" className={onTitleClass}>
        Lu par {seen.length} sur {total}
      </h2>
      <details className="text-sm">
        <summary className="flex min-h-11 cursor-pointer list-none items-center gap-2 rounded-lg focus-visible:outline-2 focus-visible:outline-prune md:min-h-8 [&::-webkit-details-marker]:hidden">
          {seen.length > 0 && <AvatarStack names={seen.map((v) => v.name)} max={6} size={28} />}
          <span className="text-[13px] text-texte-discret underline decoration-encre/20 underline-offset-2">
            {notSeen.length === 0 ? "Tout le monde l'a lu" : notSeen.length === 1 ? `${notSeen[0]?.name ?? "Une personne"} pas encore` : `${notSeen.length} pas encore`}
          </span>
        </summary>
        <ul className="m-0 mt-2 flex max-h-48 list-none flex-col gap-1 overflow-y-auto p-0">
          {seen.map((v) => (
            <li key={v.id} className="flex items-baseline justify-between gap-3 text-encre">
              <span className="min-w-0 [overflow-wrap:anywhere]">{v.name}</span>
              <time dateTime={v.first_seen_at} className="flex-none text-xs text-texte-discret">
                {dateAndHour(v.first_seen_at)}
              </time>
            </li>
          ))}
          {notSeen.map((p) => (
            <li key={p.id} className="text-texte-discret [overflow-wrap:anywhere]">
              {p.name} <span className="text-xs">(pas encore lu)</span>
            </li>
          ))}
        </ul>
      </details>
    </section>
  );
}

// « Abonnés » : qui est prévenu à chaque commentaire, et le bouton pour suivre.
function Follow({ cible: target, announce }: { cible: Target; announce: Announce }) {
  const follow = useFollowRecording(target.recordingId, target.cles);
  const [error, setError] = useState<string | null>(null);
  const names = target.subscribers.map((a) => a.name);
  const sentence =
    names.length === 0
      ? "Personne n'est prévenu des commentaires."
      : names.length <= 2
        ? `${names.join(" et ")} ${names.length > 1 ? "sont prévenus" : "est prévenu"} à chaque commentaire.`
        : `${names.length} personnes sont prévenues à chaque commentaire.`;
  return (
    <section aria-labelledby="t-abonnes" className="flex flex-col gap-2.5">
      <h2 id="t-abonnes" className={onTitleClass}>
        Abonnés
      </h2>
      <p className="m-0 text-sm leading-normal text-encre-douce [overflow-wrap:anywhere]">{sentence}</p>
      {target.projet.writable && (
        <button
          type="button"
          data-follow
          aria-pressed={target.abonne}
          aria-disabled={follow.isPending || undefined}
          onClick={() => {
            if (follow.isPending) return;
            setError(null);
            const wanted = !target.abonne;
            follow.mutate(
              { hubId: target.projet.hub_id, suivre: wanted },
              {
                onSuccess: () => announce(wanted ? "Tu suis ce message." : "Tu ne suis plus ce message."),
                onError: () => setError("Le changement n'a pas pu être enregistré."),
              },
            );
          }}
          className={`${buttonClass} self-start ${target.abonne ? "bg-white text-encre ring-1 ring-inset ring-encre/15" : "bg-encre text-white"} aria-disabled:opacity-60 print:hidden`}
        >
          <Icon name={target.abonne ? "mute" : "bell"} size={16} />
          {target.abonne ? "Ne plus suivre" : "Suivre ce message"}
        </button>
      )}
      {error && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </section>
  );
}

const PIN_CAP = "Dix messages épinglés au maximum : désépingle d'abord.";

function Actions({ data, announce }: { data: Data; announce: Announce }) {
  const { message, projet: project, admin } = data;
  const client = useQueryClient();
  const pin = usePinInCollective(message.id);
  const archiveIt = useMutation({
    mutationFn: (a: boolean) => api(`/recordings/${message.id}/${a ? "archive" : "restore"}`, { method: "POST", hubId: project.hub_id }),
    onSettled: () =>
      Promise.all([client.invalidateQueries({ queryKey: hubMessagesKey }), client.invalidateQueries({ queryKey: hubMessageKey(message.id) })]),
  });
  const [error, setError] = useState<string | null>(null);
  const busy = pin.isPending || archiveIt.isPending;
  const archive = message.status === "archived";
  if (!data.edit && !admin) return null;

  return (
    <div className="flex flex-col gap-1 border-b border-encre/10 pb-1.5 mb-1.5 print:hidden">
      <ul aria-label="Gestes sur le message" className="m-0 flex list-none flex-col p-0">
        {data.edit && (
          <li>
            <Link to={`/messages/${message.id}/edit`} className={`${rowClass} no-underline`}>
              <Icon name="pencil" size={16} />
              Modifier
            </Link>
          </li>
        )}
        {admin && (
          <li>
            <button
              type="button"
              aria-disabled={busy || undefined}
              onClick={() => {
                if (busy) return;
                const wanted = !message.pinned;
                pin.mutate(wanted, {
                  onSuccess: () => {
                    setError(null);
                    announce(wanted ? "Message épinglé en tête des messages." : "Message désépinglé.");
                  },
                  onError: (e) => setError(e instanceof ApiError && e.code === "pin_cap" ? PIN_CAP : "L'épinglage n'a pas pu être enregistré."),
                });
              }}
              className={rowClass}
            >
              {PINNED}
              {message.pinned ? "Désépingler" : "Épingler en tête"}
            </button>
          </li>
        )}
        {data.edit && (
          <li>
            <button
              type="button"
              aria-disabled={busy || undefined}
              onClick={() => {
                if (busy) return;
                archiveIt.mutate(!archive, {
                  onSuccess: () => {
                    setError(null);
                    announce(archive ? "Message restauré." : "Message archivé.");
                  },
                  onError: () => setError(archive ? "Le message n'a pas pu être restauré." : "Le message n'a pas pu être archivé."),
                });
              }}
              className={rowClass}
            >
              <Icon name={archive ? "restore" : "folder"} size={16} />
              {archive ? "Restaurer" : "Archiver"}
            </button>
          </li>
        )}
      </ul>
      {error && (
        <p role="alert" className="m-0 px-3 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}

const rowClass =
  "flex min-h-11 w-full items-center gap-3 rounded-[10px] px-3 text-left text-[14px] font-bold text-encre hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-60 md:min-h-10 [&_svg]:text-encre-douce";

const PINNED = (
  <svg aria-hidden="true" viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
    <path d="M12 17v5M9 3h6l-1 6 3 3v2H7v-2l3-3z" />
  </svg>
);
