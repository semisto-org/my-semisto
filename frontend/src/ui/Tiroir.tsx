import { useEffect, useLayoutEffect, useRef, type ReactNode } from "react";

// Le tiroir (DESIGN.md, « Tiroir ») : né dans l'Administratif (v1 `document_modal`, le panneau latéral d'une
// pièce), réemployé par Contacts et par le panneau d'un événement de l'Agenda (#381) : un `<dialog>` modal, qui garde le focus en lui, se ferme par Échap
// ou par « Fermer », et rend le focus à ce qui l'avait ouvert. Il glisse de
// la droite sur grand écran et prend toute la largeur sur téléphone.

export function Tiroir({
  titreId,
  onFermer,
  retour,
  children,
}: {
  titreId: string;
  onFermer: () => void;
  // Où rendre le focus quand l'ouvreur n'a plus lieu d'être (la pièce a été
  // supprimée) : lu à la fermeture ; null garde la règle par défaut.
  retour?: () => HTMLElement | null;
  children: ReactNode;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const cible = useRef(retour);
  cible.current = retour;
  const ouvreur = useRef<Element | null>(null);
  const fermer = useRef(onFermer);
  fermer.current = onFermer;

  useLayoutEffect(() => {
    // Ouvert depuis le tableau, le focus revient à ce qui l'a ouvert. Ouvert
    // d'ailleurs (un clic dans une cellule sans lien laisse le focus sur la
    // page ou sur le dernier élément touché), il revient au lien de la rangée
    // courante, s'il y en a une.
    const actif = document.activeElement;
    const rangee = document.querySelector('tr[aria-current="true"] [data-ouvre-tiroir]') ?? document.querySelector('tr[aria-current="true"] a');
    ouvreur.current = actif?.closest("table") ? actif : (rangee ?? (actif !== document.body ? actif : null));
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
      const avant = ouvreur.current;
      // Le focus revient à l'ouvreur s'il est encore là, sinon au titre de l'écran.
      const choisir = cible.current;
      requestAnimationFrame(() => {
        // Un tiroir rouvert entre-temps (la pièce s'est remontée, ou une autre
        // pièce s'est ouverte) a déjà posé le focus chez lui : cette frame en
        // retard ne le lui reprend pas.
        const actif = document.activeElement;
        if (actif instanceof HTMLElement && actif.isConnected && actif.closest("dialog[open]")) return;
        const ailleurs = choisir?.();
        if (ailleurs) ailleurs.focus();
        else if (avant instanceof HTMLElement && avant.isConnected && avant !== document.body) avant.focus();
        else document.querySelector<HTMLElement>("main h1")?.focus();
      });
    };
  }, []);

  useEffect(() => {
    const d = ref.current;
    if (!d) return;
    // Échap : le navigateur annule le dialogue ; on ferme par l'adresse.
    const annuler = (e: Event) => {
      e.preventDefault();
      fermer.current();
    };
    d.addEventListener("cancel", annuler);
    return () => d.removeEventListener("cancel", annuler);
  }, []);

  return (
    <dialog
      ref={ref}
      aria-labelledby={titreId}
      tabIndex={-1}
      onKeyDown={(e) => {
        // Sans `showModal` (environnements anciens), Échap ferme quand même.
        if (e.key === "Escape") {
          e.preventDefault();
          fermer.current();
        }
      }}
      onClick={(e) => {
        // Un clic sur le voile (hors du panneau) ferme.
        if (e.target === ref.current) fermer.current();
      }}
      className="m-0 ml-auto h-dvh max-h-none w-full max-w-tiroir overflow-y-auto bg-surface p-0 shadow-tiroir backdrop:bg-encre/30 focus:outline-none"
    >
      {children}
    </dialog>
  );
}
