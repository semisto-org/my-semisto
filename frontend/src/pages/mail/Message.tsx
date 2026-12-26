import { useState } from "react";
import { useMailMessage, type MailAttachment, type MailMessage } from "../../api/mail";
import { Avatar } from "../../ui/Avatar";
import { FOCUS } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { FilingDrawer } from "./Filing";
import { addressName, fileSize, longDate, shortDate } from "./format";
import { Invitation } from "./Invitation";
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
  /** Carry it to someone else. */
  onForward?: () => void;
  /** Whoever reads it. */
  me?: number;
  /** A spam: its links lead nowhere. */
  wary?: boolean;
};

export function Message({ message, mailbox, onSender, onCreateContact, onForward, me, wary = false }: Props) {
  const [asked, setAsked] = useState(false);
  const older = useMailMessage(message.id, asked && !message.body);
  const body = message.body ?? older.data?.body ?? null;
  const name = message.author?.name ?? (message.outgoing ? message.from.name || mailbox.name : addressName(message.from));
  const others = (list: MailMessage["to"]) => list.filter((a) => a.email !== mailbox.email_address);
  const to = others(message.to);
  const cc = others(message.cc);
  const bcc = others(message.bcc);
  const people = [["À", to], ["Cc", cc], ["Cci", bcc]] as const;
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
                <button type="button" onClick={() => onSender(sender)} data-hint="Qui m'écrit" className={`min-w-0 rounded text-left text-corps font-black text-encre hover:underline [overflow-wrap:anywhere] ${FOCUS}`}>{name}</button>
              ) : (
                <strong className="font-black text-corps">{name}</strong>
              )}
              {!message.outgoing && message.from.name && <span className="hidden min-w-0 truncate text-secondaire text-texte-discret @min-[44rem]/mail:inline">{message.from.email}</span>}
              {sender && onCreateContact && (
                <button type="button" onClick={() => onCreateContact(sender)} className={`relative flex-none rounded text-secondaire font-bold text-prune underline underline-offset-2 after:absolute after:-inset-2.5 hover:text-encre @min-[44rem]/mail:after:hidden ${FOCUS}`}>Créer le contact</button>
              )}
              <span className="hidden flex-1 @min-[44rem]/mail:block" />
              <span className="basis-full text-secondaire text-texte-discret @min-[44rem]/mail:basis-auto">{longDate(message.at)}</span>
              {onForward && (
                <button type="button" onClick={onForward} aria-label={`Faire suivre l'email de ${name}`} data-hint="Faire suivre" className={`-my-1 hidden h-[29px] w-[29px] flex-none items-center justify-center self-center rounded-icone text-prune hover:bg-survol-liste @min-[44rem]/mail:inline-flex ${FOCUS}`}>
                  <Icon name="forward" size={16} />
                </button>
              )}
            </div>
            {people.some(([, list]) => list.length > 0) && (
              <p className="m-0 mt-0.5 truncate text-secondaire text-texte-discret" title={[...to, ...cc, ...bcc].map((a) => a.email).join(", ")}>
                {people.filter(([, list]) => list.length > 0).map(([label, list]) => `${label} ${list.map(addressName).join(", ")}`).join(" · ")}
              </p>
            )}
          </div>
          {onForward && (
            <button type="button" onClick={onForward} aria-label={`Faire suivre l'email de ${name}`} data-hint="Faire suivre" className={`-mr-2.5 inline-flex h-11 w-11 flex-none items-center justify-center self-start rounded-full text-prune hover:bg-survol-liste @min-[44rem]/mail:hidden ${FOCUS}`}>
              <Icon name="forward" size={18} />
            </button>
          )}
        </div>
      </header>
      <div className="min-w-0 @min-[44rem]/mail:col-start-2">
        {message.invitations?.map((i) => <Invitation key={i.id} invitation={i} me={me} />)}
        <MessageBody body={body} title={`Email de ${name}`} links={!wary} />
        <Attachments files={message.attachments} />
      </div>
    </article>
  );
}

export function Attachments({ files }: { files: MailAttachment[] }) {
  const [filing, setFiling] = useState<MailAttachment[] | null>(null);
  if (files.length === 0) return null;
  return (
    <>
      <ul aria-label="Pièces jointes" className="m-0 mt-3 flex list-none flex-wrap items-center gap-2 p-0">
        {files.map((a) => <Attachment key={a.id} file={a} onFile={() => setFiling([a])} />)}
        {files.length > 1 && (
          <li>
            <button type="button" onClick={() => setFiling(files)} className={`h-11 rounded px-0.5 text-secondaire font-bold text-prune underline underline-offset-2 hover:text-encre @min-[44rem]/mail:h-[34px] ${FOCUS}`}>Tout ranger</button>
          </li>
        )}
      </ul>
      {filing && <FilingDrawer files={filing} onClose={() => setFiling(null)} />}
    </>
  );
}

function Attachment({ file, onFile }: { file: MailAttachment; onFile: () => void }) {
  const part = "inline-flex h-full items-center hover:bg-canevas focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune";
  return (
    <li className="flex h-11 max-w-full overflow-hidden rounded-[10px] border border-encre/14 bg-white @min-[44rem]/mail:h-[34px]">
      <a href={file.url} target="_blank" rel="noopener" className={`${part} min-w-0 gap-2 px-3 text-secondaire font-bold text-encre no-underline`}>
        <Icon name="trombone" size={15} />
        <span className="min-w-0 truncate">{file.filename}</span>{" "}
        <span className="flex-none font-normal text-texte-discret">{fileSize(file.byte_size)}</span>
      </a>
      <button type="button" onClick={onFile} aria-label={`Ranger ${file.filename}`} data-hint="Ranger dans la Bibliothèque ou un projet" className={`${part} w-11 flex-none justify-center border-l border-encre/14 text-prune @min-[44rem]/mail:w-[34px]`}>
        <Icon name="dossier" size={16} />
      </button>
    </li>
  );
}
