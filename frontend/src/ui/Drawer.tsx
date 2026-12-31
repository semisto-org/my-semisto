import { useEffect, useLayoutEffect, useRef, type ReactNode } from "react";

// Le tiroir (DESIGN.md, « Tiroir ») : né dans l'Administratif (v1 `document_modal`, le panneau latéral d'une
// pièce), réemployé par Contacts et par le panneau d'un événement de l'Agenda (#381) : un `<dialog>` modal, qui garde le focus en lui, se ferme par Échap
// ou par « Fermer », et rend le focus à ce qui l'avait ouvert. Il glisse de
// la droite sur grand écran et prend toute la largeur sur téléphone.

export function SideDrawer({
  titleId,
  onClose,
  return_to: back,
  children,
}: {
  titleId: string;
  onClose: () => void;
  // Où rendre le focus quand l'ouvreur n'a plus lieu d'être (la pièce a été
  // supprimée) : lu à la fermeture ; null garde la règle par défaut.
  return_to?: () => HTMLElement | null;
  children: ReactNode;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const target = useRef(back);
  target.current = back;
  const opener = useRef<Element | null>(null);
  const close = useRef(onClose);
  close.current = onClose;

  useLayoutEffect(() => {
    // Ouvert depuis le tableau, le focus revient à ce qui l'a ouvert. Ouvert
    // d'ailleurs (un clic dans une cellule sans lien laisse le focus sur la
    // page ou sur le dernier élément touché), il revient au lien de la rangée
    // courante, s'il y en a une.
    const active = document.activeElement;
    const row = document.querySelector('tr[aria-current="true"] [data-opens-drawer]') ?? document.querySelector('tr[aria-current="true"] a');
    opener.current = active?.closest("table") ? active : (row ?? (active !== document.body ? active : null));
    const d = ref.current;
    if (!d) return;
    if (typeof d.showModal === "function") {
      if (!d.open) d.showModal();
    } else {
      d.setAttribute("open", "");
    }
    d.focus();
    return () => {
      if (d.open && typeof d.close === "function") d.close();
      const before = opener.current;
      // Le focus revient à l'ouvreur s'il est encore là, sinon au titre de l'écran.
      const choose = target.current;
      requestAnimationFrame(() => {
        // Un tiroir rouvert entre-temps (la pièce s'est remontée, ou une autre
        // pièce s'est ouverte) a déjà posé le focus chez lui : cette frame en
        // retard ne le lui reprend pas.
        const active = document.activeElement;
        if (active instanceof HTMLElement && active.isConnected && active.closest("dialog[open]")) return;
        const elsewhere = choose?.();
        if (elsewhere) elsewhere.focus();
        else if (before instanceof HTMLElement && before.isConnected && before !== document.body) before.focus();
        else document.querySelector<HTMLElement>("main h1")?.focus();
      });
    };
  }, []);

  useEffect(() => {
    const d = ref.current;
    if (!d) return;
    // Échap : le navigateur annule le dialogue ; on ferme par l'adresse.
    const cancel = (e: Event) => {
      e.preventDefault();
      close.current();
    };
    d.addEventListener("cancel", cancel);
    return () => d.removeEventListener("cancel", cancel);
  }, []);

  return (
    <dialog
      ref={ref}
      aria-labelledby={titleId}
      tabIndex={-1}
      onKeyDown={(e) => {
        // Sans `showModal` (environnements anciens), Échap ferme quand même.
        if (e.key === "Escape") {
          e.preventDefault();
          close.current();
        }
      }}
      onClick={(e) => {
        // Un clic sur le voile (hors du panneau) ferme.
        if (e.target === ref.current) close.current();
      }}
      className="m-0 ml-auto h-dvh max-h-none w-full max-w-tiroir overflow-y-auto bg-surface p-0 shadow-tiroir backdrop:bg-encre/30 focus:outline-none"
    >
      {children}
    </dialog>
  );
}
