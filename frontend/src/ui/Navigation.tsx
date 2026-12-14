import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, NavLink, type LinkProps } from "react-router";
import { FOCUS } from "./Button";

// Listes, tableaux et navigation (DESIGN.md, « Lists, tables and navigation »).

// Un lien dans le texte : prune souligné ; l'encre au survol.
export function TextLink({ className = "", ...reste }: LinkProps) {
  return <Link className={`font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS} ${className}`} {...reste} />;
}

export function Breadcrumb({ items }: { items: { libelle: string; to?: string }[] }) {
  return (
    <nav aria-label="Fil d'Ariane" className="text-courant text-texte-discret">
      <ol className="m-0 flex list-none flex-wrap p-0">
        {items.map((it, i) => (
          <li key={`${it.libelle}-${i}`} className="flex items-center">
            {i > 0 && <span aria-hidden="true">&nbsp;›&nbsp;</span>}
            {it.to ? (
              <Link to={it.to} className={`inline-flex min-h-11 items-center text-prune underline underline-offset-2 hover:text-encre md:min-h-6 ${FOCUS}`}>
                {it.libelle}
              </Link>
            ) : (
              <span aria-current="page">{it.libelle}</span>
            )}
          </li>
        ))}
      </ol>
    </nav>
  );
}

// Des onglets qui sont des pages : des liens, l'actif souligné d'encre. Quand ils
// dépassent la largeur, la rangée défile ; un fondu à droite et un bouton « › »
// le disent (WCAG 1.4.10 : la page elle-même ne défile jamais de côté).
export function Tabs({ label, items }: { label: string; items: { libelle: string; to: string; end?: boolean }[] }) {
  const rangee = useRef<HTMLDivElement>(null);
  const [suite, setSuite] = useState(false);
  useEffect(() => {
    const el = rangee.current;
    if (!el) return;
    const mesurer = () => setSuite(el.scrollLeft + el.clientWidth < el.scrollWidth - 1);
    mesurer();
    el.addEventListener("scroll", mesurer, { passive: true });
    const obs = typeof ResizeObserver === "undefined" ? null : new ResizeObserver(mesurer);
    obs?.observe(el);
    return () => {
      el.removeEventListener("scroll", mesurer);
      obs?.disconnect();
    };
  }, [items.length]);
  return (
    <nav aria-label={label} className="relative border-b border-encre/10">
      <div ref={rangee} className="flex gap-1 overflow-x-auto [scrollbar-width:none]">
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
            {it.libelle}
          </NavLink>
        ))}
      </div>
      {suite && (
        <span className="pointer-events-none absolute inset-y-0 right-0 flex items-center bg-gradient-to-l from-white via-white/90 to-transparent pl-8">
          <button
            type="button"
            aria-label="Onglets suivants"
            onClick={() => rangee.current?.scrollBy({ left: 160, behavior: "smooth" })}
            className={`pointer-events-auto inline-flex h-[29px] w-[29px] items-center justify-center rounded-full border border-encre/20 bg-white text-encre ${FOCUS}`}
          >
            <span aria-hidden="true">›</span>
          </button>
        </span>
      )}
    </nav>
  );
}

export type Colonne<T> = { titre: string; cellule: (ligne: T) => ReactNode; nombre?: boolean };

// Un tableau de données : en-têtes discrets, filets fins, nombres à droite en
// chiffres tabulaires, total en gras. Le cadre défile de côté et se prend au
// clavier (WCAG 2.1.1) quand le tableau est plus large que l'écran.
export function DataTable<T>({ legende, colonnes, lignes, cle, total }: { legende: string; colonnes: Colonne<T>[]; lignes: T[]; cle: (l: T) => string; total?: ReactNode[] }) {
  const num = "text-right tabular-nums";
  return (
    <div role="region" aria-label={legende} tabIndex={0} className={`overflow-x-auto rounded-champ border border-encre/12 bg-white ${FOCUS}`}>
      <table className="w-full border-separate border-spacing-0 text-courant">
        <caption className="sr-only">{legende}</caption>
        <thead>
          <tr>
            {colonnes.map((c) => (
              <th key={c.titre} scope="col" className={`border-b border-encre/10 bg-fond-vide px-2.5 py-2 text-left text-xs font-bold uppercase tracking-[.06em] text-texte-discret ${c.nombre ? num : ""}`}>
                {c.titre}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {lignes.map((l) => (
            <tr key={cle(l)}>
              {colonnes.map((c) => (
                <td key={c.titre} className={`border-b border-encre/[.06] px-2.5 py-[9px] ${c.nombre ? num : ""}`}>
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
                <td key={i} className={`bg-fond-vide px-2.5 py-[9px] font-black ${colonnes[i]?.nombre ? num : ""}`}>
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
