import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useMailConversation, useMailMessage, useMailPresence, useMailReadMark, type MailAttachment, type MailDelivery, type MailMessage, type MailOverview, type MailPresence } from "../../api/mail";
import { Avatar } from "../../ui/Avatar";
import { Button } from "../../ui/Button";
import { Echec, echecInitial } from "../../ui/Echec";
import { Icon } from "../../ui/Icon";
import { Skeleton } from "../../ui/Retours";
import { Composer } from "./Composer";
import { MailboxPill } from "./ConversationList";
import { keepDraft, draftOf, readDraft } from "./draft";
import { addressName, fileSize, longDate, shortDate, subjectOf } from "./format";
import { AssignButton, MoreActions, StatusButtons, type Change } from "./Gestures";
import { MessageBody } from "./MessageBody";
import { PendingMail } from "./Outbox";

export function Conversation({ id, overview, back, onChange, onLeave, onSent }: {
  id: number;
  overview: MailOverview;
  back: { to: string; label: string };
  onChange: Change;
  /** Marked unread: one leaves it, or it would be read again at once. */
  onLeave: () => void;
  onSent: (delivery: MailDelivery) => void;
}) {
  const opened = useMailConversation(id);
  const readMark = useMailReadMark();
  const heading = useRef<HTMLHeadingElement>(null);
  const pane = useRef<HTMLDivElement>(null);
  const conversation = opened.data?.conversation;
  const messages = opened.data?.messages ?? [];
  const latest = messages.at(-1)?.id;
  const deliveries = opened.data?.deliveries ?? [];
  const presences = opened.data?.presences ?? [];
  // An answer already begun is there when one comes back.
  const [answering, setAnswering] = useState(() => readDraft(overview.me, id) !== null);
  const [writing, setWriting] = useState(false);
  useMailPresence(id, answering && writing);
  const canAnswer = overview.mailboxes.find((m) => m.id === conversation?.mailbox.id)?.status === "active";
  // While one leaves, no other is begun; what a colleague is writing stays open.
  const leaving = deliveries.some((d) => d.status === "queued" || d.status === "sending");
  const begun = !answering && readDraft(overview.me, id) !== null;
  const show = (messageId: number | undefined) => pane.current?.querySelector(`[data-message="${messageId}"]`)?.scrollIntoView({ block: "start" });

  // Seen once it is shown, and again when a new email arrives in front of us.
  const unread = conversation?.unread;
  const mark = readMark.mutate;
  useEffect(() => {
    if (unread && latest) mark({ id, read: true });
  }, [id, unread, latest, mark]);

  // One lands on the latest email; the earlier ones are above.
  const landed = useRef(false);
  useLayoutEffect(() => {
    if (!latest || landed.current) return;
    landed.current = true;
    const last = pane.current?.querySelector<HTMLElement>(`[data-message="${latest}"]`);
    if (pane.current && last && messages.length > 1) pane.current.scrollTop = last.offsetTop - 12;
    // On a phone the list has gone: the focus follows.
    if (document.activeElement === document.body) heading.current?.focus({ preventScroll: true });
  }, [latest, messages.length]);

  const actions = (compact: boolean) =>
    conversation && (
      <>
        <StatusButtons conversation={conversation} onChange={onChange} compact={compact} />
        <MoreActions compact={compact} onUnread={() => { mark({ id, read: false }); onLeave(); }} />
      </>
    );

  return (
    <>
      <div className="flex flex-none items-center gap-2 pb-2.5 @min-[44rem]/mail:hidden">
        <Link to={back.to} className="inline-flex h-11 min-w-0 flex-1 items-center gap-1 rounded-ligne text-corps font-bold text-prune no-underline focus-visible:outline-2 focus-visible:outline-prune">
          <Icon name="chevronGauche" size={20} />
          <span className="truncate">{back.label}</span>
        </Link>
        {actions(true)}
      </div>
      <div className="flex min-h-0 flex-1 flex-col rounded-carte bg-white shadow-carte-douce @min-[44rem]/mail:rounded-none @min-[44rem]/mail:shadow-none">
        {echecInitial(opened) ? (
          <div className="p-6">
            {opened.error instanceof ApiError && opened.error.status === 404 ? <p className="m-0 text-texte-discret">Cette conversation n'est plus ici.</p> : <Echec quoi="la conversation" requete={opened} />}
          </div>
        ) : !conversation ? (
          <div className="p-6"><Skeleton lignes={5} label="Chargement de la conversation" /></div>
        ) : (
          <>
            <header className="flex-none border-b border-encre/10 px-4 pb-3.5 pt-[18px] @min-[44rem]/mail:px-6">
              <div className="flex flex-col gap-1 @min-[44rem]/mail:flex-row @min-[44rem]/mail:items-start @min-[44rem]/mail:gap-4">
                <h2 ref={heading} tabIndex={-1} className="m-0 min-w-0 text-h2 font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none">{subjectOf(conversation.subject)}</h2>
                <span className="hidden flex-1 @min-[44rem]/mail:block" />
                <Presences people={presences} />
              </div>
              <div className="mt-2.5 flex flex-wrap items-center gap-2 @min-[44rem]/mail:mt-3">
                <MailboxPill mailbox={conversation.mailbox} />
                <AssignButton conversation={conversation} me={overview.me} people={overview.people} onChange={onChange} />
                <span className="flex-1" />
                <div className="hidden items-center gap-2 @min-[44rem]/mail:flex">{actions(false)}</div>
              </div>
            </header>
            <div ref={pane} className="relative flex min-h-0 flex-1 flex-col gap-5 overflow-y-auto overscroll-contain rounded-b-carte px-4 pb-6 pt-5 @min-[44rem]/mail:rounded-none @min-[44rem]/mail:px-6">
              {messages.map((m) => <Message key={m.id} message={m} mailbox={conversation.mailbox} />)}
              {deliveries.map((d) => (
                <PendingMail key={d.id} delivery={d} onTakeBack={(taken) => { keepDraft(overview.me, id, draftOf(taken)); setAnswering(true); }} />
              ))}
            </div>
            {canAnswer &&
              (answering ? (
                <Composer
                  overview={overview}
                  answer={{ conversationId: id, mailbox: conversation.mailbox, to: opened.data!.reply.to, cc: opened.data!.reply.cc, latest: messages.at(-1), onShowLatest: () => show(latest) }}
                  onWriting={setWriting}
                  onClose={() => setAnswering(false)}
                  onSent={(d) => { setAnswering(false); onSent(d); }}
                />
              ) : !leaving && (
                <div className="flex-none border-t border-encre/10 px-3 pb-3 pt-2.5 @min-[44rem]/mail:border-0 @min-[44rem]/mail:px-6 @min-[44rem]/mail:pb-5 @min-[44rem]/mail:pt-0">
                  <Button variant="primary" className="w-full justify-between! @max-[44rem]/mail:h-11 @min-[44rem]/mail:hidden" onClick={() => setAnswering(true)}>{begun ? "Reprendre ton brouillon" : "Répondre"}</Button>
                  <button type="button" onClick={() => setAnswering(true)} className="hidden h-12 w-full cursor-text items-center rounded-2xl border border-encre/20 bg-white px-4 text-left text-corps text-texte-discret hover:border-filet-champ focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune @min-[44rem]/mail:flex">
                    <span className="truncate">{begun ? "Reprendre ton brouillon" : `Répondre à ${addressName(conversation.correspondent)}`}</span>
                  </button>
                </div>
              ))}
          </>
        )}
      </div>
    </>
  );
}

// « Lucas lit aussi », « Lucas écrit une réponse » : one of them stops in time.
function Presences({ people }: { people: MailPresence[] }) {
  const shown = people.find((p) => p.writing) ?? people[0];
  return (
    <p role="status" className="m-0 flex-none">
      {shown && (
        <span className={`inline-flex h-6 items-center gap-[7px] text-secondaire ${shown.writing ? "font-bold text-ton-attention" : "text-texte-discret"}`}>
          <Avatar name={shown.name} size={22} outline={false} />
          {shown.short_name} {shown.writing ? "écrit une réponse" : "lit aussi"}
        </span>
      )}
    </p>
  );
}

function Message({ message, mailbox }: { message: MailMessage; mailbox: { name: string; email_address: string } }) {
  const [asked, setAsked] = useState(false);
  const older = useMailMessage(message.id, asked && !message.body);
  const body = message.body ?? older.data?.body ?? null;
  const name = message.author?.name ?? (message.outgoing ? message.from.name || mailbox.name : addressName(message.from));
  const others = (list: MailMessage["to"]) => list.filter((a) => a.email !== mailbox.email_address);
  const to = others(message.to);
  const cc = others(message.cc);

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
              <strong className="font-black text-corps">{name}</strong>
              {!message.outgoing && message.from.name && <span className="hidden min-w-0 truncate text-secondaire text-texte-discret @min-[44rem]/mail:inline">{message.from.email}</span>}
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
        {message.attachments.length > 0 && (
          <ul aria-label="Pièces jointes" className="m-0 mt-3 flex list-none flex-wrap gap-2 p-0">
            {message.attachments.map((a) => <Attachment key={a.id} file={a} />)}
          </ul>
        )}
      </div>
    </article>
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
