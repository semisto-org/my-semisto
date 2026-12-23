import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { FOCUS } from "../../ui/Button";
import { useKeepInViewport } from "../../ui/useKeepInViewport";

// A button and the small panel it opens: Escape, a click elsewhere or
// a choice closes it, and the focus comes back to the button.
export function Popover({ label, trigger, className, align = "right", side = "bottom", width = "w-64", children }: {
  /** Names the button when it only holds an icon, and the panel. */
  label: string;
  trigger: ReactNode;
  className: string;
  align?: "left" | "right";
  /** Above the button, for one that sits at the bottom of the screen. */
  side?: "top" | "bottom";
  width?: string;
  children: (close: () => void) => ReactNode;
}) {
  const [open, setOpen] = useState(false);
  const root = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  const panel = useRef<HTMLDivElement>(null);
  const id = useId();
  useKeepInViewport(panel, open);

  const close = () => {
    setOpen(false);
    button.current?.focus({ preventScroll: true });
  };

  useEffect(() => {
    if (!open) return;
    panel.current?.querySelector<HTMLElement>("input, button")?.focus({ preventScroll: true });
    // Opened low in something that scrolls, it comes into view.
    panel.current?.scrollIntoView({ block: "nearest" });
    const outside = (e: PointerEvent) => {
      if (!root.current?.contains(e.target as Node)) setOpen(false);
    };
    // A click inside an email happens in its own frame: the window only loses the focus.
    const elsewhere = () => window.setTimeout(() => document.activeElement?.tagName === "IFRAME" && setOpen(false), 0);
    document.addEventListener("pointerdown", outside);
    window.addEventListener("blur", elsewhere);
    return () => {
      document.removeEventListener("pointerdown", outside);
      window.removeEventListener("blur", elsewhere);
    };
  }, [open]);

  return (
    <div
      ref={root}
      className="relative flex-none"
      onKeyDown={(e) => {
        if (e.key !== "Escape" || !open) return;
        e.preventDefault();
        e.stopPropagation();
        close();
      }}
    >
      <button ref={button} type="button" aria-label={label} title={label} aria-haspopup="dialog" aria-expanded={open} aria-controls={open ? id : undefined} onClick={() => setOpen((o) => !o)} className={`${className} ${FOCUS}`}>
        {trigger}
      </button>
      {open && (
        <div ref={panel} id={id} role="dialog" aria-label={label} className={`absolute z-30 max-w-[calc(100vw-1rem)] rounded-menu bg-white p-1.5 shadow-menu ${side === "top" ? "bottom-full mb-1.5" : "top-full mt-1.5"} ${width} ${align === "left" ? "left-0" : "right-0"}`}>
          {children(close)}
        </div>
      )}
    </div>
  );
}

export const popoverItem =
  "flex min-h-11 w-full items-center gap-2.5 rounded-[10px] px-2.5 text-left text-courant text-encre hover:bg-survol-liste focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune md:min-h-10";
