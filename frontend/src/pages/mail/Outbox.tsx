import { useEffect, useRef, useState } from "react";
import type { MailDelivery } from "../../api/mail";
import { useRetryMail, useTakeBackMail } from "../../api/mail";
import { Avatar } from "../../ui/Avatar";
import { Button } from "../../ui/Button";
import { addressName, subjectOf } from "./format";

// What has been written and is not in its conversation yet: ten seconds to take
// it back, then on its way; or stopped, with what one can do about it.

const PROBLEMS: Record<string, string> = {
  not_sent: "Cet email n'est pas parti : Gmail ne répondait pas.",
  unsure: "Gmail n'a pas confirmé l'envoi. Vérifie dans Gmail avant de réessayer.",
  access_lost: "Cet email n'est pas parti : Google a coupé l'accès à la boîte.",
  refused: "Gmail a refusé cet email. Vérifie les adresses et les fichiers.",
};
const problemOf = (d: MailDelivery) => (d.status === "held" ? "Pas encore parti : un nouveau message est arrivé entre-temps." : (PROBLEMS[d.problem ?? ""] ?? "Cet email n'est pas parti."));
const isStopped = (d: MailDelivery) => d.status === "held" || d.status === "failed";

/** The delivery at the end of its conversation. */
export function PendingMail({ delivery: d, onTakeBack }: { delivery: MailDelivery; onTakeBack: (d: MailDelivery) => void }) {
  const stopped = isStopped(d);
  const name = d.author?.name ?? "Quelqu'un";
  return (
    <article aria-label={`Email de ${name}, ${stopped ? "arrêté" : "en train de partir"}`} className="flex flex-none gap-2.5 @min-[44rem]/mail:gap-3">
      <span className={`flex-none ${stopped ? "" : "opacity-60"}`}><Avatar name={name} size={36} outline={false} /></span>
      <div className={`min-w-0 flex-1 rounded-champ border px-3.5 py-3 ${stopped ? "border-alerte/40" : "border-dashed border-encre/25"}`}>
        <p className={`m-0 text-secondaire font-bold ${stopped ? "text-alerte" : "text-texte-discret"}`}>{stopped ? problemOf(d) : d.mine ? "Ton email part…" : `L'email de ${d.author?.short_name ?? "ton collègue"} part…`}</p>
        <p className={`m-0 mt-1.5 whitespace-pre-wrap text-corps leading-normal [overflow-wrap:anywhere] ${stopped ? "line-clamp-6" : "opacity-60"}`}>{d.body}</p>
        {stopped && <StoppedActions delivery={d} onTakeBack={onTakeBack} />}
      </div>
    </article>
  );
}

function StoppedActions({ delivery: d, onTakeBack }: { delivery: MailDelivery; onTakeBack: (d: MailDelivery) => void }) {
  const back = useTakeBackMail();
  const again = useRetryMail();
  const busy = back.isPending || again.isPending;
  return (
    <div className="mt-3 flex flex-wrap items-center gap-2">
      {d.mine && <Button aria-disabled={busy || undefined} onClick={() => !busy && back.mutate(d.id, { onSuccess: onTakeBack })}>Reprendre le texte</Button>}
      <Button aria-disabled={busy || undefined} onClick={() => !busy && again.mutate(d.id)}>{d.status === "held" ? "Envoyer quand même" : "Réessayer"}</Button>
      {(back.isError || again.isError) && <span role="alert" className="text-secondaire text-alerte">Ça n'a pas marché. Réessaie.</span>}
    </div>
  );
}

/** A new email that did not leave has no conversation to show it: it stands above the list. */
export function StoppedMails({ deliveries, onTakeBack }: { deliveries: MailDelivery[]; onTakeBack: (d: MailDelivery) => void }) {
  return deliveries.filter((d) => d.conversation_id === null).map((d) => (
    <section key={d.id} aria-label="Email arrêté" className="mx-3 mb-3 flex-none rounded-champ border border-alerte/40 px-3 py-2.5 @min-[44rem]/mail:mx-4">
      <p className="m-0 truncate text-courant font-bold">{subjectOf(d.subject)}</p>
      <p className="m-0 truncate text-secondaire text-texte-discret">À {d.to.map(addressName).join(", ")}</p>
      <p className="m-0 mt-1 text-secondaire font-bold text-alerte">{problemOf(d)}</p>
      <StoppedActions delivery={d} onTakeBack={onTakeBack} />
    </section>
  ));
}

/** Ten seconds to change one's mind, whatever one is looking at. */
export function UndoSend({ delivery, onTakeBack, onGone }: { delivery: MailDelivery; onTakeBack: (d: MailDelivery) => void; onGone: () => void }) {
  // The server's clock and this one may differ: ten seconds from now, one less for the way there.
  const [left, setLeft] = useState(9);
  const back = useTakeBackMail();
  const gone = useRef(onGone);
  gone.current = onGone;
  const over = left <= 0 && !back.isPending;
  useEffect(() => {
    const timer = window.setInterval(() => setLeft((l) => l - 1), 1000);
    return () => window.clearInterval(timer);
  }, []);
  useEffect(() => {
    if (over) gone.current();
  }, [over]);
  return (
    <div className="pointer-events-none fixed inset-x-0 bottom-24 z-50 flex justify-center px-4">
      <div className="sur-encre pointer-events-auto inline-flex items-center gap-3.5 rounded-menu bg-encre px-4 py-3 text-bouton text-white shadow-toast">
        <span role="status">{back.isError ? "Trop tard, l'email est parti." : "Email envoyé"}</span>
        {!back.isError && (
          <button
            type="button"
            onClick={() => !back.isPending && back.mutate(delivery.id, { onSuccess: onTakeBack })}
            className="min-h-6 rounded font-black tabular-nums text-bourgeon focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon"
          >
            Annuler <span aria-hidden="true">({Math.max(left, 0)})</span>
          </button>
        )}
      </div>
    </div>
  );
}
