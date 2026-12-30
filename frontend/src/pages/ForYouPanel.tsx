import { useCallback, useEffect, useRef, useState, type KeyboardEvent, type MouseEvent } from "react";
import { Link, useLocation, useNavigate } from "react-router";
import { useForYou } from "../api/myNotifications";
import { Icon } from "../ui/Icon";
import { countForYou, ForYouContent } from "./ForYou";

// « Pour toi » side panel, same shape as the Messagerie dock (`MessagingPanel`):
// opens from My Bar (desktop) or « Plus » / a deep link (mobile), without leaving
// the current page. On desktop it docks on the right; on a phone it is a full-
// screen dialog. Escape closes it and focus returns to the entry that opened it.
// There is no dedicated full page: `/notifications` redirects home and opens this.

export const FOR_YOU_PANEL_ID = "panneau-pour-toi";
const WIDE = "(min-width: 1024px)";

function correspond(q: string) {
  return typeof window.matchMedia === "function" && window.matchMedia(q).matches;
}

function useWide() {
  const [wide, setWide] = useState(() => (typeof window.matchMedia === "function" ? correspond(WIDE) : true));
  useEffect(() => {
    if (typeof window.matchMedia !== "function") return;
    const mq = window.matchMedia(WIDE);
    const follow = () => setWide(mq.matches);
    follow();
    mq.addEventListener?.("change", follow);
    return () => mq.removeEventListener?.("change", follow);
  }, []);
  return wide;
}

export const forYouLabel = (n: number) => (n > 0 ? `Pour toi, ${n} notification${n > 1 ? "s" : ""}` : "Pour toi");

// `actif` false: a member session, which has no « Pour toi » (nothing is fetched).
export function useForYouBar(active = true) {
  const forYou = useForYou(active);
  const wide = useWide();
  const location = useLocation();
  const navigate = useNavigate();
  const [isOpen, setOpen] = useState(false);
  const total = countForYou(forYou.data);

  const renderFocus = useCallback(() => {
    const entry = [...document.querySelectorAll<HTMLElement>("[data-for-you-entry]")].find((e) => e.offsetParent !== null || e.getClientRects().length > 0);
    (entry ?? document.querySelector<HTMLElement>("[data-for-you-entry]"))?.focus();
  }, []);

  const close = useCallback(
    (focus = true) => {
      setOpen(false);
      if (focus) window.setTimeout(renderFocus, 0);
    },
    [renderFocus],
  );

  const open = useCallback(() => setOpen(true), []);

  // Deep link `/notifications` → home + open the panel (no dedicated page).
  useEffect(() => {
    const state = location.state as { ouvrirPourToi?: boolean } | null;
    if (!state?.ouvrirPourToi) return;
    setOpen(true);
    navigate({ pathname: location.pathname, search: location.search, hash: location.hash }, { replace: true, state: null });
  }, [location.state, location.pathname, location.search, location.hash, navigate]);

  // On a phone (full screen), a navigation elsewhere closes the panel; on
  // desktop it stays docked beside the page.
  const path = location.pathname;
  const previous = useRef(path);
  useEffect(() => {
    if (previous.current === path) return;
    previous.current = path;
    if (!wide) setOpen(false);
  }, [path, wide]);

  return { ouvert: isOpen, ouvrir: open, fermer: close, total, wide };
}

export type ForYouBar = ReturnType<typeof useForYouBar>;

// My Bar / « Plus » entry: toggles the panel. Not a page link.
export function ForYouEntry({
  barre: bar,
  className,
  actif: active = "",
  taille: size = 17,
  label,
  labelClass,
  onLight = false,
  dense = false,
}: {
  barre: ForYouBar;
  className: string;
  actif?: string;
  taille?: number;
  label?: string;
  labelClass?: string;
  onLight?: boolean;
  dense?: boolean;
}) {
  const caption = forYouLabel(bar.total);
  const pinnedToEntry = dense && !onLight;
  const badgePlace = pinnedToEntry ? "right-px top-px" : dense ? "-right-2.5 -top-1" : "-right-2.5 -top-2";
  const onClick = (e: MouseEvent<HTMLButtonElement>) => {
    e.preventDefault();
    if (bar.ouvert) bar.fermer();
    else bar.ouvrir();
  };
  return (
    <button
      type="button"
      onClick={onClick}
      data-for-you-entry=""
      aria-label={caption}
      title={caption}
      aria-expanded={bar.ouvert}
      aria-controls={bar.ouvert ? FOR_YOU_PANEL_ID : undefined}
      className={`${className} ${bar.ouvert ? active : ""}`}
    >
      <span className={`${pinnedToEntry ? "" : "relative "}inline-flex`}>
        <Icon name="bell" size={size} />
        {bar.total > 0 && (
          <span
            aria-hidden="true"
            data-testid="entree-pour-toi-non-lus"
            className={`absolute rounded-full bg-alerte text-center font-bold text-white ${badgePlace} ${dense ? "min-w-3.5 px-[3px] text-[9px] leading-3.5" : "min-w-[1.125rem] px-1 text-[11px] leading-[1.125rem]"} ring-2 ${onLight ? "ring-white" : "ring-encre"}`}
          >
            {bar.total > 99 ? "99+" : bar.total}
          </span>
        )}
      </span>
      {label && <span aria-hidden="true" className={labelClass}>{label}</span>}
    </button>
  );
}

const focus = "focus-visible:outline-2 focus-visible:outline-prune";

export function ForYouPanel({ barre: bar }: { barre: ForYouBar }) {
  if (!bar.ouvert) return null;
  return <Panel barre={bar} />;
}

function Panel({ barre: bar }: { barre: ForYouBar }) {
  const box = useRef<HTMLDivElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const modal = !bar.wide;
  const { fermer: close } = bar;

  useEffect(() => {
    title.current?.focus({ preventScroll: true });
  }, []);

  useEffect(() => {
    if (!modal) return;
    const around = [...document.querySelectorAll<HTMLElement>("[data-shell-background]")];
    for (const e of around) e.toggleAttribute("inert", true);
    return () => {
      for (const e of around) e.toggleAttribute("inert", false);
    };
  }, [modal]);

  const keyboard = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.defaultPrevented || !box.current?.contains(e.target as Node)) return;
    if (e.key === "Escape") {
      e.preventDefault();
      close();
    } else if (e.key === "Tab" && modal) {
      const taken = [...box.current.querySelectorAll<HTMLElement>('a[href], button, input, select, textarea, [tabindex="0"], [contenteditable="true"]')].filter(
        (x) => !x.hasAttribute("disabled") && x.getClientRects().length > 0,
      );
      const first = taken[0];
      const last = taken[taken.length - 1];
      const active = document.activeElement;
      if (e.shiftKey && (active === first || active === title.current)) {
        e.preventDefault();
        last?.focus();
      } else if (!e.shiftKey && active === last) {
        e.preventDefault();
        first?.focus();
      }
    }
  };

  return (
    <div
      ref={box}
      id={FOR_YOU_PANEL_ID}
      role="dialog"
      aria-modal={modal ? true : undefined}
      aria-labelledby="panneau-pour-toi-titre"
      onKeyDown={keyboard}
      data-mode={modal ? "plein-ecran" : "cote"}
      className={
        modal
          ? "fixed inset-0 z-30 flex flex-col bg-fond-vide pb-[env(safe-area-inset-bottom)] print:hidden"
          : "fixed inset-y-4 right-4 z-30 flex w-[26rem] max-w-[calc(100vw-8rem)] flex-col overflow-hidden rounded-[28px] border border-encre/10 bg-fond-vide shadow-2xl print:hidden"
      }
    >
      <div className="flex flex-none items-center gap-1 border-b border-encre/10 py-1 pl-4 pr-1">
        <h2 id="panneau-pour-toi-titre" ref={title} tabIndex={-1} className="m-0 min-w-0 flex-1 truncate text-lg font-black text-encre focus:outline-none">
          Pour toi
        </h2>
        <Link
          to="/notifications/history"
          onClick={() => close(false)}
          className={`inline-flex min-h-11 flex-none items-center rounded-lg px-2 text-sm font-bold text-prune underline ${focus}`}
        >
          Tout l'historique
        </Link>
        <button
          type="button"
          onClick={() => close()}
          aria-label="Fermer Pour toi"
          title="Fermer Pour toi"
          className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste ${focus}`}
        >
          <span aria-hidden="true">✕</span>
        </button>
      </div>
      <div className="min-h-0 flex-1 overflow-y-auto px-3 pb-3 pt-2">
        <ForYouContent />
      </div>
    </div>
  );
}
