import { Fragment, type ReactNode } from "react";
import { Link, NavLink } from "react-router";

// Listes, tableaux et navigation (DESIGN.md, « Lists, tables and navigation »).

export function Breadcrumb({ items }: { items: { libelle: string; to?: string }[] }) {
  return (
    <nav aria-label="Fil d'Ariane" className="text-[14px] text-texte-discret">
      {items.map((it, i) => (
        <Fragment key={`${it.libelle}-${i}`}>
          {i > 0 && <span aria-hidden="true"> › </span>}
          {it.to ? (
            <Link to={it.to} className="text-brand-600 underline underline-offset-2 hover:text-encre">
              {it.libelle}
            </Link>
          ) : (
            <span aria-current="page">{it.libelle}</span>
          )}
        </Fragment>
      ))}
    </nav>
  );
}

// Des onglets qui sont des pages : des liens, l'actif souligné d'encre.
export function Tabs({ label, items }: { label: string; items: { libelle: string; to: string; end?: boolean }[] }) {
  return (
    <nav aria-label={label} className="flex gap-1 border-b border-encre/10">
      {items.map((it) => (
        <NavLink
          key={it.to}
          to={it.to}
          end={it.end}
          className={({ isActive }) =>
            `-mb-px whitespace-nowrap border-b-[2.5px] px-3.5 py-[9px] text-[14px] font-bold no-underline focus-visible:outline-2 focus-visible:outline-brand-600 ${
              isActive ? "border-encre text-encre" : "border-transparent text-texte-discret hover:text-encre"
            }`
          }
        >
          {it.libelle}
        </NavLink>
      ))}
    </nav>
  );
}

export type Colonne<T> = { titre: string; cellule: (ligne: T) => ReactNode; nombre?: boolean };

// Un tableau de données : en-têtes discrets, filets fins, nombres à droite en
// chiffres tabulaires, total en gras.
export function DataTable<T>({ legende, colonnes, lignes, cle, total }: { legende: string; colonnes: Colonne<T>[]; lignes: T[]; cle: (l: T) => string; total?: ReactNode[] }) {
  const num = "text-right tabular-nums";
  return (
    <div className="overflow-x-auto rounded-xl border border-[#1a1a1a]/12 bg-white">
      <table className="w-full border-separate border-spacing-0 text-[14px]">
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
