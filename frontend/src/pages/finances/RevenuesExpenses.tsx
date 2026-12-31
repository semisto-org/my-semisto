import { useSearchParams } from "react-router";
import { useFinancesLedger, type FinancesLedger } from "../../api/finances";
import { focus, AppLink } from "../academy/AcademyLayout";
import { FinanceFrame, PeriodTabs, useFinanceLens } from "./FinancesLayout";
import { PopoverCalculation } from "./CalculationPopover";

// « Recettes et dépenses » (v1 `financio/ledger`, ISC-1524 → ISC-1526,
// ISC-1528) : les totaux de la période face à la même période de l'an
// d'avant, « pour 100 € », les catégories (chacune ouvre ses pièces), et les
// prestations à côté des heures, par personne.

const section = "min-w-0 rounded-2xl border border-encre/10 bg-white p-5 sm:p-6";
const title2Class = "m-0 text-lg font-semibold text-encre";
const labelClass = "text-xs font-semibold uppercase tracking-[0.12em] text-texte-discret";

export function RevenuesExpenses() {
  const lens = useFinanceLens();
  const [params] = useSearchParams();
  const query = useFinancesLedger(params, lens === true);
  return (
    <FinanceFrame title="Recettes et dépenses" lens={lens} query={query}>
      {(page) => <Content page={page} />}
    </FinanceFrame>
  );
}

const TONE_TOTAL = { revenues: "text-encre", expenses: "text-encre" } as const;
const SHADES = {
  revenues: ["bg-data-recettes text-white", "bg-data-recettes/60 text-encre", "bg-data-recettes/30 text-encre"],
  expenses: ["bg-data-depenses text-encre", "bg-data-depenses/60 text-encre", "bg-data-depenses/30 text-encre"],
} as const;
const BADGES = {
  revenues: ["bg-data-recettes", "bg-data-recettes/60", "bg-data-recettes/30"],
  expenses: ["bg-data-depenses", "bg-data-depenses/60", "bg-data-depenses/30"],
} as const;
const DELTA_TONES = { good: "text-ton-succes", bad: "text-ton-erreur", neutral: "text-texte-discret" } as const;

function Content({ page }: { page: FinancesLedger }) {
  const { totals, hundred, lines, team } = page;
  if (!totals || !hundred || !lines || !team) return null;
  return (
    <>
      <PeriodTabs periods={page.periods} />

      <div className="grid grid-cols-1 gap-4 md:grid-cols-3" data-testid="finances-totals">
        {totals.map((t) => (
          <div key={t.key} className="flex min-w-0 flex-col gap-1.5 rounded-2xl border border-encre/10 bg-white p-5" data-testid={`finances-total-${t.key}`}>
            <span className={labelClass}>{t.label}</span>
            <div
              className={`text-3xl font-semibold tracking-tight tabular-nums ${
                t.key === "result" ? (t.negative ? "text-ton-erreur" : "text-encre") : TONE_TOTAL[t.key]
              }`}
            >
              <PopoverCalculation calculation={t.calculation} value={t.value} align="left" />
            </div>
            <span className="text-sm leading-snug text-texte-discret">{t.sub}</span>
          </div>
        ))}
      </div>

      <section className={`${section} flex flex-col gap-6`} data-testid="finances-hundred">
        {hundred.map((h) => (
          <div key={h.key}>
            <h2 className={title2Class}>{h.title}</h2>
            {h.parts.length > 0 ? (
              <>
                <div
                  className="mt-3 flex h-11 gap-0.5 overflow-hidden rounded-lg"
                  role="img"
                  aria-label={h.parts.map((p) => `${p.label} ${p.share} €`).join(", ")}
                >
                  {h.parts.map((p, i) => (
                    <div
                      key={p.label}
                      className={`flex min-w-0 items-center overflow-hidden whitespace-nowrap px-2.5 text-sm font-bold ${
                        p.unclassified ? "bg-data-prevu text-encre" : SHADES[h.key][i % 3]
                      }`}
                      style={{ flex: `${p.share} 1 0%` }}
                    >
                      {/* Too narrow for its figure: the legend below gives it. */}
                      {p.share >= 12 && `${p.share} €`}
                    </div>
                  ))}
                </div>
                <ul aria-hidden="true" className="m-0 mt-2.5 flex list-none flex-wrap gap-x-5 gap-y-1.5 p-0">
                  {h.parts.map((p, i) => (
                    <li key={p.label} className="inline-flex items-center gap-1.5 text-sm text-encre-douce">
                      <span className={`h-2.5 w-2.5 rounded-sm ${p.unclassified ? "bg-data-prevu" : BADGES[h.key][i % 3]}`} />
                      {p.label} <span className="text-texte-discret">{p.share} €</span>
                    </li>
                  ))}
                </ul>
              </>
            ) : (
              <p className="mb-0 mt-2 text-sm text-texte-discret">{h.empty}</p>
            )}
          </div>
        ))}
      </section>

      <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
        {lines.map((l) => (
          <Categories key={l.key} rows={l} />
        ))}
      </div>

      <Team team={team} />
    </>
  );
}

function Categories({ rows: rows }: { rows: NonNullable<FinancesLedger["lines"]>[number] }) {
  const id = `finances-lines-${rows.key}-title`;
  const bar = rows.key === "revenues" ? "bg-data-recettes" : "bg-data-depenses ring-1 ring-encre";
  return (
    <section className={section} aria-labelledby={id} data-testid={`finances-lines-${rows.key}`}>
      <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1">
        <h2 id={id} className={title2Class}>
          {rows.title}
        </h2>
        <div className="flex-1" />
        <span aria-hidden="true" className="inline-flex items-center gap-1.5 text-xs text-texte-discret">
          <span className="h-1 w-4 rounded bg-piste-switch" />
          {rows.previous}
        </span>
      </div>
      <ul className="m-0 mt-4 flex list-none flex-col gap-2 p-0">
        {rows.items.map((item) => (
          <li key={item.label}>
            <div className="flex items-center gap-3 text-sm">
              <AppLink url={item.url} className={`inline-flex min-h-11 min-w-11 items-center truncate font-medium text-encre hover:text-prune ${focus}`}>
                {item.label}
              </AppLink>
              <div className="flex-1" />
              {item.delta && (
                <span className={`text-xs font-semibold ${DELTA_TONES[item.delta_tone ?? "neutral"]}`}>
                  {item.delta}
                  <span className="sr-only"> par rapport à la même période l'an dernier</span>
                </span>
              )}
              <span className="w-24 flex-none text-right font-semibold tabular-nums text-encre">
                <PopoverCalculation calculation={item.calculation} value={item.value} />
              </span>
            </div>
            <div aria-hidden="true" className="relative h-3">
              <div className={`absolute left-0 top-0 h-2 rounded ${item.unclassified ? "bg-data-prevu" : bar}`} style={{ width: `${item.bar}%` }} />
              <div className="absolute left-0 top-2.5 h-0.5 rounded bg-piste-switch" style={{ width: `${item.previous_bar}%` }} />
            </div>
          </li>
        ))}
      </ul>
      {rows.coverage && <p className="mb-0 mt-3 rounded-lg bg-tuile-ble px-3 py-2 text-sm leading-snug text-ton-attention">{rows.coverage}</p>}
      <AppLink url={rows.all_records_url} className={`mt-2 inline-flex min-h-11 items-center text-sm font-semibold text-prune hover:text-encre ${focus}`}>
        {rows.all_records}
      </AppLink>
    </section>
  );
}

function Team({ team }: { team: NonNullable<FinancesLedger["team"]> }) {
  return (
    <section className={section} aria-labelledby="finances-team-title" data-testid="finances-team">
      <h2 id="finances-team-title" className={title2Class}>
        {team.title}
      </h2>
      <p className="mb-0 mt-1 max-w-3xl text-sm leading-relaxed text-texte-discret">{team.hint}</p>
      {team.rows.length > 0 ? (
        <div role="region" aria-label={`Tableau : ${team.title}`} tabIndex={0} className={`relative mt-4 overflow-x-auto ${focus}`}>
          <table className="w-full min-w-[560px] border-collapse text-sm">
            <thead>
              <tr className="border-b border-encre/7 text-left text-xs font-bold uppercase tracking-[0.1em] text-texte-discret">
                <th scope="col" className="sticky left-0 z-[1] bg-white py-2 pr-3">
                  {team.columns.person}
                </th>
                <th scope="col" className="px-3 py-2 text-right">
                  {team.columns.paid}
                </th>
                <th scope="col" className="px-3 py-2 text-right">
                  {team.columns.billable}
                </th>
                <th scope="col" className="py-2 pl-3 text-right">
                  {team.columns.semos}
                </th>
              </tr>
            </thead>
            <tbody className="divide-y divide-encre/7">
              {team.rows.map((r) => (
                <tr key={r.name} data-testid="finances-team-row">
                  <th scope="row" className="sticky left-0 z-[1] w-36 bg-white py-1 pr-3 text-left font-medium text-encre sm:w-auto">
                    {r.name}
                    {!r.member && <span className="ml-2 text-xs font-normal text-texte-discret">{team.not_member}</span>}
                  </th>
                  <td className={`px-3 py-1 text-right tabular-nums ${r.paid_calculation ? "font-semibold text-encre" : "text-texte-discret"}`}>
                    <PopoverCalculation calculation={r.paid_calculation} value={r.paid} />
                  </td>
                  <td className="px-3 py-1 text-right tabular-nums text-encre-douce">{r.billable}</td>
                  <td className="py-1 pl-3 text-right tabular-nums text-ton-attention">{r.semos}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : (
        <p className="mb-0 mt-3 text-sm text-texte-discret">{team.empty}</p>
      )}
    </section>
  );
}
