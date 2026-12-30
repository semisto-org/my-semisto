import { useEffect, useState, type ReactNode } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { everyMailbox, useMailReview, useReviewGesture, useReviewSeen, type MailDelivery, type MailOverview, type MailReview } from "../../api/mail";
import { Avatar } from "../../ui/Avatar";
import { Button } from "../../ui/Button";
import { Failure, initialFailure } from "../../ui/Failure";
import { Icon } from "../../ui/Icon";
import { Skeleton } from "../../ui/Feedback";
import { Comments, CommentBox } from "./Comments";
import { Composer } from "./Composer";
import { MailboxPill } from "./ConversationList";
import { Entry } from "./Entry";
import { everyone, fileSize, shortDate, subjectOf } from "./format";
import { FormattedText } from "./FormattedText";
import { attachments } from "./pictures";
import { pathOf } from "./paths";
import { nameOf, yours } from "./ReviewParts";

// What is being read before it leaves: where it stands, the list, and a new
// email on its own.

/** Where it stands, for those who only read it. */
export function ReviewCard({ review: r, me }: { review: MailReview; me: number }) {
  const back = useReviewGesture(r);
  const mine = r.author?.id === me;
  const asked = r.status === "asked";
  const who = nameOf(asked ? r.reviewer : r.author);
  const state = asked ? `${who} relit ${mine ? yours(r) : `${r.conversation_id === null ? "l'email" : "la réponse"} de ${nameOf(r.author)}`}` : r.status === "approved" ? `Relu, ${who} peut l'envoyer` : `${who} a repris son texte`;
  return (
    <article aria-label={state} data-review={r.id} className="flex flex-none gap-2.5 @min-[44rem]/mail:gap-3">
      <span className="flex-none"><Avatar name={r.author?.name ?? "Ancien membre"} size={36} outline={false} /></span>
      <div className="min-w-0 flex-1 rounded-champ border border-dashed border-encre/25 px-3.5 py-3">
        <p className="m-0 flex items-center gap-1.5 text-secondaire font-bold text-texte-discret"><Icon name="eye" size={15} /><span className="min-w-0">{state}</span></p>
        {mine && asked && r.note && <p className="m-0 mt-1 whitespace-pre-wrap text-secondaire text-encre-douce [overflow-wrap:anywhere]">« {r.note} »</p>}
        {r.conversation_id === null && <p className="m-0 mt-1.5 text-secondaire text-texte-discret [overflow-wrap:anywhere]">{everyone(r) || "Sans destinataire pour l'instant"}</p>}
        <FormattedText body={r.body} files={r.files} className="mt-1.5 text-corps leading-normal" />
        {attachments(r).length > 0 && (
          <ul aria-label="Fichiers joints" className="m-0 mt-2 flex list-none flex-wrap gap-x-4 gap-y-1 p-0 text-secondaire">
            {attachments(r).map((f, i) => <li key={i} className="flex min-w-0 items-center gap-1.5"><Icon name="trombone" size={14} /><span className="min-w-0 truncate font-bold">{f.filename}</span><span className="flex-none text-texte-discret">{fileSize(f.byte_size)}</span></li>)}
          </ul>
        )}
        {mine && asked && (
          <div className="mt-3 flex flex-wrap items-center gap-2">
            <Button aria-disabled={back.isPending || undefined} onClick={() => !back.isPending && back.mutate({ gesture: "take-back" })}>Reprendre le texte</Button>
            {back.isError && <span role="alert" className="text-secondaire text-alerte">Ça n'a pas marché. Réessaie.</span>}
          </div>
        )}
      </div>
    </article>
  );
}

/** « Relectures »: what I am asked to read, and what I gave to read. */
export function ReviewList({ overview, openId }: { overview: MailOverview; /** « review-7 », or the id of a conversation. */ openId: string | null }) {
  const { reviews, me } = overview;
  const awaits = (r: MailReview) => r.held && r.status !== "taken_back";
  const groups: [string, MailReview[]][] = [["À toi", reviews.filter(awaits)], ["En cours", reviews.filter((r) => !awaits(r))]];
  const list = reviews.length === 0 ? <p className="m-0 border-t border-encre/7 px-4 py-8 text-center text-courant text-texte-discret">Aucune relecture en cours.</p> : (
    groups.filter(([, some]) => some.length > 0).map(([title, some]) => (
        <section key={title} aria-label={title} className="border-t border-encre/7">
          <h3 className="m-0 px-4 pb-1.5 pt-3 text-libelle font-bold text-texte-discret">{title}</h3>
          <ul className="m-0 list-none border-b border-encre/7 p-0">
            {some.map((r) => {
              const open = openId === (r.conversation_id === null ? `review-${r.id}` : String(r.conversation_id));
              const box = everyMailbox(overview).find((m) => m.id === r.mailbox_id);
              const other = r.author?.id === me ? r.reviewer : r.author;
              return (
                <li key={r.id} className="border-t border-encre/7 first:border-t-0">
                  <Link to={reviewPath(r)} aria-current={open ? "true" : undefined} className={`block px-4 py-3 text-encre no-underline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune ${open ? "bg-tuile-lavande" : "hover:bg-survol-liste"}`}>
                    <span className="flex items-center gap-2">
                      <span className="min-w-0 flex-1 truncate text-[14.5px] font-bold">{subjectOf(r.subject)}</span>
                      <span className={`flex-none text-libelle ${open ? "text-encre-douce" : "text-texte-discret"}`}>{shortDate(r.at)}</span>
                    </span>
                    <span className="mt-[3px] block truncate text-courant">{stateOf(r, me)}</span>
                    <span className="mt-2 flex h-[22px] items-center gap-2">
                      {box && <MailboxPill mailbox={box} onTint={open} />}
                      <span className="flex-1" />
                      {other && <Avatar name={other.name} size={22} outline={false} announce />}
                    </span>
                  </Link>
                </li>
              );
            })}
          </ul>
        </section>
      ))
  );
  return (
    <>
      <div className="flex-none p-3 @min-[44rem]/mail:px-4 @min-[44rem]/mail:pb-3.5 @min-[44rem]/mail:pt-[18px]">
        <h2 className="m-0 truncate text-h2 font-black leading-tight text-encre @max-[44rem]/mail:pl-1">Relectures</h2>
      </div>
      <div className="relative min-h-0 flex-1 overflow-y-auto overscroll-contain @max-[44rem]/mail:pb-20" data-testid="mail-list">{list}</div>
    </>
  );
}

const reviewPath = (r: MailReview) => (r.conversation_id === null ? pathOf({ kind: "reviews" }, undefined, null, r.id) : pathOf({ kind: "reviews" }, undefined, r.conversation_id));

function stateOf(r: MailReview, me: number): string {
  if (r.author?.id !== me) return r.status === "asked" ? `${nameOf(r.author)} attend ta relecture` : r.status === "approved" ? `Relu, ${nameOf(r.author)} peut l'envoyer` : `${nameOf(r.author)} a repris son texte`;
  return r.status === "asked" ? `${nameOf(r.reviewer)} relit` : r.status === "approved" ? `Relu par ${nameOf(r.reviewer)}, tu peux l'envoyer` : "Tu as repris ton texte";
}

/** A new email being read: it has no conversation yet. */
export function ReviewScreen({ id, overview, back, onSent, onPassed, onDropped }: { id: number; overview: MailOverview; back: { to: string; label: string }; onSent: (d: MailDelivery) => void; onPassed: (review: MailReview) => void; onDropped: () => void }) {
  const opened = useMailReview(id);
  const seen = useReviewSeen().mutate;
  const review = opened.data?.review;
  const comments = opened.data?.comments ?? [];
  const [mode, setMode] = useState<"write" | "comment" | null>("write");
  const turn = review?.turn;
  useEffect(() => { if (turn) setMode("write"); }, [turn]);
  // The bell has said it.
  const said = comments.length;
  useEffect(() => { if (turn) seen(id); }, [id, turn, said, seen]);
  const mailbox = everyMailbox(overview).find((m) => m.id === review?.mailbox_id);
  const label = review?.status === "asked" ? "Relire l'email" : "Reprendre ton email";
  const writing = !!review?.held && mode === "write";
  let place: ReactNode = null;
  if (review && mailbox) {
    place = mode === "comment" ? (
      <CommentBox place={`review-${id}`} overview={overview} answerLabel={review.held ? (review.status === "asked" ? "Relire" : "Écrire") : undefined} onAnswer={review.held ? () => setMode("write") : undefined} onClose={() => setMode(null)} onAdded={() => setMode(null)} />
    ) : writing ? (
      <Composer key={`${review.id}.${review.turn}`} overview={overview} review={review} under={comments.length > 0} onComment={() => setMode("comment")} onSent={onSent} onClose={() => setMode(null)} onPassed={onPassed} onDropped={onDropped} />
    ) : (
      <Entry answer={review.held ? label : undefined} to="" onAnswer={() => setMode("write")} onComment={() => setMode("comment")} />
    );
  }
  return (
    <>
      <div className="flex flex-none items-center gap-2 pb-2.5 @min-[44rem]/mail:hidden">
        <Link to={back.to} className="inline-flex h-11 min-w-0 flex-1 items-center gap-1 rounded-ligne text-corps font-bold text-prune no-underline focus-visible:outline-2 focus-visible:outline-prune">
          <Icon name="chevronLeft" size={20} />
          <span className="truncate">{back.label}</span>
        </Link>
      </div>
      <div className="flex min-h-0 flex-1 flex-col rounded-carte bg-white shadow-carte-douce @min-[44rem]/mail:rounded-none @min-[44rem]/mail:shadow-none">
        {initialFailure(opened) ? (
          <div className="p-6">
            {opened.error instanceof ApiError && opened.error.status === 404 ? <p className="m-0 text-texte-discret">Cet email n'est plus en relecture.</p> : <Failure quoi="l'email" query={opened} />}
          </div>
        ) : !review || !mailbox ? (
          <div className="p-6"><Skeleton lignes={5} label="Chargement de l'email" /></div>
        ) : (
          <>
            <header className="flex-none border-b border-encre/10 px-4 pb-3.5 pt-[18px] @min-[44rem]/mail:px-6">
              <h2 className="m-0 min-w-0 text-h2 font-black leading-tight text-encre [overflow-wrap:anywhere]">{subjectOf(review.subject)}</h2>
              <div className="mt-2.5 flex flex-wrap items-center gap-2 @min-[44rem]/mail:mt-3">
                <MailboxPill mailbox={mailbox} />
                <span className="text-secondaire text-texte-discret">{review.author?.id === overview.me ? "Ton nouvel email" : `Nouvel email de ${nameOf(review.author)}`}</span>
              </div>
            </header>
            {(!writing || comments.length > 0) && <div className={`relative flex min-h-0 flex-col gap-5 overflow-y-auto overscroll-contain px-4 pb-6 pt-5 @min-[44rem]/mail:px-6 ${writing ? "flex-1 @min-[44rem]/mail:max-h-[38%] @min-[44rem]/mail:flex-none" : "flex-1"}`}>
              {!writing && <ReviewCard review={review} me={overview.me} />}
              {comments.length > 0 && <Comments place={`review-${id}`} comments={comments} correspondent={review.to[0] ?? { name: null, email: null }} overview={overview} />}
            </div>}
            {place}
          </>
        )}
      </div>
    </>
  );
}
