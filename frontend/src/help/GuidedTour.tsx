import { useEffect, useId, useLayoutEffect, useRef, useState, type KeyboardEvent } from "react";
import { createPortal } from "react-dom";
import type { TourStep } from "./articles";

// The guided tour (« Montre-moi ») : the page dims, one element at a time is lit
// up, and a card beside it says what it is for. « Suivant », « Précédent », the
// arrow keys and Escape drive it. The page itself is not clickable meanwhile: the
// tour shows, it does not act. On a phone the card sits at the bottom, under the
// thumb, and the lit element is scrolled to the top.

const SELECTORS = (target: string | string[]) => (Array.isArray(target) ? target : [target]);

// `laidOut` only: the element has a box, even if hidden for the moment (the
// Messagerie bubble hides while a side panel is open, and comes back with the tour).
function isVisible(el: Element, laidOut = false) {
  if (el.closest("[data-help-ignore]")) return false;
  const rects = el.getClientRects();
  if (rects.length === 0) return false;
  if (![...rects].some((r) => r.width > 0 || r.height > 0)) return false;
  return laidOut || typeof window.getComputedStyle !== "function" || window.getComputedStyle(el).visibility !== "hidden";
}

/** The first visible element a step points at, or null. */
export function visibleTarget(target: string | string[], laidOut = false): HTMLElement | null {
  for (const selector of SELECTORS(target)) {
    let found: NodeListOf<HTMLElement>;
    try {
      found = document.querySelectorAll<HTMLElement>(selector);
    } catch {
      continue;
    }
    for (const el of found) if (isVisible(el, laidOut)) return el;
  }
  return null;
}

type Box = { top: number; left: number; width: number; height: number };
const PAD = 6;

/** A target taller than the screen is lit only where it shows: never past the
 *  edges, nor behind My Bar (unless My Bar itself is the target). */
function clip(rect: DOMRect, target: Element): Box {
  const bar = document.querySelector('[data-testid="my-bar"]');
  const barBox = bar && !bar.contains(target) && !target.contains(bar) ? bar.getBoundingClientRect() : null;
  const covered = barBox && barBox.height > 0 && rect.bottom > barBox.top && rect.top < barBox.top && rect.left < barBox.right && rect.right > barBox.left;
  const floor = (covered ? barBox.top : window.innerHeight) - PAD * 2;
  const top = rect.height > window.innerHeight / 2 ? Math.max(rect.top, PAD * 2) : rect.top;
  const bottom = rect.height > window.innerHeight / 2 || covered ? Math.min(rect.bottom, floor) : rect.bottom;
  return bottom > top ? { top, left: rect.left, width: rect.width, height: bottom - top } : { top: rect.top, left: rect.left, width: rect.width, height: rect.height };
}
const GAP = 14;
const MARGIN = 16;
const PHONE = "(max-width: 639px)";

const reducedMotion = () => typeof window.matchMedia === "function" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
const isPhone = () => typeof window.matchMedia === "function" && window.matchMedia(PHONE).matches;

function sameBox(a: Box | null, b: Box | null) {
  return !!a && !!b && a.top === b.top && a.left === b.left && a.width === b.width && a.height === b.height;
}

export function GuidedTour({ steps: wanted, onClose }: { steps: TourStep[]; onClose: () => void }) {
  // The steps whose element is on screen now that the help panel is gone.
  const [steps] = useState(() => {
    const shown = wanted.filter((s) => visibleTarget(s.target));
    return shown.length > 0 ? shown : wanted;
  });
  const [index, setIndex] = useState(0);
  const [box, setBox] = useState<Box | null>(null);
  const [phone, setPhone] = useState(isPhone);
  const [cardSize, setCardSize] = useState({ width: 352, height: 220 });
  const card = useRef<HTMLDivElement>(null);
  const primary = useRef<HTMLButtonElement>(null);
  const target = useRef<HTMLElement | null>(null);
  const id = useId();
  const step = steps[index]!;
  const last = index === steps.length - 1;
  const close = useRef(onClose);
  close.current = onClose;

  // The page behind is inert while the tour runs (focus stays in the card).
  useEffect(() => {
    const around = [...document.querySelectorAll<HTMLElement>("[data-shell-background]")];
    for (const e of around) e.toggleAttribute("inert", true);
    return () => {
      for (const e of around) e.toggleAttribute("inert", false);
    };
  }, []);

  useEffect(() => {
    if (typeof window.matchMedia !== "function") return;
    const mq = window.matchMedia(PHONE);
    const follow = () => setPhone(mq.matches);
    mq.addEventListener?.("change", follow);
    return () => mq.removeEventListener?.("change", follow);
  }, []);

  // Each step: find its element, bring it into view, then follow it (smooth
  // scrolling, a panel that unfolds, a resized window) frame by frame.
  useLayoutEffect(() => {
    const el = visibleTarget(step.target);
    target.current = el;
    if (el) {
      if (phone) {
        el.scrollIntoView?.({ block: "start", inline: "nearest" });
        window.scrollBy?.(0, -72);
      } else {
        const tall = el.getBoundingClientRect().height > window.innerHeight * 0.7;
        el.scrollIntoView?.({ block: tall ? "start" : "center", inline: "nearest", behavior: reducedMotion() ? "auto" : "smooth" });
      }
    }
    let frame = 0;
    let previous: Box | null = null;
    const follow = () => {
      const now = target.current?.isConnected ? target.current.getBoundingClientRect() : null;
      const next = now && target.current ? clip(now, target.current) : null;
      if (!sameBox(previous, next)) {
        previous = next;
        setBox(next);
      }
      frame = window.requestAnimationFrame(follow);
    };
    follow();
    return () => window.cancelAnimationFrame(frame);
  }, [step, phone]);

  useLayoutEffect(() => {
    const c = card.current;
    if (!c) return;
    const r = c.getBoundingClientRect();
    if (r.width && r.height && (Math.abs(r.width - cardSize.width) > 1 || Math.abs(r.height - cardSize.height) > 1)) setCardSize({ width: r.width, height: r.height });
  });

  useEffect(() => {
    primary.current?.focus({ preventScroll: true });
  }, [index]);

  const next = () => (last ? close.current() : setIndex((i) => i + 1));
  const previous = () => setIndex((i) => Math.max(0, i - 1));

  const keys = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      close.current();
    } else if (e.key === "ArrowRight") {
      e.preventDefault();
      next();
    } else if (e.key === "ArrowLeft") {
      e.preventDefault();
      previous();
    } else if (e.key === "Tab") {
      const focusable = [...(card.current?.querySelectorAll<HTMLElement>("button") ?? [])];
      const first = focusable[0];
      const end = focusable[focusable.length - 1];
      if (e.shiftKey && document.activeElement === first) {
        e.preventDefault();
        end?.focus();
      } else if (!e.shiftKey && document.activeElement === end) {
        e.preventDefault();
        first?.focus();
      }
    }
  };

  const vw = typeof window !== "undefined" ? window.innerWidth : 1280;
  const vh = typeof window !== "undefined" ? window.innerHeight : 800;
  const placement = phone ? null : place(box, cardSize, vw, vh);

  const titleId = `${id}-titre`;
  const textId = `${id}-texte`;
  const button = "inline-flex min-h-11 items-center justify-center rounded-full px-5 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune md:min-h-10";

  return createPortal(
    <div data-testid="visite-guidee" data-help-ignore="" className="print:hidden">
      {/* Clicks on the dimmed page do nothing: the tour shows, it does not act. */}
      <div aria-hidden="true" className="fixed inset-0 z-[60]" onClick={(e) => e.preventDefault()} />
      {box ? (
        <div
          aria-hidden="true"
          data-testid="visite-projecteur"
          className="pointer-events-none fixed z-[61] rounded-2xl ring-2 ring-bourgeon motion-safe:transition-[top,left,width,height] motion-safe:duration-200"
          style={{
            top: box.top - PAD,
            left: box.left - PAD,
            width: box.width + PAD * 2,
            height: box.height + PAD * 2,
            boxShadow: "0 0 0 9999px rgb(43 40 64 / 0.55)",
          }}
        />
      ) : (
        <div aria-hidden="true" className="pointer-events-none fixed inset-0 z-[61] bg-encre/55" />
      )}
      <div
        ref={card}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        aria-describedby={textId}
        onKeyDown={keys}
        data-testid="visite-carte"
        data-placement={phone ? "bas" : placement?.side}
        className={`fixed z-[62] flex flex-col gap-3 rounded-[22px] bg-white p-5 text-encre shadow-2xl ${
          phone ? "inset-x-3 bottom-[calc(0.75rem+env(safe-area-inset-bottom))]" : "w-[22rem] max-w-[calc(100vw-2rem)]"
        }`}
        style={placement ? { top: placement.top, left: placement.left } : undefined}
      >
        <div className="flex items-center justify-between gap-3">
          <p className="m-0 text-xs font-bold uppercase tracking-[0.1em] text-texte-discret" data-testid="visite-etape">
            Étape {index + 1} sur {steps.length}
          </p>
          <button
            type="button"
            onClick={() => close.current()}
            aria-label="Quitter la visite"
            title="Quitter la visite"
            className="-mr-2 -mt-1 inline-flex h-10 w-10 items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune"
          >
            <span aria-hidden="true">✕</span>
          </button>
        </div>
        <h2 id={titleId} className="m-0 text-h2 font-black leading-tight">
          {step.title}
        </h2>
        <p id={textId} className="m-0 text-corps leading-relaxed text-encre-douce">
          {step.text}
        </p>
        <div className="mt-1 flex items-center justify-between gap-3">
          <span aria-hidden="true" className="flex flex-wrap gap-1.5">
            {steps.map((s, i) => (
              <span key={`${s.title}-${i}`} className={`h-1.5 rounded-full transition-[width] ${i === index ? "w-4 bg-prune" : "w-1.5 bg-encre/15"}`} />
            ))}
          </span>
          <span className="flex gap-2">
            {index > 0 && (
              <button type="button" onClick={previous} className={`${button} bg-white text-encre ring-1 ring-inset ring-encre/15 hover:bg-fond-vide`}>
                Précédent
              </button>
            )}
            <button ref={primary} type="button" onClick={next} className={`${button} bg-encre text-white hover:bg-encre-douce`} data-testid="visite-suivant">
              {last ? "Terminer" : "Suivant"}
            </button>
          </span>
        </div>
        <p role="status" className="sr-only">
          {`Étape ${index + 1} sur ${steps.length}. ${step.title}. ${step.text}`}
        </p>
      </div>
    </div>,
    document.body,
  );
}

// Below the element if there is room, else above, else beside it; a very tall
// element gets the card inside the screen, at the bottom. Always kept on screen.
export function place(box: Box | null, card: { width: number; height: number }, vw: number, vh: number) {
  const clampX = (x: number) => Math.min(Math.max(x, MARGIN), Math.max(MARGIN, vw - card.width - MARGIN));
  const clampY = (y: number) => Math.min(Math.max(y, MARGIN), Math.max(MARGIN, vh - card.height - MARGIN));
  if (!box) return { side: "centre", top: clampY((vh - card.height) / 2), left: clampX((vw - card.width) / 2) };
  const below = box.top + box.height + PAD + GAP;
  const above = box.top - PAD - GAP - card.height;
  if (below + card.height <= vh - MARGIN) return { side: "dessous", top: below, left: clampX(box.left) };
  if (above >= MARGIN) return { side: "dessus", top: above, left: clampX(box.left) };
  const right = box.left + box.width + PAD + GAP;
  if (right + card.width <= vw - MARGIN) return { side: "droite", top: clampY(box.top), left: right };
  const left = box.left - PAD - GAP - card.width;
  if (left >= MARGIN) return { side: "gauche", top: clampY(box.top), left };
  return { side: "dedans", top: clampY(vh - card.height - MARGIN * 2), left: clampX(box.left + MARGIN) };
}
