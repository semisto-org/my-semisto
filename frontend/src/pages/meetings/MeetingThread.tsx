import { useEffect, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useBoostRecording, useCommentRecording, useUnboostRecording, type MeetingComment, type ThreadData, type ThreadPlace } from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { useAlertText } from "../../lib/announce";
import { CommentCard } from "../../components/CommentCard";
import { useAtteindreLeCommentaire } from "../../lib/atteindreLeCommentaire";
import { SubscriptionBlock } from "../../components/SubscriptionBlock";
import { bouton, focus } from "../academy/CadreAcademy";
import { EditeurRiche, type EditeurHandle } from "../messagerie/EditeurRiche";
import { texteDe } from "../messagerie/riche";
import { refusal, useRefocus, type Feedback } from "./Common";

// The boosts and the comment thread of the meeting, after the v1
// `shared/boost_bar` and `shared/comment_thread`: every recording has them, so
// they go through the doors every recording has (`/recordings/:id/boost`,
// `/recordings/:id/comments`). The thread stays open on a cancelled meeting
// (that is where the postponement is discussed) and the « Pendant / Après la
// réunion » separators come from the meeting's own times, as in v1.

const primaire = `${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const secondaire = `${bouton} border-2 border-prune bg-white text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`;
const neutre = `${bouton} border border-encre/14 bg-white text-encre-douce`;

// The v1 quick reactions (`Boost::QUICK_MENU`), and the longest boost the model accepts.
const RAPIDES = ["🙌", "👍", "👏", "👋", "❤️", "😂", "😊", "🎉"];
const BOOST_MAX = 16;

function boostRefusal(error: unknown): string {
  const code = error instanceof ApiError ? error.code : null;
  if (code === "boost_not_found") return "Ce boost n'est plus là : la page vient d'être relue.";
  if (code === "invalid") return `Un boost tient en ${BOOST_MAX} caractères au plus.`;
  return refusal(error);
}

// `place` and `subject` let another page (a retrospective) hold the same thread.
type ThreadProps = { m: ThreadData; feedback: Feedback; place?: ThreadPlace; subject?: string };
const meetingKey = (id: number) => ["meetings", "page", String(id)] as const;

export function MeetingBoosts({ m, feedback, place, subject = "la réunion" }: ThreadProps) {
  const boost = useBoostRecording(m.id, place);
  const unboost = useUnboostRecording(m.id, place);
  const refocus = useRefocus();
  const [ouvert, setOuvert] = useState(false);
  const [texte, setTexte] = useState("");
  const [erreur, setErreur, cle] = useAlertText();
  // Only what the field holds marks it invalid; a refusal from the server or a
  // lost connection is said in the same place without blaming the field.
  const [invalide, setInvalide] = useState(false);
  const occupe = boost.isPending || unboost.isPending;
  if (m.boosts.length === 0 && !m.can_boost) return null;

  const fermer = () => {
    setOuvert(false);
    setTexte("");
    setErreur(null);
    setInvalide(false);
    refocus("boost-open");
  };

  const poser = (contenu: string) => {
    if (occupe) return;
    const c = contenu.trim();
    if (!c) {
      setErreur("Écris ton boost, ou choisis un emoji.");
      setInvalide(true);
      refocus("boost-text");
      return;
    }
    boost.mutate(c, {
      onSuccess: () => {
        feedback.announce(`Ton boost ${c} est posé.`);
        setOuvert(false);
        setTexte("");
        setErreur(null);
        setInvalide(false);
        refocus("boost-open");
      },
      onError: (e) => {
        const champ = e instanceof ApiError && e.code === "invalid";
        setErreur(boostRefusal(e));
        setInvalide(champ);
        refocus(champ ? "boost-text" : "boost-error");
      },
    });
  };

  const retirer = (id: number, contenu: string) => {
    if (occupe) return;
    unboost.mutate(id, {
      onSuccess: () => {
        feedback.announce(`Ton boost ${contenu} est retiré.`);
        // « Booster » is not drawn while the composer is open: the focus then
        // goes back into the composer, never to the page.
        refocus(ouvert ? "boost-first" : "boost-open");
      },
      onError: (e) => feedback.refuse(boostRefusal(e)),
    });
  };

  return (
    <div className="flex flex-col gap-2" data-testid="meeting-boosts">
      <div className="flex flex-wrap items-center gap-2">
        {m.boosts.length > 0 && (
          <ul aria-label="Boosts" className="m-0 flex list-none flex-wrap gap-2 p-0">
            {m.boosts.map((b) => (
              <li key={b.id} className="inline-flex min-h-11 items-center gap-1.5 rounded-full bg-tuile-ble pl-3 text-sm ring-1 ring-inset ring-ton-attention/20">
                <span>{b.content}</span>
                <span className="text-xs text-encre-douce [overflow-wrap:anywhere]">
                  <span className="sr-only">Boost de</span> {b.author ?? "Quelqu'un"}
                </span>
                {b.mine && m.can_boost ? (
                  <button
                    type="button"
                    aria-disabled={occupe || undefined}
                    onClick={() => retirer(b.id, b.content)}
                    className={`inline-flex h-11 w-11 shrink-0 items-center justify-center rounded-full text-texte-discret hover:text-alerte ${focus}`}
                  >
                    <span aria-hidden="true">✕</span>
                    <span className="sr-only">Retirer ton boost {b.content}</span>
                  </button>
                ) : (
                  <span className="w-3" />
                )}
              </li>
            ))}
          </ul>
        )}
        {m.can_boost && !ouvert && (
          <button
            type="button"
            data-focus="boost-open"
            onClick={() => {
              setOuvert(true);
              refocus("boost-first");
            }}
            className={neutre}
          >
            <span aria-hidden="true">🚀&nbsp;</span>Booster
          </button>
        )}
      </div>
      {m.can_boost && ouvert && (
        <form
          role="group"
          aria-labelledby="boost-q"
          noValidate
          className="flex flex-col gap-2 rounded-xl bg-fond-vide px-4 py-3"
          onSubmit={(e: FormEvent) => {
            e.preventDefault();
            poser(texte);
          }}
          onKeyDown={(e) => {
            if (e.key === "Escape") {
              e.preventDefault();
              fermer();
            }
          }}
        >
          <p id="boost-q" className="m-0 font-bold text-encre">
            Booster {subject}
          </p>
          <div className="flex flex-wrap gap-1">
            {RAPIDES.map((emoji, i) => (
              <button
                key={emoji}
                type="button"
                data-focus={i === 0 ? "boost-first" : undefined}
                aria-disabled={occupe || undefined}
                onClick={() => poser(emoji)}
                className={`inline-flex h-11 w-11 items-center justify-center rounded-full bg-white text-xl ring-1 ring-inset ring-encre/10 hover:bg-tuile-ble ${focus}`}
              >
                <span aria-hidden="true">{emoji}</span>
                <span className="sr-only">Booster avec {emoji}</span>
              </button>
            ))}
          </div>
          <label htmlFor="boost-text" className="text-sm font-bold text-encre-douce">
            Ou écris un boost court
          </label>
          <div className="flex flex-wrap gap-2">
            <input
              id="boost-text"
              data-focus="boost-text"
              value={texte}
              maxLength={BOOST_MAX}
              onChange={(e) => {
                setTexte(e.target.value);
                if (erreur) setErreur(null);
                setInvalide(false);
              }}
              aria-invalid={invalide || undefined}
              aria-describedby={erreur ? "boost-error" : "boost-hint"}
              className={`min-h-11 w-40 min-w-0 rounded-lg border border-filet-champ bg-white px-3 ${focus}`}
            />
            <button type="submit" aria-disabled={occupe || undefined} className={primaire}>
              {boost.isPending ? "Envoi…" : "Booster"}
            </button>
            <button type="button" onClick={fermer} className={neutre}>
              Annuler
            </button>
          </div>
          <p id="boost-hint" className="m-0 text-xs text-texte-discret">
            {BOOST_MAX} caractères au plus.
          </p>
          {erreur && (
            <p id="boost-error" key={cle} role="alert" data-focus="boost-error" tabIndex={-1} className="m-0 text-sm font-bold text-alerte outline-none">
              {erreur}
            </p>
          )}
        </form>
      )}
    </div>
  );
}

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
    <section aria-labelledby="meeting-comments" className="flex flex-col gap-3 border-t border-encre/10 pt-6">
      <h2 id="meeting-comments" data-focus="meeting-comments" tabIndex={-1} className="m-0 text-xl font-extrabold text-encre outline-none">
        Commentaires
      </h2>
      {m.comments.length === 0 ? (
        <p className="m-0 text-texte-discret">Aucun commentaire pour l'instant.</p>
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
            <div className="min-w-0 rounded-lg border border-filet-champ bg-white">
              <EditeurRiche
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
