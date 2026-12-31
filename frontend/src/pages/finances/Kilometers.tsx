import { useSearchParams } from "react-router";
import { useFinancesMileage, type FinancesMileage } from "../../api/finances";
import { focus } from "../academy/AcademyLayout";
import { FinanceFrame, PeriodTabs, useFinanceLens } from "./FinancesLayout";
import { PopoverCalculation } from "./CalculationPopover";

// « Nos kilomètres » (v1 `financio/mileage`, ISC-1537 → ISC-1541) : les km des
// missions du hub, par mois et par pôle, par mission, par personne, et les
// jours où plusieurs voitures sont allées au même endroit.

const section = "min-w-0 rounded-2xl border border-encre/10 bg-white p-5 sm:p-6";
const title2Class = "m-0 text-lg font-semibold text-encre";
const headerClass = "py-2 text-xs font-semibold uppercase tracking-[0.1em] text-texte-discret";
const TONES = { plus: "text-ton-succes", minus: "text-ton-erreur" } as const;
// Sans pôle : la couleur du design system, pas une couleur de pôle.
const WITHOUT_POLE = "var(--color-data-prevu)";

export function Kilometers() {
  const lens = useFinanceLens();
  const [params] = useSearchParams();
  const query = useFinancesMileage(params, lens === true);
  return (
    <FinanceFrame title="Nos kilomètres" lens={lens} query={query} sameEmpty>
      {(page) => <Content page={page} />}
    </FinanceFrame>
  );
}

function Content({ page }: { page: FinancesMileage }) {
  const { kpis, months, missions, drivers, shared } = page;
  return (
    <>
      <PeriodTabs periods={page.periods} />
      {page.empty || !kpis || !months || !missions || !drivers || !shared ? (
        <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret" data-testid="finances-km-empty">
          {page.empty}
        </p>
      ) : (
        <>
          <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
            {kpis.map((k) => (
              <div key={k.key} className="flex min-w-0 flex-col gap-1.5 rounded-2xl border border-encre/10 bg-white p-5" data-testid={`finances-km-${k.key}`}>
                <span className="text-xs font-semibold uppercase tracking-[0.12em] text-texte-discret">{k.label}</span>
                <span className={`text-3xl font-semibold tracking-tight tabular-nums ${k.tone ? TONES[k.tone] : "text-encre"}`}>
                  <PopoverCalculation calculation={k.calculation} value={k.value} align="left" />
                </span>
                <span className="text-sm leading-snug text-texte-discret">{k.sub}</span>
              </div>
            ))}
          </div>

          <Month months={months} />

          <section className={section} aria-labelledby="finances-km-missions-title" data-testid="finances-km-missions">
            <h2 id="finances-km-missions-title" className={title2Class}>
              {missions.title}
            </h2>
            <div role="region" aria-label={`Tableau : ${missions.title}`} tabIndex={0} className={`relative mt-4 overflow-x-auto ${focus}`}>
              <table className="w-full min-w-[720px] border-collapse text-sm">
                <thead>
                  <tr className="border-b border-encre/10 text-left">
                    <th scope="col" className={`sticky left-0 z-[1] bg-white pr-3 ${headerClass}`}>
                      {missions.columns.mission}
                    </th>
                    <th scope="col" className={`px-3 ${headerClass}`}>
                      {missions.columns.pole}
                    </th>
                    {(["km", "trips", "per_trip", "hours"] as const).map((c) => (
                      <th key={c} scope="col" className={`px-3 text-right ${headerClass}`}>
                        {missions.columns[c]}
                      </th>
                    ))}
                    <th scope="col" className={`pl-3 ${headerClass}`}>
                      {missions.columns.per_hour}
                    </th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-encre/7">
                  {missions.rows.map((m, i) => (
                    <tr key={i} data-testid="finances-km-mission">
                      <th scope="row" className="sticky left-0 z-[1] bg-white py-2.5 pr-3 text-left font-semibold text-encre">
                        {m.name}
                      </th>
                      <td className="px-3 py-2.5 text-encre-douce">{m.pole}</td>
                      <td className="px-3 py-2.5 text-right font-semibold tabular-nums text-encre">{m.km}</td>
                      <td className="px-3 py-2.5 text-right tabular-nums text-encre-douce">{m.trips}</td>
                      <td className="px-3 py-2.5 text-right tabular-nums text-encre-douce">{m.per_trip}</td>
                      <td className="px-3 py-2.5 text-right tabular-nums text-encre-douce">{m.hours}</td>
                      <td className="py-2.5 pl-3">
                        {m.per_hour ? (
                          <div className="flex items-center gap-2">
                            <div aria-hidden="true" className="h-2 flex-1 overflow-hidden rounded-full bg-tuile-lavande">
                              <div className="h-2 bg-data-recettes" style={{ width: `${m.per_hour_bar}%` }} />
                            </div>
                            <span className="w-14 text-right text-sm font-bold tabular-nums text-encre">{m.per_hour}</span>
                          </div>
                        ) : (
                          <span className="text-xs text-texte-discret">{missions.no_hours}</span>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </section>

          <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
            <section className={section} aria-labelledby="finances-km-drivers-title" data-testid="finances-km-drivers">
              <div className="flex flex-wrap items-baseline gap-x-3">
                <h2 id="finances-km-drivers-title" className={title2Class}>
                  {drivers.title}
                </h2>
                <div className="flex-1" />
                <span className="text-sm text-texte-discret">{drivers.rate}</span>
              </div>
              <ul className="m-0 mt-4 flex list-none flex-col gap-3 p-0">
                {drivers.items.map((d, i) => (
                  <li key={i}>
                    <div className="flex flex-wrap items-baseline gap-x-2 text-sm">
                      <span className="font-semibold text-encre">{d.name}</span>
                      <span className="text-texte-discret">{d.trips}</span>
                      <span className="flex-1" />
                      <span className="font-semibold tabular-nums text-encre">{d.km}</span>
                      <span className="w-20 text-right tabular-nums text-texte-discret">{d.amount}</span>
                    </div>
                    <div aria-hidden="true" className="mt-1 h-1.5 rounded-full bg-data-recettes" style={{ width: `${d.bar}%` }} />
                  </li>
                ))}
              </ul>
              <p className="mb-0 mt-4 text-sm leading-relaxed text-texte-discret">{drivers.hint}</p>
            </section>

            <section className={section} aria-labelledby="finances-km-shared-title" data-testid="finances-km-shared-days">
              <h2 id="finances-km-shared-title" className={title2Class}>
                {shared.title}
              </h2>
              <p className="mb-0 mt-1 text-sm leading-relaxed text-texte-discret">{shared.hint}</p>
              {shared.items.length > 0 && (
                <table className="mt-3 w-full border-collapse text-sm">
                  <thead>
                    <tr className="border-b border-encre/10 text-left">
                      <th scope="col" className={`pr-2 ${headerClass}`}>
                        {shared.columns.day}
                      </th>
                      <th scope="col" className={`px-2 ${headerClass}`}>
                        {shared.columns.mission}
                      </th>
                      <th scope="col" className={`pl-2 text-right ${headerClass}`}>
                        {shared.columns.avoidable}
                      </th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-encre/7">
                    {shared.items.map((d, i) => (
                      <tr key={i} data-testid="finances-km-shared-day">
                        <td className="whitespace-nowrap py-2 pr-2 align-top text-texte-discret">{d.day}</td>
                        <th scope="row" className="px-2 py-2 text-left align-top font-normal">
                          <span className="block text-encre">{d.mission}</span>
                          <span className="block text-xs text-texte-discret">{d.cars}</span>
                        </th>
                        <td className="whitespace-nowrap py-2 pl-2 text-right align-top font-bold tabular-nums text-ton-succes">{d.avoidable}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              )}
            </section>
          </div>

          {page.coverage && <p className="m-0 rounded-lg bg-tuile-ble px-3 py-2 text-sm leading-snug text-ton-attention">{page.coverage}</p>}
        </>
      )}
    </>
  );
}

// Les km par mois, empilés par pôle : chaque mois se lit (nom, total, km par
// heure), les barres sont décoratives et la légende dit les couleurs.
function Month({ months }: { months: NonNullable<FinancesMileage["months"]> }) {
  const width = months.items.length * 52;
  return (
    <section className={section} aria-labelledby="finances-km-months-title" data-testid="finances-km-months">
      <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        <h2 id="finances-km-months-title" className={title2Class}>
          {months.title}
        </h2>
        <div className="flex-1" />
        <ul className="m-0 flex list-none flex-wrap gap-x-4 gap-y-1 p-0" aria-label="Légende">
          {months.legend.map((l) => (
            <li key={l.label} className="inline-flex items-center gap-1.5 text-xs text-texte-discret">
              <span aria-hidden="true" className="h-2.5 w-2.5 rounded-sm" style={{ background: l.color ?? WITHOUT_POLE }} />
              {l.label}
            </li>
          ))}
        </ul>
      </div>
      <div role="region" aria-label={`Graphique : ${months.title}`} tabIndex={0} className={`relative mt-4 overflow-x-auto ${focus}`}>
        <ol className="m-0 flex list-none gap-3 p-0" style={{ minWidth: width }}>
          {months.items.map((m) => (
            <li key={m.label} className="flex min-w-0 flex-1 flex-col items-center" data-testid="finances-km-month">
              <span className="sr-only">
                {m.label} : {m.km ?? "0 km"}
                {m.per_hour ? `, ${m.per_hour}` : ""}
              </span>
              <div aria-hidden="true" className="flex h-48 w-full flex-col items-center justify-end gap-1 border-b border-encre/10">
                <span className="text-xs font-semibold tabular-nums text-encre">{m.km ?? ""}</span>
                <div className="flex w-full max-w-14 flex-col overflow-hidden rounded-t">
                  {m.parts.map((p) => (
                    <div key={p.label} style={{ height: p.height, background: p.color ?? WITHOUT_POLE }} />
                  ))}
                </div>
              </div>
              <span aria-hidden="true" className="mt-1.5 text-xs font-semibold text-encre-douce">
                {m.month}
              </span>
              <span aria-hidden="true" className="text-xs tabular-nums text-texte-discret">
                {m.per_hour ?? ""}
              </span>
            </li>
          ))}
        </ol>
      </div>
      <p className="mb-0 mt-4 max-w-3xl text-sm leading-relaxed text-texte-discret">{months.hint}</p>
    </section>
  );
}
