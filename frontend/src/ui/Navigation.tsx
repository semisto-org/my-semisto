import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, NavLink, type LinkProps } from "react-router";
import { FOCUS } from "./Button";

// Listes, tableaux et navigation (DESIGN.md, « Lists, tables and navigation »).

// Un lien dans le texte : prune souligné ; l'encre au survol.
export function TextLink({ className = "", ...remainder }: LinkProps) {
  return <Link className={`font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS} ${className}`} {...remainder} />;
}

// Shared breadcrumb: `text-sm text-texte-discret`, separator ›, ancestor links
// in prune, current page as plain text. An item without `to` that is not last
// stays text (for example the hub name in Settings).
// Hide the nav when no ancestor is a link. A lone current-page label, and
// ancestors that are not links, leave nowhere to go back.
export function Breadcrumb({
  items,
  className = "",
}: {
  items: { label: string; to?: string }[];
  className?: string;
}) {
  const parents = items.slice(0, -1);
  if (!parents.some((it) => it.to)) return null;
  return (
    <nav aria-label="Fil d'Ariane" className={`text-sm text-texte-discret ${className}`.trim()}>
      <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
        {items.flatMap((it, i) => {
          const last = i === items.length - 1;
          const key = `${it.label}-${i}`;
          const sep =
            i > 0
              ? [
                  <li key={`${key}-sep`} aria-hidden="true">
                    ›
                  </li>,
                ]
              : [];
          return [
            ...sep,
            <li key={key} className="min-w-0 [overflow-wrap:anywhere]">
              {it.to && !last ? (
                <Link to={it.to} className={`inline-flex min-h-11 min-w-11 items-center font-bold text-prune md:min-w-0 underline hover:text-encre ${FOCUS}`}>
                  {it.label}
                </Link>
              ) : (
                <span aria-current={last ? "page" : undefined}>{it.label}</span>
              )}
            </li>,
          ];
        })}
      </ol>
    </nav>
  );
}

// Des onglets qui sont des pages : des liens, l'actif souligné d'encre. Quand ils
// dépassent la largeur, la rangée défile ; un fondu à droite et un bouton « › »
// le disent (WCAG 1.4.10 : la page elle-même ne défile jamais de côté).
export function Tabs({ label, items }: { label: string; items: { label: string; to: string; end?: boolean }[] }) {
  const row = useRef<HTMLDivElement>(null);
  const [continuation, setContinuation] = useState(false);
  useEffect(() => {
    const el = row.current;
    if (!el) return;
    const measure = () => setContinuation(el.scrollLeft + el.clientWidth < el.scrollWidth - 1);
    measure();
    el.addEventListener("scroll", measure, { passive: true });
    const obs = typeof ResizeObserver === "undefined" ? null : new ResizeObserver(measure);
    obs?.observe(el);
    return () => {
      el.removeEventListener("scroll", measure);
      obs?.disconnect();
    };
  }, [items.length]);
  return (
    <nav aria-label={label} className="relative border-b border-encre/10" data-help="section-tabs">
      <div ref={row} className="flex gap-1 overflow-x-auto [scrollbar-width:none]">
        {items.map((it) => (
          <NavLink
            key={it.to}
            to={it.to}
            end={it.end}
            className={({ isActive }) =>
              `-mb-px whitespace-nowrap border-b-[2.5px] px-3.5 py-[9px] text-courant font-bold no-underline ${FOCUS} focus-visible:outline-offset-[-2px] ${
                isActive ? "border-encre text-encre" : "border-transparent text-texte-discret hover:text-encre"
              }`
            }
          >
            {it.label}
          </NavLink>
        ))}
      </div>
      {continuation && (
        <span className="pointer-events-none absolute inset-y-0 right-0 flex items-center bg-gradient-to-l from-white via-white/90 to-transparent pl-8">
          <button
            type="button"
            aria-label="Onglets suivants"
            onClick={() => row.current?.scrollBy({ left: 160, behavior: "smooth" })}
            className={`pointer-events-auto inline-flex h-[29px] w-[29px] items-center justify-center rounded-full border border-encre/20 bg-white text-encre ${FOCUS}`}
          >
            <span aria-hidden="true">›</span>
          </button>
        </span>
      )}
    </nav>
  );
}

// Lens section tabs (Finances, Academy, …): API-driven current state, app-or-v1
// URLs. Page navigation keeps <nav> + aria-current="page" (links stay links).
// Two weights, never the same shape, and never an ink pill (that shape is the
// create button):
//   md, the section bar. Ink underline on a hairline, same language as Tabs.
//   sm, the page row under that bar. No second rule. Regular words, and the
//        current page in a quiet lavender wash (rounded-icone, not a pill).
export type SectionTab = { key: string; label: string; url: string; current?: boolean };

function AppOrV1Link({ url, className, children, ...remainder }: { url: string; className?: string; children: ReactNode } & Record<string, unknown>) {
  if (url.startsWith("/app/")) {
    return (
      <Link to={url.slice(4) || "/"} className={className} {...remainder}>
        {children}
      </Link>
    );
  }
  return (
    <a href={url} className={className} {...remainder}>
      {children}
    </a>
  );
}

// Offset pulled inside the row: the scroller would clip an outline that sits outside.
const SECTION_TAB =
  "inline-flex min-h-11 flex-none items-center whitespace-nowrap focus-visible:outline-2 focus-visible:outline-offset-[-2px] focus-visible:outline-prune";

// md sits on the hairline. sm is a quiet row: the current page is a lavender
// wash around the word (the link stays min-h-11, the wash does not fill it).
function sectionTabClass(under: boolean, current: boolean) {
  if (under) return `${SECTION_TAB} group px-1 text-secondaire no-underline`;
  return `${SECTION_TAB} -mb-px border-b-[2.5px] px-3.5 text-courant font-bold no-underline ${
    current ? "border-encre text-encre" : "border-transparent text-texte-discret hover:text-encre"
  }`;
}

function pageTabLabelClass(current: boolean) {
  return `rounded-icone px-2.5 py-1 ${
    current ? "bg-tuile-lavande font-bold text-encre" : "font-normal text-texte-discret group-hover:bg-survol-liste group-hover:text-encre"
  }`;
}

export function SectionTabs({
  label,
  items,
  size = "md",
  className = "",
  "data-testid": testId,
  scrollCurrentIntoView = false,
}: {
  label: string;
  items: SectionTab[];
  size?: "md" | "sm";
  className?: string;
  "data-testid"?: string;
  scrollCurrentIntoView?: boolean;
}) {
  const row = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!scrollCurrentIntoView) return;
    const el = row.current;
    const current = el?.querySelector<HTMLElement>('[aria-current="page"]');
    if (el && current && current.offsetLeft + current.offsetWidth > el.clientWidth) {
      el.scrollLeft = Math.max(0, current.offsetLeft - 8);
    }
  }, [scrollCurrentIntoView, items]);

  const under = size === "sm";
  return (
    <nav aria-label={label} className={`relative min-w-0 ${under ? "pt-2" : "border-b border-encre/10"} ${className}`.trim()} data-testid={testId} data-help={under ? "section-subtabs" : "section-tabs"}>
      <div ref={row} className="-mx-1 flex gap-0.5 overflow-x-auto scroll-px-4 px-1 [scrollbar-width:none]">
        {items.map((it) => {
          const current = Boolean(it.current);
          return (
            <AppOrV1Link key={it.key} url={it.url} aria-current={current ? "page" : undefined} className={sectionTabClass(under, current)}>
              {under ? <span className={pageTabLabelClass(current)}>{it.label}</span> : it.label}
            </AppOrV1Link>
          );
        })}
      </div>
    </nav>
  );
}

// Primary section bar, then the quieter page row when the rubric has sous-onglets.
export function StackedSectionTabs({
  primary,
  secondary,
}: {
  primary: { label: string; items: SectionTab[]; "data-testid"?: string };
  secondary?: { label: string; items: SectionTab[] };
}) {
  return (
    <div className="flex min-w-0 flex-col">
      <SectionTabs label={primary.label} items={primary.items} data-testid={primary["data-testid"]} scrollCurrentIntoView />
      {secondary && secondary.items.length > 0 && <SectionTabs label={secondary.label} items={secondary.items} size="sm" />}
    </div>
  );
}

export type Column<T> = { title: string; cellule: (row: T) => ReactNode; number?: boolean };

// Un tableau de données : en-têtes discrets, filets fins, nombres à droite en
// chiffres tabulaires, total en gras. Le cadre défile de côté et se prend au
// clavier (WCAG 2.1.1) quand le tableau est plus large que l'écran.
export function DataTable<T>({ caption: caption, columns: columns, rows: rows, itemKey: key, total }: { caption: string; columns: Column<T>[]; rows: T[]; itemKey: (l: T) => string; total?: ReactNode[] }) {
  const num = "text-right tabular-nums";
  return (
    <div role="region" aria-label={caption} tabIndex={0} className={`overflow-x-auto rounded-champ border border-encre/12 bg-white ${FOCUS}`}>
      <table className="w-full border-separate border-spacing-0 text-courant">
        <caption className="sr-only">{caption}</caption>
        <thead>
          <tr>
            {columns.map((c) => (
              <th key={c.title} scope="col" className={`border-b border-encre/10 bg-fond-vide px-2.5 py-2 text-left text-xs font-bold uppercase tracking-[.06em] text-texte-discret ${c.number ? num : ""}`}>
                {c.title}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.map((l) => (
            <tr key={key(l)}>
              {columns.map((c) => (
                <td key={c.title} className={`border-b border-encre/[.06] px-2.5 py-[9px] ${c.number ? num : ""}`}>
                  {c.cellule(l)}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
        {total && (
          <tfoot>
            <tr>
              {total.map((t, i) => (
                <td key={i} className={`bg-fond-vide px-2.5 py-[9px] font-black ${columns[i]?.number ? num : ""}`}>
                  {t}
                </td>
              ))}
            </tr>
          </tfoot>
        )}
      </table>
    </div>
  );
}
