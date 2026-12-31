import { useRef, useState, type ReactNode } from "react";
import { Link } from "react-router";
import { useHistoryAction, useNotificationHistory, type HistoryAction, type HistoryRow } from "../api/myNotifications";
import { itYa } from "../lib/dates";
import { openMention, openProject } from "../lib/v1";
import { Failure, initialFailure } from "../ui/Failure";
import { Breadcrumb } from "../ui/Navigation";

// « Historique des notifications » (v2), d'après la v1 `/notifications` : tout ce
// que ce hub t'a signalé, « Nouveautés pour toi » (non lu, rangé par projet) puis
// « Précédentes » (lu). Suivre une ligne la marque lue (comme en v1), « ✕ » la
// marque lue sans l'ouvrir, « Marquer comme non lue » la rend, « Arrêter les
// notifications » désabonne du fil, « Tout marquer lu » vide le hub ou un projet.
// La Messagerie a sa place (son badge) : elle n'est pas dans cette liste.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center rounded-full px-3 text-[15px] font-bold ${focus}`;
const secondaryClass = `${buttonClass} border border-encre/14 bg-white text-encre hover:bg-survol-liste aria-disabled:cursor-wait`;
const cardClass = "rounded-2xl border border-encre/10 bg-white shadow-sm";

// « Julie », « Julie et Tom », « Julie, Tom et 2 autres ».
function who(l: HistoryRow) {
  if (l.actors.length === 0) return "";
  const remainder = l.actors_total - l.actors.length;
  if (remainder > 0) return `${l.actors.join(", ")} et ${remainder} autre${remainder > 1 ? "s" : ""}`;
  if (l.actors.length === 1) return l.actors[0]!;
  return `${l.actors.slice(0, -1).join(", ")} et ${l.actors[l.actors.length - 1]}`;
}
const completeSentence = (l: HistoryRow) => [who(l), l.sentence].filter(Boolean).join(" ");

// Outside a project, a line says where it comes from: a mailbox, for an email.
const inProject = (l: HistoryRow) => /^\d+$/.test(l.group);

export function NotificationHistory() {
  const query = useNotificationHistory();
  const action = useHistoryAction();
  const [announcement, setAnnouncement] = useState("");
  const h1 = useRef<HTMLHeadingElement>(null);
  const newsTitle = useRef<HTMLHeadingElement>(null);
  const previousTitle = useRef<HTMLHeadingElement>(null);
  const d = query.data;

  // Un geste : la ligne change de section ou disparaît, le focus passe au titre de la
  // section d'où elle part (jamais sur BODY), et le résultat est annoncé.
  const perform = (g: HistoryAction, back: React.RefObject<HTMLElement | null>, says: string, failure: string) => {
    if (action.isPending) return;
    action.mutate(g, {
      onSuccess: () => {
        setAnnouncement(says);
        back.current?.focus();
      },
      onError: () => setAnnouncement(failure),
    });
  };

  const groups = new Map<string, { name: string | null; rows: HistoryRow[] }>();
  for (const l of d?.news ?? []) {
    const g = groups.get(l.group) ?? { name: inProject(l) ? l.project : null, rows: [] };
    g.rows.push(l);
    groups.set(l.group, g);
  }

  return (
    <div className="flex max-w-[960px] flex-col gap-6 pb-10">
      <Breadcrumb items={[{ label: "Historique des notifications" }]} />
      <header className="flex flex-col gap-2">
        <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Historique des notifications
        </h1>
        {d && <p className="m-0 text-encre-douce">Ce qui t'a été signalé dans {d.hub.name}.</p>}
        <nav aria-label="Autres écrans de notifications" className="flex flex-wrap gap-x-4">
          <Link to="/notifications" className={`inline-flex min-h-11 items-center text-sm font-bold text-prune underline ${focus}`}>
            Retour à « Pour toi »
          </Link>
          <Link to="/messaging" className={`inline-flex min-h-11 items-center text-sm font-bold text-prune underline ${focus}`}>
            Tes conversations (Messagerie)
          </Link>
          <Link to="/account/notifications" className={`inline-flex min-h-11 items-center text-sm font-bold text-prune underline ${focus}`}>
            Activer les notifications sur cet appareil
          </Link>
        </nav>
      </header>

      <p role="status" className="sr-only">
        {announcement}
      </p>

      {initialFailure(query) ? (
        <Failure what="l'historique" query={query} testId="historique-echec" />
      ) : !d ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : (
        <>
          <section aria-labelledby="h-nouveautes" className="flex flex-col gap-3" data-testid="historique-nouveautes">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <h2 id="h-nouveautes" ref={newsTitle} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
                Nouveautés pour toi
              </h2>
              {d.news.length > 0 && (
                <button
                  type="button"
                  aria-disabled={action.isPending}
                  onClick={() => perform({ gesture: "tout" }, newsTitle, "Tout est marqué comme lu.", "Impossible de tout marquer comme lu.")}
                  className={secondaryClass}
                  data-testid="historique-tout-lu"
                >
                  Tout marquer lu
                </button>
              )}
            </div>
            {d.news.length === 0 ? (
              <p className="m-0 text-encre-douce">Tu es à jour.</p>
            ) : (
              [...groups.entries()].map(([key, g]) => (
                <div key={key} className={`${cardClass} overflow-hidden`} data-testid="historique-groupe">
                  <div className="flex flex-wrap items-center justify-between gap-2 border-b border-encre/10 bg-fond-vide px-4">
                    <div className="flex flex-wrap items-center gap-x-2">
                      <h3 className="m-0 text-sm font-black uppercase tracking-wide text-encre-douce">
                        {g.name && /^\d+$/.test(key) ? (
                          <a href={openProject(Number(key))} className={`inline-flex min-h-11 items-center text-inherit no-underline hover:underline ${focus}`}>
                            {g.name}
                          </a>
                        ) : (
                          (g.name ?? "Sans projet")
                        )}
                      </h3>
                      <span className="text-sm text-texte-discret" data-testid="historique-groupe-compte">
                        {g.rows.length} notification{g.rows.length > 1 ? "s" : ""}
                      </span>
                    </div>
                    {groups.size > 1 && (
                      <button
                        type="button"
                        aria-disabled={action.isPending}
                        onClick={() => perform({ gesture: "tout", group: key }, newsTitle, `Le groupe ${g.name ?? "sans projet"} est marqué comme lu.`, "Impossible de marquer ce groupe comme lu.")}
                        className={`${buttonClass} text-prune underline aria-disabled:cursor-wait`}
                      >
                        Tout marquer lu<span className="sr-only"> : {g.name ?? "sans projet"}</span>
                      </button>
                    )}
                  </div>
                  <ul className="m-0 list-none p-0">
                    {g.rows.map((l) => (
                      <Row key={l.id} l={l} inGroup={inProject(l)}>
                        <Actions l={l} perform={perform} return_to={newsTitle} busy={action.isPending} />
                      </Row>
                    ))}
                  </ul>
                </div>
              ))
            )}
          </section>

          <section aria-labelledby="h-precedentes" className="flex flex-col gap-3" data-testid="historique-precedentes">
            <h2 id="h-precedentes" ref={previousTitle} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
              Précédentes
            </h2>
            {d.previous.length === 0 ? (
              <p className="m-0 text-encre-douce">Rien de plus ancien.</p>
            ) : (
              <ul className={`${cardClass} m-0 list-none p-0`}>
                {d.previous.map((l) => (
                  <Row key={l.id} l={l} inGroup={false}>
                    <Actions l={l} perform={perform} return_to={previousTitle} busy={action.isPending} />
                  </Row>
                ))}
              </ul>
            )}
          </section>
        </>
      )}
    </div>
  );
}

function Row({ l, inGroup, children }: { l: HistoryRow; inGroup: boolean; children: ReactNode }) {
  const text = (
    <>
      <span className={l.read ? "" : "font-bold"}>{completeSentence(l)}</span>
      {l.title && <> «{" "}{l.title}{" "}»</>}
      {l.complement && <> {l.complement}</>}
    </>
  );
  return (
    <li className="relative flex flex-wrap items-start gap-2 border-t border-encre/10 px-4 py-3 first:border-t-0 sm:flex-nowrap" data-testid="historique-ligne">
      <div className="min-w-0 flex-1">
        <p className={`m-0 text-[15px] leading-snug [overflow-wrap:anywhere] ${l.read ? "text-encre-douce" : "text-encre"}`}>
          {l.recording_id || l.mail_conversation_id || l.mail_review_id ? (
            // `/open/notification/:id` marque la ligne lue puis mène à ce dont elle parle.
            <a href={openMention(l.id)} className={`inline-flex min-h-11 items-center text-inherit no-underline hover:underline ${focus}`}>
              <span>{text}</span>
            </a>
          ) : (
            text
          )}
        </p>
        {l.hint && (
          <p className="m-0 text-sm text-texte-discret" data-testid="historique-indice">
            {l.hint}
          </p>
        )}
        <p className="m-0 flex flex-wrap items-center gap-x-2 text-sm text-texte-discret">
          {!inGroup && l.project && <span className="font-bold text-encre-douce">{l.project}</span>}
          <span>{itYa(l.created_at)}</span>
          {!l.read && <span className="rounded-full bg-tuile-lavande px-2 text-xs font-bold text-encre">Non lue</span>}
        </p>
        {l.brief && (
          // Hors du lien de la ligne : un lien dans un lien n'est pas du HTML.
          <div className="text-sm text-texte-discret" data-testid="historique-brief">
            <p className="m-0">{l.brief.sentence}</p>
            <a href={l.brief.url} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
              Préparer l'ordre du jour
            </a>
          </div>
        )}
      </div>
      <div className="flex flex-none flex-wrap items-center gap-1">{children}</div>
    </li>
  );
}

function Actions({
  l,
  perform,
  return_to: back,
  busy,
}: {
  l: HistoryRow;
  perform: (g: HistoryAction, back: React.RefObject<HTMLElement | null>, says: string, failure: string) => void;
  return_to: React.RefObject<HTMLElement | null>;
  busy: boolean;
}) {
  const name = l.title ?? completeSentence(l);
  return (
    <>
      {l.read ? (
        <button
          type="button"
          aria-disabled={busy}
          onClick={() => perform({ gesture: "non_lue", id: l.id }, back, "Notification marquée comme non lue.", "Impossible de la marquer comme non lue.")}
          className={secondaryClass}
        >
          Marquer comme non lue<span className="sr-only"> : {name}</span>
        </button>
      ) : (
        <button
          type="button"
          aria-disabled={busy}
          onClick={() => perform({ gesture: "lue", id: l.id }, back, "Notification marquée comme lue.", "Impossible de la marquer comme lue.")}
          className={secondaryClass}
        >
          Marquer comme lue<span className="sr-only"> : {name}</span>
        </button>
      )}
      {l.arretable && l.recording_id && (
        <button
          type="button"
          aria-disabled={busy}
          onClick={() => perform({ gesture: "arreter", recording_id: l.recording_id! }, back, "Tu ne seras plus prévenu·e pour ce fil.", "Impossible d'arrêter les notifications de ce fil.")}
          className={`${buttonClass} text-encre underline aria-disabled:cursor-wait`}
        >
          Arrêter les notifications<span className="sr-only"> : {name}</span>
        </button>
      )}
    </>
  );
}
