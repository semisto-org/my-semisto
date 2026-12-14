import { forwardRef, type CSSProperties, type ReactNode } from "react";
import { Link } from "react-router";
import { Icon, type IconName } from "../../ui/Icon";

// The frame of a My Bar panel (mockups MyBarTaches and MyBarAgenda, `.mbt`): a
// white card above the bar, its title and the way to the full screen. A
// non-modal dialog: the page stays usable, Escape or a click elsewhere closes
// it (MyBar.tsx), and focus lands on its title when it opens.

export type PanelProps = {
  id: string;
  title: string;
  icon: IconName;
  more: { to: string; label: string };
  style?: CSSProperties;
  wide?: boolean;
  children: ReactNode;
};

export const Panel = forwardRef<HTMLDivElement, PanelProps>(function Panel({ id, title, icon, more, style, wide = false, children }, ref) {
  return (
    <div
      ref={ref}
      id={id}
      role="dialog"
      aria-labelledby={`${id}-title`}
      data-testid="my-bar-panel"
      style={style}
      className={`fixed bottom-[84px] z-20 flex max-h-[min(600px,calc(100vh-120px))] max-w-[calc(100vw-2rem)] flex-col overflow-y-auto rounded-[24px] bg-surface px-5 pb-4 pt-[18px] text-encre shadow-[0_24px_60px_rgba(43,40,64,0.3),0_0_0_1px_rgba(43,40,64,0.06)] print:hidden ${wide ? "w-[540px]" : "w-[440px]"}`}
    >
      <div className="flex items-center gap-2">
        <h2 id={`${id}-title`} tabIndex={-1} className="m-0 flex items-center gap-2 text-h2 font-black leading-tight focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune">
          <Icon name={icon} size={18} />
          {title}
        </h2>
        <Link
          to={more.to}
          className="ml-auto inline-flex min-h-11 items-center px-1 text-secondaire font-bold text-prune no-underline hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
        >
          {more.label} <span aria-hidden="true">&nbsp;→</span>
        </Link>
      </div>
      {children}
    </div>
  );
});

// The small grey line under a row title.
export const meta = "m-0 block text-[12.5px] text-texte-discret";
// A row of a panel: 44 px at least, the hover of the lists.
export const row = "flex min-h-11 items-center gap-3 rounded-[14px] px-2.5 py-2 text-encre no-underline hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-offset-[-2px] focus-visible:outline-prune";
// The day or group heading (`.dl`).
export const groupHeading = "m-0 mb-1.5 mt-3.5 text-[11.5px] font-black uppercase tracking-[0.07em] text-texte-discret";
