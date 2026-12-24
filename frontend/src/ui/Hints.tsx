import { useEffect, useLayoutEffect, useRef, useState } from "react";

// The names of the icons: anything under it with a `data-hint` shows it as soon as
// the pointer stays on it, the keyboard reaches it, or a finger rests on it (which
// then does not press it). Placed once per page. The accessible name stays the
// `aria-label` of each button: this is only for the eyes.

const REST = 150;
const HOLD = 450;
const GAP = 7;
const MARGIN = 8;

type Hint = { on: HTMLElement; text: string };

/** What it says, unless one already reads it on the button, or it has opened. */
function hintOf(target: EventTarget | null): Hint | null {
  const on = target instanceof Element ? target.closest<HTMLElement>("[data-hint]") : null;
  const text = on?.dataset.hint;
  return on && text && on.getAttribute("aria-expanded") !== "true" && !on.textContent?.includes(text) ? { on, text } : null;
}

export function Hints() {
  const [hint, setHint] = useState<Hint | null>(null);
  const bubble = useRef<HTMLSpanElement>(null);
  const shown = useRef(false);
  shown.current = hint !== null;

  useEffect(() => {
    let timer = 0;
    let held = false;
    const hide = () => {
      window.clearTimeout(timer);
      setHint(null);
    };
    const show = (next: Hint | null, after: number) => {
      window.clearTimeout(timer);
      if (!next) return setHint(null);
      timer = window.setTimeout(() => setHint(next.on.isConnected ? next : null), after);
    };
    const over = (e: PointerEvent) => {
      // From one icon to the next, without waiting again.
      if (e.pointerType !== "touch") show(hintOf(e.target), shown.current ? 0 : REST);
    };
    const down = (e: PointerEvent) => {
      held = false;
      hide();
      const next = e.pointerType === "touch" ? hintOf(e.target) : null;
      if (next) timer = window.setTimeout(() => { held = true; setHint(next); }, HOLD);
    };
    const up = (e: PointerEvent) => {
      if (e.pointerType !== "touch") return;
      window.clearTimeout(timer);
      // Long enough to be read once the finger is off it.
      if (held) timer = window.setTimeout(() => setHint(null), 1500);
    };
    // The finger was asking, not pressing.
    const click = (e: MouseEvent) => {
      if (!held) return hide();
      held = false;
      e.preventDefault();
      e.stopPropagation();
    };
    const menu = (e: Event) => { if (held) e.preventDefault(); };
    const focus = (e: FocusEvent) => { if (e.target instanceof Element && e.target.matches(":focus-visible")) show(hintOf(e.target), 0); };
    const key = (e: KeyboardEvent) => { if (e.key !== "Tab" && e.key !== "Shift") hide(); };
    const events: [string, (e: never) => void][] = [
      ["pointerover", over], ["pointerdown", down], ["pointerup", up], ["pointercancel", hide], ["click", click], ["contextmenu", menu], ["focusin", focus], ["focusout", hide], ["keydown", key], ["scroll", hide],
    ];
    for (const [name, on] of events) document.addEventListener(name, on as EventListener, true);
    return () => {
      window.clearTimeout(timer);
      for (const [name, on] of events) document.removeEventListener(name, on as EventListener, true);
    };
  }, []);

  // Above the button, or under it near the top of the screen; over the dialogs too.
  useLayoutEffect(() => {
    const el = bubble.current;
    if (!hint || !el) return;
    if (typeof el.showPopover === "function") el.showPopover();
    const at = hint.on.getBoundingClientRect();
    const { width, height } = el.getBoundingClientRect();
    const left = Math.min(Math.max(at.left + at.width / 2 - width / 2, MARGIN), document.documentElement.clientWidth - width - MARGIN);
    el.style.left = `${Math.round(left)}px`;
    el.style.top = `${Math.round(at.top - height - GAP < MARGIN ? at.bottom + GAP : at.top - height - GAP)}px`;
  }, [hint]);

  if (!hint) return null;
  return (
    <span
      // A new one each time: the browser puts the last one opened on top.
      key={hint.text}
      ref={bubble}
      popover="manual"
      aria-hidden="true"
      data-testid="hint"
      className="pointer-events-none fixed inset-auto m-0 w-max max-w-64 overflow-visible [overflow-wrap:anywhere] rounded-md border-0 bg-encre px-[9px] py-1.5 text-pastille font-bold leading-tight text-white shadow-infobulle print:hidden"
    >
      {hint.text}
    </span>
  );
}
