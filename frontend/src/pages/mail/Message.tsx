import { useState } from "react";
import { useMailMessage, type MailAttachment, type MailMessage } from "../../api/mail";
import { Avatar } from "../../ui/Avatar";
import { FOCUS } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { addressName, fileSize, longDate, shortDate } from "./format";
import { MessageBody } from "./MessageBody";
import type { Sender } from "./People";

// One email of a conversation: who wrote it, to whom, what it says and its files.

type Props = {
  message: MailMessage;
  mailbox: { name: string; email_address: string };
  /** What we know of who wrote. */
  onSender?: (sender: Sender) => void;
  /** They have no contact card yet. */
  onCreateContact?: (sender: Sender) => void;
};

export function Message({ message, mailbox, onSender, onCreateContact }: Props) {
  const [asked, setAsked] = useState(false);
  const older = useMailMessage(message.id, asked && !message.body);
  const body = message.body ?? older.data?.body ?? null;
  const name = message.author?.name ?? (message.outgoing ? message.from.name || mailbox.name : addressName(message.from));
  const others = (list: MailMessage["to"]) => list.filter((a) => a.email !== mailbox.email_address);
  const to = others(message.to);
  const cc = others(message.cc);
  const sender = !message.outgoing && message.from.email ? { email: message.from.email, name, messageId: message.id } : null;

  if (!body) {
    return (
      <article data-message={message.id} className="flex-none">
        <button
          type="button"
          onClick={() => setAsked(true)}
          aria-busy={older.isFetching || undefined}
          className="-mx-2 flex w-[calc(100%+1rem)] items-center gap-2.5 rounded-champ px-2 py-1 @min-[44rem]/mail:gap-3 text-left hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune"
        >
          <Avatar name={name} size={36} outline={false} />
          <span className="min-w-0 flex-1">
            <span className="flex items-baseline gap-2">
              <span className="min-w-0 flex-1 truncate text-corps font-bold">{name}</span>
              <span className="flex-none text-secondaire text-texte-discret">{shortDate(message.at)}</span>
            </span>
            <span className="block truncate text-secondaire text-texte-discret">{older.isError ? "Impossible de charger cet email. Réessaie." : older.isFetching ? "Chargement…" : message.excerpt}</span>
          </span>
        </button>
      </article>
    );
  }

  return (
    <article data-message={message.id} className="flex flex-none flex-col gap-2.5 @min-[44rem]/mail:grid @min-[44rem]/mail:grid-cols-[36px_minmax(0,1fr)] @min-[44rem]/mail:gap-x-3 @min-[44rem]/mail:gap-y-2">
      <header className="contents">
        <div className="flex min-w-0 items-center gap-2.5 @min-[44rem]/mail:contents">
          <span className="flex-none @min-[44rem]/mail:row-span-2"><Avatar name={name} size={36} outline={false} /></span>
          <div className="min-w-0 flex-1">
            <div className="flex min-w-0 flex-wrap items-baseline gap-x-2">
              {sender && onSender ? (
                <button type="button" onClick={() => onSender(sender)} title="Qui m'écrit" className={`min-w-0 rounded text-left text-corps font-black text-encre hover:underline [overflow-wrap:anywhere] ${FOCUS}`}>{name}</button>
              ) : (
                <strong className="font-black text-corps">{name}</strong>
              )}
              {!message.outgoing && message.from.name && <span className="hidden min-w-0 truncate text-secondaire text-texte-discret @min-[44rem]/mail:inline">{message.from.email}</span>}
              {sender && onCreateContact && (
                <button type="button" onClick={() => onCreateContact(sender)} className={`relative flex-none rounded text-secondaire font-bold text-prune underline underline-offset-2 after:absolute after:-inset-2.5 hover:text-encre @min-[44rem]/mail:after:hidden ${FOCUS}`}>Créer le contact</button>
              )}
              <span className="hidden flex-1 @min-[44rem]/mail:block" />
              <span className="basis-full text-secondaire text-texte-discret @min-[44rem]/mail:basis-auto">{longDate(message.at)}</span>
            </div>
            {(to.length > 0 || cc.length > 0) && (
              <p className="m-0 mt-0.5 truncate text-secondaire text-texte-discret" title={[...to, ...cc].map((a) => a.email).join(", ")}>
                {to.length > 0 && `À ${to.map(addressName).join(", ")}`}
                {to.length > 0 && cc.length > 0 && " · "}
                {cc.length > 0 && `Cc ${cc.map(addressName).join(", ")}`}
              </p>
            )}
          </div>
        </div>
      </header>
      <div className="min-w-0 @min-[44rem]/mail:col-start-2">
        <MessageBody body={body} title={`Email de ${name}`} />
        <Attachments files={message.attachments} />
      </div>
    </article>
  );
}

export function Attachments({ files }: { files: MailAttachment[] }) {
  if (files.length === 0) return null;
  return (
    <ul aria-label="Pièces jointes" className="m-0 mt-3 flex list-none flex-wrap gap-2 p-0">
      {files.map((a) => <Attachment key={a.id} file={a} />)}
    </ul>
  );
}

function Attachment({ file }: { file: MailAttachment }) {
  return (
    <li className="max-w-full">
      <a
        href={file.url}
        target="_blank"
        rel="noopener"
        className="inline-flex h-11 max-w-full items-center gap-2 rounded-[10px] border border-encre/14 bg-white px-3 text-secondaire font-bold text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune @min-[44rem]/mail:h-[34px]"
      >
        <Icon name="trombone" size={15} />
        <span className="min-w-0 truncate">{file.filename}</span>{" "}
        <span className="flex-none font-normal text-texte-discret">{fileSize(file.byte_size)}</span>
      </a>
    </li>
  );
}
