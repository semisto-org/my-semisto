import { useCallback, useEffect, useRef, useState, type KeyboardEvent, type MouseEvent } from "react";
import { Link, useLocation, useNavigate } from "react-router";
import { usePourToi } from "../api/myNotifications";
import { Icon } from "../ui/Icon";
import { compterPourToi, ContenuPourToi } from "./PourToi";

// « Pour toi » side panel, same shape as the Messagerie dock (`PanneauMessagerie`):
// opens from My Bar (desktop) or « Plus » / a deep link (mobile), without leaving
// the current page. On desktop it docks on the right; on a phone it is a full-
// screen dialog. Escape closes it and focus returns to the entry that opened it.
// There is no dedicated full page: `/notifications` redirects home and opens this.

export const ID_PANNEAU_POUR_TOI = "panneau-pour-toi";
const LARGE = "(min-width: 1024px)";

function correspond(q: string) {
  return typeof window.matchMedia === "function" && window.matchMedia(q).matches;
}

function useLarge() {
  const [large, setLarge] = useState(() => (typeof window.matchMedia === "function" ? correspond(LARGE) : true));
  useEffect(() => {
    if (typeof window.matchMedia !== "function") return;
    const mq = window.matchMedia(LARGE);
    const suivre = () => setLarge(mq.matches);
    suivre();
    mq.addEventListener?.("change", suivre);
    return () => mq.removeEventListener?.("change", suivre);
  }, []);
  return large;
}

export const etiquettePourToi = (n: number) => (n > 0 ? `Pour toi, ${n} notification${n > 1 ? "s" : ""}` : "Pour toi");

// `actif` false: a member session, which has no « Pour toi » (nothing is fetched).
export function useBarrePourToi(actif = true) {
  const pourToi = usePourToi(actif);
  const large = useLarge();
  const location = useLocation();
  const navigate = useNavigate();
  const [ouvert, setOuvert] = useState(false);
  const total = compterPourToi(pourToi.data);

  const rendreLeFocus = useCallback(() => {
    const entree = [...document.querySelectorAll<HTMLElement>("[data-entree-pour-toi]")].find((e) => e.offsetParent !== null || e.getClientRects().length > 0);
    (entree ?? document.querySelector<HTMLElement>("[data-entree-pour-toi]"))?.focus();
  }, []);

  const fermer = useCallback(
    (focus = true) => {
      setOuvert(false);
      if (focus) window.setTimeout(rendreLeFocus, 0);
    },
    [rendreLeFocus],
  );

  const ouvrir = useCallback(() => setOuvert(true), []);

  // Deep link `/notifications` → home + open the panel (no dedicated page).
  useEffect(() => {
    const etat = location.state as { ouvrirPourToi?: boolean } | null;
    if (!etat?.ouvrirPourToi) return;
    setOuvert(true);
    navigate({ pathname: location.pathname, search: location.search, hash: location.hash }, { replace: true, state: null });
  }, [location.state, location.pathname, location.search, location.hash, navigate]);

  // On a phone (full screen), a navigation elsewhere closes the panel; on
  // desktop it stays docked beside the page.
  const chemin = location.pathname;
  const precedent = useRef(chemin);
  useEffect(() => {
    if (precedent.current === chemin) return;
    precedent.current = chemin;
    if (!large) setOuvert(false);
  }, [chemin, large]);

  return { ouvert, ouvrir, fermer, total, large };
}

export type BarrePourToi = ReturnType<typeof useBarrePourToi>;

// My Bar / « Plus » entry: toggles the panel. Not a page link.
export function EntreePourToi({
  barre,
  className,
  actif = "",
  taille = 17,
  label,
  labelClass,
  onLight = false,
  dense = false,
}: {
  barre: BarrePourToi;
  className: string;
  actif?: string;
  taille?: number;
  label?: string;
  labelClass?: string;
  onLight?: boolean;
  dense?: boolean;
}) {
  const etiquette = etiquettePourToi(barre.total);
  const pinnedToEntry = dense && !onLight;
  const badgePlace = pinnedToEntry ? "right-px top-px" : dense ? "-right-2.5 -top-1" : "-right-2.5 -top-2";
  const surClic = (e: MouseEvent<HTMLButtonElement>) => {
    e.preventDefault();
    if (barre.ouvert) barre.fermer();
    else barre.ouvrir();
  };
  return (
    <button
      type="button"
      onClick={surClic}
      data-entree-pour-toi=""
      aria-label={etiquette}
      title={etiquette}
      aria-expanded={barre.ouvert}
      aria-controls={barre.ouvert ? ID_PANNEAU_POUR_TOI : undefined}
      className={`${className} ${barre.ouvert ? actif : ""}`}
    >
      <span className={`${pinnedToEntry ? "" : "relative "}inline-flex`}>
        <Icon name="cloche" size={taille} />
        {barre.total > 0 && (
          <span
            aria-hidden="true"
            data-testid="entree-pour-toi-non-lus"
            className={`absolute rounded-full bg-alerte text-center font-bold text-white ${badgePlace} ${dense ? "min-w-3.5 px-[3px] text-[9px] leading-3.5" : "min-w-[1.125rem] px-1 text-[11px] leading-[1.125rem]"} ring-2 ${onLight ? "ring-white" : "ring-encre"}`}
          >
            {barre.total > 99 ? "99+" : barre.total}
          </span>
        )}
      </span>
      {label && <span aria-hidden="true" className={labelClass}>{label}</span>}
    </button>
  );
}

const focus = "focus-visible:outline-2 focus-visible:outline-prune";

export function PanneauPourToi({ barre }: { barre: BarrePourToi }) {
  if (!barre.ouvert) return null;
  return <Panneau barre={barre} />;
}

function Panneau({ barre }: { barre: BarrePourToi }) {
  const boite = useRef<HTMLDivElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const modal = !barre.large;
  const { fermer } = barre;

  useEffect(() => {
    titre.current?.focus({ preventScroll: true });
  }, []);

  useEffect(() => {
    if (!modal) return;
    const autour = [...document.querySelectorAll<HTMLElement>("[data-shell-fond]")];
    for (const e of autour) e.toggleAttribute("inert", true);
    return () => {
      for (const e of autour) e.toggleAttribute("inert", false);
    };
  }, [modal]);

  const clavier = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.defaultPrevented || !boite.current?.contains(e.target as Node)) return;
    if (e.key === "Escape") {
      e.preventDefault();
      fermer();
    } else if (e.key === "Tab" && modal) {
      const pris = [...boite.current.querySelectorAll<HTMLElement>('a[href], button, input, select, textarea, [tabindex="0"], [contenteditable="true"]')].filter(
        (x) => !x.hasAttribute("disabled") && x.getClientRects().length > 0,
      );
      const premier = pris[0];
      const dernier = pris[pris.length - 1];
      const actif = document.activeElement;
      if (e.shiftKey && (actif === premier || actif === titre.current)) {
        e.preventDefault();
        dernier?.focus();
      } else if (!e.shiftKey && actif === dernier) {
        e.preventDefault();
        premier?.focus();
      }
    }
  };

  return (
    <div
      ref={boite}
      id={ID_PANNEAU_POUR_TOI}
      role="dialog"
      aria-modal={modal ? true : undefined}
      aria-labelledby="panneau-pour-toi-titre"
      onKeyDown={clavier}
      data-mode={modal ? "plein-ecran" : "cote"}
      className={
        modal
          ? "fixed inset-0 z-30 flex flex-col bg-fond-vide pb-[env(safe-area-inset-bottom)] print:hidden"
          : "fixed inset-y-4 right-4 z-30 flex w-[26rem] max-w-[calc(100vw-8rem)] flex-col overflow-hidden rounded-[28px] border border-encre/10 bg-fond-vide shadow-2xl print:hidden"
      }
    >
      <div className="flex flex-none items-center gap-1 border-b border-encre/10 py-1 pl-4 pr-1">
        <h2 id="panneau-pour-toi-titre" ref={titre} tabIndex={-1} className="m-0 min-w-0 flex-1 truncate text-lg font-black text-encre focus:outline-none">
          Pour toi
        </h2>
        <Link
          to="/notifications/historique"
          onClick={() => fermer(false)}
          className={`inline-flex min-h-11 flex-none items-center rounded-lg px-2 text-sm font-bold text-prune underline ${focus}`}
        >
          Tout l'historique
        </Link>
        <button
          type="button"
          onClick={() => fermer()}
          aria-label="Fermer Pour toi"
          title="Fermer Pour toi"
          className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste ${focus}`}
        >
          <span aria-hidden="true">✕</span>
        </button>
      </div>
      <div className="min-h-0 flex-1 overflow-y-auto px-3 pb-3 pt-2">
        <ContenuPourToi />
      </div>
    </div>
  );
}
