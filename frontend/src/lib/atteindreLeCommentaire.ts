import { useEffect, useRef } from "react";
import { useLocation } from "react-router";

// Un lien direct vers un commentaire : `#comment-<id>` (React, `LienV2`) ou
// `#comment_<id>` (liens de la v1, e-mails, notifications).
export const idDuCommentaireDuLien = (hash: string): number | null => {
  const m = /^#comment[-_](\d+)$/.exec(hash);
  return m ? Number(m[1]) : null;
};

// L'identifiant du `<li>` d'un commentaire : l'ancre que `LienV2` produit.
export const ancreDuCommentaire = (id: number) => `comment-${id}`;

// Le hash de l'adresse désigne-t-il un commentaire ? Sert à une page à onglets
// (la fiche d'un contact) pour ouvrir l'onglet qui les montre.
export const lienVersUnCommentaire = (hash: string) => idDuCommentaireDuLien(hash) !== null;

// Le lien direct : une fois la liste rendue, la page défile jusqu'au commentaire
// désigné et lui donne le focus, une seule fois par lien. `rendus` change avec
// la liste (le commentaire peut arriver avec la relecture de la page). Le
// commentaire doit porter `id="comment-<id>"` et `tabIndex={-1}`.
export function useAtteindreLeCommentaire(rendus: unknown) {
  const { hash, key } = useLocation();
  const dejaAtteint = useRef<string | null>(null);
  useEffect(() => {
    const id = idDuCommentaireDuLien(hash);
    const cle = `${key}${hash}`;
    if (id === null || dejaAtteint.current === cle) return;
    if (!document.getElementById(ancreDuCommentaire(id))) return;
    // Après la page : elle pose le focus sur son titre à l'arrivée, dans le
    // même rendu, et le lien direct doit avoir le dernier mot.
    const minuteur = window.setTimeout(() => {
      const carte = document.getElementById(ancreDuCommentaire(id));
      if (!carte) return;
      dejaAtteint.current = cle;
      carte.scrollIntoView?.({ block: "center" });
      carte.focus({ preventScroll: true });
    });
    return () => window.clearTimeout(minuteur);
  }, [hash, key, rendus]);
}
