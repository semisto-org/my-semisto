import { Fragment, useEffect, useLayoutEffect, useRef, useState } from "react";
import { Link, useLocation } from "react-router";
import { ApiError } from "../../api/client";
import { useMailConversation, useMailPresence, useMailReadMark, type MailBin, type MailConversation, type MailDelivery, type MailDraft, type MailMessage, type MailOverview, type MailPresence, type MailReview } from "../../api/mail";
import { Avatar } from "../../ui/Avatar";
import { Failure, initialFailure } from "../../ui/Failure";
import { Icon } from "../../ui/Icon";
import { Skeleton } from "../../ui/Feedback";
import { BinnedConversation, type Say } from "./Bin";
import { BookmarkButton } from "./BookmarkButton";
import { CommentBox, Comments } from "./Comments";
import { Composer } from "./Composer";
import { MailboxPill } from "./ConversationList";
import { draftOf, keepDraft, keyOfDelivery, readDraft, readNote } from "./draft";
import { DraftCard } from "./Drafts";
import { Entry } from "./Entry";
import { addressName, subjectOf } from "./format";
import { AssignButton, DeleteButton, MoreActions, StatusButtons, type Change } from "./Gestures";
import { Message } from "./Message";
import { FileQuestion, Issue, NewsletterButton } from "./Newsletters";
import { PendingMail } from "./Outbox";
import { CorrespondentDrawer, NewContactDrawer, type Sender } from "./People";
import { nameOf } from "./ReviewParts";
import { ReviewCard } from "./Reviews";
import { NewTaskDrawer, TaskLine } from "./Tasks";
import { canForward, ForwardLine } from "./Forward";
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
  /** Given to read, or read. */
  onPassed: (review: MailReview) => void;
  onDropped: () => void;
  onDropDraft: (draft: MailDraft) => void;
  onForward: (messageId: number) => void;
  onBin: (as: MailBin["as"]) => void;
  toast: Say;
  /** The draft one comes for. */
  draftId?: number | null;
};

// An issue of a newsletter is read and commented; nobody has to deal with it.
export function Conversation(props: Props) {
  const opened = useMailConversation(props.id).data;
  const called = useLocation().hash === "#comments";
  if (opened?.conversation.bin) return <BinnedConversation {...opened} bin={opened.conversation.bin} overview={props.overview} back={props.back} toast={props.toast} />;
  if (!opened?.newsletter) return <Thread {...props} />;
  return <Issue {...opened} newsletter={opened.newsletter} called={called} overview={props.overview} back={props.back} onTransfer={(to) => props.onTransfer(opened.conversation, to)} onForward={canForward(opened.conversation, props.overview) ? props.onForward : undefined} onLeave={props.onLeave} onBin={props.onBin} />;
}

function Thread({ id, overview, back, onChange, onTransfer, onLeave, onFiled, onSent, onPassed, onDropped, onDropDraft, onForward, onBin, draftId = null }: Props) {
  const opened = useMailConversation(id);
  const readMark = useMailReadMark();
  const heading = useRef<HTMLHeadingElement>(null);
  const pane = useRef<HTMLDivElement>(null);
  const root = useRef<HTMLDivElement>(null);
  const conversation = opened.data?.conversation;
  const messages = opened.data?.messages ?? [];
  const latest = messages.at(-1)?.id;
  const deliveries = opened.data?.deliveries ?? [];
  const attendances = opened.data?.presences ?? [];
  const comments = opened.data?.comments ?? [];
  const transfers = opened.data?.transfers ?? [];
  const forwards = opened.data?.forwards ?? [];
  const tasks = opened.data?.tasks ?? [];
  // An answer or a comment already begun is there when one comes back.
  const [mode, setMode] = useState<"answer" | "comment" | null>(() => (draftId !== null || readDraft(overview.me, id) ? "answer" : readNote(overview.me, id) ? "comment" : null));
  // Which draft of the server is in the editor; without one, what one writes oneself.
  const [draftOpen, setDraftOpen] = useState(draftId);
  const drafts = opened.data?.drafts ?? [];
  const kept = drafts.find((d) => d.id === draftOpen && !d.gmail_only) ?? null;
  const write = (draft: number | null = null) => { setDraftOpen(draft); setMode("answer"); };
  // Gone meanwhile, sent by a colleague for instance: the editor closes.
  const lost = draftOpen !== null && !kept && opened.isFetchedAfterMount && !opened.isFetching;
  useEffect(() => { if (lost) { setDraftOpen(null); setMode(null); } }, [lost]);
  const answering = mode === "answer" && (draftOpen === null || !!kept);
  // One's own mailbox: nobody to give it to, nobody to talk to.
  const personal = !!conversation?.mailbox.personal;
  const [writing, setWriting] = useState(false);
  useMailPresence(id, answering && writing);
  const canAnswer = !!conversation && canForward(conversation, overview);
  // While one leaves, no other is begun; what a colleague is writing stays open.
  const leaving = deliveries.some((d) => d.status === "queued" || d.status === "sending");
  // An answer a colleague reads before it leaves: open for the one whose turn it is.
  const review = opened.data?.review ?? null;
  const held = review?.held ? review : null;
  const given = !!review && !held && review.author?.id === overview.me;
  const turn = held && `${held.id}.${held.turn}`;
  const calledByComment = useLocation().hash === "#comments";
  useEffect(() => { if (turn && !calledByComment && draftId === null) write(); }, [turn, calledByComment, draftId]);
  const begun = !held && !answering && readDraft(overview.me, id) !== null;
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
  const called = calledByComment && comments.length > 0;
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

  // Given to read, or read: one sees where it stands.
  const [passed, setPassed] = useState(0);
  useEffect(() => {
    if (passed) pane.current?.querySelector("[data-review]")?.scrollIntoView({ block: "nearest" });
  }, [passed]);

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
        {!compact && <BookmarkButton conversation={conversation} />}
        {!compact && canAnswer && <DeleteButton onDelete={() => onBin("trash")} />}
        <MoreActions compact={compact} bookmark={compact ? (close) => <BookmarkButton conversation={conversation} onPicked={close} /> : undefined} onBin={canAnswer ? onBin : undefined} onForward={canAnswer && latest ? () => onForward(latest) : undefined} onTask={() => setTasking(true)} onFile={compact && received ? () => setFiling(true) : undefined} onUnread={() => { mark({ id, read: false }); onLeave(); }} />
      </>
    );

  return (
    <>
      <div className="flex flex-none items-center gap-2 pb-2.5 @min-[44rem]/mail:hidden">
        <Link to={back.to} className="inline-flex h-11 min-w-0 flex-1 items-center gap-1 rounded-ligne text-corps font-bold text-prune no-underline focus-visible:outline-2 focus-visible:outline-prune">
          <Icon name="chevronLeft" size={20} />
          <span className="truncate">{back.label}</span>
        </Link>
        {actions(true)}
      </div>
      <div ref={root} className="flex min-h-0 flex-1 flex-col rounded-carte bg-white shadow-carte-douce @min-[44rem]/mail:rounded-none @min-[44rem]/mail:shadow-none">
        {initialFailure(opened) ? (
          <div className="p-6">
            {opened.error instanceof ApiError && opened.error.status === 404 ? <p className="m-0 text-texte-discret">Cette conversation n'est plus ici.</p> : <Failure quoi="la conversation" query={opened} />}
          </div>
        ) : !conversation ? (
          <div className="p-6"><Skeleton lignes={5} label="Chargement de la conversation" /></div>
        ) : (
          <>
            <header className="flex-none border-b border-encre/10 px-4 pb-3.5 pt-[18px] @min-[44rem]/mail:px-6">
              <div className="flex flex-col gap-1 @min-[44rem]/mail:flex-row @min-[44rem]/mail:items-start @min-[44rem]/mail:gap-4">
                <h2 ref={heading} tabIndex={-1} className="m-0 min-w-0 text-h2 font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none">{subjectOf(conversation.subject)}</h2>
                <span className="hidden flex-1 @min-[44rem]/mail:block" />
                <Attendances people={attendances} />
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
                      me={overview.me}
                      onSender={(sender) => setPerson({ sender, creating: false })}
                      onForward={canAnswer ? () => onForward(m.id) : undefined}
                      onCreateContact={strangers.includes(m.from.email?.toLowerCase() ?? "") ? (sender) => setPerson({ sender, creating: true }) : undefined}
                    />
                    {said.length > 0 && <Comments place={id} comments={said} correspondent={conversation.correspondent} overview={overview} />}
                    {moved.map((t) => <TransferLine key={t.id} transfer={t} />)}
                    {after(forwards, messages, i).map((f) => <ForwardLine key={f.id} forward={f} messages={messages} />)}
                    {after(tasks, messages, i).map((t) => <TaskLine key={t.id} task={t} me={overview.me} />)}
                  </Fragment>
                );
              })}
              {deliveries.map((d) => (
                <PendingMail key={d.id} delivery={d} onTakeBack={(taken) => { if (taken.draft) return write(taken.draft.id); keepDraft(overview.me, keyOfDelivery(taken), draftOf(taken)); if (!taken.review) write(); }} />
              ))}
              {review && !(held && answering && canAnswer) && <ReviewCard review={review} me={overview.me} />}
              {drafts.filter((d) => !(answering && canAnswer && d === kept)).map((d) => (
                <DraftCard key={d.id} draft={d} me={overview.me} mailbox={conversation.mailbox} onOpen={canAnswer && !leaving && !given ? () => write(d.id) : undefined} onDrop={() => onDropDraft(d)} />
              ))}
            </div>
            {mode === "comment" && !personal ? (
              <CommentBox
                place={id}
                answerLabel={held ? (held.status === "asked" ? "Relire" : "Écrire") : undefined}
                overview={overview}
                onAnswer={canAnswer && !leaving && !given ? () => (kept ? setMode("answer") : write()) : undefined}
                onClose={() => setMode(null)}
                onAdded={(comment) => { setMode(null); setAdded(comment.id); }}
              />
            ) : answering && canAnswer && !given ? (
              <Composer
                key={kept ? `draft-${kept.id}` : (turn ?? "answer")}
                kept={kept}
                review={kept ? null : held}
                onPassed={(r) => { setMode(null); setPassed(r.turn); onPassed(r); }}
                onDropped={() => { setMode(null); if (kept) onDropDraft(kept); else onDropped(); }}
                overview={overview}
                answer={{ conversationId: id, mailbox: conversation.mailbox, to: opened.data!.reply.to, cc: opened.data!.reply.cc, latest: messages.at(-1), nova: opened.data!.nova_draft, onShowLatest: () => show(latest), onComment: personal ? undefined : () => setMode("comment") }}
                onWriting={setWriting}
                onClose={() => setMode(null)}
                onSent={(d) => { setMode(null); onSent(d); }}
              />
            ) : (
              <Entry
                answer={canAnswer && !leaving && !given ? (held ? (held.status === "asked" ? `Relire la réponse de ${nameOf(held.author)}` : "Reprendre ta réponse") : begun ? "Reprendre ton brouillon" : prepared ? "Relire le brouillon de Nova" : null) : undefined}
                to={addressName(conversation.correspondent)}
                onAnswer={() => write()}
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

// « Lucas lit aussi », « Lucas écrit une réponse » : one of them stops in time.
function Attendances({ people }: { people: MailPresence[] }) {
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
