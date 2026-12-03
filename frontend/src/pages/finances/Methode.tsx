import { useSearchParams } from "react-router";
import { useFinancesMethod, type FinancesMethod } from "../../api/finances";
import { CadreFinances, useLentilleFinances } from "./CadreFinances";

// « Comment lire ces chiffres » (v1 `financio/methodology`, ISC-1550,
// ISC-1552) : les sources et leur fraîcheur, le pont avec Administratif, les
// conventions, ce que l'écran montre et ne montre pas, le lexique.

const section = "min-w-0 rounded-2xl border border-loam-200/70 bg-white p-5 sm:p-6";
const titre2 = "m-0 text-lg font-semibold text-loam-900";
const ETATS = {
  fresh: { point: "bg-feuille-500", texte: "text-loam-700" },
  stale: { point: "bg-humus-500", texte: "text-humus-700" },
  never: { point: "bg-loam-300", texte: "text-loam-700" },
} as const;

export function Methode() {
  const lentille = useLentilleFinances();
  const [params] = useSearchParams();
  const requete = useFinancesMethod(params.get("structure_id"), lentille === true);
  return (
    <CadreFinances titre="Comment lire ces chiffres" lentille={lentille} requete={requete} memeVide>
      {(page) => <Contenu page={page} />}
    </CadreFinances>
  );
}

function Contenu({ page }: { page: FinancesMethod }) {
  const { sources, bridge, conventions, shows, accounts, glossary } = page;
  return (
    <>
      <section className={section} aria-labelledby="finances-sources-title" data-testid="finances-sources">
        <h2 id="finances-sources-title" className={titre2}>
          {sources.title}
        </h2>
        <ul className="m-0 mt-3 list-none divide-y divide-loam-100 p-0">
          {sources.items.map((s) => (
            <li
              key={s.key}
              className="grid grid-cols-1 gap-1 py-3 sm:grid-cols-[12rem_minmax(0,1fr)_14rem] sm:items-center sm:gap-4"
              data-testid={`finances-source-${s.key}`}
            >
              <span className="font-semibold text-loam-900">{s.name}</span>
              <span className="text-sm leading-relaxed text-loam-700">{s.what}</span>
              <span className={`inline-flex items-center gap-2 text-sm sm:justify-end ${ETATS[s.state].texte}`}>
                <span aria-hidden="true" className={`h-2 w-2 flex-none rounded-full ${ETATS[s.state].point}`} />
                {s.last}
              </span>
            </li>
          ))}
        </ul>
      </section>

      {bridge && (
        <section className={section} aria-labelledby="finances-bridge-title" data-testid="finances-bridge">
          <h2 id="finances-bridge-title" className={titre2}>
            {bridge.title}
          </h2>
          <p className="mb-0 mt-1 text-sm leading-relaxed text-loam-700">{bridge.intro}</p>
          {/* Une grille et non un tableau, comme en v1 : sous `sm`, le libellé prend
              toute la largeur et les deux montants passent dessous, chacun nommé. */}
          <div className="relative mt-4 text-sm" role="table" aria-labelledby="finances-bridge-title">
            <div className="sr-only sm:not-sr-only" role="rowgroup">
              <div
                className="border-b border-loam-100 py-2 text-xs font-semibold uppercase tracking-[0.1em] text-loam-600 sm:grid sm:grid-cols-[minmax(0,1fr)_9rem_9rem] sm:gap-x-6"
                role="row"
              >
                <span role="columnheader">
                  <span className="sr-only">{bridge.columns.step}</span>
                </span>
                <span className="text-right" role="columnheader">
                  {bridge.columns.revenues}
                </span>
                <span className="text-right" role="columnheader">
                  {bridge.columns.expenses}
                </span>
              </div>
            </div>
            <div role="rowgroup">
              {bridge.rows.map((r) => (
                <div
                  key={r.key}
                  role="row"
                  className={`grid grid-cols-2 gap-x-4 gap-y-1 py-2.5 sm:grid-cols-[minmax(0,1fr)_9rem_9rem] sm:items-baseline sm:gap-x-6 ${
                    r.total ? "border-t-2 border-brand-200 font-semibold text-brand-900" : "border-t border-loam-100 text-loam-700"
                  }`}
                  data-testid={`finances-bridge-${r.key}`}
                >
                  <span role="rowheader" className="col-span-2 min-w-0 sm:col-span-1">
                    {r.label}
                  </span>
                  {(["revenues", "expenses"] as const).map((c) => (
                    <span key={c} role="cell" className={`flex items-baseline justify-between gap-2 tabular-nums sm:justify-end ${r.total ? "" : "text-loam-800"}`}>
                      <span aria-hidden="true" className="text-xs font-normal text-loam-600 sm:hidden">
                        {bridge.columns[c]}
                      </span>
                      <span className="whitespace-nowrap">{r[c]}</span>
                    </span>
                  ))}
                </div>
              ))}
            </div>
          </div>
          <p className="mb-0 mt-3 text-xs leading-relaxed text-loam-600">{bridge.note}</p>
        </section>
      )}

      <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
        <section className={section} aria-labelledby="finances-conventions-title" data-testid="finances-conventions">
          <h2 id="finances-conventions-title" className={titre2}>
            {conventions.title}
          </h2>
          <dl className="m-0 mt-3 divide-y divide-loam-100">
            {conventions.items.map((c) => (
              <div key={c.title} className="py-2.5">
                <dt className="text-sm font-semibold text-loam-900">{c.title}</dt>
                <dd className="m-0 text-sm leading-relaxed text-loam-700">{c.body}</dd>
              </div>
            ))}
          </dl>
        </section>
        <div className="flex min-w-0 flex-col gap-4">
          <section className="min-w-0 rounded-2xl border border-brand-100 bg-brand-50 p-5 sm:p-6" aria-labelledby="finances-shows-title" data-testid="finances-shows">
            <h2 id="finances-shows-title" className="m-0 text-lg font-semibold text-brand-900">
              {shows.title}
            </h2>
            <ul className="mb-0 mt-3 flex list-disc flex-col gap-2 pl-5 text-sm leading-relaxed text-loam-800">
              {shows.items.map((s) => (
                <li key={s}>{s}</li>
              ))}
            </ul>
          </section>
          <section className={section} aria-labelledby="finances-accounts-method-title">
            <h2 id="finances-accounts-method-title" className={titre2}>
              {accounts.title}
            </h2>
            <p className="mb-0 mt-2 text-sm leading-relaxed text-loam-700">{accounts.body}</p>
          </section>
        </div>
      </div>

      <section className={section} aria-labelledby="finances-glossary-title" data-testid="finances-glossary">
        <h2 id="finances-glossary-title" className={titre2}>
          {glossary.title}
        </h2>
        <dl className="m-0 mt-4 grid grid-cols-1 gap-x-8 gap-y-4 md:grid-cols-2">
          {glossary.items.map((g) => (
            <div key={g.term} className="min-w-0">
              <dt className="text-sm font-bold text-brand-800">{g.term}</dt>
              <dd className="m-0 mt-0.5 text-sm leading-relaxed text-loam-700">{g.definition}</dd>
            </div>
          ))}
        </dl>
      </section>
    </>
  );
}
