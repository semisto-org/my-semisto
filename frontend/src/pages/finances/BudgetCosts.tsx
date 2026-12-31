import { useSearchParams } from "react-router";
import { useFinancesUnitCosts, type FinancesUnitCosts } from "../../api/finances";
import { button as buttonClass, focus, AppLink } from "../academy/AcademyLayout";
import { FinanceFrame, useFinanceLens } from "./FinancesLayout";
import { PopoverCalculation } from "./CalculationPopover";

// « Coûts et budget » (v1 `financio/unit_costs`, ISC-1547 → ISC-1549) : une
// formation par participant·e, un m² de jardin-forêt conçu, et le projet de
// budget de l'année suivante par pôle. L'export CSV reste celui de Rails.

const section = "min-w-0 rounded-2xl border border-encre/10 bg-white p-5 sm:p-6";
const title2Class = "m-0 text-lg font-semibold text-encre";
const headerClass = "py-2 text-xs font-semibold uppercase tracking-[0.1em] text-texte-discret";

export function BudgetCosts() {
  const lens = useFinanceLens();
  const [params] = useSearchParams();
  const query = useFinancesUnitCosts(params.get("structure_id"), lens === true);
  return (
    <FinanceFrame title="Coûts et budget" lens={lens} query={query} sameEmpty>
      {(page) => <Content page={page} />}
    </FinanceFrame>
  );
}

// « – » sans détail se dit « aucun ».
function Value({ value, calculation: calculation }: { value: string; calculation: FinancesUnitCosts["designs"]["rows"][number]["per_m2"]["calculation"] }) {
  if (value === "–" && !calculation)
    return (
      <>
        <span aria-hidden="true">–</span>
        <span className="sr-only">aucun</span>
      </>
    );
  return <PopoverCalculation calculation={calculation} value={value} />;
}

function Content({ page }: { page: FinancesUnitCosts }) {
  const { trainings, designs, budget } = page;
  return (
    <>
      <section className={section} aria-labelledby="finances-trainings-title" data-testid="finances-trainings">
        <h2 id="finances-trainings-title" className={title2Class}>
          {trainings.title}
        </h2>
        <p className="mb-0 mt-1 max-w-3xl text-sm leading-relaxed text-texte-discret">{trainings.hint}</p>
        {trainings.rows.length === 0 ? (
          <p className="mb-0 mt-3 text-sm text-texte-discret">{page.no_data}</p>
        ) : (
          <div role="region" aria-label={`Tableau : ${trainings.title}`} tabIndex={0} className={`relative mt-4 overflow-x-auto ${focus}`}>
            <table className="w-full min-w-[640px] border-collapse text-sm">
              <thead>
                <tr className="border-b border-encre/10 text-left">
                  <th scope="col" className={`sticky left-0 z-[1] bg-white pr-3 ${headerClass}`}>
                    {trainings.columns.training}
                  </th>
                  {(["participants", "revenue_pp", "cost_pp", "margin_pp"] as const).map((c) => (
                    <th key={c} scope="col" className={`px-3 text-right last:pr-0 ${headerClass}`}>
                      {trainings.columns[c]}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody className="divide-y divide-encre/7">
                {trainings.rows.map((r) => (
                  <tr key={r.id} data-testid="finances-training-row">
                    <th scope="row" className="sticky left-0 z-[1] bg-white py-2 pr-3 text-left align-middle font-normal">
                      <AppLink url={r.url} className={`inline-flex min-h-11 items-center font-semibold text-encre hover:text-prune ${focus}`}>
                        {r.name}
                      </AppLink>
                      <span className="block text-xs text-texte-discret">{r.totals}</span>
                    </th>
                    <td className="relative px-3 py-2 text-right align-middle tabular-nums text-encre-douce">
                      <Value value={r.participants} calculation={null} />
                    </td>
                    <td className="relative px-3 py-2 text-right align-middle tabular-nums text-encre">
                      <Value {...r.revenue_pp} />
                    </td>
                    <td className="relative px-3 py-2 text-right align-middle tabular-nums text-encre">
                      <Value {...r.cost_pp} />
                    </td>
                    <td className={`relative py-2 pl-3 text-right align-middle font-bold tabular-nums ${r.margin_pp.negative ? "text-ton-erreur" : "text-encre"}`}>
                      <Value value={r.margin_pp.value} calculation={r.margin_pp.calculation} />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>

      <section className={section} aria-labelledby="finances-designs-title" data-testid="finances-design-m2">
        <h2 id="finances-designs-title" className={title2Class}>
          {designs.title}
        </h2>
        <p className="mb-0 mt-1 max-w-3xl text-sm leading-relaxed text-texte-discret">{designs.hint}</p>
        {designs.rows.length === 0 ? (
          <p className="mb-0 mt-3 text-sm text-texte-discret">{designs.none}</p>
        ) : (
          <div role="region" aria-label={`Tableau : ${designs.title}`} tabIndex={0} className={`relative mt-4 overflow-x-auto ${focus}`}>
            <table className="w-full min-w-[640px] border-collapse text-sm">
              <thead>
                <tr className="border-b border-encre/10 text-left">
                  <th scope="col" className={`sticky left-0 z-[1] bg-white pr-3 ${headerClass}`}>
                    {designs.columns.project}
                  </th>
                  {(["area", "expenses", "hours", "per_m2"] as const).map((c) => (
                    <th key={c} scope="col" className={`px-3 text-right last:pr-0 ${headerClass}`}>
                      {designs.columns[c]}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody className="divide-y divide-encre/7">
                {designs.rows.map((r) => (
                  <tr key={r.id} data-testid="finances-design-m2-row">
                    <th scope="row" className="sticky left-0 z-[1] bg-white py-2 pr-3 text-left align-middle font-normal">
                      <AppLink url={r.url} className={`inline-flex min-h-11 items-center font-semibold text-encre hover:text-prune ${focus}`}>
                        {r.name}
                      </AppLink>
                    </th>
                    <td className="px-3 py-2 text-right align-middle tabular-nums text-encre-douce">{r.area}</td>
                    <td className="px-3 py-2 text-right align-middle tabular-nums text-encre-douce">{r.expenses}</td>
                    <td className="px-3 py-2 text-right align-middle tabular-nums text-encre-douce">{r.hours}</td>
                    <td className="relative py-2 pl-3 text-right align-middle font-bold tabular-nums text-encre">
                      <Value {...r.per_m2} />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        {designs.missing && (
          <p className="mb-0 mt-3 rounded-lg bg-tuile-ble px-3 py-2 text-sm text-ton-attention" data-testid="finances-design-m2-missing">
            {designs.missing}
          </p>
        )}
      </section>

      <section className={section} aria-labelledby="finances-budget-title" data-testid="finances-budget">
        <div className="flex flex-wrap items-center gap-3">
          <h2 id="finances-budget-title" className={title2Class}>
            {budget.title}
          </h2>
          <div className="flex-1" />
          {/* L'export reste un fichier rendu par Rails : un lien ordinaire, pas une route de l'écran. */}
          <a href={budget.export_url} download className={`${buttonClass} border border-prune/20 bg-white text-prune hover:bg-survol-liste`} data-testid="finances-budget-export">
            {budget.export}
          </a>
        </div>
        <p className="mb-0 mt-1 max-w-3xl text-sm leading-relaxed text-texte-discret">{budget.hint}</p>
        {budget.poles.length === 0 ? (
          <p className="mb-0 mt-3 text-sm text-texte-discret">{page.no_data}</p>
        ) : (
          <div className="mt-3 flex flex-col gap-3">
            {budget.poles.map((p) => (
              <details key={p.label} className="group min-w-0 rounded-xl border border-encre/7" data-testid="finances-budget-pole">
                <summary className={`flex min-h-11 cursor-pointer list-none flex-wrap items-center gap-x-4 gap-y-1 rounded-xl px-4 py-3 ${focus}`}>
                  <span aria-hidden="true" className="text-texte-discret transition group-open:rotate-90">
                    ›
                  </span>
                  <span className="font-semibold text-encre">{p.label}</span>
                  <span className="flex-1" />
                  <span className="text-sm tabular-nums text-encre">{p.revenues}</span>
                  <span className="text-sm tabular-nums text-encre">{p.expenses}</span>
                  <span className={`text-sm font-bold tabular-nums ${p.negative ? "text-ton-erreur" : "text-encre"}`}>{p.result}</span>
                </summary>
                <ul className="m-0 list-none divide-y divide-encre/7 border-t border-encre/7 px-4 py-0">
                  {p.lines.map((l, i) => (
                    <li key={i} className="flex items-baseline gap-3 py-2 text-sm">
                      <span className={`w-20 flex-none text-xs font-semibold uppercase tracking-[0.08em] text-encre-douce`}>
                        {l.kind_label}
                      </span>
                      <span className="min-w-0 flex-1 break-words text-encre">{l.category}</span>
                      <span className="flex-none font-semibold tabular-nums text-encre">{l.amount}</span>
                    </li>
                  ))}
                </ul>
              </details>
            ))}
          </div>
        )}
      </section>
    </>
  );
}
