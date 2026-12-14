import { useEffect, useRef } from "react";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import { useFinancesPieces, type FinancesPieces } from "../../api/finances";
import { useAnnouncer } from "../../lib/announce";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { focus } from "../academy/CadreAcademy";
import { CadreFinances, Periodes, useLentilleFinances } from "./CadreFinances";

// « Les pièces » (v1 `financio/pieces`, ISC-1527) : chaque recette et chaque
// dépense de la période, avec son justificatif, en lecture, 30 par page. La
// sorte se choisit par des liens, la catégorie et le pôle se cherchent ; tout
// vit dans l'adresse, qui se partage. Sur un téléphone, une pièce est une
// carte ; à partir de `sm`, une ligne du tableau.

const etiquette = "block text-xs font-semibold uppercase tracking-[0.12em] text-texte-discret";

export function Pieces() {
  const lentille = useLentilleFinances();
  const [params] = useSearchParams();
  const requete = useFinancesPieces(params, lentille === true);
  return (
    <CadreFinances titre="Les pièces" lentille={lentille} requete={requete}>
      {(page) => <Contenu page={page} chargement={requete.isPlaceholderData} />}
    </CadreFinances>
  );
}

function Contenu({ page, chargement }: { page: FinancesPieces; chargement: boolean }) {
  const { pathname, search } = useLocation();
  const navigate = useNavigate();
  const resultats = useRef<HTMLHeadingElement>(null);
  const [dit, annoncer] = useAnnouncer();
  const attendu = useRef<"filtre" | "page" | null>(null);
  // Après un filtre ou une page, le nouveau total se dit ; après une page, le
  // focus va au début des résultats (le lien suivi peut disparaître).
  const vers = (changes: Record<string, string | null>) => {
    const params = new URLSearchParams(search);
    for (const [k, v] of Object.entries(changes)) {
      if (v) params.set(k, v);
      else params.delete(k);
    }
    return `${pathname}?${params}`;
  };
  const changer = (changes: Record<string, string | null>) => {
    attendu.current = "filtre";
    void navigate(vers({ ...changes, page: null, common: null }));
  };
  useEffect(() => {
    if (chargement || !attendu.current) return;
    if (attendu.current === "page") resultats.current?.focus();
    attendu.current = null;
    annoncer(page.summary);
  }, [chargement, page.summary, page.pagination.page, annoncer]);

  const { filters, pagination } = page;
  const categories = [{ valeur: "", libelle: filters.category.all }, ...filters.category.options.map((o) => ({ valeur: o.value, libelle: o.label }))];
  const poles = [{ valeur: "", libelle: filters.pole.all }, ...filters.pole.options.map((o) => ({ valeur: o.value, libelle: o.label }))];
  const actif = (filters.category.current || filters.pole.current) !== "";

  return (
    <>
      <Periodes periods={page.periods} />

      <div className="flex flex-wrap items-end gap-3">
        <nav aria-label="Sorte de pièces" className="flex gap-2">
          {page.kinds.map((k) => (
            <Link
              key={k.key}
              to={vers({ kind: k.key, category: null, pole: null, common: null, page: null })}
              aria-current={k.current ? "page" : undefined}
              onClick={() => {
                if (!k.current) attendu.current = "filtre";
              }}
              className={`inline-flex min-h-11 items-center rounded-full px-4 text-sm font-semibold no-underline ${focus} ${
                k.current ? "bg-encre text-white" : "border border-encre/10 bg-white text-encre-douce hover:text-encre"
              }`}
              data-testid={`finances-kind-${k.key}`}
            >
              {k.label}
            </Link>
          ))}
        </nav>
        <div className="w-full min-w-0 sm:w-56">
          <ListeCherchable
            etiquette={filters.category.label}
            etiquetteVisible={etiquette}
            options={categories}
            valeur={filters.category.current}
            onChoisir={(v) => changer({ category: v || null })}
            testId="finances-filter-category"
          />
        </div>
        <div className="w-full min-w-0 sm:w-56">
          <ListeCherchable
            etiquette={filters.pole.label}
            etiquetteVisible={etiquette}
            options={poles}
            valeur={filters.pole.current}
            onChoisir={(v) => changer({ pole: v || null })}
            testId="finances-filter-pole"
          />
        </div>
        {actif && (
          <button
            type="button"
            onClick={() => {
              // Le bouton disparaît avec le filtre : le focus ira aux résultats.
              changer({ category: null, pole: null });
              attendu.current = "page";
            }}
            className={`inline-flex min-h-11 items-center rounded-full px-3 text-sm font-semibold text-encre-douce hover:text-encre ${focus}`}
          >
            {filters.clear}
          </button>
        )}
      </div>

      <section aria-labelledby="finances-pieces-summary" className="flex flex-col gap-3" aria-busy={chargement || undefined}>
        <h2 id="finances-pieces-summary" ref={resultats} tabIndex={-1} className="m-0 text-sm font-semibold text-encre-douce focus:outline-none">
          {page.summary}
        </h2>
        {page.pieces.length === 0 ? (
          <p className="m-0 py-6 text-center text-sm text-texte-discret">{page.empty}</p>
        ) : (
          <>
            <ul className="m-0 flex list-none flex-col gap-3 p-0 sm:hidden" data-testid="finances-pieces-cards">
              {page.pieces.map((p) => (
                <li key={p.id} className="flex min-w-0 flex-col gap-1 rounded-2xl border border-encre/10 bg-white p-4">
                  <div className="flex items-baseline gap-3">
                    <span className="min-w-0 flex-1 break-words font-medium text-encre">{p.name}</span>
                    <span className="flex-none font-semibold tabular-nums text-encre">{p.amount}</span>
                  </div>
                  <span className="text-sm text-texte-discret">
                    {p.date} · {p.who}
                  </span>
                  <span className="text-sm text-texte-discret">
                    {p.poles} · {p.category}
                  </span>
                  <Justificatif piece={p} />
                </li>
              ))}
            </ul>
            <div role="region" aria-label={`Tableau : ${page.title}`} tabIndex={0} className={`relative hidden overflow-x-auto sm:block ${focus}`}>
              <table className="w-full min-w-[760px] border-collapse text-sm" data-testid="finances-pieces">
                <thead>
                  <tr className="border-b border-encre/10 text-left text-xs font-bold uppercase tracking-[0.1em] text-texte-discret">
                    <th scope="col" className="py-2 pr-3">
                      {page.columns.date}
                    </th>
                    <th scope="col" className="px-3 py-2">
                      {page.columns.label}
                    </th>
                    <th scope="col" className="px-3 py-2">
                      {page.columns.who}
                    </th>
                    <th scope="col" className="px-3 py-2">
                      {page.columns.pole}
                    </th>
                    <th scope="col" className="px-3 py-2">
                      {page.columns.category}
                    </th>
                    <th scope="col" className="px-3 py-2 text-right">
                      {page.columns.amount}
                    </th>
                    <th scope="col" className="py-2 pl-3 text-right">
                      {page.columns.document}
                    </th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-encre/7">
                  {page.pieces.map((p) => (
                    <tr key={p.id} data-testid="finances-piece">
                      <td className="whitespace-nowrap py-2.5 pr-3 text-texte-discret">{p.date}</td>
                      <td className="px-3 py-2.5 text-encre">{p.name}</td>
                      <td className="px-3 py-2.5 text-encre-douce">{p.who}</td>
                      <td className="px-3 py-2.5 text-encre-douce">{p.poles}</td>
                      <td className="px-3 py-2.5 text-texte-discret">{p.category}</td>
                      <td className="px-3 py-2.5 text-right font-semibold tabular-nums text-encre">{p.amount}</td>
                      <td className="py-1 pl-3 text-right">
                        <Justificatif piece={p} />
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </>
        )}
      </section>

      {pagination.pages > 1 && (
        <nav aria-label={pagination.label} className="flex items-center justify-center gap-3 text-sm" data-testid="finances-pagination">
          {pagination.page > 1 && (
            <Link
              to={vers({ page: String(pagination.page - 1) })}
              onClick={() => (attendu.current = "page")}
              className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-md border border-encre/10 bg-white px-3 no-underline hover:border-prune/40 ${focus}`}
            >
              <span aria-hidden="true">←</span>
              <span className="sr-only">Page précédente</span>
            </Link>
          )}
          <span className="text-texte-discret">{pagination.text}</span>
          {pagination.page < pagination.pages && (
            <Link
              to={vers({ page: String(pagination.page + 1) })}
              onClick={() => (attendu.current = "page")}
              className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-md border border-encre/10 bg-white px-3 no-underline hover:border-prune/40 ${focus}`}
            >
              <span aria-hidden="true">→</span>
              <span className="sr-only">Page suivante</span>
            </Link>
          )}
        </nav>
      )}
      <p role="status" className="sr-only" data-testid="finances-pieces-status">
        {dit}
      </p>
    </>
  );
}

function Justificatif({ piece }: { piece: FinancesPieces["pieces"][number] }) {
  if (piece.document)
    return (
      <a
        href={piece.document.url}
        target="_blank"
        rel="noopener"
        className={`inline-flex min-h-11 min-w-11 items-center text-sm font-semibold text-prune hover:text-encre ${focus}`}
      >
        {piece.document.label}
        <span className="sr-only">
          {" "}
          le justificatif de {piece.name} (nouvel onglet)
        </span>
      </a>
    );
  return <span className="text-sm font-semibold text-ton-attention">{piece.missing}</span>;
}
