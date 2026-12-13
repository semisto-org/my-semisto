import { useEffect, useState, type RefObject } from "react";

// L'infobulle de la barre latérale (maquettes v2) : le nom de l'entrée, dans une
// pastille sombre à droite de l'icône, dès le survol et au focus clavier, sans le
// délai du `title` natif. La barre défile quand elle est plus haute que l'écran :
// un pseudo-élément y serait coupé, d'où une seule pastille en position fixe,
// placée d'après l'entrée survolée (`data-tip`). Décorative : le nom accessible
// reste l'aria-label de chaque entrée.
type Bulle = { texte: string; x: number; y: number };

export function InfobulleDeBarre({ barre }: { barre: RefObject<HTMLElement | null> }) {
  const [bulle, setBulle] = useState<Bulle | null>(null);

  useEffect(() => {
    const nav = barre.current;
    if (!nav) return;
    const montrer = (cible: EventTarget | null) => {
      const el = cible instanceof Element ? cible.closest<HTMLElement>("[data-tip]") : null;
      if (!el || !nav.contains(el)) return setBulle(null);
      const r = el.getBoundingClientRect();
      setBulle({ texte: el.dataset.tip ?? "", x: r.right + 12, y: r.top + r.height / 2 });
    };
    const surSurvol = (e: MouseEvent) => montrer(e.target);
    const surFocus = (e: FocusEvent) => {
      if (e.target instanceof HTMLElement && e.target.matches(":focus-visible")) montrer(e.target);
    };
    const cacher = () => setBulle(null);
    nav.addEventListener("mouseover", surSurvol);
    nav.addEventListener("mouseleave", cacher);
    nav.addEventListener("focusin", surFocus);
    nav.addEventListener("focusout", cacher);
    nav.addEventListener("scroll", cacher);
    nav.addEventListener("click", cacher);
    return () => {
      nav.removeEventListener("mouseover", surSurvol);
      nav.removeEventListener("mouseleave", cacher);
      nav.removeEventListener("focusin", surFocus);
      nav.removeEventListener("focusout", cacher);
      nav.removeEventListener("scroll", cacher);
      nav.removeEventListener("click", cacher);
    };
  }, [barre]);

  if (!bulle?.texte) return null;
  return (
    <span
      aria-hidden="true"
      data-testid="infobulle-barre"
      className="pointer-events-none fixed z-40 -translate-y-1/2 whitespace-nowrap rounded-md bg-[#1a1a1a] px-2.5 py-1.5 text-[13px] leading-tight font-bold text-white shadow-[0_4px_12px_rgb(0_0_0/0.25)] print:hidden"
      style={{ left: bulle.x, top: bulle.y }}
    >
      {bulle.texte}
    </span>
  );
}
