import { useEffect, useRef, useState } from "react";
import { Link } from "react-router";
import type { MailDelivery, MailOverview } from "../../api/mail";
import { useRetryMail, useTakeBackMail } from "../../api/mail";
import { Avatar } from "../../ui/Avatar";
import { Button, FOCUS } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { calledName, everyone, leavingTime, sentTo, subjectOf } from "./format";
import { FormattedText } from "./FormattedText";
import { pathOf } from "./paths";

// What has been written and is not in its conversation yet: ten seconds to take
// it back, then on its way; waiting for the hour one chose; or stopped, with what one can do about it.

const PROBLEMS: Record<string, string> = {
  not_sent: "Cet email n'est pas parti : Gmail ne répondait pas.",
  unsure: "Gmail n'a pas confirmé l'envoi. Vérifie dans Gmail avant de réessayer.",
  access_lost: "Cet email n'est pas parti : Google a coupé l'accès à la boîte.",
  original_gone: "Cet email n'est pas parti : celui qu'il faisait suivre n'existe plus.",
  refused: "Gmail a refusé cet email. Vérifie les adresses et les fichiers.",
};
const problemOf = (d: MailDelivery) => (d.status === "held" ? "Pas encore parti : un nouveau message est arrivé entre-temps." : (PROBLEMS[d.problem ?? ""] ?? "Cet email n'est pas parti."));
const isStopped = (d: MailDelivery) => d.status === "held" || d.status === "failed";

/** The delivery at the end of its conversation. */
export function PendingMail({ delivery: d, onTakeBack }: { delivery: MailDelivery; onTakeBack: (d: MailDelivery) => void }) {
  const stopped = isStopped(d);
  const later = d.status === "scheduled";
  const name = d.author?.name ?? "Quelqu'un";
  return (
    <article aria-label={`Email de ${name}, ${stopped ? "arrêté" : later ? "programmé" : "en train de partir"}`} className="flex flex-none gap-2.5 @min-[44rem]/mail:gap-3">
      <span className={`flex-none ${stopped || later ? "" : "opacity-60"}`}><Avatar name={name} size={36} outline={false} /></span>
      <div className={`min-w-0 flex-1 rounded-champ border px-3.5 py-3 ${stopped ? "border-alerte/40" : "border-dashed border-encre/25"}`}>
        <p className={`m-0 text-secondaire font-bold ${stopped ? "text-alerte" : "text-texte-discret"}`}>{stopped ? problemOf(d) : later ? <><span aria-hidden="true" className="mr-1.5 inline-flex align-[-3px]"><Icon name="agenda" size={15} /></span>{`Part ${leavingTime(d.send_at)}, sauf si ${(d.to[0] && calledName(d.to[0])) || "quelqu'un"} écrit avant.`}</> : d.mine ? "Ton email part…" : `L'email de ${d.author?.short_name ?? "ton collègue"} part…`}</p>
        <FormattedText body={d.body} files={d.files} className={`mt-1.5 text-corps leading-normal ${stopped ? "line-clamp-6" : later ? "line-clamp-[14]" : "opacity-60"}`} />
        {(stopped || later) && <PendingActions delivery={d} onTakeBack={onTakeBack} />}
      </div>
    </article>
  );
}

function PendingActions({ delivery: d, onTakeBack }: { delivery: MailDelivery; onTakeBack: (d: MailDelivery) => void }) {
  const back = useTakeBackMail();
  const again = useRetryMail();
  const busy = back.isPending || again.isPending;
  return (
    <div className="mt-3 flex flex-wrap items-center gap-2">
      {d.mine && <Button aria-disabled={busy || undefined} onClick={() => !busy && back.mutate(d.id, { onSuccess: onTakeBack })}>{d.status === "scheduled" ? "Modifier" : "Reprendre le texte"}</Button>}
      <Button aria-disabled={busy || undefined} onClick={() => !busy && again.mutate(d.id)}>{d.status === "held" ? "Envoyer quand même" : d.status === "scheduled" ? "Envoyer maintenant" : "Réessayer"}</Button>
      {(back.isError || again.isError) && <span role="alert" className="text-secondaire text-alerte">Ça n'a pas marché. Réessaie.</span>}
    </div>
  );
}

/** A new email that did not leave has no conversation to show it: it stands above the list. */
export function StoppedMails({ deliveries, onTakeBack }: { deliveries: MailDelivery[]; onTakeBack: (d: MailDelivery) => void }) {
  return deliveries.filter((d) => d.conversation_id === null).map((d) => (
    <section key={d.id} aria-label="Email arrêté" className="mx-3 mb-3 flex-none rounded-champ border border-alerte/40 px-3 py-2.5 @min-[44rem]/mail:mx-4">
      <p className="m-0 truncate text-courant font-bold">{subjectOf(d.subject)}</p>
      <p className="m-0 truncate text-secondaire text-texte-discret">{everyone(d)}</p>
      <p className="m-0 mt-1 text-secondaire font-bold text-alerte">{problemOf(d)}</p>
      <PendingActions delivery={d} onTakeBack={onTakeBack} />
    </section>
  ));
}

/** What leaves later, the soonest first, above what was sent. */
export function ScheduledMails({ overview, onTakeBack }: { overview: MailOverview; onTakeBack: (d: MailDelivery) => void }) {
  if (overview.scheduled.length === 0) return null;
  return (
    <section aria-label="Programmés" className="border-t border-encre/7 bg-tuile-lavande/45 px-4 py-3">
      <h3 className="m-0 text-libelle font-bold text-texte-discret">Programmés</h3>
      <ul className="m-0 list-none p-0">
        {overview.scheduled.map((d) => (
          <li key={d.id} className="border-t border-encre/7 py-3 first:border-0 first:pt-1.5 last:pb-0">
            <div className="flex items-center gap-2">
              <span className="min-w-0 flex-1 truncate text-[14.5px] font-bold"><span className="font-normal">{sentTo(d).label} </span>{sentTo(d).names}</span>
              {d.author && <Avatar name={d.author.name} size={22} outline={false} annoncer />}
            </div>
            {d.conversation_id === null
              ? <p className="m-0 mt-[3px] truncate text-courant">{subjectOf(d.subject)}</p>
              : <Link to={pathOf({ kind: "sent" }, undefined, d.conversation_id)} className={`mt-[3px] block truncate rounded text-courant text-encre underline underline-offset-2 hover:text-prune ${FOCUS}`}>{subjectOf(d.subject)}</Link>}
            <p className="m-0 mt-0.5 text-secondaire text-encre-douce">Part {leavingTime(d.send_at)}</p>
            <PendingActions delivery={d} onTakeBack={onTakeBack} />
          </li>
        ))}
      </ul>
    </section>
  );
}

/** Ten seconds to change one's mind, whatever one is looking at. */
export function UndoSend({ delivery, onTakeBack, onGone }: { delivery: MailDelivery; onTakeBack: (d: MailDelivery) => void; onGone: () => void }) {
  // The server's clock and this one may differ: ten seconds from now, one less for the way there.
  const [left, setLeft] = useState(9);
  const back = useTakeBackMail();
  const gone = useRef(onGone);
  gone.current = onGone;
  const later = delivery.status === "scheduled";
  const over = left <= 0 && !back.isPending;
  useEffect(() => {
    const timer = window.setInterval(() => setLeft((l) => l - 1), 1000);
    return () => window.clearInterval(timer);
  }, []);
  useEffect(() => {
    if (over) gone.current();
  }, [over]);
  return (
    <div className="pointer-events-none fixed inset-x-0 bottom-38 z-50 flex justify-center px-4 md:bottom-24">
      <div className="sur-encre pointer-events-auto inline-flex items-center gap-3.5 rounded-menu bg-encre px-4 py-3 text-bouton text-white shadow-toast">
        <span role="status">{back.isError ? "Trop tard, l'email est parti." : later ? `Email programmé, il part ${leavingTime(delivery.send_at)}` : "Email envoyé"}</span>
        {!back.isError && (
          <button
            type="button"
            onClick={() => !back.isPending && back.mutate(delivery.id, { onSuccess: onTakeBack })}
            className="min-h-6 rounded font-black tabular-nums text-bourgeon focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon"
          >
            Annuler {!later && <span aria-hidden="true">({Math.max(left, 0)})</span>}
          </button>
        )}
      </div>
    </div>
  );
}
