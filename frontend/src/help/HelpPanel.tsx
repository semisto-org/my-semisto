import { useCallback, useEffect, useRef, useState, type KeyboardEvent } from "react";
import { useLocation } from "react-router";
import { Icon } from "../ui/Icon";
import { findArticle, type HelpArticle, type TourStep } from "./articles";
import { visibleTarget } from "./GuidedTour";

// The help panel (« Aide ») : the help of the screen in view, docked on the right
// on a wide screen (like « Pour toi » and the Messagerie), full screen on a phone.
// It follows the page: navigate while it is open and it explains the new screen.
// « Montre-moi » hides it and starts the guided tour of the same screen.

export const HELP_PANEL_ID = "panneau-aide";
const WIDE = "(min-width: 1024px)";

function useWide() {
  const [wide, setWide] = useState(() => (typeof window.matchMedia === "function" ? window.matchMedia(WIDE).matches : true));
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

// Focus goes back to the visible help entry (My Bar on a wide screen, « Plus » on a phone).
function focusEntry() {
  const entries = [...document.querySelectorAll<HTMLElement>("[data-help-entry]")];
  (entries.find((e) => e.getClientRects().length > 0) ?? entries[0])?.focus();
}

export function useHelpPanel() {
  const wide = useWide();
  const location = useLocation();
  const [open, setOpen] = useState(false);
  const [tour, setTour] = useState<TourStep[] | null>(null);
  const article = findArticle(location.pathname);

  const close = useCallback((giveFocusBack = true) => {
    setOpen(false);
    if (giveFocusBack) window.setTimeout(focusEntry, 0);
  }, []);
  const openPanel = useCallback(() => {
    setTour(null);
    setOpen(true);
  }, []);
  const toggle = useCallback(() => (open ? close() : openPanel()), [open, close, openPanel]);

  // « Montre-moi » : the panel steps aside, the tour runs on the page.
  const startTour = useCallback((steps: TourStep[]) => {
    setOpen(false);
    setTour(steps);
  }, []);
  const endTour = useCallback(() => {
    setTour(null);
    window.setTimeout(focusEntry, 0);
  }, []);

  // A navigation ends a tour (its targets are gone). On a phone it also closes
  // the full-screen panel; on a wide screen the panel stays and follows the page.
  const path = location.pathname;
  const previous = useRef(path);
  useEffect(() => {
    if (previous.current === path) return;
    previous.current = path;
    setTour(null);
    if (!wide) setOpen(false);
  }, [path, wide]);

  return { open, openPanel, close, toggle, wide, article, tour, startTour, endTour };
}

export type HelpPanelState = ReturnType<typeof useHelpPanel>;

// « ? » : opens the help of the screen in view, wherever focus is not in a field.
export function useHelpShortcut(help: HelpPanelState, enabled: boolean) {
  const { toggle } = help;
  useEffect(() => {
    if (!enabled) return;
    const key = (e: globalThis.KeyboardEvent) => {
      if (e.key !== "?" || e.metaKey || e.ctrlKey || e.altKey || e.isComposing || e.repeat || e.defaultPrevented) return;
      const t = e.target as HTMLElement | null;
      if (t && (t.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName))) return;
      if (document.querySelector("dialog[open]")) return;
      e.preventDefault();
      toggle();
    };
    document.addEventListener("keydown", key);
    return () => document.removeEventListener("keydown", key);
  }, [toggle, enabled]);
}

// The « ? » entry: toggles the panel. `menu` marks the « Plus » sheet entry,
// which the tour does not point at (the sheet is closed by then).
export function HelpEntry({
  help,
  className,
  active = "",
  size = 17,
  label,
  labelClass,
  menu = false,
  onOpen,
}: {
  help: HelpPanelState;
  className: string;
  active?: string;
  size?: number;
  label?: string;
  labelClass?: string;
  menu?: boolean;
  onOpen?: () => void;
}) {
  const name = `Aide sur cet écran : ${help.article.title}`;
  return (
    <button
      type="button"
      data-help-entry={menu ? "menu" : ""}
      aria-label={name}
      title={menu ? undefined : "Aide sur cet écran · ?"}
      aria-expanded={help.open}
      aria-controls={help.open ? HELP_PANEL_ID : undefined}
      aria-keyshortcuts="?"
      onClick={() => {
        if (help.open) help.close();
        else {
          help.openPanel();
          onOpen?.();
        }
      }}
      className={`${className} ${help.open ? active : ""}`}
    >
      <Icon name="help" size={size} />
      {label && (
        <span aria-hidden="true" className={labelClass}>
          {label}
        </span>
      )}
    </button>
  );
}

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";

export function HelpPanel({ help }: { help: HelpPanelState }) {
  if (!help.open) return null;
  return <Panel help={help} />;
}

function Panel({ help }: { help: HelpPanelState }) {
  const box = useRef<HTMLDivElement>(null);
  const heading = useRef<HTMLHeadingElement>(null);
  const modal = !help.wide;
  const { close, article } = help;
  const [nothingToShow, setNothingToShow] = useState(false);

  // Focus on the title when the panel opens, and when it changes screen.
  useEffect(() => {
    heading.current?.focus({ preventScroll: true });
    setNothingToShow(false);
  }, [article.id]);

  useEffect(() => {
    if (!modal) return;
    const around = [...document.querySelectorAll<HTMLElement>("[data-shell-background]")];
    for (const e of around) e.toggleAttribute("inert", true);
    return () => {
      for (const e of around) e.toggleAttribute("inert", false);
    };
  }, [modal]);

  const keys = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.defaultPrevented || !box.current?.contains(e.target as Node)) return;
    if (e.key === "Escape") {
      e.preventDefault();
      close();
    } else if (e.key === "Tab" && modal) {
      const focusable = [...box.current.querySelectorAll<HTMLElement>("a[href], button, [tabindex='0']")].filter((x) => !x.hasAttribute("disabled") && x.getClientRects().length > 0);
      const first = focusable[0];
      const last = focusable[focusable.length - 1];
      const now = document.activeElement;
      if (e.shiftKey && (now === first || now === heading.current)) {
        e.preventDefault();
        last?.focus();
      } else if (!e.shiftKey && now === last) {
        e.preventDefault();
        first?.focus();
      }
    }
  };

  // Only the steps whose target is on screen now; none: say so instead of an empty tour.
  const showMe = (a: HelpArticle) => {
    const steps = (a.tour ?? []).filter((s) => visibleTarget(s.target, true));
    if (steps.length === 0) setNothingToShow(true);
    else help.startTour(steps);
  };

  return (
    <div
      ref={box}
      id={HELP_PANEL_ID}
      role="dialog"
      aria-modal={modal ? true : undefined}
      aria-labelledby="panneau-aide-titre"
      onKeyDown={keys}
      data-mode={modal ? "plein-ecran" : "cote"}
      data-testid="panneau-aide"
      className={
        modal
          ? "fixed inset-0 z-30 flex flex-col bg-fond-vide pb-[env(safe-area-inset-bottom)] print:hidden"
          : "fixed inset-y-4 right-4 z-30 flex w-[26rem] max-w-[calc(100vw-8rem)] flex-col overflow-hidden rounded-[28px] border border-encre/10 bg-fond-vide shadow-2xl print:hidden"
      }
    >
      <div className="flex flex-none items-center gap-2 border-b border-encre/10 py-1 pl-5 pr-1">
        <span aria-hidden="true" className="inline-flex text-prune">
          <Icon name="help" size={18} />
        </span>
        <p className="m-0 min-w-0 flex-1 truncate text-sm font-bold uppercase tracking-[0.1em] text-texte-discret">Aide</p>
        <button
          type="button"
          onClick={() => close()}
          aria-label="Fermer l'aide"
          title="Fermer l'aide"
          className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste ${focus}`}
        >
          <span aria-hidden="true">✕</span>
        </button>
      </div>

      <div className="min-h-0 flex-1 overflow-y-auto px-5 pb-8 pt-5">
        <h2 id="panneau-aide-titre" ref={heading} tabIndex={-1} className="m-0 text-[22px] font-black leading-tight text-encre focus:outline-none">
          {article.title}
        </h2>
        <p className="m-0 mt-2 text-corps leading-relaxed text-encre-douce">{article.intro}</p>

        {article.tour && article.tour.length > 0 && (
          <div className="mt-5 flex flex-col gap-2">
            <button
              type="button"
              onClick={() => showMe(article)}
              data-testid="aide-montre-moi"
              className={`inline-flex min-h-11 items-center justify-center gap-2 self-start rounded-full bg-encre px-5 text-bouton font-bold text-white hover:bg-encre-douce ${focus}`}
            >
              <Icon name="chevronRight" size={16} />
              Montre-moi
            </button>
            <p className="m-0 text-secondaire text-texte-discret">Un tour de l'écran, pas à pas, directement dessus.</p>
            {nothingToShow && (
              <p role="status" className="m-0 rounded-xl bg-tuile-lavande px-3 py-2 text-secondaire font-semibold text-encre">
                Rien à montrer sur cet écran pour l'instant : il est encore vide ou en train de charger.
              </p>
            )}
          </div>
        )}

        {article.sections.map((s) => (
          <section key={s.title} aria-labelledby={`aide-${article.id}-${s.title}`} className="mt-7">
            <h3 id={`aide-${article.id}-${s.title}`} className="m-0 text-xs font-bold uppercase tracking-[0.1em] text-texte-discret">
              {s.title}
            </h3>
            <ul className="m-0 mt-2.5 flex list-none flex-col gap-2.5 p-0">
              {s.points.map((p) => (
                <li key={p} className="relative pl-4 text-corps leading-relaxed text-encre">
                  <span aria-hidden="true" className="absolute left-0 top-[0.6em] size-1.5 rounded-full bg-prune/50" />
                  {p}
                </li>
              ))}
            </ul>
          </section>
        ))}

        <p className="m-0 mt-8 hidden border-t border-encre/10 pt-4 text-secondaire text-texte-discret md:block">
          Astuce : la touche <kbd className="rounded border border-encre/20 bg-white px-1.5 font-sans text-xs font-bold text-encre">?</kbd> ouvre et ferme cette aide.
        </p>
      </div>
    </div>
  );
}
