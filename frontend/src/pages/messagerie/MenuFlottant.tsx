import { useEffect, useLayoutEffect, useRef, useState, type CSSProperties, type KeyboardEvent, type ReactNode, type RefObject } from "react";
import { createPortal } from "react-dom";

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const itemDeMenu = `flex min-h-11 w-full items-center px-4 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`;

// Le menu ··· : un bouton de 44 px, un menu au clavier (flèches, Début, Fin),
// Échap ou Tab le ferme et rend le focus au bouton. Le menu sort de la zone qui
// défile (portail, position fixe calée sur le bouton, ouvert vers le haut quand
// la place manque dessous) : sinon il y serait rogné, au dernier message surtout.
// Sur un petit écran, c'est une feuille posée en bas de l'écran.
const PETIT_ECRAN = "(max-width: 639px)";
const petitEcran = () => typeof window.matchMedia === "function" && window.matchMedia(PETIT_ECRAN).matches;

type Props = {
  messageId?: number;
  label: string;
  bouton: RefObject<HTMLButtonElement | null>;
  // Another button than « ··· »: what it shows, and its look.
  declencheur?: { contenu: ReactNode; className: string; title?: string };
  // `choisir(action)`: closes the menu, then acts; `rendre` false leaves the focus to the action.
  children: (choisir: (action: () => void, rendre?: boolean) => () => void, fermer: () => void) => ReactNode;
};

export function MenuFlottant({ messageId, label, bouton, declencheur, children }: Props) {
  const [ouvert, setOuvert] = useState(false);
  const [feuille, setFeuille] = useState(false);
  const [place, setPlace] = useState<CSSProperties>({ visibility: "hidden" });
  const liste = useRef<HTMLDivElement>(null);
  const items = () => [...(liste.current?.querySelectorAll<HTMLElement>('[role^="menuitem"]') ?? [])];

  // La position se calcule avant que le menu ne se peigne : sous le bouton, ou
  // au-dessus si la place manque, jamais hors de l'écran.
  useLayoutEffect(() => {
    if (!ouvert || feuille) return;
    const caler = () => {
      const b = bouton.current?.getBoundingClientRect();
      const h = liste.current?.offsetHeight ?? 0;
      if (!b) return;
      const marge = 8;
      const dessous = window.innerHeight - b.bottom - marge;
      const top = dessous >= h + 4 || b.top < h + marge ? Math.min(b.bottom + 4, Math.max(marge, window.innerHeight - h - marge)) : b.top - h - 4;
      setPlace({ position: "fixed", top, right: Math.max(marge, window.innerWidth - b.right) });
    };
    caler();
    window.addEventListener("resize", caler);
    return () => window.removeEventListener("resize", caler);
  }, [ouvert, feuille]); // eslint-disable-line react-hooks/exhaustive-deps

  // Le focus va au premier item une fois le menu VISIBLE : un élément en
  // `visibility: hidden` ne prend pas le focus, qui resterait sur le bouton.
  const focusPose = useRef(false);
  useLayoutEffect(() => {
    if (!ouvert) {
      focusPose.current = false;
      return;
    }
    if (focusPose.current || (!feuille && place.visibility === "hidden")) return;
    focusPose.current = true;
    items()[0]?.focus({ preventScroll: true });
  }, [ouvert, feuille, place]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (!ouvert) return;
    // La feuille se ferme par son fond (ci-dessous) : fermer au toucher du
    // document démonterait le fond avant le clic, qui tomberait sur la page.
    const dehors = (e: MouseEvent) => {
      if (feuille) return;
      const cible = e.target as Node;
      if (!liste.current?.contains(cible) && !bouton.current?.contains(cible)) setOuvert(false);
    };
    // Le fil qui défile sous un menu calé sur le bouton le décrocherait : on le ferme.
    const defile = (e: Event) => {
      if (!feuille && !liste.current?.contains(e.target as Node)) setOuvert(false);
    };
    document.addEventListener("mousedown", dehors);
    document.addEventListener("scroll", defile, true);
    return () => {
      document.removeEventListener("mousedown", dehors);
      document.removeEventListener("scroll", defile, true);
    };
  }, [ouvert, feuille]); // eslint-disable-line react-hooks/exhaustive-deps

  const basculer = () => {
    if (!ouvert) {
      setFeuille(petitEcran());
      setPlace({ visibility: "hidden" });
    }
    setOuvert((o) => !o);
  };
  const fermer = () => {
    setOuvert(false);
    bouton.current?.focus();
  };
  const choisir = (action: () => void, rendre = true) => () => {
    setOuvert(false);
    if (rendre) bouton.current?.focus();
    action();
  };
  const surTouche = (e: KeyboardEvent<HTMLDivElement>) => {
    const l = items();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const aller = (j: number) => {
      e.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (e.key === "ArrowDown" || e.key === "ArrowRight") aller(i + 1);
    else if (e.key === "ArrowUp" || e.key === "ArrowLeft") aller(i - 1);
    else if (e.key === "Home") aller(0);
    else if (e.key === "End") aller(l.length - 1);
    else if (e.key === "Escape" || e.key === "Tab") {
      // Le menu vit en fin de page (portail) : Tab y perdrait le focus.
      e.preventDefault();
      fermer();
    }
  };

  return (
    <div className="flex">
      <button
        ref={bouton}
        type="button"
        data-menu-message={messageId}
        aria-haspopup="menu"
        aria-expanded={ouvert}
        aria-label={label}
        onClick={basculer}
        title={declencheur?.title}
        className={declencheur?.className ?? `inline-flex h-11 w-11 items-center justify-center rounded-lg text-xl leading-none text-texte-discret hover:bg-survol-liste md:h-7 md:w-7 md:rounded-md md:text-base ${focus}`}
      >
        {declencheur?.contenu ?? <span aria-hidden="true">···</span>}
      </button>
      {ouvert &&
        createPortal(
          <>
            {feuille && (
              <div
                aria-hidden="true"
                data-fond-menu
                // Le toucher est retenu ; le fond se ferme au clic, et le clic
                // ne retombe sur rien dessous.
                onPointerDown={(e) => e.preventDefault()}
                onMouseDown={(e) => e.preventDefault()}
                onClick={(e) => {
                  e.preventDefault();
                  e.stopPropagation();
                  fermer();
                }}
                className="fixed inset-0 z-40 bg-encre/30"
              />
            )}
            <div
              ref={liste}
              role="menu"
              aria-label={label}
              onKeyDown={surTouche}
              data-feuille={feuille || undefined}
              style={feuille ? undefined : place}
              className={
                feuille
                  ? "fixed inset-x-0 bottom-0 z-50 rounded-t-2xl border-t border-encre/10 bg-white pb-[max(0.5rem,env(safe-area-inset-bottom))] pt-2 shadow-lg"
                  : "z-50 w-64 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white py-1 shadow-lg"
              }
            >
              {children(choisir, () => setOuvert(false))}
            </div>
          </>,
          document.body,
        )}
    </div>
  );
}
