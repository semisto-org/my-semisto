import { useLayoutEffect, useRef, type ReactNode, type RefObject } from "react";
import { Link, useLocation } from "react-router";
import { FOCUS } from "../../ui/Button";
import { figuresTabsFor } from "./tabs";

// The header every page of « Chiffres » shares (mock-up of 2026-12-30): the
// section's name, what the page says under it, its choices on the right, then six
// tabs. A tab that holds several pages shows them below as a segmented control.
export function FiguresHeader({ page, lead, finance, h1, actions }: { page: string | null; lead: ReactNode; finance: boolean; h1: RefObject<HTMLHeadingElement | null>; actions?: ReactNode }) {
  const { pathname, search } = useLocation();
  const here = pathname.replace(/\/+$/, "");
  // The structure is the one choice that follows from tab to tab.
  const structure = new URLSearchParams(search).get("structure_id");
  const to = (path: string) => (structure ? `${path}?structure_id=${encodeURIComponent(structure)}` : path);
  const tabs = figuresTabsFor(finance);
  const open = tabs.find((tab) => tab.pages.some((p) => p.path === here) || tab.also?.includes(here));

  const rows = useRef<HTMLDivElement>(null);
  // On a phone the rows scroll: the current one must be visible in them.
  useLayoutEffect(() => {
    for (const row of rows.current?.querySelectorAll<HTMLElement>("[data-row]") ?? []) {
      const current = row.querySelector<HTMLElement>("[aria-current]");
      if (current) row.scrollLeft = Math.max(0, current.offsetLeft - (row.clientWidth - current.offsetWidth) / 2);
    }
  }, [here, finance]);

  return (
    <div className="flex min-w-0 flex-col gap-5 md:gap-6">
      <header className="flex flex-wrap items-end justify-between gap-x-8 gap-y-4">
        <div className="min-w-0">
          <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,5vw,2.75rem)] font-black leading-[1.1] tracking-tight text-encre outline-none">
            Chiffres{page && <span className="sr-only"> : {page}</span>}
          </h1>
          {lead && <p className="m-0 mt-1.5 max-w-3xl text-pretty text-texte-discret">{lead}</p>}
        </div>
        {actions && <div className="flex flex-wrap items-center gap-2 max-md:w-full">{actions}</div>}
      </header>
      <div ref={rows} className="flex min-w-0 flex-col gap-4">
        <nav aria-label="Sections de Chiffres" className="relative border-b border-encre/14" data-testid="finances-nav">
          <span aria-hidden="true" className="pointer-events-none absolute inset-y-0 right-0 z-[1] w-8 bg-gradient-to-l from-[var(--color-canevas)] to-transparent md:hidden" />
          <div data-row className="relative flex items-end gap-x-6 overflow-x-auto pr-8 [scrollbar-width:none] md:gap-x-5 md:pr-0 lg:gap-x-[30px]">
            {tabs.map((tab) => (
              // « page » when the tab is the page itself, « true » when it holds the page.
              <Link
                key={tab.key}
                to={to(tab.pages[0]!.path)}
                aria-current={tab !== open ? undefined : tab.pages.length === 1 ? "page" : "true"}
                className={`-mb-px inline-flex min-h-11 flex-none items-center border-b-[3px] text-courant no-underline md:text-base ${FOCUS} ${
                  tab === open ? "border-prune font-black text-encre" : "border-transparent font-bold text-texte-discret hover:text-encre"
                }`}
              >
                {tab.label}
              </Link>
            ))}
          </div>
        </nav>
        {open && open.pages.length > 1 && (
          <nav aria-label={open.label} className="max-w-full self-start" data-testid="finances-pages">
            <div data-row className="relative flex gap-0.5 overflow-x-auto rounded-full bg-tuile-lavande p-1 [scrollbar-width:none]">
              {open.pages.map((p) => (
                <Link
                  key={p.path}
                  to={to(p.path)}
                  aria-current={p.path === here ? "page" : undefined}
                  className={`inline-flex min-h-11 flex-none items-center rounded-full px-[17px] text-courant font-bold no-underline md:min-h-[34px] ${FOCUS} ${p.path === here ? "bg-white text-encre" : "text-encre-douce hover:text-encre"}`}
                >
                  {p.label}
                </Link>
              ))}
            </div>
          </nav>
        )}
      </div>
    </div>
  );
}
