import { useEffect, useId, useRef, type KeyboardEvent, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { focus } from "../AcademyLayout";

// Une modale (v1 : `tn-modal`) : titre, contenu, Échap et un clic à côté la
// ferment, le focus y reste enfermé et part sur le premier champ (sinon le
// titre). À la fermeture, l'appelant rend le focus à ce qui l'a ouverte.
export function Dialog({ titre: title, onClose, children }: { titre: string; onClose: () => void; children: ReactNode }) {
  const titleId = useId();
  const box = useRef<HTMLDivElement>(null);
  const header = useRef<HTMLHeadingElement>(null);

  useEffect(() => {
    const field = box.current?.querySelector<HTMLElement>("input, textarea");
    (field ?? header.current)?.focus();
  }, []);

  const keyboard = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.key === "Escape") {
      e.preventDefault();
      onClose();
    } else if (e.key === "Tab" && box.current) {
      const taken = [...box.current.querySelectorAll<HTMLElement>('button, input, textarea, select, a[href], [tabindex]:not([tabindex="-1"])')];
      const first = taken[0];
      const last = taken[taken.length - 1];
      const active = document.activeElement as HTMLElement | null;
      // Le focus peut être hors de la liste (le titre, focusable par script
      // seulement) : Maj+Tab irait alors hors de la modale.
      const outside = !active || !taken.includes(active);
      if (e.shiftKey && (outside || active === first)) {
        e.preventDefault();
        last?.focus();
      } else if (!e.shiftKey && (outside || active === last)) {
        e.preventDefault();
        first?.focus();
      }
    }
  };

  return createPortal(
    <div
      className="fixed inset-0 z-[60] flex items-center justify-center bg-encre/40 p-4"
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div
        ref={box}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        onKeyDown={keyboard}
        className="flex max-h-[90dvh] w-full max-w-md flex-col gap-3 overflow-y-auto rounded-2xl bg-white p-5 shadow-2xl"
      >
        <h2 id={titleId} ref={header} tabIndex={-1} className={`m-0 text-xl font-black text-encre [overflow-wrap:anywhere] focus:outline-none ${focus}`}>
          {title}
        </h2>
        {children}
      </div>
    </div>,
    document.body,
  );
}
