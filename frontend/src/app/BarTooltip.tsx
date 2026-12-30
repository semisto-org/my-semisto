import { useEffect, useState, type RefObject } from "react";

// L'infobulle de la barre latérale (maquettes v2) : le nom de l'entrée, dans une
// pastille sombre à droite de l'icône, dès le survol et au focus clavier, sans le
// délai du `title` natif. La barre défile quand elle est plus haute que l'écran :
// un pseudo-élément y serait coupé, d'où une seule pastille en position fixe,
// placée d'après l'entrée survolée (`data-tip`). Décorative : le nom accessible
// reste l'aria-label de chaque entrée.
type Bubble = { texte: string; x: number; y: number };

// `cote` : à droite de l'entrée (la barre latérale) ou à gauche (le bouton rond
// de la Messagerie, collé au bord droit de l'écran).
export function BarTooltip({ barre: bar, cote: side = "droite" }: { barre: RefObject<HTMLElement | null>; cote?: "droite" | "gauche" }) {
  const [bubble, setBubble] = useState<Bubble | null>(null);

  useEffect(() => {
    const nav = bar.current;
    if (!nav) return;
    const show = (target: EventTarget | null) => {
      const el = target instanceof Element ? target.closest<HTMLElement>("[data-tip]") : null;
      if (!el || !nav.contains(el)) return setBubble(null);
      const r = el.getBoundingClientRect();
      setBubble({ texte: el.dataset.tip ?? "", x: side === "droite" ? r.right + 12 : r.left - 12, y: r.top + r.height / 2 });
    };
    const onHover = (e: MouseEvent) => show(e.target);
    const onFocus = (e: FocusEvent) => {
      if (e.target instanceof HTMLElement && e.target.matches(":focus-visible")) show(e.target);
    };
    const hide = () => setBubble(null);
    // Tab vers une entrée hors de vue fait défiler la barre : la bulle suit
    // l'entrée focalisée au clavier au lieu de disparaître.
    const onScroll = () => {
      const a = document.activeElement;
      if (a instanceof HTMLElement && nav.contains(a) && a.matches(":focus-visible")) show(a);
      else hide();
    };
    // WCAG 1.4.13 : Échap la fait disparaître sans bouger ni souris ni focus.
    const escape = (e: KeyboardEvent) => {
      if (e.key === "Escape") hide();
    };
    nav.addEventListener("mouseover", onHover);
    nav.addEventListener("mouseleave", hide);
    nav.addEventListener("focusin", onFocus);
    nav.addEventListener("focusout", hide);
    nav.addEventListener("scroll", onScroll);
    document.addEventListener("keydown", escape);
    window.addEventListener("resize", hide);
    nav.addEventListener("click", hide);
    return () => {
      nav.removeEventListener("mouseover", onHover);
      nav.removeEventListener("mouseleave", hide);
      nav.removeEventListener("focusin", onFocus);
      nav.removeEventListener("focusout", hide);
      nav.removeEventListener("scroll", onScroll);
      document.removeEventListener("keydown", escape);
      window.removeEventListener("resize", hide);
      nav.removeEventListener("click", hide);
    };
  }, [bar, side]);

  if (!bubble?.texte) return null;
  return (
    <span
      aria-hidden="true"
      data-testid="infobulle-barre"
      className={`pointer-events-none fixed z-40 -translate-y-1/2 ${side === "gauche" ? "-translate-x-full" : ""} whitespace-nowrap rounded-md bg-[#1a1a1a] px-2.5 py-1.5 text-[13px] leading-tight font-bold text-white shadow-[0_4px_12px_rgb(0_0_0/0.25)] print:hidden`}
      style={{ left: bubble.x, top: bubble.y }}
    >
      {bubble.texte}
    </span>
  );
}
