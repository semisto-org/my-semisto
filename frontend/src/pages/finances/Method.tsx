import { useSearchParams } from "react-router";
import { useFinancesMethod, type FinancesMethod } from "../../api/finances";
import { FinanceFrame, useFinanceLens } from "./FinancesLayout";

// « Comment lire ces chiffres » (v1 `financio/methodology`, ISC-1550,
// ISC-1552) : les sources et leur fraîcheur, le pont avec Administratif, les
// conventions, ce que l'écran montre et ne montre pas, le lexique.

const section = "min-w-0 rounded-2xl border border-encre/10 bg-white p-5 sm:p-6";
const title2Class = "m-0 text-lg font-semibold text-encre";
const STATES = {
  fresh: { point: "bg-ton-succes", texte: "text-encre-douce" },
  stale: { point: "bg-point-miel ring-[1.5px] ring-encre", texte: "text-ton-attention" },
  never: { point: "bg-piste-switch", texte: "text-encre-douce" },
} as const;

export function Method() {
  const lens = useFinanceLens();
  const [params] = useSearchParams();
  const query = useFinancesMethod(params.get("structure_id"), lens === true);
  return (
    <FinanceFrame titre="Comment lire ces chiffres" lentille={lens} query={query} sameEmpty>
      {(page) => <Content page={page} />}
    </FinanceFrame>
  );
}

function Content({ page }: { page: FinancesMethod }) {
  const { trust, sources, bridge, conventions: agreements, shows, accounts, glossary } = page;
  return (
    <>
      {trust && (
        <section className="rounded-2xl border border-prune/15 bg-tuile-lavande p-5 sm:p-6" aria-labelledby="finances-trust-title" data-testid="finances-trust">
          <h2 id="finances-trust-title" className={title2Class}>
            {trust.title}
          </h2>
          <dl className="m-0 mt-4 grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
            {trust.items.map((item) => (
              <div key={item.label} className="flex flex-col-reverse">
                <dt className="text-sm text-encre-douce">{item.label}</dt>
                <dd className="m-0 text-2xl font-semibold tabular-nums text-encre">{item.value}</dd>
              </div>
            ))}
          </dl>
        </section>
      )}

      <section className={section} aria-labelledby="finances-sources-title" data-testid="finances-sources">
        <h2 id="finances-sources-title" className={title2Class}>
          {sources.title}
        </h2>
        <ul className="m-0 mt-3 list-none divide-y divide-encre/7 p-0">
          {sources.items.map((s) => (
            <li
              key={s.key}
              className="grid grid-cols-1 gap-1 py-3 sm:grid-cols-[12rem_minmax(0,1fr)_14rem] sm:items-center sm:gap-4"
              data-testid={`finances-source-${s.key}`}
            >
              <span className="font-semibold text-encre">{s.name}</span>
              <span className="text-sm leading-relaxed text-encre-douce">{s.what}</span>
              <span className={`inline-flex items-center gap-2 text-sm sm:justify-end ${STATES[s.state].texte}`}>
                <span aria-hidden="true" className={`h-2 w-2 flex-none rounded-full ${STATES[s.state].point}`} />
                {s.last}
              </span>
            </li>
          ))}
        </ul>
      </section>

      {bridge && (
        <section className={section} aria-labelledby="finances-bridge-title" data-testid="finances-bridge">
          <h2 id="finances-bridge-title" className={title2Class}>
            {bridge.title}
          </h2>
          <p className="mb-0 mt-1 text-sm leading-relaxed text-encre-douce">{bridge.intro}</p>
          {/* Une grille et non un tableau, comme en v1 : sous `sm`, le libellé prend
              toute la largeur et les deux montants passent dessous, chacun nommé. */}
          <div className="relative mt-4 text-sm" role="table" aria-labelledby="finances-bridge-title">
            <div className="sr-only sm:not-sr-only" role="rowgroup">
              <div
                className="border-b border-encre/7 py-2 text-xs font-semibold uppercase tracking-[0.1em] text-texte-discret sm:grid sm:grid-cols-[minmax(0,1fr)_9rem_9rem] sm:gap-x-6"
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
                    r.total ? "border-t-2 border-prune/20 font-semibold text-encre" : "border-t border-encre/7 text-encre-douce"
                  }`}
                  data-testid={`finances-bridge-${r.key}`}
                >
                  <span role="rowheader" className="col-span-2 min-w-0 sm:col-span-1">
                    {r.label}
                  </span>
                  {(["revenues", "expenses"] as const).map((c) => (
                    <span key={c} role="cell" className={`flex items-baseline justify-between gap-2 tabular-nums sm:justify-end ${r.total ? "" : "text-encre"}`}>
                      <span aria-hidden="true" className="text-xs font-normal text-texte-discret sm:hidden">
                        {bridge.columns[c]}
                      </span>
                      <span className="whitespace-nowrap">{r[c]}</span>
                    </span>
                  ))}
                </div>
              ))}
            </div>
          </div>
          <p className="mb-0 mt-3 text-xs leading-relaxed text-texte-discret">{bridge.note}</p>
        </section>
      )}

      <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
        <section className={section} aria-labelledby="finances-conventions-title" data-testid="finances-conventions">
          <h2 id="finances-conventions-title" className={title2Class}>
            {agreements.title}
          </h2>
          <dl className="m-0 mt-3 divide-y divide-encre/7">
            {agreements.items.map((c) => (
              <div key={c.title} className="py-2.5">
                <dt className="text-sm font-semibold text-encre">{c.title}</dt>
                <dd className="m-0 text-sm leading-relaxed text-encre-douce">{c.body}</dd>
              </div>
            ))}
          </dl>
        </section>
        <div className="flex min-w-0 flex-col gap-4">
          <section className="min-w-0 rounded-2xl border border-prune/15 bg-tuile-lavande p-5 sm:p-6" aria-labelledby="finances-shows-title" data-testid="finances-shows">
            <h2 id="finances-shows-title" className="m-0 text-lg font-semibold text-encre">
              {shows.title}
            </h2>
            <ul className="mb-0 mt-3 flex list-disc flex-col gap-2 pl-5 text-sm leading-relaxed text-encre">
              {shows.items.map((s) => (
                <li key={s}>{s}</li>
              ))}
            </ul>
          </section>
          <section className={section} aria-labelledby="finances-accounts-method-title">
            <h2 id="finances-accounts-method-title" className={title2Class}>
              {accounts.title}
            </h2>
            <p className="mb-0 mt-2 text-sm leading-relaxed text-encre-douce">{accounts.body}</p>
          </section>
        </div>
      </div>

      <section className={section} aria-labelledby="finances-glossary-title" data-testid="finances-glossary">
        <h2 id="finances-glossary-title" className={title2Class}>
          {glossary.title}
        </h2>
        <dl className="m-0 mt-4 grid grid-cols-1 gap-x-8 gap-y-4 md:grid-cols-2">
          {glossary.items.map((g) => (
            <div key={g.term} className="min-w-0">
              <dt className="text-sm font-bold text-encre">{g.term}</dt>
              <dd className="m-0 mt-0.5 text-sm leading-relaxed text-encre-douce">{g.definition}</dd>
            </div>
          ))}
        </dl>
      </section>
    </>
  );
}
