import { useEffect, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useCommentRecording, type MeetingComment, type ThreadData, type ThreadPlace } from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { CommentCard } from "../../components/CommentCard";
import { useAlertText } from "../../lib/announce";
import { useAtteindreLeCommentaire } from "../../lib/atteindreLeCommentaire";
import { SubscriptionBlock } from "../../components/SubscriptionBlock";
import { bouton } from "../academy/CadreAcademy";
import { EditeurDocument, type EditeurHandle } from "../messagerie/EditeurRiche";
import { texteDe } from "../messagerie/riche";
import { EtatVide, titreSection, refusal, useRefocus, type Feedback } from "./Common";

// The comment thread of the meeting, after the v1 `shared/comment_thread`:
// every recording has it, through `/recordings/:id/comments`. The thread stays
// open on a cancelled meeting (that is where the postponement is discussed)
// and the « Pendant / Après la réunion » separators come from the meeting's
// own times, as in v1.

const primaire = `${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const secondaire = `${bouton} border-2 border-prune bg-white text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`;

// `place` lets another page (a retrospective) hold the same thread.
type ThreadProps = { m: ThreadData; feedback: Feedback; place?: ThreadPlace; subject?: string };
const meetingKey = (id: number) => ["meetings", "page", String(id)] as const;

export function MeetingComments({ m, feedback, place }: ThreadProps) {
  const comment = useCommentRecording(m.id, place);
  const refocus = useRefocus();
  const editeur = useRef<EditeurHandle>(null);
  const liste = useRef<HTMLOListElement>(null);
  useAtteindreLeCommentaire(m.comments);
  const [erreur, setErreur, cle] = useAlertText();
  const [vide, setVide] = useState(false);
  // How many comments there were when one was posted: once the page is reread
  // with one more, the focus goes to the newest.
  const [attendu, setAttendu] = useState<number | null>(null);

  useEffect(() => {
    if (attendu === null || m.comments.length <= attendu) return;
    const tous = liste.current?.querySelectorAll<HTMLElement>("li[data-comment]");
    tous?.[tous.length - 1]?.focus();
    setAttendu(null);
  }, [attendu, m.comments.length]);

  const publier = (e: FormEvent) => {
    e.preventDefault();
    if (comment.isPending) return;
    const html = editeur.current?.html() ?? "";
    if (!texteDe(html)) {
      setErreur("Écris ton commentaire avant de le publier.");
      setVide(true);
      editeur.current?.focus();
      return;
    }
    setErreur(null);
    setVide(false);
    const avant = m.comments.length;
    comment.mutate(html, {
      onSuccess: () => {
        editeur.current?.vider();
        feedback.announce("Commentaire publié.");
        setAttendu(avant);
      },
      onError: (x) => {
        setErreur(x instanceof ApiError && x.code ? refusal(x) : "Le commentaire n'a pas pu être publié. Ton texte est gardé.");
        editeur.current?.focus();
      },
    });
  };

  return (
    <section aria-labelledby="meeting-comments" className="flex flex-col gap-3">
      <h2 id="meeting-comments" data-focus="meeting-comments" tabIndex={-1} className={`${titreSection} outline-none`}>
        Commentaires
      </h2>
      {m.comments.length === 0 ? (
        <EtatVide>{m.can_comment && !m.comments_closed ? "Aucun commentaire pour l'instant. Ouvre la discussion ci-dessous." : "Aucun commentaire pour l'instant."}</EtatVide>
      ) : (
        <ol ref={liste} className="m-0 flex list-none flex-col gap-3 p-0" data-testid="meeting-thread">
          {avecSeparateurs(m.comments, m.thread_separators ?? []).map((x) =>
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
      {m.comments_closed ? (
        <p className="m-0 rounded-lg border border-encre/10 bg-fond-vide px-3 py-2 text-sm text-encre-douce">La discussion est close : on ne peut plus commenter.</p>
      ) : (
        m.can_comment && (
          <form onSubmit={publier} className="flex flex-col gap-2" noValidate>
            <span id="meeting-comment-label" className="text-sm font-bold text-encre">
              Ajouter un commentaire
            </span>
            <div className="min-w-0">
              <EditeurDocument
                ref={editeur}
                id="meeting-comment"
                label="Ajouter un commentaire"
                labelledBy="meeting-comment-label"
                invalid={vide || undefined}
                describedBy={erreur ? "meeting-comment-error" : undefined}
                initial=""
              />
            </div>
            {erreur && (
              <p id="meeting-comment-error" key={cle} role="alert" className="m-0 text-sm font-bold text-alerte">
                {erreur}
              </p>
            )}
            <div>
              <button type="submit" aria-disabled={comment.isPending || undefined} className={secondaire}>
                {comment.isPending ? "Publication…" : "Commenter"}
              </button>
            </div>
          </form>
        )
      )}
      <SubscriptionBlock recordingId={m.id} s={m.subscription} hubId={place?.hubId} queryKey={place?.queryKey ?? meetingKey(m.id)} announce={feedback.announce} />
    </section>
  );
}

// `onTrashed` comes from the thread, which stays mounted: the card that asked
// is already gone when the focus has to move.
function Comment({ c, place, announce, onTrashed }: { c: MeetingComment; place: ThreadPlace; announce: (t: string) => void; onTrashed: () => void }) {
  const auteur = c.author ?? "Quelqu'un";
  return (
    <CommentCard
      c={c}
      author={auteur}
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

export function avecSeparateurs(comments: MeetingComment[], separateurs: { label: string; at: string }[]): Item[] {
  const bornes = [...separateurs].sort((a, b) => Date.parse(a.at) - Date.parse(b.at));
  const items: Item[] = [];
  comments.forEach((c, i) => {
    const franchies: string[] = [];
    for (let b = bornes[0]; b && Date.parse(c.created_at) >= Date.parse(b.at); b = bornes[0]) franchies.push(bornes.shift()?.label ?? "");
    const derniere = franchies.at(-1);
    if (derniere && i > 0) items.push({ kind: "separator", label: derniere });
    items.push({ kind: "comment", c });
  });
  return items;
}
