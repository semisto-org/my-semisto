import { Link } from "react-router";
import { everyMailbox, useMailConversation, useMailMessage, type MailConversation, type MailDelivery, type MailForward, type MailMessage, type MailOverview } from "../../api/mail";
import { Failure, initialFailure } from "../../ui/Failure";
import { Icon } from "../../ui/Icon";
import { Skeleton } from "../../ui/Feedback";
import { FOCUS } from "../../ui/Button";
import { Composer } from "./Composer";
import { addressName, commentDate, everyone, longDate } from "./format";
import { MessageBody } from "./MessageBody";
import { pathOf } from "./paths";

// « Faire suivre »: an email leaves again, whole and with its files, to someone
// who had not received it. It opens a conversation of its own; the first one
// keeps a line that says so.

export function ForwardScreen({ conversationId, messageId, overview, onSent, onClose }: { conversationId: number; messageId: number; overview: MailOverview; onSent: (delivery: MailDelivery) => void; onClose: () => void }) {
  const opened = useMailConversation(conversationId);
  const original = useMailMessage(messageId, true);
  const failed = initialFailure(opened) ? opened : initialFailure(original) ? original : null;
  const conversation = opened.data?.conversation;
  if (failed) return <div className="flex-1 rounded-carte bg-white p-6 shadow-carte-douce @min-[44rem]/mail:shadow-none"><Failure quoi="l'email à faire suivre" query={failed} /></div>;
  if (!conversation || !original.data) return <div className="flex-1 rounded-carte bg-white p-6 shadow-carte-douce @min-[44rem]/mail:shadow-none"><Skeleton lignes={5} label="Chargement de l'email" /></div>;
  return <Composer overview={overview} forward={{ message: original.data, conversation }} onSent={onSent} onPassed={() => undefined} onClose={onClose} />;
}

/** Whether an email of this conversation can leave again now. */
export const canForward = (conversation: MailConversation, overview: MailOverview) => !conversation.moving && everyMailbox(overview).find((m) => m.id === conversation.mailbox.id)?.status === "active";

/** Under what one writes: the email that goes with it, as it will arrive. */
export function Original({ message }: { message: MailMessage }) {
  const name = message.author?.name ?? addressName(message.from);
  return (
    <section aria-label="Email transféré" className="mb-4 mt-2 flex-none rounded-champ border border-encre/14 bg-white">
      <header className="border-b border-encre/8 px-3.5 py-2.5">
        <p className="m-0 text-secondaire font-bold text-encre">Email de {name}<span className="font-normal text-texte-discret">, {longDate(message.at)}</span></p>
        <p className="m-0 mt-0.5 text-secondaire text-texte-discret">Il part en entier sous ton message.</p>
      </header>
      <div className="px-3.5 py-3">{message.body && <MessageBody body={message.body} title={`Email de ${name}`} />}</div>
    </section>
  );
}

/** In the thread: who had it carried to whom. */
export function ForwardLine({ forward, messages }: { forward: MailForward; messages: MailMessage[] }) {
  const original = messages.find((m) => m.id === forward.message_id);
  const whose = messages.length > 1 && original ? `l'email de ${original.author?.short_name ?? addressName(original.from)}` : "cet email";
  const recipients = everyone(forward).replace(/^À /, "à ").replace(/^Cci /, "en copie cachée à ");
  return (
    <p className="m-0 flex-none text-balance px-2 text-center text-secondaire text-texte-discret">
      <span aria-hidden="true" className="mr-1.5 inline-flex align-[-3px]"><Icon name="forward" size={15} /></span>
      {forward.author?.short_name ?? "Quelqu'un"} a fait suivre {whose} {recipients}, {commentDate(forward.at)}.{" "}
      <Link to={pathOf({ kind: "sent" }, undefined, forward.conversation_id)} className={`rounded font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`}>Voir l'envoi</Link>
    </p>
  );
}
