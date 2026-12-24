import { useEffect, useId, useLayoutEffect, useRef, useState, type ReactNode, type RefObject } from "react";
import { useEcranLarge } from "../../lib/ecranLarge";
import { FOCUS } from "../../ui/Button";
import { useKeepInViewport } from "../../ui/useKeepInViewport";

// A button and the small panel it opens: Escape, a click elsewhere or
// a choice closes it, and the focus comes back to the button.
export function Popover({ label, trigger, className, align = "right", side = "bottom", width = "w-64", sheet, hint = label, opener, onLeave, children }: {
  /** Names the button when it only holds an icon, and the panel. */
  label: string;
  trigger: ReactNode;
  className: string;
  align?: "left" | "right";
  /** Above the button, for one that sits at the bottom of the screen. */
  side?: "top" | "bottom";
  width?: string;
  /** Comes up from the bottom of a phone; `always`: a dialog on a wide screen too. */
  sheet?: "phone" | "always";
  /** What the icon does, when it says more than the name. */
  hint?: string;
  /** Opens it from elsewhere. */
  opener?: RefObject<(() => void) | null>;
  /** Takes the focus once it closes, instead of the button. */
  onLeave?: () => void;
  children: (close: () => void) => ReactNode;
}) {
  const [open, setOpen] = useState(false);
  const root = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  const panel = useRef<HTMLDivElement>(null);
  const leaving = useRef(false);
  const id = useId();
  const wide = useEcranLarge();
  const low = sheet === "always" || (sheet === "phone" && !wide);
  useKeepInViewport(panel, open && !low);

  const close = () => {
    setOpen(false);
    leaving.current = true;
    if (!onLeave) button.current?.focus({ preventScroll: true });
  };
  // Once it is gone: under a dialog, nothing takes the focus.
  const leave = useRef(onLeave);
  leave.current = onLeave;
  useEffect(() => {
    if (!open && leaving.current) leave.current?.();
    leaving.current = false;
  }, [open]);
  useEffect(() => {
    if (!opener) return;
    opener.current = () => setOpen(true);
    return () => { opener.current = null; };
  }, [opener]);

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
      <button ref={button} type="button" aria-label={label} data-hint={hint} aria-haspopup="dialog" aria-expanded={open} aria-controls={open ? id : undefined} onClick={() => setOpen((o) => !o)} className={`${className} ${FOCUS}`}>
        {trigger}
      </button>
      {open && low && <Sheet label={label} id={id} panel={panel} onClose={close}>{children(close)}</Sheet>}
      {open && !low && (
        <div ref={panel} id={id} role="dialog" aria-label={label} className={`absolute z-30 max-w-[calc(100vw-1rem)] rounded-menu bg-white p-1.5 shadow-menu ${side === "top" ? "bottom-full mb-1.5" : "top-full mt-1.5"} ${width} ${align === "left" ? "left-0" : "right-0"}`}>
          {children(close)}
        </div>
      )}
    </div>
  );
}

/** In the browser's top layer: nothing on the page covers or clips it. */
export function Sheet({ label, id, panel, width = "md:w-[410px]", onClose, children }: { label: string; id?: string; panel?: RefObject<HTMLElement | null>; width?: string; onClose: () => void; children: ReactNode }) {
  const ref = useRef<HTMLDialogElement>(null);
  const closing = useRef(onClose);
  closing.current = onClose;
  useLayoutEffect(() => {
    const dialog = ref.current;
    if (!dialog) return;
    if (panel) panel.current = dialog;
    if (typeof dialog.showModal === "function") dialog.showModal();
    else dialog.setAttribute("open", "");
    const cancel = (e: Event) => {
      e.preventDefault();
      closing.current();
    };
    dialog.addEventListener("cancel", cancel);
    return () => {
      dialog.removeEventListener("cancel", cancel);
      // The focus returns to what had it.
      if (dialog.open && typeof dialog.close === "function") dialog.close();
    };
  }, [panel]);
  return (
    <dialog
      ref={ref}
      id={id}
      aria-label={label}
      onClick={(e) => e.target === ref.current && onClose()}
      className={`m-0 mt-auto max-h-none w-full max-w-none overflow-visible rounded-t-carte bg-white px-3 pb-[max(1rem,env(safe-area-inset-bottom))] pt-2.5 text-left text-encre shadow-modal backdrop:bg-encre/30 md:m-auto md:rounded-carte md:p-2 ${width}`}
    >
      <span aria-hidden="true" className="mx-auto mb-3 block h-1 w-10 rounded-full bg-encre/15 md:hidden" />
      {children}
    </dialog>
  );
}

export const popoverItem =
  "flex min-h-11 w-full items-center gap-2.5 rounded-[10px] px-2.5 text-left text-courant text-encre hover:bg-survol-liste focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune md:min-h-10";
