import { useEffect, useRef } from "react";
import { useLocation } from "react-router";

// Un lien direct vers un commentaire : `#comment-<id>` (React, `LinkV2`) ou
// `#comment_<id>` (liens de la v1, e-mails, notifications).
export const linkCommentId = (hash: string): number | null => {
  const m = /^#comment[-_](\d+)$/.exec(hash);
  return m ? Number(m[1]) : null;
};

// L'identifiant du `<li>` d'un commentaire : l'ancre que `LinkV2` produit.
export const commentAnchor = (id: number) => `comment-${id}`;

// Le hash de l'adresse désigne-t-il un commentaire ? Sert à une page à onglets
// (la fiche d'un contact) pour ouvrir l'onglet qui les montre.
export const linkToAComment = (hash: string) => linkCommentId(hash) !== null;

// Le lien direct : une fois la liste rendue, la page défile jusqu'au commentaire
// désigné et lui donne le focus, une seule fois par lien. `rendus` change avec
// la liste (le commentaire peut arriver avec la relecture de la page). Le
// commentaire doit porter `id="comment-<id>"` et `tabIndex={-1}`.
export function useReachComment(rendered: unknown) {
  const { hash, key } = useLocation();
  const alreadyReached = useRef<string | null>(null);
  useEffect(() => {
    const id = linkCommentId(hash);
    const itemKey = `${key}${hash}`;
    if (id === null || alreadyReached.current === itemKey) return;
    if (!document.getElementById(commentAnchor(id))) return;
    // Après la page : elle pose le focus sur son titre à l'arrivée, dans le
    // même rendu, et le lien direct doit avoir le dernier mot.
    const timer = window.setTimeout(() => {
      const card = document.getElementById(commentAnchor(id));
      if (!card) return;
      alreadyReached.current = itemKey;
      card.scrollIntoView?.({ block: "center" });
      card.focus({ preventScroll: true });
    });
    return () => window.clearTimeout(timer);
  }, [hash, key, rendered]);
}
