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

export function ContextualHelp({ label = "Aide", children, className = "" }: Props) {
  const [open, setOpen] = useState(false);
  const id = useId();
  const root = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (!open) return;
    const onClick = (e: MouseEvent) => {
      if (root.current && !root.current.contains(e.target as Node)) setOpen(false);
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== "Escape") return;
      e.stopPropagation();
      setOpen(false);
      button.current?.focus();
    };
    document.addEventListener("mousedown", onClick);
    document.addEventListener("keydown", onKey);
    return () => {
      document.removeEventListener("mousedown", onClick);
      document.removeEventListener("keydown", onKey);
    };
  }, [open]);

  return (
    <div ref={root} className={`relative inline-flex shrink-0 ${className}`}>
      <button
        ref={button}
        type="button"
        aria-label={label}
        aria-expanded={open}
        aria-controls={id}
        onClick={() => setOpen((o) => !o)}
        className={`inline-flex h-[29px] w-[29px] items-center justify-center rounded-full border border-encre/20 bg-white text-sm font-bold text-prune transition-colors hover:bg-canevas hover:text-encre-douce ${FOCUS}`}
        data-testid="aide-contextuelle"
      >
        <span aria-hidden="true">?</span>
      </button>
      {open && (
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
