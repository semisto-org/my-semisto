import { Fragment, useEffect, useLayoutEffect, useRef, useState } from "react";
import { Link, useLocation } from "react-router";
import { ApiError } from "../../api/client";
import { everyMailbox, useMailConversation, useMailPresence, useMailReadMark, type MailConversation, type MailDelivery, type MailMessage, type MailOverview, type MailPresence } from "../../api/mail";
import { Avatar } from "../../ui/Avatar";
import { Button } from "../../ui/Button";
import { Echec, echecInitial } from "../../ui/Echec";
import { Icon } from "../../ui/Icon";
import { Skeleton } from "../../ui/Retours";
import { CommentBox, Comments } from "./Comments";
import { Composer } from "./Composer";
import { MailboxPill } from "./ConversationList";
import { keepDraft, draftOf, readDraft, readNote } from "./draft";
import { addressName, subjectOf } from "./format";
import { AssignButton, MoreActions, StatusButtons, type Change } from "./Gestures";
import { Message } from "./Message";
import { FileQuestion, Issue, NewsletterButton } from "./Newsletters";
import { PendingMail } from "./Outbox";
import { CorrespondentDrawer, NewContactDrawer, type Sender } from "./People";
import { NewTaskDrawer, TaskLine } from "./Tasks";
import { TransferButton, TransferLine, type TransferTo } from "./Transfer";

type Props = {
  id: number;
  overview: MailOverview;
  back: { to: string; label: string };
  onChange: Change;
  onTransfer: (conversation: MailConversation, to: TransferTo) => void;
  /** Marked unread: one leaves it, or it would be read again at once. */
  onLeave: () => void;
  /** It has joined the newsletters. */
  onFiled: () => void;
  onSent: (delivery: MailDelivery) => void;
};

// An issue of a newsletter is read and commented; nobody has to deal with it.
export function Conversation(props: Props) {
  const opened = useMailConversation(props.id).data;
  const called = useLocation().hash === "#comments";
  if (!opened?.newsletter) return <Thread {...props} />;
  return <Issue {...opened} newsletter={opened.newsletter} called={called} overview={props.overview} back={props.back} onTransfer={(to) => props.onTransfer(opened.conversation, to)} onLeave={props.onLeave} />;
}

function Thread({ id, overview, back, onChange, onTransfer, onLeave, onFiled, onSent }: Props) {
  const opened = useMailConversation(id);
  const readMark = useMailReadMark();
  const heading = useRef<HTMLHeadingElement>(null);
  const pane = useRef<HTMLDivElement>(null);
  const root = useRef<HTMLDivElement>(null);
  const conversation = opened.data?.conversation;
  const messages = opened.data?.messages ?? [];
  const latest = messages.at(-1)?.id;
  const deliveries = opened.data?.deliveries ?? [];
  const presences = opened.data?.presences ?? [];
  const comments = opened.data?.comments ?? [];
  const transfers = opened.data?.transfers ?? [];
  const tasks = opened.data?.tasks ?? [];
  // An answer or a comment already begun is there when one comes back.
  const [mode, setMode] = useState<"answer" | "comment" | null>(() => (readDraft(overview.me, id) ? "answer" : readNote(overview.me, id) ? "comment" : null));
  const answering = mode === "answer";
  // One's own mailbox: nobody to give it to, nobody to talk to.
  const personal = !!conversation?.mailbox.personal;
  const [writing, setWriting] = useState(false);
  useMailPresence(id, answering && writing);
  const canAnswer = everyMailbox(overview).find((m) => m.id === conversation?.mailbox.id)?.status === "active" && !conversation?.moving;
  // While one leaves, no other is begun; what a colleague is writing stays open.
  const leaving = deliveries.some((d) => d.status === "queued" || d.status === "sending");
  const begun = !answering && readDraft(overview.me, id) !== null;
  const prepared = opened.data?.nova_draft?.status === "ready";
  const show = (messageId: number | undefined) => pane.current?.querySelector(`[data-message="${messageId}"]`)?.scrollIntoView({ block: "start" });

  // Seen once it is shown, and again when a new email arrives in front of us.
  const unread = conversation?.unread;
  const mark = readMark.mutate;
  useEffect(() => {
    if (unread && latest) mark({ id, read: true });
  }, [id, unread, latest, mark]);

  // One lands on the latest email; the earlier ones are above. Called by a
  // comment (`#comments`), on the latest one, until the emails above it have
  // taken their height.
  const landed = useRef(false);
  const called = useLocation().hash === "#comments" && comments.length > 0;
  useEffect(() => {
    const el = pane.current;
    if (!called || !latest || !el) return;
    const show = () => [...el.querySelectorAll("[data-comment]")].at(-1)?.scrollIntoView({ block: "center" });
    const heights = new ResizeObserver(show);
    for (const child of el.children) heights.observe(child);
    const stop = () => heights.disconnect();
    const timer = window.setTimeout(stop, 3000);
    const gestures = ["wheel", "touchstart", "pointerdown", "keydown"] as const;
    gestures.forEach((g) => el.addEventListener(g, stop, { passive: true, once: true }));
    show();
    return () => {
      stop();
      window.clearTimeout(timer);
      gestures.forEach((g) => el.removeEventListener(g, stop));
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [called, latest === undefined]);
  useLayoutEffect(() => {
    if (!latest || landed.current) return;
    landed.current = true;
    const last = pane.current?.querySelector<HTMLElement>(`[data-message="${latest}"]`);
    if (pane.current && last && messages.length > 1) pane.current.scrollTop = last.offsetTop - 12;
    // On a phone the list has gone: the focus follows.
    if (document.activeElement === document.body) heading.current?.focus({ preventScroll: true });
  }, [latest, messages.length]);

  // The comment one has just written comes into view, and the focus goes back to the button.
  const [added, setAdded] = useState<number | null>(null);
  useEffect(() => {
    if (added === null) return;
    pane.current?.querySelector(`[data-comment="${added}"]`)?.scrollIntoView({ block: "nearest" });
    root.current?.querySelector<HTMLElement>("[data-comment-button]")?.focus({ preventScroll: true });
  }, [added]);

  // Nova's place under it, then her answer.
  const nova = added === null ? undefined : comments.find((c) => c.nova && c.id > added);
  useEffect(() => {
    if (nova) pane.current?.querySelector(`[data-comment="${nova.id}"]`)?.scrollIntoView({ block: "nearest" });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [nova?.id, nova?.thinking]);

  const [filing, setFiling] = useState(false);
  const [tasking, setTasking] = useState(false);
  const [made, setMade] = useState<number | null>(null);
  useEffect(() => {
    if (made !== null) pane.current?.querySelector(`[data-task="${made}"]`)?.scrollIntoView({ block: "nearest" });
  }, [made]);
  const [person, setPerson] = useState<{ sender: Sender; creating: boolean } | null>(null);
  const strangers = opened.data?.strangers ?? [];
  const received = !personal && messages.some((m) => !m.outgoing) && !conversation?.moving;

  const actions = (compact: boolean) =>
    conversation && (
      <>
        <StatusButtons conversation={conversation} onChange={onChange} compact={compact} />
        <TransferButton conversation={conversation} overview={overview} onTransfer={(to) => onTransfer(conversation, to)} compact={compact} />
        {!compact && received && <NewsletterButton onOpen={() => setFiling(true)} />}
        <MoreActions compact={compact} onTask={() => setTasking(true)} onFile={compact && received ? () => setFiling(true) : undefined} onUnread={() => { mark({ id, read: false }); onLeave(); }} />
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
      <div ref={root} className="flex min-h-0 flex-1 flex-col rounded-carte bg-white shadow-carte-douce @min-[44rem]/mail:rounded-none @min-[44rem]/mail:shadow-none">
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
                {!personal && <AssignButton conversation={conversation} me={overview.me} people={overview.people} onChange={onChange} />}
                <span className="flex-1" />
                <div className="hidden items-center gap-2 @min-[44rem]/mail:flex">{actions(false)}</div>
              </div>
            </header>
            <div ref={pane} className="relative flex min-h-0 flex-1 flex-col gap-5 overflow-y-auto overscroll-contain rounded-b-carte px-4 pb-6 pt-5 @min-[44rem]/mail:rounded-none @min-[44rem]/mail:px-6">
              {messages.map((m, i) => {
                const said = after(comments, messages, i);
                const moved = after(transfers, messages, i);
                return (
                  <Fragment key={m.id}>
                    <Message
                      message={m}
                      mailbox={conversation.mailbox}
                      onSender={(sender) => setPerson({ sender, creating: false })}
                      onCreateContact={strangers.includes(m.from.email?.toLowerCase() ?? "") ? (sender) => setPerson({ sender, creating: true }) : undefined}
                    />
                    {said.length > 0 && <Comments conversationId={id} comments={said} correspondent={conversation.correspondent} overview={overview} />}
                    {moved.map((t) => <TransferLine key={t.id} transfer={t} />)}
                    {after(tasks, messages, i).map((t) => <TaskLine key={t.id} task={t} me={overview.me} />)}
                  </Fragment>
                );
              })}
              {deliveries.map((d) => (
                <PendingMail key={d.id} delivery={d} onTakeBack={(taken) => { keepDraft(overview.me, id, draftOf(taken)); setMode("answer"); }} />
              ))}
            </div>
            {mode === "comment" && !personal ? (
              <CommentBox
                conversationId={id}
                overview={overview}
                onAnswer={canAnswer && !leaving ? () => setMode("answer") : undefined}
                onClose={() => setMode(null)}
                onAdded={(comment) => { setMode(null); setAdded(comment.id); }}
              />
            ) : answering && canAnswer ? (
              <Composer
                overview={overview}
                answer={{ conversationId: id, mailbox: conversation.mailbox, to: opened.data!.reply.to, cc: opened.data!.reply.cc, latest: messages.at(-1), nova: opened.data!.nova_draft, onShowLatest: () => show(latest), onComment: personal ? undefined : () => setMode("comment") }}
                onWriting={setWriting}
                onClose={() => setMode(null)}
                onSent={(d) => { setMode(null); onSent(d); }}
              />
            ) : (
              <Entry
                answer={canAnswer && !leaving ? (begun ? "Reprendre ton brouillon" : prepared ? "Relire le brouillon de Nova" : null) : undefined}
                to={addressName(conversation.correspondent)}
                onAnswer={() => setMode("answer")}
                onComment={personal ? undefined : () => setMode("comment")}
              />
            )}
            {person && (person.creating
              ? <NewContactDrawer sender={person.sender} onClose={() => setPerson(null)} />
              : <CorrespondentDrawer sender={person.sender} conversationId={id} onCreate={() => setPerson({ ...person, creating: true })} onClose={() => setPerson(null)} />)}
            {tasking && <NewTaskDrawer conversation={conversation} me={overview.me} onClose={() => setTasking(false)} onCreated={(t) => { setTasking(false); setMade(t.id); }} />}
            {filing && <FileQuestion conversation={conversation} onClose={() => setFiling(false)} onFiled={onFiled} />}
          </>
        )}
      </div>
    </>
  );
}

// What happened between this email and the next.
function after<T extends { at: string }>(events: T[], messages: MailMessage[], i: number): T[] {
  const from = i === 0 ? "" : messages[i]!.at;
  const until = messages[i + 1]?.at;
  return events.filter((c) => Date.parse(c.at) >= (from ? Date.parse(from) : -Infinity) && (!until || Date.parse(c.at) < Date.parse(until)));
}

// Where one starts writing. `answer`: what the button says instead of « Répondre »,
// undefined when one cannot answer now.
function Entry({ answer, to, onAnswer, onComment }: { answer: string | null | undefined; to: string; onAnswer: () => void; onComment?: () => void }) {
  if (answer === undefined && !onComment) return null;
  const field = "hidden h-12 items-center rounded-2xl border border-encre/20 bg-white px-4 text-corps hover:border-filet-champ focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune @min-[44rem]/mail:flex";
  return (
    <div className="flex flex-none items-center gap-2 border-t border-encre/10 px-3 pb-3 pt-2.5 @min-[44rem]/mail:border-0 @min-[44rem]/mail:px-6 @min-[44rem]/mail:pb-5 @min-[44rem]/mail:pt-0">
      {answer !== undefined && (
        <>
          <Button variant="primary" className="min-w-0 flex-1 justify-between! @max-[44rem]/mail:h-11 @min-[44rem]/mail:hidden" onClick={onAnswer}>{answer ?? "Répondre"}</Button>
          <button type="button" onClick={onAnswer} className={`${field} min-w-0 flex-1 cursor-text text-left text-texte-discret`}>
            <span className="truncate">{answer ?? `Répondre à ${to}`}</span>
          </button>
        </>
      )}
      {onComment && <button
        type="button"
        data-comment-button=""
        onClick={onComment}
        className={`inline-flex h-11 items-center justify-center gap-2 rounded-full border border-encre/15 bg-white text-courant font-bold text-encre hover:bg-canevas focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune @min-[44rem]/mail:h-12 @min-[44rem]/mail:rounded-2xl @min-[44rem]/mail:border-encre/20 @min-[44rem]/mail:px-4 ${answer === undefined ? "flex-1 px-4" : "w-11 flex-none @min-[44rem]/mail:w-auto"}`}
      >
        <Icon name="fil" size={18} />
        <span className={answer === undefined ? "" : "sr-only @min-[44rem]/mail:not-sr-only"}>Commenter</span>
      </button>}
    </div>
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
