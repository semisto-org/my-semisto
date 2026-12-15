import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { FOCUS } from "./Button";

// Contextual help: a compact « ? » control that opens a short explanation.
// Click to toggle, Escape closes and returns focus to the button, click outside
// dismisses. Reusable wherever a section needs a one-line tip without cluttering
// the status line.

type Props = {
  /** Accessible name of the control (French). */
  label?: string;
  children: ReactNode;
  className?: string;
};

export function AideContextuelle({ label = "Aide", children, className = "" }: Props) {
  const [ouverte, setOuverte] = useState(false);
  const id = useId();
  const racine = useRef<HTMLDivElement>(null);
  const bouton = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (!ouverte) return;
    const surClic = (e: MouseEvent) => {
      if (racine.current && !racine.current.contains(e.target as Node)) setOuverte(false);
    };
    const surTouche = (e: KeyboardEvent) => {
      if (e.key !== "Escape") return;
      e.stopPropagation();
      setOuverte(false);
      bouton.current?.focus();
    };
    document.addEventListener("mousedown", surClic);
    document.addEventListener("keydown", surTouche);
    return () => {
      document.removeEventListener("mousedown", surClic);
      document.removeEventListener("keydown", surTouche);
    };
  }, [ouverte]);

  return (
    <div ref={racine} className={`relative inline-flex shrink-0 ${className}`}>
      <button
        ref={bouton}
        type="button"
        aria-label={label}
        aria-expanded={ouverte}
        aria-controls={id}
        onClick={() => setOuverte((o) => !o)}
        className={`inline-flex h-[29px] w-[29px] items-center justify-center rounded-full border border-encre/20 bg-white text-sm font-bold text-prune transition-colors hover:bg-canevas hover:text-encre-douce ${FOCUS}`}
        data-testid="aide-contextuelle"
      >
        <span aria-hidden="true">?</span>
      </button>
      {ouverte && (
        <div
          id={id}
          role="region"
          aria-label={label}
          className="absolute right-0 top-full z-50 mt-2 w-max max-w-64 rounded-md bg-encre px-3 py-2 text-sm leading-snug font-normal text-white shadow-infobulle"
          data-testid="aide-contextuelle-contenu"
        >
          {children}
        </div>
      )}
    </div>
  );
}
