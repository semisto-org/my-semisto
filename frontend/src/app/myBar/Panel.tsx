import { createContext, forwardRef, useState, type CSSProperties, type ReactNode } from "react";
import { Link } from "react-router";
import { Icon, type IconName } from "../../ui/Icon";

// Where a panel parks controls that belong in the title row (the tasks
// « Nouvelle tâche » button sits here, left of the link to the full screen).
export const PanelActions = createContext<HTMLDivElement | null>(null);

// The frame of a My Bar panel (mockups MyBarTaches and MyBarAgenda, `.mbt`): a
// white card above the bar, its title and the way to the full screen. A
// non-modal dialog: the page stays usable, Escape or a click elsewhere closes
// it (MyBar.tsx), and focus lands on its title when it opens.

export type PanelProps = {
  id: string;
  title: string;
  icon: IconName;
  more?: { to: string; label: string; button?: boolean };
  style?: CSSProperties;
  wide?: boolean;
  // Notes and Tasks span the My Bar itself (same left and right edges) and
  // take its height, the way the v1 tray and the tasks popup do. Other panels
  // stay anchored to their button.
  fullBar?: boolean;
  barEdge?: string;
  children: ReactNode;
};

export const Panel = forwardRef<HTMLDivElement, PanelProps>(function Panel({ id, title, icon, more, style, wide = false, fullBar = false, barEdge = "right-6", children }, ref) {
  const [actions, setActions] = useState<HTMLDivElement | null>(null);
  return (
    <PanelActions.Provider value={actions}>
    <div
      ref={ref}
      id={id}
      role="dialog"
      aria-labelledby={`${id}-title`}
      data-testid="my-bar-panel"
      data-span={fullBar ? "bar" : "button"}
      style={fullBar ? undefined : style}
      className={
        fullBar
          ? `fixed bottom-[72px] left-[88px] z-20 flex h-[min(75dvh,44rem)] max-h-[calc(100vh-120px)] flex-col overflow-hidden rounded-carte bg-surface text-encre shadow-my-bar-panel print:hidden ${barEdge}`
          : `fixed bottom-[72px] z-20 flex max-h-[min(600px,calc(100vh-120px))] max-w-[calc(100vw-2rem)] flex-col overflow-y-auto rounded-carte bg-surface px-5 pb-4 pt-[18px] text-encre shadow-my-bar-panel print:hidden ${wide ? "w-[540px]" : "w-[440px]"}`
      }
    >
      <div className={`flex items-center gap-2 ${fullBar ? "shrink-0 px-5 pt-[18px]" : ""}`}>
        <h2 id={`${id}-title`} tabIndex={-1} className="m-0 flex min-w-0 items-center gap-2 text-h2 font-black leading-tight focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune">
          <Icon name={icon} size={18} />
          {title}
        </h2>
        <div className="ml-auto flex shrink-0 items-center gap-2">
          <div ref={setActions} className="flex items-center gap-2" />
          {more && (
            <Link
              to={more.to}
              className={
                more.button
                  ? "inline-flex min-h-11 items-center rounded-icone border border-encre/25 bg-white px-3 text-secondaire font-bold text-encre no-underline hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
                  : "inline-flex min-h-11 items-center px-1 text-secondaire font-bold text-prune no-underline hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
              }
            >
              {more.label}
              {!more.button && <span aria-hidden="true">&nbsp;→</span>}
            </Link>
          )}
        </div>
      </div>
      {fullBar ? <div className="mt-2 flex min-h-0 flex-1 flex-col">{children}</div> : children}
    </div>
    </PanelActions.Provider>
  );
});

// The small grey line under a row title.
export const meta = "m-0 block text-libelle text-texte-discret";
// A row of a panel: 44 px at least, the hover of the lists.
export const row = "flex min-h-11 items-center gap-3 rounded-menu px-2.5 py-2 text-encre no-underline hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-offset-[-2px] focus-visible:outline-prune";
// The day or group heading (`.dl`).
export const groupHeading = "m-0 mb-1.5 mt-3.5 text-sur-titre font-black uppercase tracking-[0.07em] text-texte-discret";
