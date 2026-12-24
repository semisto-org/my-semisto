import { useEffect, useId, useLayoutEffect, useRef, type ReactNode } from "react";
import { Button, classesBouton } from "./Button";

// La confirmation d'un geste qui ne se défait pas (DESIGN.md, « ModaleConfirmation ») : un `<dialog>` modal natif,
// la question pour titre, ce qu'il faut choisir avant de confirmer (la portée d'une suppression), puis « Annuler » et
// le geste. Le focus va à « Annuler » (le choix sûr). Échap ou « Annuler » ferment LA MODALE seulement, jamais le
// tiroir qui la porte : l'écran rend alors le focus au bouton d'origine (`onAnnuler`).

const CIBLE = "max-md:h-11";

export function ModaleConfirmation({
  titre,
  children,
  libelle,
  danger = false,
  primary = false,
  envoi = false,
  onConfirmer,
  onAnnuler,
  testId,
}: {
  titre: string;
  children?: ReactNode;
  libelle: string;
  danger?: boolean;
  /** A step forward rather than something to weigh. */
  primary?: boolean;
  envoi?: boolean;
  onConfirmer: () => void;
  onAnnuler: () => void;
  testId?: string;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const annuler = useRef<HTMLButtonElement>(null);
  const titreId = useId();
  const fermer = useRef(onAnnuler);
  fermer.current = onAnnuler;

  useLayoutEffect(() => {
    const d = ref.current;
    if (!d) return;
    if (typeof d.showModal === "function") {
      if (!d.open) d.showModal();
    } else {
      d.setAttribute("open", "");
    }
    annuler.current?.focus();
    return () => {
      if (d.open && typeof d.close === "function") d.close();
    };
  }, []);

  useEffect(() => {
    const d = ref.current;
    if (!d) return;
    // Échap : le navigateur annule le dialogue du dessus (celui-ci) ; on ferme par l'écran.
    const surAnnulation = (e: Event) => {
      e.preventDefault();
      fermer.current();
    };
    d.addEventListener("cancel", surAnnulation);
    return () => d.removeEventListener("cancel", surAnnulation);
  }, []);

  return (
    <dialog
      ref={ref}
      role="alertdialog"
      aria-modal="true"
      aria-labelledby={titreId}
      data-testid={testId}
      onKeyDown={(e) => {
        // Jamais jusqu'au tiroir qui porte la modale : Échap ferme celle-ci seulement.
        if (e.key === "Escape") {
          e.preventDefault();
          e.stopPropagation();
          fermer.current();
        }
      }}
      className="m-auto w-full max-w-md rounded-carte bg-surface p-6 text-encre shadow-tiroir backdrop:bg-encre/30"
    >
      <h2 id={titreId} className="m-0 text-h2 font-black">
        {titre}
      </h2>
      {children && <div className="mt-4">{children}</div>}
      <div className="mt-6 flex flex-wrap justify-end gap-2">
        <button ref={annuler} type="button" onClick={onAnnuler} className={`${classesBouton("secondary")} ${CIBLE}`}>
          Annuler
        </button>
        <Button variant={danger ? "danger" : primary ? "primary" : "secondary"} onClick={onConfirmer} disabled={envoi} aria-disabled={envoi || undefined} className={CIBLE}>
          {libelle}
        </Button>
      </div>
    </dialog>
  );
}
