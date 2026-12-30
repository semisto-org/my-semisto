import { useEffect, useLayoutEffect, useRef, useState, type CSSProperties, type KeyboardEvent, type ReactNode, type RefObject } from "react";
import { createPortal } from "react-dom";

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const menuItem = `flex min-h-11 w-full items-center px-4 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`;

// Le menu ··· : un bouton de 44 px, un menu au clavier (flèches, Début, Fin),
// Échap ou Tab le ferme et rend le focus au bouton. Le menu sort de la zone qui
// défile (portail, position fixe calée sur le bouton, ouvert vers le haut quand
// la place manque dessous) : sinon il y serait rogné, au dernier message surtout.
// Sur un petit écran, c'est une feuille posée en bas de l'écran.
const SMALL_SCREEN = "(max-width: 639px)";
const smallScreen = () => typeof window.matchMedia === "function" && window.matchMedia(SMALL_SCREEN).matches;

type Props = {
  messageId?: number;
  label: string;
  bouton: RefObject<HTMLButtonElement | null>;
  // Another button than « ··· »: what it shows, and its look.
  trigger?: { contenu: ReactNode; className: string; title?: string };
  // `choisir(action)`: closes the menu, then acts; `rendre` false leaves the focus to the action.
  children: (choose: (action: () => void, render?: boolean) => () => void, close: () => void) => ReactNode;
};

export function FloatingMenu({ messageId, label, bouton: button, trigger, children }: Props) {
  const [open, setOpen] = useState(false);
  const [sheet, setSheet] = useState(false);
  const [place, setPlace] = useState<CSSProperties>({ visibility: "hidden" });
  const list = useRef<HTMLDivElement>(null);
  const items = () => [...(list.current?.querySelectorAll<HTMLElement>('[role^="menuitem"]') ?? [])];

  // La position se calcule avant que le menu ne se peigne : sous le bouton, ou
  // au-dessus si la place manque, jamais hors de l'écran.
  useLayoutEffect(() => {
    if (!open || sheet) return;
    const align = () => {
      const b = button.current?.getBoundingClientRect();
      const h = list.current?.offsetHeight ?? 0;
      if (!b) return;
      const margin = 8;
      const below = window.innerHeight - b.bottom - margin;
      const top = below >= h + 4 || b.top < h + margin ? Math.min(b.bottom + 4, Math.max(margin, window.innerHeight - h - margin)) : b.top - h - 4;
      setPlace({ position: "fixed", top, right: Math.max(margin, window.innerWidth - b.right) });
    };
    align();
    window.addEventListener("resize", align);
    return () => window.removeEventListener("resize", align);
  }, [open, sheet]); // eslint-disable-line react-hooks/exhaustive-deps

  // Le focus va au premier item une fois le menu VISIBLE : un élément en
  // `visibility: hidden` ne prend pas le focus, qui resterait sur le bouton.
  const focusSet = useRef(false);
  useLayoutEffect(() => {
    if (!open) {
      focusSet.current = false;
      return;
    }
    if (focusSet.current || (!sheet && place.visibility === "hidden")) return;
    focusSet.current = true;
    items()[0]?.focus({ preventScroll: true });
  }, [open, sheet, place]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (!open) return;
    // La feuille se ferme par son fond (ci-dessous) : fermer au toucher du
    // document démonterait le fond avant le clic, qui tomberait sur la page.
    const outside = (e: MouseEvent) => {
      if (sheet) return;
      const target = e.target as Node;
      if (!list.current?.contains(target) && !button.current?.contains(target)) setOpen(false);
    };
    // Le fil qui défile sous un menu calé sur le bouton le décrocherait : on le ferme.
    const scrolled = (e: Event) => {
      if (!sheet && !list.current?.contains(e.target as Node)) setOpen(false);
    };
    document.addEventListener("mousedown", outside);
    document.addEventListener("scroll", scrolled, true);
    return () => {
      document.removeEventListener("mousedown", outside);
      document.removeEventListener("scroll", scrolled, true);
    };
  }, [open, sheet]); // eslint-disable-line react-hooks/exhaustive-deps

  const toggle = () => {
    if (!open) {
      setSheet(smallScreen());
      setPlace({ visibility: "hidden" });
    }
    setOpen((o) => !o);
  };
  const close = () => {
    setOpen(false);
    button.current?.focus();
  };
  const choose = (action: () => void, render = true) => () => {
    setOpen(false);
    if (render) button.current?.focus();
    action();
  };
  const onKey = (e: KeyboardEvent<HTMLDivElement>) => {
    const l = items();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const go = (j: number) => {
      e.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (e.key === "ArrowDown" || e.key === "ArrowRight") go(i + 1);
    else if (e.key === "ArrowUp" || e.key === "ArrowLeft") go(i - 1);
    else if (e.key === "Home") go(0);
    else if (e.key === "End") go(l.length - 1);
    else if (e.key === "Escape" || e.key === "Tab") {
      // Le menu vit en fin de page (portail) : Tab y perdrait le focus.
      e.preventDefault();
      close();
    }
  };

  return (
    <div className="flex">
      <button
        ref={button}
        type="button"
        data-message-menu={messageId}
        aria-haspopup="menu"
        aria-expanded={open}
        aria-label={label}
        onClick={toggle}
        title={trigger?.title}
        className={trigger?.className ?? `inline-flex h-11 w-11 items-center justify-center rounded-lg text-xl leading-none text-texte-discret hover:bg-survol-liste md:h-7 md:w-7 md:rounded-md md:text-base ${focus}`}
      >
        {trigger?.contenu ?? <span aria-hidden="true">···</span>}
      </button>
      {open &&
        createPortal(
          <>
            {sheet && (
              <div
                aria-hidden="true"
                data-menu-background
                // Le toucher est retenu ; le fond se ferme au clic, et le clic
                // ne retombe sur rien dessous.
                onPointerDown={(e) => e.preventDefault()}
                onMouseDown={(e) => e.preventDefault()}
                onClick={(e) => {
                  e.preventDefault();
                  e.stopPropagation();
                  close();
                }}
                className="fixed inset-0 z-40 bg-encre/30"
              />
            )}
            <div
              ref={list}
              role="menu"
              aria-label={label}
              onKeyDown={onKey}
              data-sheet={sheet || undefined}
              style={sheet ? undefined : place}
              className={
                sheet
                  ? "fixed inset-x-0 bottom-0 z-50 rounded-t-2xl border-t border-encre/10 bg-white pb-[max(0.5rem,env(safe-area-inset-bottom))] pt-2 shadow-lg"
                  : "z-50 w-64 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white py-1 shadow-lg"
              }
            >
              {children(choose, () => setOpen(false))}
            </div>
          </>,
          document.body,
        )}
    </div>
  );
}
