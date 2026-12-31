import { ContextualHelp } from "../../ui/ContextualHelp";
import { useQueryClient, type QueryKey } from "@tanstack/react-query";
import { VoiceNoteReader, ComposerNote, pendingNote, useVoiceNote } from "../messaging/Records";
import { useEffect, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { sendFile } from "../../api/directUpload";
import {
  useCommentRecording,
  useFollowRecording,
  type RecordingComment,
  type RecordingThread,
  type RecordingReaders,
  type RecordingReference,
} from "../../api/recordingThread";
import { CommentCard } from "../../components/CommentCard";
import { useReachComment } from "../../lib/reachComment";
import { TIMEZONE } from "../../lib/dates";
import { openRecording } from "../../lib/v1";
import { PersonName } from "../../components/PersonName";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";
import { textOf } from "../messaging/rich";

// Le fil d'une page v2 (un message, un document) : les abonnés et « Suivre »,
// le fil de commentaires et son composeur. Les gestes passent par la spine,
// dans le hub du projet ; `cles` dit quelles requêtes recharger.

// Ce qu'il faut pour un geste sur le fil d'un élément (commenter, suivre).
export type ThreadTarget = {
  projet: { hub_id: number; writable: boolean };
  recordingId: number;
  cles: readonly QueryKey[];
  // « Suivre ce message », « Suivre ce document », « Suivre ce fichier », « Suivre cette liste », « Suivre cette page ».
  genre: "message" | "document" | "fichier" | "lien" | "liste" | "e-mail" | "page" | "carte" | "colonne" | "instantané" | "tâche";
};

export type Target = RecordingThread & ThreadTarget;

// « ce message », « cette liste ».
const thisKind = (kind: ThreadTarget["genre"]) => `${kind === "liste" || kind === "page" || kind === "carte" || kind === "colonne" || kind === "tâche" ? "cette" : kind === "e-mail" || kind === "instantané" ? "cet" : "ce"} ${kind}`;

const buttonClass = "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton focus-visible:outline-2 focus-visible:outline-prune";

export const richBody =
  "min-w-0 text-[15px] leading-relaxed text-encre [overflow-wrap:anywhere] [&_a]:font-bold [&_a]:text-prune [&_a]:underline [&_blockquote]:border-l-4 [&_blockquote]:border-encre/10 [&_blockquote]:pl-3 [&_h2]:text-lg [&_h2]:font-bold [&_h3]:font-bold [&_img]:h-auto [&_img]:max-w-full [&_li]:my-0.5 [&_ol]:list-decimal [&_ol]:pl-6 [&_p]:my-2 [&_pre]:overflow-x-auto [&_pre]:rounded-lg [&_pre]:bg-fond-vide [&_pre]:p-3 [&_ul]:list-disc [&_ul]:pl-6";

// « 19 juil. 2026 à 14:05 », à Bruxelles comme le reste de l'app.
export const dateAndHour = (iso: string) => {
  const d = new Date(iso);
  const day = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: TIMEZONE }).format(d);
  const hour = new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", timeZone: TIMEZONE }).format(d);
  return `${day} à ${hour}`;
};

const notified = (n: number) =>
  n === 0
    ? "Personne ne sera prévenu quand quelqu'un commentera."
    : `${n} personne${n > 1 ? "s seront prévenues" : " sera prévenue"} quand quelqu'un commentera.`;

// Un refus du serveur (projet passé en lecture seule entre-temps) :
// la page rechargée ne propose plus le geste.
const isARefusal = (e: unknown) => e instanceof ApiError && e.code === "read_only_project";

const refusal = (e: unknown, defaultValue: string) =>
  e instanceof ApiError && e.code === "read_only_project"
    ? "Tu lis ce projet sans pouvoir y écrire."
    : defaultValue;

export type Announce = (t: string) => void;

export function Subscribers({ cible: target, announce }: { cible: Target; announce: Announce }) {
  const follow = useFollowRecording(target.recordingId, target.cles);
  const [error, setError] = useState<string | null>(null);
  const sentence = useRef<HTMLParagraphElement>(null);
  const toggle = () => {
    if (follow.isPending) return;
    setError(null);
    const wanted = !target.abonne;
    follow.mutate(
      { hubId: target.projet.hub_id, suivre: wanted },
      {
        onSuccess: () => announce(wanted ? `Tu suis ${thisKind(target.genre)}.` : `Tu ne suis plus ${thisKind(target.genre)}.`),
        onError: (e) => {
          const text = refusal(e, "Le changement n'a pas pu être enregistré.");
          setError(text);
          if (!isARefusal(e)) return; // l'alerte suffit, une seule annonce
          announce(text);
          // La page rechargée n'a plus le bouton : le focus va à la phrase voisine.
          window.setTimeout(() => {
            if (!document.querySelector("[data-follow]")) sentence.current?.focus();
          });
        },
      },
    );
  };
  return (
    <div className="mt-5 flex flex-col gap-2 border-t border-encre/10 pt-4">
      <div className="flex flex-wrap items-center gap-3">
        {target.projet.writable && (
          <button
            type="button"
            data-follow
            aria-pressed={target.abonne}
            aria-disabled={follow.isPending || undefined}
            onClick={toggle}
            className={`${buttonClass} gap-2 ${target.abonne ? "bg-encre text-white" : "bg-white text-encre ring-1 ring-inset ring-prune/40"} aria-disabled:opacity-60 print:hidden`}
          >
            {target.abonne && <span aria-hidden="true">✓</span>}
            Suivre {thisKind(target.genre)}
          </button>
        )}
        <p ref={sentence} tabIndex={-1} className="m-0 text-sm text-encre-douce focus:outline-none">
          {notified(target.subscribers.length)}
        </p>
      </div>
      {target.subscribers.length > 0 && (
        <details className="text-sm">
          <summary className="inline-flex min-h-11 cursor-pointer items-center text-prune underline focus-visible:outline-2 focus-visible:outline-prune">
            Voir les abonnés
          </summary>
          <ul className="m-0 flex list-none flex-wrap gap-x-4 gap-y-1 p-0">
            {target.subscribers.map((a, i) => (
              <li key={a.id ?? i} className="text-encre-douce [overflow-wrap:anywhere]">
                {a.name}
              </li>
            ))}
          </ul>
        </details>
      )}
      {error && target.projet.writable && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}

// « Suivre cette liste » au niveau des commentaires, avec son aide : suivre, c'est être prévenu à chaque commentaire.
function FollowThread({ cible: target, announce }: { cible: Target; announce: Announce }) {
  const follow = useFollowRecording(target.recordingId, target.cles);
  const [error, setError] = useState<string | null>(null);
  if (!target.projet.writable) return null;
  const toggle = () => {
    if (follow.isPending) return;
    setError(null);
    const wanted = !target.abonne;
    follow.mutate(
      { hubId: target.projet.hub_id, suivre: wanted },
      {
        onSuccess: () => announce(wanted ? `Tu suis ${thisKind(target.genre)}.` : `Tu ne suis plus ${thisKind(target.genre)}.`),
        onError: (e) => setError(refusal(e, "Le changement n'a pas pu être enregistré.")),
      },
    );
  };
  return (
    <div className="flex flex-wrap items-center gap-2 print:hidden">
      <button
        type="button"
        data-follow
        aria-pressed={target.abonne}
        aria-disabled={follow.isPending || undefined}
        onClick={toggle}
        className={`${buttonClass} gap-2 ${target.abonne ? "bg-encre text-white" : "bg-white text-encre ring-1 ring-inset ring-encre/14"} aria-disabled:opacity-60`}
      >
        {target.abonne && <span aria-hidden="true">✓</span>}
        Suivre {thisKind(target.genre)}
      </button>
      <ContextualHelp label={`Que veut dire suivre ${thisKind(target.genre)} ?`}>
        Suivre {thisKind(target.genre)}, c'est être prévenu à chaque nouveau commentaire publié.
      </ContextualHelp>
      {error && (
        <p role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}

export { linkCommentId } from "../../lib/reachComment";

const WITHOUT_VOICE_NOTE: ThreadTarget["genre"][] = ["document", "fichier", "lien"];

type CommentProps = {
  cible: Target;
  announce: Announce;
  texte: string;
  setText: (t: string) => void;
  // Sous un e-mail transféré dont l'expéditeur est connu : le commentaire peut
  // aussi lui partir en réponse (v1 `inbox_forwards/_comment_kind_fields`).
  reponseA?: string | null;
  // Le bouton pour suivre l'élément et son aide, au niveau du titre (la page d'une liste de tâches).
  followToTitle?: boolean;
  // L'éditeur reste un champ d'une ligne jusqu'au clic (la page d'un message du collectif), et le titre porte le compte.
  compact?: boolean;
};

// « Référencé dans » (v1 `shared/_recording_references`) : chaque endroit qui lie cet
// élément. La phrase sur la portée est dite même quand la liste est courte : sans
// elle, une liste incomplète passerait pour la liste entière.
export function References({ references }: { references: RecordingReference[] | undefined }) {
  if (!references || references.length === 0) return null;
  return (
    <section aria-labelledby="t-references" className="flex flex-col gap-2">
      <h2 id="t-references" className="m-0 text-lg font-bold text-encre">
        Références
      </h2>
      <ul className="m-0 flex list-none flex-col gap-1 p-0 text-[15px]">
        {references.map((r, i) => (
          <li key={`${r.id}-${i}`}>
            Mentionné dans{" "}
            <a href={openRecording(r.id)} className="inline-flex min-h-11 items-center font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune">
              « {r.titre} »
            </a>{" "}
            <span className="text-texte-discret">
              · {r.genre} · {r.projet}
            </span>
          </li>
        ))}
      </ul>
      <p className="m-0 text-xs text-texte-discret">Tu ne vois que les références venant de projets auxquels tu as accès.</p>
    </section>
  );
}

export function Comments({ cible: target, announce, texte: text, setText, reponseA: aAnswer, followToTitle = false, compact = false }: CommentProps) {
  const [open, setOpen] = useState(!compact);
  const openField = () => {
    setOpen(true);
    window.setTimeout(() => editor.current?.focus());
  };
  const comment = useCommentRecording(target.recordingId, target.cles);
  // La note vocale du commentaire (v1 `shared/_voice_recorder`) : enregistrée,
  // envoyée tout de suite, elle part avec le texte, ou seule.
  const note = useVoiceNote(target.projet.hub_id, announce, "commentaire");
  const [error, setError] = useState<string | null>(null);
  // Change à chaque refus : la même phrase deux fois de suite est redite.
  const [nError, setNError] = useState(0);
  const editor = useRef<EditorHandle>(null);
  const [focusLast, setFocusLast] = useState(false);
  const list = useRef<HTMLOListElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const write = target.projet.writable;
  // Pas de note vocale sous un document, un fichier ou un lien.
  const voice = !WITHOUT_VOICE_NOTE.includes(target.genre);
  const [kind, setKind] = useState<"internal" | "reply">("internal");

  // Le lien direct `#comment-<id>` : défilement et focus sur le commentaire.
  useReachComment(target.commentaires);

  // Le commentaire publié, une fois la page rechargée : le focus va sur lui.
  useEffect(() => {
    if (!focusLast) return;
    list.current?.querySelector<HTMLElement>("li:last-child")?.focus();
    setFocusLast(false);
  }, [focusLast, target.commentaires.length]);

  // The parent keeps the draft so a failed reload can put it back. The editor
  // applies `initial` only on mount, so an external wipe still has to clear it.
  useEffect(() => {
    if (text !== "") return;
    if (textOf(editor.current?.html() ?? "")) editor.current?.empty();
  }, [text]);

  const send = (e: React.FormEvent) => {
    e.preventDefault();
    if (comment.isPending) return;
    const waiting = pendingNote(note);
    if (waiting) {
      setError(waiting);
      setNError((n) => n + 1);
      return;
    }
    const html = editor.current?.html() ?? "";
    if (!textOf(html) && !note.signedId) {
      // Le focus sur le champ fait entendre aria-invalid et la phrase liée.
      setError(voice ? "Écris ton commentaire ou enregistre une note vocale avant de le publier." : "Écris ton commentaire avant de le publier.");
      setNError((n) => n + 1);
      editor.current?.focus();
      return;
    }
    setError(null);
    comment.mutate(
      { hubId: target.projet.hub_id, html: textOf(html) ? html : "", noteVocale: note.signedId, ...(aAnswer ? { kind: kind } : {}) },
      {
        onSuccess: () => {
          setText("");
          editor.current?.empty();
          note.empty();
          announce(aAnswer && kind === "reply" ? `Réponse envoyée à ${aAnswer}.` : "Commentaire publié.");
          setKind("internal");
          setFocusLast(true);
        },
        onError: (err) => {
          const sentence = refusal(err, "Le commentaire n'a pas pu être publié. Ton texte est gardé.");
          setError(sentence);
          setNError((n) => n + 1);
          if (!isARefusal(err)) return; // l'alerte suffit, une seule annonce
          announce(sentence);
          // La page est déjà rechargée : si le formulaire a disparu, le focus
          // va au titre du fil ; sinon il reste en place.
          window.setTimeout(() => {
            if (document.getElementById("nouveau-commentaire")) return;
            title.current?.focus();
          });
        },
      },
    );
  };

  return (
    <>
    <References references={target.references} />
    <section aria-labelledby="t-commentaires" className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 ref={title} id="t-commentaires" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
          Commentaires
          {compact && target.commentaires.length > 0 && <span className="ml-2 font-bold text-texte-discret">{target.commentaires.length}</span>}
        </h2>
        {followToTitle && <FollowThread cible={target} announce={announce} />}
      </div>
      {target.commentaires.length === 0 ? (
        !compact && <p className="m-0 text-texte-discret">Aucun commentaire.</p>
      ) : (
        <ol ref={list} className="m-0 flex list-none flex-col gap-3 p-0">
          {target.commentaires.map((c) => (
            <Comment
              key={c.id}
              c={c}
              hubId={target.projet.hub_id}
              cles={target.cles}
              announce={announce}
              onTrashed={() => title.current?.focus()}
            />
          ))}
        </ol>
      )}

      {write && !open && !textOf(text) && (
        <button
          type="button"
          onClick={openField}
          className="flex min-h-12 w-full items-center rounded-champ bg-white px-4 text-left text-[15px] text-texte-discret ring-1 ring-inset ring-encre/16 hover:ring-prune/40 focus-visible:outline-2 focus-visible:outline-prune print:hidden"
        >
          Écrire un commentaire… (@ pour citer quelqu'un)
        </button>
      )}
      {write && (open || Boolean(textOf(text))) && (
        <form onSubmit={send} className="flex flex-col gap-2 print:hidden" noValidate>
          <span id="nouveau-commentaire-libelle" className="text-sm font-bold text-encre">
            Ajouter un commentaire
          </span>
          <div className="min-w-0">
            <DocumentEditor
              ref={editor}
              id="nouveau-commentaire"
              label="Ajouter un commentaire"
              labelledBy="nouveau-commentaire-libelle"
              invalid={error ? true : undefined}
              describedBy={error ? "aide-commentaire erreur-commentaire" : "aide-commentaire"}
              initial={text}
              onChange={setText}
            />
          </div>
          <p id="aide-commentaire" className="m-0 text-xs text-texte-discret">
            La barre met en forme le commentaire. Pour citer quelqu'un, écris @ suivi de son identifiant (le début de son e-mail, avant le @).
          </p>
          {aAnswer && (
            <fieldset className="m-0 flex flex-col gap-1 border-0 p-0 text-[15px] text-encre">
              <legend className="mb-1 p-0 text-sm font-bold text-encre">Ce commentaire</legend>
              <label className="inline-flex min-h-11 items-center gap-2">
                <input type="radio" name="nature-commentaire" value="internal" checked={kind === "internal"} onChange={() => setKind("internal")} className="h-5 w-5 accent-prune" />
                Reste interne à l'équipe
              </label>
              <label className="inline-flex min-h-11 items-center gap-2 [overflow-wrap:anywhere]" data-testid="comment-kind-reply">
                <input type="radio" name="nature-commentaire" value="reply" checked={kind === "reply"} onChange={() => setKind("reply")} className="h-5 w-5 flex-none accent-prune" />
                <span className="min-w-0">Part aussi en réponse à {aAnswer}</span>
              </label>
            </fieldset>
          )}
          {error && (
            <p key={nError} id="erreur-commentaire" role="alert" className="m-0 text-sm font-bold text-alerte">
              {error}
            </p>
          )}
          {voice && <ComposerNote note={note} />}
          <div className="flex flex-wrap items-center gap-2">
            <button type="submit" aria-disabled={comment.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
              {comment.isPending ? "Publication…" : aAnswer && kind === "reply" ? "Envoyer la réponse" : "Commenter"}
            </button>
            {voice && note.possible && note.etat === "repos" && (
              <button ref={note.refs.microphone} type="button" onClick={() => void note.start()} className={`${buttonClass} gap-2 bg-white text-encre ring-1 ring-inset ring-encre/14`}>
                <span aria-hidden="true">🎙</span>
                Enregistrer une note vocale
              </button>
            )}
          </div>
        </form>
      )}
    </section>
    </>
  );
}

function Comment({
  c, hubId, cles: keys, announce, onTrashed,
}: {
  c: RecordingComment;
  hubId: number;
  cles: readonly QueryKey[];
  announce: Announce;
  onTrashed: () => void;
}) {
  const author = c.author?.name ?? "Quelqu'un";
  const client = useQueryClient();
  return (
    <CommentCard
      c={{
        id: c.id,
        body_html: c.body_html,
        boosts: c.boosts ?? [],
        can_boost: c.can_boost ?? false,
        can_edit: c.can_edit ?? false,
        can_trash: c.can_trash ?? false,
        bookmarked: c.bookmarked ?? false,
        notified: c.notified ?? [],
      }}
      author={author}
      authorLink={c.author?.id ? <PersonName id={c.author.id} name={author} hubId={hubId} className="inline-flex min-h-11 items-center text-encre" /> : undefined}
      meta={
        <>
          <time dateTime={c.created_at}>{dateAndHour(c.created_at)}</time>
          {c.nature === "inbound" && <span className="ml-2 rounded bg-tuile-lavande px-1.5 py-0.5 font-bold text-prune">Réponse reçue par e-mail</span>}
          {c.nature === "reply" && <span className="ml-2 rounded bg-tuile-ble px-1.5 py-0.5 font-bold text-ton-attention">Envoyé par e-mail</span>}
        </>
      }
      body={c.body_html && <div className={richBody} dangerouslySetInnerHTML={{ __html: c.body_html }} />}
      extra={c.voice_note && <VoiceNoteReader note={c.voice_note} />}
      hubId={hubId}
      // Chaque geste relit la page, comme les autres gestes du fil.
      reread={() => Promise.all(keys.map((queryKey) => client.invalidateQueries({ queryKey })))}
      announce={announce}
      onTrashed={onTrashed}
      sourceHtml={c.source_html}
      upload={c.can_edit ? (f) => sendFile(f, { hubId }) : undefined}
    />
  );
}

const shortDay = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: TIMEZONE }).format(new Date(iso));

// « Vu par » et « Pas encore vu » (v1 `shared/_readers`, sur la page d'un
// message) : le compteur déplie les deux listes. La règle (auteur et Nova
// exclus, les membres du projet seulement pour « Pas encore vu ») vient du
// serveur, la page ne la refait pas.
export function Readers({ lecteurs: readers }: { lecteurs: RecordingReaders | undefined }) {
  if (!readers || (readers.seen.length === 0 && readers.not_seen.length === 0)) return null;
  const { seen: seen, not_seen: notSeen } = readers;
  const summary =
    seen.length > 0
      ? `Vu par ${seen.length}${notSeen.length > 0 ? ` · ${notSeen.length} pas encore vu${notSeen.length > 1 ? "s" : ""}` : ""}`
      : `Personne n'a encore vu ce message (sur ${notSeen.length})`;
  return (
    <details data-testid="lecteurs" className="mt-3 text-sm">
      <summary className="inline-flex min-h-11 cursor-pointer items-center text-prune underline focus-visible:outline-2 focus-visible:outline-prune">{summary}</summary>
      <div className="mt-1 flex flex-col gap-2 rounded-xl border border-encre/10 bg-white p-3">
        <section aria-label="Vu par">
          <h3 className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">Vu par · {seen.length}</h3>
          {seen.length === 0 ? (
            <p className="m-0 text-texte-discret">Personne</p>
          ) : (
            <ul className="m-0 mt-1 flex max-h-48 list-none flex-col gap-1 overflow-y-auto p-0">
              {seen.map((v) => (
                <li key={v.id} className="flex items-baseline justify-between gap-3 text-encre">
                  <span className="min-w-0 [overflow-wrap:anywhere]">{v.name}</span>
                  <time dateTime={v.first_seen_at} title={`Vu pour la première fois le ${dateAndHour(v.first_seen_at)}`} className="flex-none text-xs text-texte-discret">
                    {shortDay(v.first_seen_at)}
                  </time>
                </li>
              ))}
            </ul>
          )}
        </section>
        {notSeen.length > 0 && (
          <section aria-label="Pas encore vu">
            <h3 className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">Pas encore vu · {notSeen.length}</h3>
            <ul className="m-0 mt-1 flex max-h-48 list-none flex-col gap-1 overflow-y-auto p-0">
              {notSeen.map((p) => (
                <li key={p.id} className="text-encre-douce [overflow-wrap:anywhere]">
                  {p.name}
                </li>
              ))}
            </ul>
          </section>
        )}
      </div>
    </details>
  );
}
