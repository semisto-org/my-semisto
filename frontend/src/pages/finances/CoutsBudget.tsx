import { useSearchParams } from "react-router";
import { useFinancesUnitCosts, type FinancesUnitCosts } from "../../api/finances";
import { bouton, focus, Lien } from "../academy/CadreAcademy";
import { CadreFinances, useLentilleFinances } from "./CadreFinances";
import { CalculPopover } from "./CalculPopover";

// « Coûts et budget » (v1 `financio/unit_costs`, ISC-1547 → ISC-1549) : une
// formation par participant·e, un m² de jardin-forêt conçu, et le projet de
// budget de l'année suivante par pôle. L'export CSV reste celui de Rails.

const section = "min-w-0 rounded-2xl border border-loam-200/70 bg-white p-5 sm:p-6";
const titre2 = "m-0 text-lg font-semibold text-loam-900";
const entete = "py-2 text-xs font-semibold uppercase tracking-[0.1em] text-loam-600";

export function CoutsBudget() {
  const lentille = useLentilleFinances();
  const [params] = useSearchParams();
  const requete = useFinancesUnitCosts(params.get("structure_id"), lentille === true);
  return (
    <CadreFinances titre="Coûts et budget" lentille={lentille} requete={requete} memeVide>
      {(page) => <Contenu page={page} />}
    </CadreFinances>
  );
}

// « – » sans détail se dit « aucun ».
function Valeur({ value, calcul }: { value: string; calcul: FinancesUnitCosts["designs"]["rows"][number]["per_m2"]["calcul"] }) {
  if (value === "–" && !calcul)
    return (
      <>
        <span aria-hidden="true">–</span>
        <span className="sr-only">aucun</span>
      </>
    );
  return <CalculPopover calcul={calcul} value={value} />;
}

function Contenu({ page }: { page: FinancesUnitCosts }) {
  const { trainings, designs, budget } = page;
  return (
    <>
      <section className={section} aria-labelledby="finances-trainings-title" data-testid="finances-trainings">
        <h2 id="finances-trainings-title" className={titre2}>
          {trainings.title}
        </h2>
        <p className="mb-0 mt-1 max-w-3xl text-sm leading-relaxed text-loam-600">{trainings.hint}</p>
        {trainings.rows.length === 0 ? (
          <p className="mb-0 mt-3 text-sm text-loam-600">{page.no_data}</p>
        ) : (
          <div role="region" aria-label={`Tableau : ${trainings.title}`} tabIndex={0} className={`relative mt-4 overflow-x-auto ${focus}`}>
            <table className="w-full min-w-[640px] border-collapse text-sm">
              <thead>
                <tr className="border-b border-loam-200 text-left">
                  <th scope="col" className={`sticky left-0 z-[1] bg-white pr-3 ${entete}`}>
                    {trainings.columns.training}
                  </th>
                  {(["participants", "revenue_pp", "cost_pp", "margin_pp"] as const).map((c) => (
                    <th key={c} scope="col" className={`px-3 text-right last:pr-0 ${entete}`}>
                      {trainings.columns[c]}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody className="divide-y divide-loam-100">
                {trainings.rows.map((r) => (
                  <tr key={r.id} data-testid="finances-training-row">
                    <th scope="row" className="sticky left-0 z-[1] bg-white py-2 pr-3 text-left align-top font-normal">
                      <Lien url={r.url} className={`inline-flex min-h-11 items-center font-semibold text-loam-900 hover:text-brand-700 ${focus}`}>
                        {r.name}
                      </Lien>
                      <span className="block text-xs text-loam-600">{r.totals}</span>
                    </th>
                    <td className="relative px-3 py-2 text-right align-top tabular-nums text-loam-700">
                      <Valeur value={r.participants} calcul={null} />
                    </td>
                    <td className="relative px-3 py-2 text-right align-top tabular-nums text-feuille-700">
                      <Valeur {...r.revenue_pp} />
                    </td>
                    <td className="relative px-3 py-2 text-right align-top tabular-nums text-danger-700">
                      <Valeur {...r.cost_pp} />
                    </td>
                    <td className={`relative py-2 pl-3 text-right align-top font-bold tabular-nums ${r.margin_pp.negative ? "text-danger-700" : "text-loam-900"}`}>
                      <Valeur value={r.margin_pp.value} calcul={r.margin_pp.calcul} />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>

      <section className={section} aria-labelledby="finances-designs-title" data-testid="finances-design-m2">
        <h2 id="finances-designs-title" className={titre2}>
          {designs.title}
        </h2>
        <p className="mb-0 mt-1 max-w-3xl text-sm leading-relaxed text-loam-600">{designs.hint}</p>
        {designs.rows.length === 0 ? (
          <p className="mb-0 mt-3 text-sm text-loam-600">{designs.none}</p>
        ) : (
          <div role="region" aria-label={`Tableau : ${designs.title}`} tabIndex={0} className={`relative mt-4 overflow-x-auto ${focus}`}>
            <table className="w-full min-w-[640px] border-collapse text-sm">
              <thead>
                <tr className="border-b border-loam-200 text-left">
                  <th scope="col" className={`sticky left-0 z-[1] bg-white pr-3 ${entete}`}>
                    {designs.columns.project}
                  </th>
                  {(["area", "expenses", "hours", "per_m2"] as const).map((c) => (
                    <th key={c} scope="col" className={`px-3 text-right last:pr-0 ${entete}`}>
                      {designs.columns[c]}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody className="divide-y divide-loam-100">
                {designs.rows.map((r) => (
                  <tr key={r.id} data-testid="finances-design-m2-row">
                    <th scope="row" className="sticky left-0 z-[1] bg-white py-2 pr-3 text-left align-top font-normal">
                      <Lien url={r.url} className={`inline-flex min-h-11 items-center font-semibold text-loam-900 hover:text-brand-700 ${focus}`}>
                        {r.name}
                      </Lien>
                    </th>
                    <td className="px-3 py-2 text-right align-top tabular-nums text-loam-700">{r.area}</td>
                    <td className="px-3 py-2 text-right align-top tabular-nums text-loam-700">{r.expenses}</td>
                    <td className="px-3 py-2 text-right align-top tabular-nums text-loam-700">{r.hours}</td>
                    <td className="relative py-2 pl-3 text-right align-top font-bold tabular-nums text-loam-900">
                      <Valeur {...r.per_m2} />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        {designs.missing && (
          <p className="mb-0 mt-3 rounded-lg bg-humus-50 px-3 py-2 text-sm text-humus-700" data-testid="finances-design-m2-missing">
            {designs.missing}
          </p>
        )}
      </section>

      <section className={section} aria-labelledby="finances-budget-title" data-testid="finances-budget">
        <div className="flex flex-wrap items-center gap-3">
          <h2 id="finances-budget-title" className={titre2}>
            {budget.title}
          </h2>
          <div className="flex-1" />
          {/* L'export reste un fichier rendu par Rails : un lien ordinaire, pas une route de l'écran. */}
          <a href={budget.export_url} download className={`${bouton} border border-brand-200 bg-white text-brand-700 hover:bg-brand-50`} data-testid="finances-budget-export">
            {budget.export}
          </a>
        </div>
        <p className="mb-0 mt-1 max-w-3xl text-sm leading-relaxed text-loam-600">{budget.hint}</p>
        {budget.poles.length === 0 ? (
          <p className="mb-0 mt-3 text-sm text-loam-600">{page.no_data}</p>
        ) : (
          <div className="mt-3 flex flex-col gap-3">
            {budget.poles.map((p) => (
              <details key={p.label} className="group min-w-0 rounded-xl border border-loam-100" data-testid="finances-budget-pole">
                <summary className={`flex min-h-11 cursor-pointer list-none flex-wrap items-center gap-x-4 gap-y-1 rounded-xl px-4 py-3 ${focus}`}>
                  <span aria-hidden="true" className="text-loam-500 transition group-open:rotate-90">
                    ›
                  </span>
                  <span className="font-semibold text-loam-900">{p.label}</span>
                  <span className="flex-1" />
                  <span className="text-sm tabular-nums text-feuille-700">{p.revenues}</span>
                  <span className="text-sm tabular-nums text-danger-700">{p.expenses}</span>
                  <span className={`text-sm font-bold tabular-nums ${p.negative ? "text-danger-700" : "text-loam-900"}`}>{p.result}</span>
                </summary>
                <ul className="m-0 list-none divide-y divide-loam-100 border-t border-loam-100 px-4 py-0">
                  {p.lines.map((l, i) => (
                    <li key={i} className="flex items-baseline gap-3 py-2 text-sm">
                      <span className={`w-20 flex-none text-xs font-semibold uppercase tracking-[0.08em] ${l.kind === "revenue" ? "text-feuille-700" : "text-danger-700"}`}>
                        {l.kind_label}
                      </span>
                      <span className="min-w-0 flex-1 break-words text-loam-800">{l.category}</span>
                      <span className="flex-none font-semibold tabular-nums text-loam-900">{l.amount}</span>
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
