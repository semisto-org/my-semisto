import { useSearchParams } from "react-router";
import { useFinancesOverview, type FinancesOverview, type Verdict } from "../../api/finances";
import { focus, AppLink } from "../academy/AcademyLayout";
import { FinanceFrame, useFinanceLens } from "./FinancesLayout";
import { PopoverCalculation } from "./CalculationPopover";

// « En bref » (v1 `financio/home`, ISC-1516 → ISC-1520) : où en est-on ? Le
// verdict, les quatre chiffres clés et leur détail, la trésorerie sur 12 mois
// et les 3 prochains, ce qui a bougé, les recettes et dépenses mois par mois,
// et ce qui dit si l'on peut se fier aux chiffres.

const TONES: Record<Verdict, string> = {
  ok: "border-ton-succes/20 bg-tuile-pousse text-ton-succes",
  watch: "border-ton-attention/20 bg-tuile-ble text-ton-attention",
  tight: "border-alerte/20 bg-tuile-rose text-ton-erreur",
  unknown: "border-encre/10 bg-fond-vide text-encre-douce",
};
const POINTS: Record<Verdict, string> = { ok: "bg-ton-succes", watch: "bg-point-miel ring-[1.5px] ring-encre", tight: "bg-alerte", unknown: "bg-piste-switch" };

const tileClass = "flex min-w-0 flex-col gap-1.5 rounded-carte px-[18px] py-4 nth-[4n+1]:bg-tuile-lavande nth-[4n+2]:bg-tuile-ble nth-[4n+3]:bg-tuile-rose nth-[4n+4]:bg-tuile-pousse";
const labelClass = "text-xs font-semibold uppercase tracking-[0.12em] text-texte-discret";
const section = "min-w-0 rounded-2xl border border-encre/10 bg-white p-5 sm:p-6";

export function InBrief() {
  const lens = useFinanceLens();
  const [params] = useSearchParams();
  const query = useFinancesOverview(params.get("structure_id"), lens === true);
  return (
    <FinanceFrame titre="Où en est-on ?" lentille={lens} query={query}>
      {(page) => <Content page={page} />}
    </FinanceFrame>
  );
}

function Content({ page }: { page: FinancesOverview }) {
  const { verdict, kpis, chart, moves, bars, trust } = page;
  if (!verdict || !kpis || !chart || !moves || !bars || !trust) return null;
  return (
    <>
      <section className={`flex items-start gap-4 rounded-2xl border px-5 py-5 sm:px-6 ${TONES[verdict.key]}`} data-testid="finances-verdict" data-verdict={verdict.key}>
        <span aria-hidden="true" className={`mt-1.5 h-3.5 w-3.5 flex-none rounded-full ${POINTS[verdict.key]}`} />
        <div className="min-w-0">
          <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1">
            <h2 className="m-0 text-2xl font-semibold tracking-tight">{verdict.title}</h2>
            <span className="text-xs font-bold uppercase tracking-[0.12em]">{verdict.chip}</span>
          </div>
          <p className="mb-0 mt-1.5 max-w-3xl text-base leading-relaxed text-encre">{verdict.text}</p>
          {verdict.consolidated && <p className="mb-0 mt-2 text-sm text-texte-discret">{verdict.consolidated}</p>}
        </div>
      </section>

      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <div className={tileClass} data-testid="kpi-available">
          <span className={labelClass}>{kpis.available.label}</span>
          <div className="text-3xl font-semibold tracking-tight tabular-nums text-encre">
            <PopoverCalculation calcul={kpis.available.calcul} value={kpis.available.value} align="left" />
          </div>
          {kpis.available.sub && <span className="text-sm leading-snug text-texte-discret">{kpis.available.sub}</span>}
        </div>

        <div className={tileClass} data-testid="kpi-autonomy">
          <span className={labelClass}>{kpis.autonomy.label}</span>
          <div className="text-3xl font-semibold tracking-tight tabular-nums text-encre">
            <PopoverCalculation calcul={kpis.autonomy.calcul} value={kpis.autonomy.value} align="left" />
          </div>
          {kpis.autonomy.gauge && (
            <div className="relative mt-1 h-2 rounded-full bg-tuile-lavande" aria-hidden="true">
              <div className={`absolute inset-y-0 left-0 rounded-full ${POINTS[kpis.autonomy.gauge.verdict]}`} style={{ width: `${kpis.autonomy.gauge.fill}%` }} />
              <div className="absolute -top-1 h-4 w-0.5 bg-alerte" style={{ left: `${kpis.autonomy.gauge.mark}%` }} />
            </div>
          )}
          {kpis.autonomy.sub && <span className="text-sm leading-snug text-texte-discret">{kpis.autonomy.sub}</span>}
        </div>

        <div className={tileClass} data-testid="kpi-result">
          <span className={labelClass}>{kpis.result.label}</span>
          <div className={`text-3xl font-semibold tracking-tight tabular-nums ${kpis.result.negative ? "text-ton-erreur" : "text-encre"}`}>
            <PopoverCalculation calcul={kpis.result.calcul} value={kpis.result.value} align="left" />
          </div>
          {kpis.result.sub && <span className="text-sm leading-snug text-texte-discret">{kpis.result.sub}</span>}
        </div>

        <div className={tileClass} data-testid="kpi-outstanding">
          <span className={labelClass}>{kpis.outstanding.label}</span>
          {[
            { k: kpis.outstanding.to_collect, ton: "text-encre" },
            { k: kpis.outstanding.to_pay, ton: "text-ton-erreur" },
          ].map(({ k, ton: your }) => (
            <div key={k.label} className="flex flex-wrap items-baseline justify-between gap-x-2">
              <span className="text-sm text-texte-discret">{k.label}</span>
              <div className={`text-xl font-semibold tabular-nums ${your}`}>
                <PopoverCalculation calcul={k.calcul} value={k.value} />
              </div>
            </div>
          ))}
          <span className={`text-sm leading-snug ${kpis.outstanding.late ? "text-ton-attention" : "text-texte-discret"}`}>{kpis.outstanding.late_text}</span>
        </div>
      </div>

      <Curve chart={chart} />

      <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
        <section className={section} aria-labelledby="finances-moves-title" data-testid="finances-moves">
          <h2 id="finances-moves-title" className="m-0 text-lg font-semibold text-encre">
            {moves.title}
          </h2>
          {moves.items.length > 0 ? (
            <ul className="m-0 mt-3 list-none divide-y divide-encre/7 p-0">
              {moves.items.map((m, i) => (
                <li key={i} className="flex items-baseline gap-4 py-2.5">
                  <span className={`w-24 flex-none text-right font-semibold tabular-nums sm:w-28 ${m.positive ? "text-encre" : "text-ton-erreur"}`}>{m.amount}</span>
                  <span className="min-w-0 break-words text-sm leading-snug text-encre">{m.label}</span>
                </li>
              ))}
            </ul>
          ) : (
            <p className="mb-0 mt-3 text-sm text-texte-discret">{moves.empty}</p>
          )}
          <AppLink url={moves.more_url} className={`mt-2 inline-flex min-h-11 items-center text-sm font-semibold text-prune hover:text-encre ${focus}`}>
            {moves.more}
          </AppLink>
        </section>

        <Bars bars={bars} />
      </div>

      <section className="rounded-2xl border border-prune/15 bg-tuile-lavande p-5 sm:p-6" aria-labelledby="finances-trust-title" data-testid="finances-trust">
        <div className="flex flex-wrap items-center gap-3">
          <h2 id="finances-trust-title" className="m-0 text-base font-semibold text-encre">
            {trust.title}
          </h2>
          <div className="flex-1" />
          <AppLink url={trust.method_url} className={`inline-flex min-h-11 items-center text-sm font-semibold text-prune hover:text-encre ${focus}`}>
            {trust.method}
          </AppLink>
        </div>
        <dl className="m-0 mt-4 grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
          {trust.items.map((item) => (
            <div key={item.label} className="flex flex-col-reverse">
              <dt className="text-sm text-encre-douce">{item.label}</dt>
              <dd className="m-0 text-2xl font-semibold tabular-nums text-encre">{item.value}</dd>
            </div>
          ))}
        </dl>
      </section>
    </>
  );
}

// La courbe, dessinée d'après la géométrie que calcule le serveur (la même que la v1).
function Curve({ chart }: { chart: NonNullable<FinancesOverview["chart"]> }) {
  return (
    <section className={section} aria-labelledby="finances-chart-title" data-testid="finances-treasury-chart">
      <div className="flex flex-wrap items-center gap-x-5 gap-y-2">
        <h2 id="finances-chart-title" className="m-0 text-lg font-semibold text-encre">
          {chart.title}
        </h2>
        <div className="flex-1" />
        <span className="inline-flex items-center gap-2 text-sm text-texte-discret">
          <span aria-hidden="true" className="h-0.5 w-5 rounded bg-encre" />
          {chart.real}
        </span>
        <span className="inline-flex items-center gap-2 text-sm text-texte-discret">
          <span aria-hidden="true" className="w-5 border-t-2 border-dashed border-prune/50" />
          {chart.projected}
        </span>
        {chart.threshold && (
          <span className="inline-flex items-center gap-2 text-sm text-texte-discret">
            <span aria-hidden="true" className="w-5 border-t-2 border-dashed border-alerte" />
            {chart.threshold}
          </span>
        )}
      </div>
      <svg viewBox={`-10 -10 ${chart.width + 20} ${chart.height + 44}`} className="mt-5 h-auto w-full" role="img" aria-label={chart.aria}>
        <rect x={chart.projection_x} y={0} width={chart.width - chart.projection_x} height={chart.height} className="fill-tuile-lavande" />
        <line x1={0} x2={chart.width} y1={chart.zero_y} y2={chart.zero_y} className="stroke-encre/15" strokeWidth={1} />
        {chart.area && <path d={chart.area} className="fill-prune/10" />}
        {chart.threshold_y !== null && (
          <line x1={0} x2={chart.width} y1={chart.threshold_y} y2={chart.threshold_y} className="stroke-alerte" strokeWidth={1.5} strokeDasharray="5 5" />
        )}
        {chart.line && <path d={chart.line} fill="none" className="stroke-prune" strokeWidth={2.5} strokeLinejoin="round" strokeLinecap="round" />}
        {chart.projection && <path d={chart.projection} fill="none" className="stroke-prune" strokeWidth={2.5} strokeDasharray="7 6" strokeLinecap="round" />}
        {chart.now && <circle cx={chart.now.x} cy={chart.now.y} r={5} className="fill-prune stroke-white" strokeWidth={2} />}
        {chart.labels.map((label, i) => (
          <text key={i} x={label.x} y={chart.height + 26} textAnchor="middle" fontSize={13} className={label.projected ? "fill-prune" : "fill-texte-discret"}>
            {label.label}
          </text>
        ))}
      </svg>
    </section>
  );
}

// Les barres : chaque mois se dit en entier aux lecteurs d'écran (la bulle de la v1).
function Bars({ bars }: { bars: NonNullable<FinancesOverview["bars"]> }) {
  return (
    <section className={section} aria-labelledby="finances-bars-title" data-testid="finances-bars">
      <div className="flex flex-wrap items-center gap-x-4 gap-y-1">
        <h2 id="finances-bars-title" className="m-0 text-lg font-semibold text-encre">
          {bars.title}
        </h2>
        <div className="flex-1" />
        <span className="inline-flex items-center gap-1.5 text-sm text-texte-discret">
          <span aria-hidden="true" className="h-2.5 w-2.5 rounded-sm bg-data-recettes" />
          {bars.revenues}
        </span>
        <span className="inline-flex items-center gap-1.5 text-sm text-texte-discret">
          <span aria-hidden="true" className="h-2.5 w-2.5 rounded-sm bg-data-depenses ring-1 ring-encre" />
          {bars.expenses}
        </span>
      </div>
      <ul className="m-0 mt-4 flex h-44 list-none items-end gap-1 border-b border-encre/10 p-0 sm:gap-2">
        {bars.items.map((bar, i) => (
          <li key={i} className="flex h-full min-w-0 flex-1 items-end justify-center gap-0.5" title={bar.tip}>
            <span className="sr-only">{bar.tip}</span>
            <span aria-hidden="true" className="w-2 rounded-t bg-data-recettes sm:w-3" style={{ height: bar.revenues_px }} />
            <span aria-hidden="true" className="w-2 rounded-t bg-data-depenses ring-1 ring-encre sm:w-3" style={{ height: bar.expenses_px }} />
          </li>
        ))}
      </ul>
      <div aria-hidden="true" className="mt-1.5 flex gap-1 sm:gap-2">
        {bars.items.map((bar, i) => (
          // Sur un téléphone, un mois sur deux, compté depuis le dernier (le plus
          // récent se lit toujours) : chaque libellé prend la place de deux
          // colonnes et s'aligne au bord droit de la sienne, un mot de quatre
          // lettres ne déborde plus. Un premier mois resté seul se tait.
          <span
            key={i}
            className="min-w-0 flex-1 text-center text-xs text-texte-discret max-sm:flex-[2] max-sm:text-right max-sm:[&:nth-last-child(even)]:hidden max-sm:[&:first-child:nth-last-child(odd)]:invisible max-sm:[&:first-child:nth-last-child(odd)]:flex-1"
          >
            {bar.month}
          </span>
        ))}
      </div>
    </section>
  );
}
