import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { api, ApiError } from "../api/client";
import { useAlertText } from "../lib/announce";
import { EditeurRiche, type EditeurHandle } from "../pages/messagerie/EditeurRiche";
import { texteDe } from "../pages/messagerie/riche";
import { Avatar } from "../ui/Avatar";
import { ConfirmationEnLigne } from "../ui/ConfirmationEnLigne";

// One comment of a thread and its ••• menu, after the v1 `shared/_comment_menu`
// (#739), shared by every v2 screen that shows a thread (a meeting, a to-do).
// In the v1 order: the reaction grid (`Boost::QUICK_MENU`), « Modifier »,
// the bookmark, « Copier le lien », who was notified, and the trash, confirmed
// with its destination. Every gesture goes through the doors every recording
// has (`/recordings/:id`, `/boost`, `/bookmark`), so the API applies the same
// predicates as the screen; the fields come from `CommentMenuFields`.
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

// The v1 quick reactions (`Boost::QUICK_MENU`), the same as the boost bar's.
type Geste = { path: string; method: "POST" | "PATCH" | "DELETE"; body?: unknown };

export const REACTIONS = ["🙌", "👍", "👏", "👋", "❤️", "😂", "😊", "🎉"];

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-sm font-bold ${focus}`;
const item = `flex min-h-11 w-full items-center gap-2 rounded-lg px-3 text-left text-sm text-encre hover:bg-survol-liste ${focus}`;

function refus(e: unknown, g: Geste): string {
  const code = e instanceof ApiError ? e.code : null;
  if (code === "not_editable") return "Seul son auteur corrige ce commentaire.";
  if (code === "not_trashable") return "Seul son auteur met ce commentaire à la corbeille.";
  if (code === "invalid_signed_id" || code === "upload_incomplete") return "Un fichier joint n'est pas arrivé en entier. Retire-le puis joins-le de nouveau.";
  if (code === "body_required") return "Un commentaire ne peut pas être vide.";
  if (code === "impersonation_refused") return "Ce geste se fait en son nom propre, pas pendant une prise d'identité.";
  if (code === "read_only_project") return "Tu ne fais que lire ce projet : le commentaire ne se change pas d'ici.";
  if (code === "boost_not_found") return "Cette réaction n'est plus là : la page vient d'être relue.";
  // A rewrite refused as invalid is the comment itself; otherwise a reaction.
  if (code === "invalid") return g.method === "PATCH" ? "Ce commentaire n'a pas pu être enregistré." : "Cette réaction n'a pas pu être posée.";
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
  relire,
  authorLink,
  announce,
  onTrashed,
  sourceHtml,
  televerser,
  permalien,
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
  relire?: () => unknown;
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
  televerser?: (fichier: File) => Promise<string>;
  // L'adresse à copier pour « Copier le lien », quand la page courante n'est pas
  // celle du fil (« Tout » : le fil est ailleurs). Absente : la page courante.
  permalien?: string;
}) {
  const client = useQueryClient();
  const panneau = useId();
  const [ouvert, setOuvert] = useState(false);
  const [edition, setEdition] = useState(false);
  const [jeter, setJeter] = useState(false);
  const [vide, setVide] = useState(false);
  const [erreur, setErreur, cle] = useAlertText();
  const declencheur = useRef<HTMLButtonElement>(null);
  const carte = useRef<HTMLLIElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const editeur = useRef<EditeurHandle>(null);
  const corbeille = useRef<HTMLButtonElement>(null);
  const [focusAlerte, setFocusAlerte] = useState(0);

  const geste = useMutation({
    mutationFn: (g: Geste) => api(g.path, { method: g.method, body: g.body, hubId }),
    onSettled: () => (relire ? relire() : client.invalidateQueries({ queryKey })),
  });
  const occupe = geste.isPending;
  const peutModifier = c.can_edit && sourceHtml !== null;

  // A refusal takes the focus, once its text is on screen.
  useEffect(() => {
    if (focusAlerte) alerte.current?.focus();
  }, [focusAlerte]);

  const refuser = (e: unknown, g: Geste) => {
    setErreur(refus(e, g));
    setFocusAlerte((n) => n + 1);
  };

  const fermer = () => {
    setOuvert(false);
    setJeter(false);
    declencheur.current?.focus();
  };

  const faire = (g: Geste, ok: () => void) => {
    if (occupe) return;
    setErreur(null);
    geste.mutate(g, { onSuccess: ok, onError: (e) => refuser(e, g) });
  };

  const reagir = (emoji: string) =>
    faire({ path: `/recordings/${c.id}/boost`, method: "POST", body: { content: emoji } }, () => {
      announce(`Ta réaction ${emoji} est posée sur le commentaire de ${author}.`);
      fermer();
    });

  const retirerReaction = (id: number, contenu: string) =>
    faire({ path: `/recordings/${c.id}/boost`, method: "DELETE", body: { boost_id: id } }, () => {
      announce(`Ta réaction ${contenu} est retirée.`);
      declencheur.current?.focus();
    });

  const signet = () =>
    faire({ path: `/recordings/${c.id}/bookmark`, method: c.bookmarked ? "DELETE" : "POST" }, () =>
      announce(c.bookmarked ? "Le commentaire est retiré de tes signets." : "Le commentaire est dans tes signets."),
    );

  const copier = async () => {
    const lien = permalien ?? `${window.location.origin}${window.location.pathname}#comment-${c.id}`;
    try {
      await navigator.clipboard.writeText(lien);
      announce("Lien du commentaire copié.");
      fermer();
    } catch {
      setErreur(`Le lien n'a pas pu être copié. Le voici : ${lien}`);
      setFocusAlerte((n) => n + 1);
    }
  };

  const enregistrer = () => {
    if (occupe) return;
    if (editeur.current?.enCours()) {
      setErreur("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
      setFocusAlerte((n) => n + 1);
      return;
    }
    const html = editeur.current?.html() ?? "";
    if (!texteDe(html) && !html.includes("action-text-attachment")) {
      setErreur("Un commentaire ne peut pas être vide.");
      setVide(true);
      editeur.current?.focus();
      return;
    }
    setVide(false);
    faire({ path: `/recordings/${c.id}`, method: "PATCH", body: { body: html } }, () => {
      announce("Commentaire corrigé.");
      setEdition(false);
      carte.current?.focus();
    });
  };

  const annulerEdition = () => {
    setEdition(false);
    setErreur(null);
    setVide(false);
    // The trigger comes back with the comment, on the next render.
    window.setTimeout(() => declencheur.current?.focus(), 0);
  };

  return (
    <li ref={carte} id={`comment-${c.id}`} data-comment tabIndex={-1} className={`flex gap-3 rounded-xl border border-encre/10 bg-white p-4 ${focus}`}>
      <span aria-hidden="true" className="flex-none">
        <Avatar name={author} size={32} />
      </span>
      <div className="min-w-0 flex-1">
        <div className="flex items-start justify-between gap-2">
          <p className="m-0 min-w-0 pt-3 text-xs text-texte-discret [overflow-wrap:anywhere]">
            {authorLink ?? <span className="font-bold text-encre">{author}</span>} · {meta}
          </p>
          {!edition && (
            <button
              ref={declencheur}
              type="button"
              aria-expanded={ouvert}
              aria-controls={panneau}
              onClick={() => {
                setOuvert((o) => !o);
                setJeter(false);
              }}
              className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-full text-texte-discret hover:bg-survol-liste hover:text-encre ${focus}`}
            >
              <span aria-hidden="true">•••</span>
              <span className="sr-only">Actions sur le commentaire de {author}</span>
            </button>
          )}
        </div>

        {edition ? (
          <form
            className="mt-2 flex flex-col gap-2"
            noValidate
            onSubmit={(e) => {
              e.preventDefault();
              enregistrer();
            }}
          >
            <div className="min-w-0 rounded-lg border border-filet-champ bg-white">
              <EditeurRiche
                ref={editeur}
                id={`comment-edit-${c.id}`}
                label="Modifier le commentaire"
                initial={sourceHtml ?? c.body_html ?? ""}
                sansBarre={!televerser}
                televerser={televerser}
                invalid={vide || undefined}
                describedBy={erreur ? `comment-error-${c.id}` : undefined}
                onEchap={() => {
                  annulerEdition();
                  return true;
                }}
              />
            </div>
            <div className="flex flex-wrap gap-2">
              <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-70`}>
                {occupe ? "Enregistrement…" : "Enregistrer"}
              </button>
              <button type="button" onClick={annulerEdition} className={`${bouton} border border-encre/14 bg-white text-encre-douce`}>
                Annuler
              </button>
            </div>
          </form>
        ) : (
          body
        )}
        {extra}

        {c.boosts.length > 0 && (
          <ul aria-label={`Réactions au commentaire de ${author}`} className="m-0 mt-2 flex list-none flex-wrap gap-1.5 p-0">
            {c.boosts.map((b) => (
              <li key={b.id} className="inline-flex min-h-11 items-center gap-1 rounded-full bg-tuile-ble pl-3 text-sm ring-1 ring-inset ring-ton-attention/20">
                <span>{b.content}</span>
                <span className="text-xs text-encre-douce [overflow-wrap:anywhere]">
                  <span className="sr-only">de</span> {b.author ?? "Quelqu'un"}
                </span>
                {b.mine && c.can_boost ? (
                  <button
                    type="button"
                    aria-disabled={occupe || undefined}
                    onClick={() => retirerReaction(b.id, b.content)}
                    className={`inline-flex h-11 w-11 items-center justify-center rounded-full text-texte-discret hover:text-alerte ${focus}`}
                  >
                    <span aria-hidden="true">✕</span>
                    <span className="sr-only">Retirer ta réaction {b.content}</span>
                  </button>
                ) : (
                  <span className="w-3" />
                )}
              </li>
            ))}
          </ul>
        )}

        <div
          id={panneau}
          role="group"
          aria-label={`Actions sur le commentaire de ${author}`}
          hidden={!ouvert || edition}
          onKeyDown={(e) => {
            if (e.key === "Escape" && !jeter) {
              e.preventDefault();
              fermer();
            }
          }}
          className="mt-2 flex flex-col gap-1 rounded-xl border border-encre/10 bg-fond-vide p-2"
          data-testid="comment-menu-panel"
        >
          {ouvert && !edition && (
            <>
              {c.can_boost && (
                <div role="group" aria-label="Réagir" className="flex flex-wrap gap-1 pb-1">
                  {REACTIONS.map((emoji) => (
                    <button
                      key={emoji}
                      type="button"
                      aria-disabled={occupe || undefined}
                      onClick={() => reagir(emoji)}
                      className={`inline-flex h-11 w-11 items-center justify-center rounded-full bg-white text-lg ring-1 ring-inset ring-encre/10 hover:bg-tuile-ble ${focus}`}
                    >
                      <span aria-hidden="true">{emoji}</span>
                      <span className="sr-only">Réagir avec {emoji}</span>
                    </button>
                  ))}
                </div>
              )}
              {peutModifier && (
                <button
                  type="button"
                  onClick={() => {
                    setOuvert(false);
                    setEdition(true);
                    setErreur(null);
                    window.setTimeout(() => editeur.current?.focus(), 0);
                  }}
                  className={item}
                >
                  Modifier
                </button>
              )}
              {c.can_boost && (
                <button type="button" aria-disabled={occupe || undefined} onClick={signet} className={item}>
                  {c.bookmarked ? "Retirer le signet" : "Signet"}
                </button>
              )}
              <button type="button" onClick={() => void copier()} className={item}>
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
                (jeter ? (
                  <ConfirmationEnLigne
                    texte="Envoyer à la corbeille ? Récupérable depuis la corbeille du projet."
                    libelle="Mettre à la corbeille"
                    danger
                    envoi={occupe}
                    nommeeParLaQuestion
                    onConfirmer={() =>
                      faire({ path: `/recordings/${c.id}`, method: "DELETE" }, () => {
                        announce(`Le commentaire de ${author} est dans la corbeille du projet.`);
                        onTrashed();
                      })
                    }
                    onAnnuler={() => {
                      setJeter(false);
                      window.setTimeout(() => corbeille.current?.focus(), 0);
                    }}
                  />
                ) : (
                  <button ref={corbeille} type="button" onClick={() => setJeter(true)} className={item.replace("text-encre", "text-alerte")}>
                    Mettre à la corbeille
                  </button>
                ))}
            </>
          )}
        </div>

        {erreur && (
          <p
            ref={alerte}
            id={`comment-error-${c.id}`}
            key={cle}
            role="alert"
            tabIndex={-1}
            className="m-0 mt-2 text-sm font-bold text-alerte outline-none [overflow-wrap:anywhere]"
          >
            {erreur}
          </p>
        )}
      </div>
    </li>
  );
}
