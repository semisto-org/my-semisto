import { useEffect, useState, type ReactNode } from "react";
import { markRead, useMarkRead, useForYou, type NotifRow, type ForYou } from "../api/myNotifications";
import { itYa } from "../lib/dates";
import { openMailConversation, openMailReview, openRecording } from "../lib/v1";

// « Pour toi » : two blocks, every hub together, no tabs and no hub filter.
//   · « À toi de jouer » : waiting on a gesture. The line stays until « Fait »
//     (opening is not enough: reading is not answering).
//   · « Du nouveau » : for information. Opening a line marks it read, « Tout vu »
//     clears the block, and anything older than 7 days leaves on its own.
// Messagerie and reminders are elsewhere: they have their own place.
// The UI lives in the side panel (`ForYouPanel`); there is no dedicated page.

const buttonClass =
  "inline-flex min-h-11 items-center justify-center rounded-full px-3 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-prune";
const cardClass = "rounded-2xl border border-encre/10 bg-white shadow-sm";

export function countForYou(d: ForYou | undefined): number {
  if (!d) return 0;
  return d.is_yours.length + d.has_news.length;
}

export function ForYouContent() {
  const query = useForYou();
  const mark = useMarkRead();
  const [announcement, setAnnouncement] = useState("");
  const [focusAfter, setFocusAfter] = useState<string | null>(null);
  const data = query.data;
  const severalHubs = (data?.hubs.length ?? 0) > 1;
  const hubName = (id: number | null) => (severalHubs && id ? (data?.hubs.find((h) => h.id === id)?.name ?? null) : null);

  // After « Fait », the line disappears: focus moves to the next « Fait »,
  // otherwise to the block title, once the list has reloaded. On failure, focus
  // stays on the button.
  useEffect(() => {
    if (focusAfter === null || mark.isPending) return;
    const target = document.querySelector<HTMLElement>(`[data-done="${focusAfter}"]`) ?? document.getElementById("t-a-toi");
    target?.focus();
    setFocusAfter(null);
  }, [data, focusAfter, mark.isPending]);

  const done = (l: NotifRow, next: NotifRow | undefined) => {
    if (mark.isPending) return;
    mark.mutate(l.ids, {
      onSuccess: () => {
        setFocusAfter(next ? key(next) : "");
        setAnnouncement(`${l.title ?? "Notification"} : fait.`);
      },
      onError: () => setAnnouncement("Impossible de marquer cette ligne comme faite."),
    });
  };

  const allSeen = () => {
    if (mark.isPending) return;
    mark.mutate(undefined, {
      onSuccess: () => {
        setAnnouncement("Tout le nouveau est marqué comme vu.");
        document.getElementById("t-du-nouveau")?.focus();
      },
      onError: () => setAnnouncement("Impossible de tout marquer comme vu."),
    });
  };

  return (
    <div className="flex flex-col gap-5 pb-2">
      <p role="status" className="sr-only">
        {announcement}
      </p>

      {query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : query.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes notifications.</p>
          <button
            type="button"
            onClick={() => void query.refetch()}
            className={`${buttonClass} bg-encre px-4 text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : (
        <>
          <section aria-labelledby="t-a-toi" className="flex flex-col gap-2">
            <h2 id="t-a-toi" tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
              À toi de jouer
            </h2>
            {data!.is_yours.length === 0 ? (
              <p className="m-0 text-encre-douce">Rien ne t'attend.</p>
            ) : (
              <ul className={`${cardClass} m-0 list-none p-0`}>
                {data!.is_yours.map((l, i) => (
                  <Row key={key(l)} l={l} hub={hubName(l.hub_id)}>
                    <button
                      type="button"
                      data-done={key(l)}
                      aria-disabled={mark.isPending}
                      aria-label={`Fait : ${l.title ?? completeSentence(l)}`}
                      onClick={() => done(l, data!.is_yours[i + 1] ?? data!.is_yours[i - 1])}
                      className={`${buttonClass} relative z-10 flex-none border border-encre/14 bg-white text-encre hover:bg-survol-liste aria-disabled:cursor-wait`}
                    >
                      Fait
                    </button>
                  </Row>
                ))}
              </ul>
            )}
          </section>

          <section aria-labelledby="t-du-nouveau" className="flex flex-col gap-2">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h2 id="t-du-nouveau" tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
                Du nouveau
              </h2>
              {data!.has_news.length > 0 && (
                <button
                  type="button"
                  aria-disabled={mark.isPending}
                  onClick={allSeen}
                  className={`${buttonClass} border border-encre/14 bg-white text-encre hover:bg-survol-liste aria-disabled:cursor-wait`}
                >
                  Tout vu
                </button>
              )}
            </div>
            {data!.has_news.length === 0 ? (
              <p className="m-0 text-encre-douce">Rien de neuf cette semaine.</p>
            ) : (
              <ul className={`${cardClass} m-0 list-none p-0`}>
                {data!.has_news.map((l) => (
                  // Opening means seeing: the line leaves as read, even if the page changes.
                  <Row key={key(l)} l={l} hub={hubName(l.hub_id)} onOpen={() => void markRead(l.ids, true).catch(() => undefined)} />
                ))}
              </ul>
            )}
          </section>
        </>
      )}
    </div>
  );
}

const key = (l: NotifRow) => String(l.ids[0]);

// « Julie », « Julie et Tom », « Julie, Tom et 2 autres ».
function who(l: NotifRow) {
  if (l.actors.length === 0) return "";
  const remainder = l.actors_total - l.actors.length;
  if (remainder > 0) return `${l.actors.join(", ")} et ${remainder} autre${remainder > 1 ? "s" : ""}`;
  if (l.actors.length === 1) return l.actors[0]!;
  return `${l.actors.slice(0, -1).join(", ")} et ${l.actors[l.actors.length - 1]}`;
}

const completeSentence = (l: NotifRow) => [who(l), l.sentence].filter(Boolean).join(" ");

function Row({ l, hub, onOpen, children }: { l: NotifRow; hub: string | null; onOpen?: () => void; children?: ReactNode }) {
  const address = l.recording_id ? openRecording(l.recording_id) : l.mail_conversation_id ? openMailConversation(l.mail_conversation_id, l.kind) : l.mail_review_id ? openMailReview(l.mail_review_id) : null;
  const text = (
    <>
      <span className="font-bold">{completeSentence(l)}</span>
      {l.title && <> «{"\u00a0"}{l.title}{"\u00a0"}»</>}
      {l.complement && <> {l.complement}</>}
    </>
  );
  return (
    <li className="relative flex items-start gap-3 border-t border-encre/10 px-4 py-3 first:border-t-0">
      <div className="min-w-0 flex-1">
        <p className="m-0 text-[15px] leading-snug text-encre [overflow-wrap:anywhere]">
          {address ? (
            <a
              href={address}
              onClick={onOpen}
              className="text-encre no-underline after:absolute after:inset-0 after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune"
            >
              {text}
            </a>
          ) : (
            text
          )}
        </p>
        <p className="m-0 mt-1 flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-texte-discret">
          {l.project && <span>{l.project}</span>}
          {hub && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">{hub}</span>}
          <span>{itYa(l.created_at)}</span>
          {l.count > 1 && <span>{l.count} notifications</span>}
        </p>
      </div>
      {children}
    </li>
  );
}
