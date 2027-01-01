import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { api, ApiError } from "../api/client";
import { useAlertText } from "../lib/announce";
import { DocumentEditor, type EditorHandle } from "../pages/messaging/RichEditor";
import { textOf } from "../pages/messaging/rich";
import { Avatar } from "../ui/Avatar";
import { ConfirmationOnline } from "../ui/InlineConfirmation";

// One comment of a thread and its ••• menu, after the v1 `shared/_comment_menu`
// (#739), shared by every v2 screen that shows a thread (a meeting, a to-do).
// Order: « Modifier », the bookmark, « Copier le lien », who was notified, and
// the trash, confirmed with its destination. Every gesture goes through the
// doors every recording has (`/recordings/:id`, `/bookmark`), so the API
// applies the same predicates as the screen; the fields come from
// `CommentMenuFields`.
//
// The panel opens in the flow of the comment rather than floating over the
// page: it never overflows a phone screen, and the focus order stays the
// reading order. Escape closes it and gives the focus back to the trigger.

export type CommentMenuData = {
  id: number;
  body_html: string | null;
  boosts: { id: number; content: string; author: string | null; mine: boolean }[];
  can_boost: boolean;
  can_edit: boolean;
  can_trash: boolean;
  bookmarked: boolean;
  notified: string[];
};

type Action = { path: string; method: "POST" | "PATCH" | "DELETE"; body?: unknown };

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-sm font-bold ${focus}`;
const item = `flex min-h-11 w-full items-center gap-2 rounded-lg px-3 text-left text-sm text-encre hover:bg-survol-liste ${focus}`;

function refusal(e: unknown, _g: Action): string {
  const code = e instanceof ApiError ? e.code : null;
  if (code === "not_editable") return "Seul son auteur corrige ce commentaire.";
  if (code === "not_trashable") return "Seul son auteur met ce commentaire à la corbeille.";
  if (code === "invalid_signed_id" || code === "upload_incomplete") return "Un fichier joint n'est pas arrivé en entier. Retire-le puis joins-le de nouveau.";
  if (code === "body_required") return "Un commentaire ne peut pas être vide.";
  if (code === "impersonation_refused") return "Ce geste se fait en son nom propre, pas pendant une prise d'identité.";
  if (code === "read_only_project") return "Tu ne fais que lire ce projet : le commentaire ne se change pas d'ici.";
  if (code === "invalid") return "Ce commentaire n'a pas pu être enregistré.";
  if (e instanceof ApiError && e.status === 404) return "Ce commentaire n'existe plus : la page vient d'être relue.";
  return "Le geste n'a pas pu aboutir. Réessaie dans un instant.";
}

export function CommentCard({
  c,
  author,
  meta,
  body,
  extra,
  hubId,
  queryKey,
  reread,
  authorLink,
  announce,
  onTrashed,
  sourceHtml,
  upload,
  permalink,
  bare = false,
}: {
  c: CommentMenuData;
  author: string;
  // The line under the author: the time, in each screen's own format.
  meta: ReactNode;
  body: ReactNode;
  extra?: ReactNode;
  hubId?: number;
  // The page that holds the thread, reread after each gesture.
  queryKey?: readonly unknown[];
  // Or, for a page that holds the thread in several queries, what rereads them.
  reread?: () => unknown;
  // The author's name as a link to their card, when the screen has one.
  authorLink?: ReactNode;
  announce: (text: string) => void;
  // After a trash the comment is gone: the screen says where the focus goes.
  onTrashed: () => void;
  // The editable source with its attached files (`source_html`). Absent: the
  // rendered body is edited as is. `null`: the text carries something the
  // editor cannot keep (a non-file attachment), so « Modifier » is not offered.
  sourceHtml?: string | null;
  // Present: the bar offers « Joindre un fichier » and pasted files are attached
  // (direct upload, resolved by the server with the files already attached).
  upload?: (file: File) => Promise<string>;
  // L'adresse à copier pour « Copier le lien », quand la page courante n'est pas
  // celle du fil (« Tout » : le fil est ailleurs). Absente : la page courante.
  permalink?: string;
  // A conversation in a narrow column: no frame around each message, the menu shows on hover.
  bare?: boolean;
}) {
  const client = useQueryClient();
  const panel = useId();
  const [open, setOpen] = useState(false);
  const [editing, setEditing] = useState(false);
  const [discard, setDiscard] = useState(false);
  const [empty, setEmpty] = useState(false);
  const [error, setError, key] = useAlertText();
  const trigger = useRef<HTMLButtonElement>(null);
  const card = useRef<HTMLLIElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const editor = useRef<EditorHandle>(null);
  const trash = useRef<HTMLButtonElement>(null);
  const [focusAlert, setFocusAlert] = useState(0);

  const action = useMutation({
    mutationFn: (g: Action) => api(g.path, { method: g.method, body: g.body, hubId }),
    onSettled: () => (reread ? reread() : client.invalidateQueries({ queryKey })),
  });
  const busy = action.isPending;
  const canEdit = c.can_edit && sourceHtml !== null;

  // A refusal takes the focus, once its text is on screen.
  useEffect(() => {
    if (focusAlert) alert.current?.focus();
  }, [focusAlert]);

  const refuse = (e: unknown, g: Action) => {
    setError(refusal(e, g));
    setFocusAlert((n) => n + 1);
  };

  const close = () => {
    setOpen(false);
    setDiscard(false);
    trigger.current?.focus();
  };

  const perform = (g: Action, ok: () => void) => {
    if (busy) return;
    setError(null);
    action.mutate(g, { onSuccess: ok, onError: (e) => refuse(e, g) });
  };

  const bookmark = () =>
    perform({ path: `/recordings/${c.id}/bookmark`, method: c.bookmarked ? "DELETE" : "POST" }, () =>
      announce(c.bookmarked ? "Le commentaire est retiré de tes signets." : "Le commentaire est dans tes signets."),
    );

  const copy = async () => {
    const link = permalink ?? `${window.location.origin}${window.location.pathname}#comment-${c.id}`;
    try {
      await navigator.clipboard.writeText(link);
      announce("Lien du commentaire copié.");
      close();
    } catch {
      setError(`Le lien n'a pas pu être copié. Le voici : ${link}`);
      setFocusAlert((n) => n + 1);
    }
  };

  const save = () => {
    if (busy) return;
    if (editor.current?.inProgress()) {
      setError("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
      setFocusAlert((n) => n + 1);
      return;
    }
    const html = editor.current?.html() ?? "";
    if (!textOf(html) && !html.includes("action-text-attachment")) {
      setError("Un commentaire ne peut pas être vide.");
      setEmpty(true);
      editor.current?.focus();
      return;
    }
    setEmpty(false);
    perform({ path: `/recordings/${c.id}`, method: "PATCH", body: { body: html } }, () => {
      announce("Commentaire corrigé.");
      setEditing(false);
      card.current?.focus();
    });
  };

  const cancelEditing = () => {
    setEditing(false);
    setError(null);
    setEmpty(false);
    // The trigger comes back with the comment, on the next render.
    window.setTimeout(() => trigger.current?.focus(), 0);
  };

  return (
    <li ref={card} id={`comment-${c.id}`} data-comment tabIndex={-1} className={`group/message flex ${bare ? "gap-2.5" : "gap-3 rounded-xl border border-encre/10 bg-white p-4"} ${focus}`}>
      <span aria-hidden="true" className="flex-none">
        <Avatar name={author} size={bare ? 30 : 32} />
      </span>
      <div className="min-w-0 flex-1">
        <div className="flex items-start justify-between gap-2">
          <p className={`m-0 min-w-0 text-texte-discret [overflow-wrap:anywhere] ${bare ? "text-[13.5px] leading-5" : "pt-3 text-xs"}`}>
            {authorLink ?? <span className="font-bold text-encre">{author}</span>} {bare ? "" : "· "}
            {meta}
          </p>
          {!editing && (
            <button
              ref={trigger}
              type="button"
              aria-expanded={open}
              aria-controls={panel}
              onClick={() => {
                setOpen((o) => !o);
                setDiscard(false);
              }}
              className={`inline-flex flex-none items-center justify-center rounded-full ${bare ? "-my-3 h-11 w-11 sm:-my-1 sm:h-7 sm:w-7 sm:opacity-0 sm:focus-visible:opacity-100 sm:group-hover/message:opacity-100 sm:aria-expanded:opacity-100" : "h-11 w-11"} text-texte-discret hover:bg-survol-liste hover:text-encre ${focus}`}
            >
              <span aria-hidden="true">{bare ? "···" : "•••"}</span>
              <span className="sr-only">Actions sur le commentaire de {author}</span>
            </button>
          )}
        </div>

        {editing ? (
          <form
            className="mt-2 flex flex-col gap-2"
            noValidate
            onSubmit={(e) => {
              e.preventDefault();
              save();
            }}
          >
            <div className="min-w-0">
              <DocumentEditor
                ref={editor}
                id={`comment-edit-${c.id}`}
                label="Modifier le commentaire"
                initial={sourceHtml ?? c.body_html ?? ""}
                upload={upload}
                invalid={empty || undefined}
                describedBy={error ? `comment-error-${c.id}` : undefined}
                onEscape={() => {
                  cancelEditing();
                  return true;
                }}
              />
            </div>
            <div className="flex flex-wrap gap-2">
              <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-70`}>
                {busy ? "Enregistrement…" : "Enregistrer"}
              </button>
              <button type="button" onClick={cancelEditing} className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}>
                Annuler
              </button>
            </div>
          </form>
        ) : (
          body
        )}
        {extra}

        <div
          id={panel}
          role="group"
          aria-label={`Actions sur le commentaire de ${author}`}
          hidden={!open || editing}
          onKeyDown={(e) => {
            if (e.key === "Escape" && !discard) {
              e.preventDefault();
              close();
            }
          }}
          className="mt-2 flex flex-col gap-1 rounded-xl border border-encre/10 bg-fond-vide p-2"
          data-testid="comment-menu-panel"
        >
          {open && !editing && (
            <>
              {canEdit && (
                <button
                  type="button"
                  onClick={() => {
                    setOpen(false);
                    setEditing(true);
                    setError(null);
                    window.setTimeout(() => editor.current?.focus(), 0);
                  }}
                  className={item}
                >
                  Modifier
                </button>
              )}
              {c.can_boost && (
                <button type="button" aria-disabled={busy || undefined} onClick={bookmark} className={item}>
                  {c.bookmarked ? "Retirer le signet" : "Signet"}
                </button>
              )}
              <button type="button" onClick={() => void copy()} className={item}>
                Copier le lien
              </button>
              <p className="m-0 border-t border-encre/10 px-3 py-2 text-sm text-texte-discret [overflow-wrap:anywhere]">
                {c.notified.length > 0 ? (
                  <>
                    Prévenus : <span className="text-encre">{c.notified.join(", ")}</span>
                  </>
                ) : (
                  "Personne n'a été prévenu"
                )}
              </p>
              {c.can_trash &&
                (discard ? (
                  <ConfirmationOnline
                    text="Envoyer à la corbeille ? Récupérable depuis la corbeille du projet."
                    label="Mettre à la corbeille"
                    danger
                    sending={busy}
                    namedByQuestion
                    onConfirm={() =>
                      perform({ path: `/recordings/${c.id}`, method: "DELETE" }, () => {
                        announce(`Le commentaire de ${author} est dans la corbeille du projet.`);
                        onTrashed();
                      })
                    }
                    onCancel={() => {
                      setDiscard(false);
                      window.setTimeout(() => trash.current?.focus(), 0);
                    }}
                  />
                ) : (
                  <button ref={trash} type="button" onClick={() => setDiscard(true)} className={item.replace("text-encre", "text-alerte")}>
                    Mettre à la corbeille
                  </button>
                ))}
            </>
          )}
        </div>

        {error && (
          <p
            ref={alert}
            id={`comment-error-${c.id}`}
            key={key}
            role="alert"
            tabIndex={-1}
            className="m-0 mt-2 text-sm font-bold text-alerte outline-none [overflow-wrap:anywhere]"
          >
            {error}
          </p>
        )}
      </div>
    </li>
  );
}
