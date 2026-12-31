import { useRef } from "react";
import { Link } from "react-router";
import { dateAndHour, useThreadListPage } from "../../api/academyExperienceMessages";
import { useMe } from "../../api/me";
import { PaneFrame, card as cardClass, focus } from "./ExperienceShared";

// Semisto Experience, les fils relais entre les formateur·rices et leurs
// inscrit·es, d'après l'écran v1 `/academio/experience/messages` : le plus
// récent d'abord, « À répondre » quand le dernier mot est celui de l'inscrit·e.

export function ExperienceMessages() {
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const page = useThreadListPage(lens === true);
  const title = useRef<HTMLHeadingElement>(null);
  const p = page.data;

  return (
    <PaneFrame
      title="Messages Semisto Experience"
      breadcrumb="Messages"
      active="conversations"
      what="des messages"
      lens={lens}
      query={page}
      announcement=""
      titleRef={title}
    >
      {p &&
        (p.threads.length === 0 ? (
          <p className={`${cardClass} m-0 p-6 text-encre-douce`}>Aucun message échangé pour l'instant.</p>
        ) : (
          <ul aria-label="Fils de messages" className={`${cardClass} m-0 list-none divide-y divide-encre/10 p-0`}>
            {p.threads.map((f) => (
              <li key={f.id}>
                <Link
                  to={f.url.slice(4)}
                  className={`flex min-h-11 flex-wrap items-baseline justify-between gap-x-4 gap-y-1 px-4 py-4 no-underline hover:bg-survol-liste sm:px-5 ${focus}`}
                >
                  <span className="flex min-w-0 flex-col gap-0.5">
                    <span className="break-words">
                      <span className="font-bold text-encre">{f.registrant}</span>
                      <span className="text-sm text-texte-discret">
                        {" "}
                        · {f.session}
                        {f.trainer && ` · ${f.trainer}`}
                      </span>
                    </span>
                    <span className="break-words text-sm text-encre-douce">{f.excerpt}</span>
                  </span>
                  <span className="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-texte-discret">
                    {f.to_answer && <span className="rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-bold text-ton-attention">À répondre</span>}
                    <span>{f.messages_label}</span>
                    <span>{dateAndHour(f.last_on)}</span>
                  </span>
                </Link>
              </li>
            ))}
          </ul>
        ))}
    </PaneFrame>
  );
}
