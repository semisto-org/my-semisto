import { useEffect, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useCommentRecording, type MeetingComment, type ThreadData, type ThreadPlace } from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { CommentCard } from "../../components/CommentCard";
import { useAlertText } from "../../lib/announce";
import { useReachComment } from "../../lib/reachComment";
import { SubscriptionBlock } from "../../components/SubscriptionBlock";
import { button as buttonClass } from "../academy/AcademyLayout";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";
import { textOf } from "../messaging/rich";
import { EmptyState, sectionTitle as sectionTitleClass, refusal, useRefocus, type Feedback } from "./Common";

// The comment thread of the meeting, after the v1 `shared/comment_thread`:
// every recording has it, through `/recordings/:id/comments`. The thread stays
// open on a cancelled meeting (that is where the postponement is discussed)
// and the « Pendant / Après la réunion » separators come from the meeting's
// own times, as in v1.

const secondaryClass = `${buttonClass} border-2 border-prune bg-white text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`;

// `place` lets another page (a retrospective) hold the same thread.
type ThreadProps = { m: ThreadData; feedback: Feedback; place?: ThreadPlace; subject?: string };
const meetingKey = (id: number) => ["meetings", "page", String(id)] as const;

export function MeetingComments({ m, feedback, place }: ThreadProps) {
  const comment = useCommentRecording(m.id, place);
  const refocus = useRefocus();
  const editor = useRef<EditorHandle>(null);
  const list = useRef<HTMLOListElement>(null);
  useReachComment(m.comments);
  const [error, setError, key] = useAlertText();
  const [empty, setEmpty] = useState(false);
  // How many comments there were when one was posted: once the page is reread
  // with one more, the focus goes to the newest.
  const [expected, setExpected] = useState<number | null>(null);

  useEffect(() => {
    if (expected === null || m.comments.length <= expected) return;
    const all = list.current?.querySelectorAll<HTMLElement>("li[data-comment]");
    all?.[all.length - 1]?.focus();
    setExpected(null);
  }, [expected, m.comments.length]);

  const publish = (e: FormEvent) => {
    e.preventDefault();
    if (comment.isPending) return;
    const html = editor.current?.html() ?? "";
    if (!textOf(html)) {
      setError("Écris ton commentaire avant de le publier.");
      setEmpty(true);
      editor.current?.focus();
      return;
    }
    setError(null);
    setEmpty(false);
    const before = m.comments.length;
    comment.mutate(html, {
      onSuccess: () => {
        editor.current?.empty();
        feedback.announce("Commentaire publié.");
        setExpected(before);
      },
      onError: (x) => {
        setError(x instanceof ApiError && x.code ? refusal(x) : "Le commentaire n'a pas pu être publié. Ton texte est gardé.");
        editor.current?.focus();
      },
    });
  };

  return (
    <section aria-labelledby="meeting-comments" className="flex flex-col gap-3">
      <h2 id="meeting-comments" data-focus="meeting-comments" tabIndex={-1} className={`${sectionTitleClass} outline-none`}>
        Commentaires
      </h2>
      {m.comments.length === 0 ? (
        <EmptyState>{m.can_comment ? "Aucun commentaire pour l'instant. Ouvre la discussion ci-dessous." : "Aucun commentaire pour l'instant."}</EmptyState>
      ) : (
        <ol ref={list} className="m-0 flex list-none flex-col gap-3 p-0" data-testid="meeting-thread">
          {withSeparators(m.comments, m.thread_separators ?? []).map((x) =>
            x.kind === "separator" ? (
              // A presentational li keeps the separator out of the comment count;
              // its visible label is read as it is shown, the lines are decoration.
              <li key={`s-${x.label}`} role="presentation" className="flex items-center gap-3" data-testid="thread-separator">
                <span aria-hidden="true" className="h-px flex-1 bg-encre/10" />
                <span className="text-xs font-bold uppercase tracking-wide text-texte-discret">{x.label}</span>
                <span aria-hidden="true" className="h-px flex-1 bg-encre/10" />
              </li>
            ) : (
              <Comment key={x.c.id} c={x.c} place={place ?? { queryKey: meetingKey(m.id) }} announce={feedback.announce} onTrashed={() => refocus("meeting-comments")} />
            ),
          )}
        </ol>
      )}
      {m.can_comment && (
        <form onSubmit={publish} className="flex flex-col gap-2" noValidate>
          <span id="meeting-comment-label" className="text-sm font-bold text-encre">
            Ajouter un commentaire
          </span>
          <div className="min-w-0">
            <DocumentEditor
              ref={editor}
              id="meeting-comment"
              label="Ajouter un commentaire"
              labelledBy="meeting-comment-label"
              invalid={empty || undefined}
              describedBy={error ? "meeting-comment-error" : undefined}
              initial=""
            />
          </div>
          {error && (
            <p id="meeting-comment-error" key={key} role="alert" className="m-0 text-sm font-bold text-alerte">
              {error}
            </p>
          )}
          <div>
            <button type="submit" aria-disabled={comment.isPending || undefined} className={secondaryClass}>
              {comment.isPending ? "Publication…" : "Commenter"}
            </button>
          </div>
        </form>
      )}
      <SubscriptionBlock recordingId={m.id} s={m.subscription} hubId={place?.hubId} queryKey={place?.queryKey ?? meetingKey(m.id)} announce={feedback.announce} />
    </section>
  );
}

// `onTrashed` comes from the thread, which stays mounted: the card that asked
// is already gone when the focus has to move.
function Comment({ c, place, announce, onTrashed }: { c: MeetingComment; place: ThreadPlace; announce: (t: string) => void; onTrashed: () => void }) {
  const author = c.author ?? "Quelqu'un";
  return (
    <CommentCard
      c={c}
      author={author}
      meta={<time dateTime={c.created_at}>{c.created_label}</time>}
      body={c.body_html && <RichText html={c.body_html} className="mt-1 break-words" />}
      extra={c.voice_note && <p className="m-0 mt-2 text-sm text-encre-douce">Ce commentaire porte une note vocale : écoute-la sur l'écran complet.</p>}
      queryKey={place.queryKey}
      hubId={place.hubId}
      announce={announce}
      onTrashed={onTrashed}
    />
  );
}

// A separator is drawn only where it separates: at least one comment before it
// and one after; when several fall between two comments, the last one speaks
// (v1 `shared/comment_thread`).
type Item = { kind: "comment"; c: MeetingComment } | { kind: "separator"; label: string };

export function withSeparators(comments: MeetingComment[], separators: { label: string; at: string }[]): Item[] {
  const bounds = [...separators].sort((a, b) => Date.parse(a.at) - Date.parse(b.at));
  const items: Item[] = [];
  comments.forEach((c, i) => {
    const franchies: string[] = [];
    for (let b = bounds[0]; b && Date.parse(c.created_at) >= Date.parse(b.at); b = bounds[0]) franchies.push(bounds.shift()?.label ?? "");
    const last = franchies.at(-1);
    if (last && i > 0) items.push({ kind: "separator", label: last });
    items.push({ kind: "comment", c });
  });
  return items;
}
