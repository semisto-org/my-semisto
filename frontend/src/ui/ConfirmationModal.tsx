import { useEffect, useId, useLayoutEffect, useRef, type ReactNode } from "react";
import { Button, classesButton } from "./Button";

// La confirmation d'un geste qui ne se défait pas (DESIGN.md, « ModaleConfirmation ») : un `<dialog>` modal natif,
// la question pour titre, ce qu'il faut choisir avant de confirmer (la portée d'une suppression), puis « Annuler » et
// le geste. Le focus va à « Annuler » (le choix sûr). Échap ou « Annuler » ferment LA MODALE seulement, jamais le
// tiroir qui la porte : l'écran rend alors le focus au bouton d'origine (`onCancel`).

const TARGET = "max-md:h-11";

export function ConfirmationModal({
  titre: title,
  children,
  libelle: label,
  danger = false,
  primary = false,
  envoi: sending = false,
  onConfirm,
  onCancel,
  testId,
}: {
  titre: string;
  children?: ReactNode;
  libelle: string;
  danger?: boolean;
  /** A step forward rather than something to weigh. */
  primary?: boolean;
  envoi?: boolean;
  onConfirm: () => void;
  onCancel: () => void;
  testId?: string;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const cancel = useRef<HTMLButtonElement>(null);
  const titleId = useId();
  const close = useRef(onCancel);
  close.current = onCancel;

  useLayoutEffect(() => {
    const d = ref.current;
    if (!d) return;
    if (typeof d.showModal === "function") {
      if (!d.open) d.showModal();
    } else {
      d.setAttribute("open", "");
    }
    cancel.current?.focus();
    return () => {
      if (d.open && typeof d.close === "function") d.close();
    };
  }, []);

  useEffect(() => {
    const d = ref.current;
    if (!d) return;
    // Échap : le navigateur annule le dialogue du dessus (celui-ci) ; on ferme par l'écran.
    const onCancellation = (e: Event) => {
      e.preventDefault();
      close.current();
    };
    d.addEventListener("cancel", onCancellation);
    return () => d.removeEventListener("cancel", onCancellation);
  }, []);

  return (
    <dialog
      ref={ref}
      role="alertdialog"
      aria-modal="true"
      aria-labelledby={titleId}
      data-testid={testId}
      onKeyDown={(e) => {
        // Jamais jusqu'au tiroir qui porte la modale : Échap ferme celle-ci seulement.
        if (e.key === "Escape") {
          e.preventDefault();
          e.stopPropagation();
          close.current();
        }
      }}
      className="m-auto w-full max-w-md rounded-carte bg-surface p-6 text-encre shadow-tiroir backdrop:bg-encre/30"
    >
      <h2 id={titleId} className="m-0 text-h2 font-black">
        {title}
      </h2>
      {children && <div className="mt-4">{children}</div>}
      <div className="mt-6 flex flex-wrap justify-end gap-2">
        <button ref={cancel} type="button" onClick={onCancel} className={`${classesButton("secondary")} ${TARGET}`}>
          Annuler
        </button>
        <Button variant={danger ? "danger" : primary ? "primary" : "secondary"} onClick={onConfirm} disabled={sending} aria-disabled={sending || undefined} className={TARGET}>
          {label}
        </Button>
      </div>
    </dialog>
  );
}
