import { useId, useState } from "react";
import { useSearchParams } from "react-router";
import { useFinancesDecided, type FinancesDecided } from "../../api/finances";
import { button as buttonClass, focus, AppLink } from "../academy/AcademyLayout";
import { FinanceFrame, useFinanceLens } from "./FinancesLayout";

// « Décider ensemble » (v1 `financio/decide`, ISC-1542 → ISC-1546) : les
// signaux recalculés à chaque affichage, le brouillon « Et si… ? » et les
// gestes. Le brouillon se calcule ici, dans le navigateur, comme en v1 : une
// dépense et une recette posées le mois prochain se reportent sur les mois
// suivants. Rien n'est enregistré.

const section = "min-w-0 rounded-2xl border border-encre/10 bg-white p-5 sm:p-6";
const title2Class = "m-0 text-lg font-semibold text-encre";
const LEVELS = { watch: "bg-tuile-ble text-ton-attention", act: "bg-tuile-rose text-ton-erreur", follow: "bg-tuile-lavande text-prune" } as const;

// Les euros arrondis, comme le brouillon v1 (« 12 300 € »).
export function euros(cents: number) {
  return `${Math.round(cents / 100)
    .toLocaleString("fr-BE")
    .replace(/[  ]/g, " ")} €`;
}

export function Decide() {
  const lens = useFinanceLens();
  const [params] = useSearchParams();
  const query = useFinancesDecided(params.get("structure_id"), lens === true);
  return (
    <FinanceFrame titre="Décider ensemble" lentille={lens} query={query} sameEmpty>
      {(page) => <Content page={page} />}
    </FinanceFrame>
  );
}

function Content({ page }: { page: FinancesDecided }) {
  const { signals, simulator, actions } = page;
  return (
    <>
      <section aria-labelledby="finances-signals-title" className="flex min-w-0 flex-col gap-3" data-testid="finances-signals">
        <h2 id="finances-signals-title" className={title2Class}>
          {signals.title}
        </h2>
        {signals.items.length === 0 ? (
          <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">{signals.none}</p>
        ) : (
          <div className="grid grid-cols-1 gap-4 md:grid-cols-2">
            {signals.items.map((s) => (
              <article
                key={s.key}
                aria-labelledby={`finances-signal-${s.key}`}
                className="flex min-w-0 flex-col gap-2.5 rounded-2xl border border-encre/10 bg-white p-5"
                data-testid={`finances-signal-${s.key}`}
              >
                <span className={`self-start rounded-md px-2 py-1 text-xs font-bold uppercase tracking-[0.1em] ${LEVELS[s.level]}`}>{s.level_label}</span>
                <h3 id={`finances-signal-${s.key}`} className="m-0 text-lg font-semibold leading-snug text-encre">
                  {s.title}
                </h3>
                {s.body && <p className="m-0 text-sm leading-relaxed text-encre-douce">{s.body}</p>}
                {s.items.length > 0 && (
                  <ul className="m-0 flex list-none flex-col gap-1 p-0 text-sm text-encre-douce">
                    {s.items.map((item, i) => (
                      <li key={i} className="break-words">
                        {item.label} · {item.days} · <strong className="tabular-nums">{item.amount}</strong>
                      </li>
                    ))}
                  </ul>
                )}
                <ul className="m-0 flex list-none flex-col gap-1 p-0 text-sm text-encre">
                  {s.moves.map((m) => (
                    <li key={m.label}>
                      <span aria-hidden="true">→ </span>
                      {m.url ? (
                        <AppLink url={m.url} className={`inline-flex min-h-11 items-center font-semibold text-prune hover:text-encre ${focus}`}>
                          {m.label}
                        </AppLink>
                      ) : (
                        m.label
                      )}
                    </li>
                  ))}
                </ul>
              </article>
            ))}
          </div>
        )}
      </section>

      {simulator && <Draft simulator={simulator} />}

      <section
        aria-labelledby="finances-decide-actions-title"
        className="flex min-w-0 flex-col gap-4 rounded-2xl border border-prune/15 bg-tuile-lavande p-5 sm:flex-row sm:items-center sm:p-6"
        data-testid="finances-decide-actions"
      >
        <div className="min-w-0 flex-1">
          <h2 id="finances-decide-actions-title" className="m-0 text-base font-semibold text-encre">
            {actions.title}
          </h2>
          <p className="mb-0 mt-1 text-sm leading-relaxed text-encre-douce">{actions.body}</p>
        </div>
        <div className="flex flex-none flex-wrap gap-2">
          <AppLink url={actions.planned_url} className={`${buttonClass} border border-prune/20 bg-white text-prune hover:bg-tuile-lavande`}>
            {actions.planned}
          </AppLink>
          {actions.ask_url && (
            <AppLink url={actions.ask_url} className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}>
              {actions.ask}
            </AppLink>
          )}
        </div>
      </section>
    </>
  );
}

// « Et si… ? » : la marge avant le seuil, mois le plus bas de la projection.
function Draft({ simulator: s }: { simulator: NonNullable<FinancesDecided["simulator"]> }) {
  const id = useId();
  const [expense, setExpense] = useState(0);
  const [revenue, setRevenue] = useState(0);
  const ends = s.months.map((m) => m.end_cents - expense + revenue);
  const bottom = Math.min(...ends);
  const month = s.months[ends.indexOf(bottom)]?.label ?? "";
  const margin = bottom - s.threshold_cents;
  const ok = margin >= 0;
  const text = (ok ? s.ok : s.below).replace("%{month}", month).replace("%{amount}", euros(Math.abs(margin)));
  const scale = Math.max(...ends, s.threshold_cents, 1) * 1.1;
  const height = (cents: number) => Math.max(Math.round((Math.max(cents, 0) / scale) * 200), 2);

  const cursor = (key: "spend" | "extra", value: number, change: (v: number) => void, max: number, label: string, help: string) => (
    <div className="flex flex-col gap-2">
      <label htmlFor={`${id}-${key}`} className="flex justify-between gap-3 text-sm font-semibold text-encre">
        <span>{label}</span>
        <span className="flex-none tabular-nums" aria-hidden="true">
          {euros(value)}
        </span>
      </label>
      <input
        id={`${id}-${key}`}
        type="range"
        min={0}
        max={max / 100}
        step={s.step_cents / 100}
        value={value / 100}
        aria-valuetext={euros(value)}
        aria-describedby={`${id}-${key}-aide`}
        onChange={(e) => change(Number(e.target.value) * 100)}
        className={`h-11 w-full accent-prune ${focus}`}
        data-testid={`finances-simulator-${key}`}
      />
      <span id={`${id}-${key}-aide`} className="text-xs leading-snug text-texte-discret">
        {help}
      </span>
    </div>
  );

  return (
    <section className={section} aria-labelledby={`${id}-titre`} data-testid="finances-simulator">
      <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1">
        <h2 id={`${id}-titre`} className="m-0 text-xl font-semibold text-encre">
          {s.title}
        </h2>
        <span className="text-sm text-texte-discret">{s.hint}</span>
      </div>
      <div className="mt-5 grid grid-cols-1 gap-8 lg:grid-cols-[minmax(0,26rem)_minmax(0,1fr)]">
        <div className="flex min-w-0 flex-col gap-6">
          {cursor("spend", expense, setExpense, s.spend_max_cents, s.spend, s.spend_hint)}
          {cursor("extra", revenue, setRevenue, s.extra_max_cents, s.extra, s.extra_hint)}
          <div
            className={`rounded-xl border p-4 ${ok ? "border-ton-succes/20 bg-tuile-pousse" : "border-alerte/20 bg-tuile-rose"}`}
            data-state={ok ? "ok" : "below"}
            data-testid="finances-simulator-margin"
          >
            <span id={`${id}-marge`} className="text-xs font-bold uppercase tracking-[0.1em] text-encre-douce">
              {s.margin}
            </span>
            <output htmlFor={`${id}-spend ${id}-extra`} aria-labelledby={`${id}-marge`} className="mt-1 block text-3xl font-semibold tabular-nums text-encre">
              {ok ? "+" : "−"}
              {euros(Math.abs(margin))}
            </output>
            <p className="mb-0 mt-1 text-sm leading-relaxed text-encre" data-testid="finances-simulator-text">
              {text}
            </p>
          </div>
        </div>
        <div className="min-w-0">
          <div className="relative">
            <div
              aria-hidden="true"
              className="pointer-events-none absolute inset-x-0 border-t-2 border-dashed border-alerte"
              style={{ bottom: Math.round((s.threshold_cents / scale) * 200) }}
            />
            <ul className="m-0 flex list-none items-end gap-3 border-b border-encre/10 p-0 sm:gap-6 sm:px-4" style={{ height: 252 }}>
              {s.months.map((m, i) => (
                <li key={m.label} className="flex h-full min-w-0 flex-1 flex-col items-center justify-end gap-1.5" data-testid="finances-simulator-month">
                  <span className="text-center text-sm font-bold tabular-nums text-encre">
                    <span className="sr-only">{m.label} : </span>
                    {euros(ends[i]!)}
                  </span>
                  <div
                    aria-hidden="true"
                    className={`w-full max-w-28 rounded-t-lg ${ends[i]! < s.threshold_cents ? "bg-tuile-rose" : "bg-data-recettes"}`}
                    style={{ height: height(ends[i]!) }}
                  />
                </li>
              ))}
            </ul>
          </div>
          <div aria-hidden="true" className="mt-2 flex gap-3 sm:gap-6 sm:px-4">
            {s.months.map((m) => (
              <span key={m.label} className="min-w-0 flex-1 text-center text-sm font-semibold text-encre-douce">
                {m.label}
              </span>
            ))}
          </div>
          <p className="mb-0 mt-2 text-xs font-bold text-ton-erreur">{s.threshold_label}</p>
          <p className="mb-0 mt-3 text-sm leading-relaxed text-texte-discret">{s.method}</p>
        </div>
      </div>
    </section>
  );
}
