import { useCallback, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useFinancesTreasury, useWithdrawPlannedExpense, type FinancesTreasury, type OutstandingList, type ProjectionCell } from "../../api/finances";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { button as buttonClass, focus, AppLink } from "../academy/AcademyLayout";
import { FinanceFrame, useFinanceLens } from "./FinancesLayout";
import { PopoverCalculation } from "./CalculationPopover";

// « Trésorerie » (v1 `financio/treasury`, ISC-1521 → ISC-1523, ISC-1546) :
// l'argent disponible compte par compte, ce qui va entrer et sortir dans les
// trois prochains mois (chaque case avec son détail), qui nous doit, ce que
// nous devons, et les dépenses déjà prévues, que leur auteur peut retirer.

const section = "min-w-0 rounded-2xl border border-encre/10 bg-white p-5 sm:p-6";
const title2Class = "m-0 text-lg font-semibold text-encre";

export function Treasury() {
  const lens = useFinanceLens();
  const [params] = useSearchParams();
  const query = useFinancesTreasury(params.get("structure_id"), lens === true);
  return (
    <FinanceFrame title="Trésorerie" lens={lens} query={query}>
      {(page) => <Content page={page} />}
    </FinanceFrame>
  );
}

function Content({ page }: { page: FinancesTreasury }) {
  const { accounts, projection, receivables, payables, planned, chart, moves } = page;
  if (!accounts || !projection || !receivables || !payables || !planned) return null;
  return (
    <>
      <section aria-labelledby="finances-accounts-title" data-testid="finances-accounts">
        <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1">
          <h2 id="finances-accounts-title" className={title2Class}>
            {accounts.title}
          </h2>
          <div className="flex-1" />
          <span className="text-sm text-texte-discret">
            {accounts.total_label}{" "}
            <strong className="text-lg tabular-nums text-encre">
              <PopoverCalculation calculation={accounts.calculation} value={accounts.total} testId="finances-accounts-total" />
            </strong>
          </span>
        </div>
        <ul className="m-0 mt-3 grid list-none grid-cols-1 gap-4 p-0 sm:grid-cols-2 lg:grid-cols-4">
          {accounts.items.map((a) => (
            <li key={a.id} className="flex min-w-0 flex-col gap-1.5 rounded-2xl border border-encre/10 bg-white p-5" data-testid="finances-account">
              <span className="truncate text-sm font-semibold text-encre">{a.name}</span>
              {a.structure && <span className="text-xs text-texte-discret">{a.structure}</span>}
              <span className={`text-2xl font-semibold tracking-tight tabular-nums ${a.negative ? "text-ton-erreur" : "text-encre"}`}>{a.balance}</span>
              <div aria-hidden="true" className="h-1.5 rounded-full bg-tuile-lavande">
                <div className="h-1.5 rounded-full bg-data-recettes" style={{ width: `${a.bar}%` }} />
              </div>
              <span className="text-sm text-texte-discret">{a.last_movement}</span>
            </li>
          ))}
        </ul>
      </section>

      {chart && <Curve chart={chart} />}

      <Projection projection={projection} />

      <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
        <InProgress itemKey="receivables" list={receivables} tone="text-ton-succes" />
        <InProgress itemKey="payables" list={payables} tone="text-ton-erreur" />
      </div>

      <Planned planned={planned} structureId={page.frame.structure_id} />

      {moves && <Transactions moves={moves} />}
    </>
  );
}

const TONES: Record<ProjectionCell["tone"], string> = {
  strong: "font-semibold text-encre",
  zero: "text-texte-discret",
  plus: "text-ton-succes",
  minus: "text-ton-erreur",
};

function Projection({ projection }: { projection: NonNullable<FinancesTreasury["projection"]> }) {
  return (
    <section className={section} aria-labelledby="finances-projection-title" data-testid="finances-projection">
      <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1">
        <h2 id="finances-projection-title" className={title2Class}>
          {projection.title}
        </h2>
        <span className="text-sm text-texte-discret">{projection.hint}</span>
      </div>
      {/* Le tableau garde ses trois mois côte à côte : sur un téléphone, il
          défile dans son cadre (au clavier aussi), jamais la page, et la
          colonne des postes reste en place pendant qu'il défile. */}
      <div
        role="region"
        aria-label={`Tableau : ${projection.title}`}
        tabIndex={0}
        className={`relative mt-4 overflow-x-auto ${focus}`}
        data-testid="finances-projection-scroll"
      >
        <table className="w-full min-w-[560px] border-collapse text-sm">
          <thead>
            <tr className="border-b border-encre/7 text-left text-xs font-bold uppercase tracking-[0.1em] text-texte-discret">
              <th scope="col" className="sticky left-0 z-[1] bg-white py-2 pr-3 font-bold">
                {projection.line}
              </th>
              {projection.months.map((m) => (
                <th key={m} scope="col" className="py-2 pl-3 text-right font-bold">
                  {m}
                </th>
              ))}
            </tr>
          </thead>
          <tbody className="divide-y divide-encre/7">
            {projection.rows.map((row) => (
              <tr key={row.key} className={row.strong ? "bg-canevas/70" : undefined} data-testid={`finances-projection-${row.key}`}>
                <th scope="row" className={`sticky left-0 z-[1] w-36 py-2.5 pr-3 text-left font-normal sm:w-auto ${row.strong ? "bg-fond-vide" : "bg-white"}`}>
                  <span className={`block ${row.strong ? "font-semibold text-encre" : "text-encre"}`}>{row.label}</span>
                  {row.hint && <span className="block text-xs text-texte-discret">{row.hint}</span>}
                </th>
                {row.cells.map((cell, i) => (
                  <td key={i} className={`relative py-1 pl-3 text-right tabular-nums ${TONES[cell.tone]}`}>
                    {cell.tone === "zero" && !cell.calculation ? (
                      <>
                        <span aria-hidden="true">{cell.value}</span>
                        <span className="sr-only">aucun</span>
                      </>
                    ) : (
                      <PopoverCalculation calculation={cell.calculation} value={cell.value} />
                    )}
                  </td>
                ))}
              </tr>
            ))}
            {projection.threshold && (
              <tr>
                <th scope="row" className="sticky left-0 z-[1] bg-white py-3 pr-3 text-left font-normal text-texte-discret">
                  {projection.threshold.label}
                </th>
                {projection.threshold.cells.map((c, i) => (
                  <td key={i} className="py-3 pl-3 text-right">
                    <span
                      className={`inline-block rounded-md px-2 py-1 text-xs font-bold ${c.below ? "bg-tuile-rose text-ton-erreur" : "bg-tuile-pousse text-ton-succes"}`}
                      data-testid="finances-projection-verdict"
                    >
                      {c.text}
                    </span>
                  </td>
                ))}
              </tr>
            )}
          </tbody>
        </table>
      </div>
      <p className="mb-0 mt-4 max-w-3xl text-sm leading-relaxed text-texte-discret">{projection.method}</p>
    </section>
  );
}

function InProgress({ itemKey: key, list: list, tone: your }: { itemKey: "receivables" | "payables"; list: OutstandingList; tone: string }) {
  const id = `finances-${key}-title`;
  return (
    <section className={section} aria-labelledby={id} data-testid={`finances-${key}`}>
      <div className="flex flex-wrap items-baseline gap-3">
        <h2 id={id} className={title2Class}>
          {list.title}
        </h2>
        <div className="flex-1" />
        <span className={`text-lg font-semibold tabular-nums ${your}`}>
          <PopoverCalculation calculation={list.calculation} value={list.total} />
        </span>
      </div>
      {list.items.length > 0 ? (
        <>
          <ul className="m-0 mt-3 list-none divide-y divide-encre/7 p-0">
            {list.items.map((item) => (
              <li key={item.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 py-2.5">
                <span className="min-w-[9rem] flex-1">
                  <span className="block truncate text-sm font-medium text-encre">{item.name}</span>
                  <span className="block text-xs text-texte-discret">
                    {item.who ? `${item.who} ` : ""}
                    {item.due}
                  </span>
                </span>
                {item.late && <span className="flex-none rounded-md bg-tuile-rose px-2 py-0.5 text-xs font-bold text-ton-erreur">{item.late}</span>}
                <span className="w-24 flex-none text-right text-sm font-semibold tabular-nums text-encre">{item.amount}</span>
              </li>
            ))}
          </ul>
          {list.more && <p className="mb-0 mt-2 text-sm text-texte-discret">{list.more}</p>}
        </>
      ) : (
        <p className="mb-0 mt-3 text-sm text-texte-discret">{list.empty}</p>
      )}
    </section>
  );
}

function Planned({ planned, structureId }: { planned: NonNullable<FinancesTreasury["planned"]>; structureId: string }) {
  const h2 = useRef<HTMLHeadingElement>(null);
  const triggers = useRef(new Map<number, HTMLButtonElement>());
  const [confirmed, setConfirmed] = useState<number | null>(null);
  const [says, announce] = useAnnouncer();
  const [refusal, setRefusal, keyRefusal] = useAlertText();
  const remove = useWithdrawPlannedExpense();

  const cancel = (id: number) => {
    setConfirmed(null);
    triggers.current.get(id)?.focus();
  };
  const confirm = (id: number) => {
    setRefusal(null);
    remove.mutate(id, {
      onSuccess: () => {
        setConfirmed(null);
        announce(planned.withdrawn);
        h2.current?.focus();
      },
      onError: (e) => {
        setConfirmed(null);
        setRefusal(e instanceof ApiError && e.status === 404 ? planned.not_yours : "Le retrait n'a pas abouti. Réessaie dans un instant.");
      },
    });
  };
  // Le refus prend le focus au moment où il est rendu (une référence stable :
  // appelée à chaque nouvelle alerte, la clé changeant, et jamais à un simple
  // rafraîchissement). Les rappels de la mutation arrivent groupés : un
  // minuteur posé dans `onError` passait avant le rendu et laissait le focus sur BODY.
  const prendFocus = useCallback((el: HTMLParagraphElement | null) => el?.focus(), []);

  return (
    <section className="min-w-0 rounded-2xl border border-encre/10 bg-fond-vide/60 p-5 sm:p-6" aria-labelledby="finances-planned-title" data-testid="finances-planned">
      <div className="flex flex-wrap items-center gap-3">
        <h2 id="finances-planned-title" ref={h2} tabIndex={-1} className={`${title2Class} focus:outline-none`}>
          {planned.title}
        </h2>
        <div className="flex-1" />
        <Link
          to={`/finances/planned-expenses/new?${new URLSearchParams({ structure_id: structureId })}`}
          className={`${buttonClass} border border-prune/20 bg-white text-prune hover:bg-survol-liste`}
          data-testid="finances-planned-add"
        >
          {planned.add}
        </Link>
      </div>
      {refusal && (
        <p key={keyRefusal} ref={prendFocus} role="alert" tabIndex={-1} className="mb-0 mt-3 rounded-lg bg-tuile-rose px-3 py-2 text-sm text-ton-erreur focus:outline-none">
          {refusal}
        </p>
      )}
      {planned.items.length > 0 ? (
        <ul className="m-0 mt-3 list-none divide-y divide-encre/10 p-0">
          {planned.items.map((item) => (
            <li key={item.id} className="flex flex-col gap-2 py-2 text-sm" data-testid="finances-planned-item">
              <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
                <span className="w-24 flex-none text-texte-discret">{item.due}</span>
                <span className="min-w-[8rem] flex-1 text-encre">
                  {item.name}
                  {item.by && <span className="text-xs text-texte-discret"> {item.by}</span>}
                </span>
                <span className="flex-none font-semibold tabular-nums text-encre">{item.amount}</span>
                {item.mine && (
                  <button
                    type="button"
                    ref={(b) => {
                      if (b) triggers.current.set(item.id, b);
                      else triggers.current.delete(item.id);
                    }}
                    aria-expanded={confirmed === item.id}
                    onClick={() => setConfirmed(confirmed === item.id ? null : item.id)}
                    className={`inline-flex min-h-11 min-w-11 flex-none items-center justify-center rounded-full px-3 text-xs font-semibold text-alerte hover:bg-tuile-rose ${focus}`}
                    data-testid="finances-planned-withdraw"
                  >
                    {planned.withdraw}
                    <span className="sr-only"> {item.name}</span>
                  </button>
                )}
              </div>
              {confirmed === item.id && (
                <ConfirmationOnline
                  text={planned.withdraw_confirm}
                  label={planned.withdraw}
                  danger
                  namedByQuestion
                  sending={remove.isPending}
                  onConfirm={() => confirm(item.id)}
                  onCancel={() => cancel(item.id)}
                  testId="finances-planned-confirm"
                />
              )}
            </li>
          ))}
        </ul>
      ) : (
        <p className="mb-0 mt-3 text-sm text-texte-discret">{planned.empty}</p>
      )}
      <p role="status" className="sr-only" data-testid="finances-planned-status">
        {says}
      </p>
    </section>
  );
}

// La courbe, dessinée d'après la géométrie que calcule le serveur (la même que la v1).
function Curve({ chart }: { chart: NonNullable<FinancesTreasury["chart"]> }) {
  return (
    <section className={section} aria-labelledby="finances-chart-title" data-testid="finances-treasury-chart">
      <div className="flex flex-wrap items-center gap-x-5 gap-y-2">
        <h2 id="finances-chart-title" className="m-0 text-lg font-semibold text-encre">
          {chart.title}
        </h2>
        <div className="flex-1" />
        <span className="inline-flex items-center gap-2 text-sm text-texte-discret">
          <span aria-hidden="true" className="h-0.5 w-5 rounded bg-prune" />
          {chart.real}
        </span>
        <span className="inline-flex items-center gap-2 text-sm text-texte-discret">
          <span aria-hidden="true" className="w-5 border-t-2 border-dashed border-prune" />
          {chart.projected}
        </span>
        {chart.threshold && (
          <span className="inline-flex items-center gap-2 text-sm text-texte-discret">
            <span aria-hidden="true" className="w-5 border-t-2 border-dashed border-alerte" />
            {chart.threshold}
          </span>
        )}
      </div>
      <svg viewBox={`-20 -10 ${chart.width + 40} ${chart.height + 44}`} className="mt-5 h-auto w-full" role="img" aria-label={chart.aria}>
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

// The biggest movements of the last month that has some.
function Transactions({ moves }: { moves: NonNullable<FinancesTreasury["moves"]> }) {
  return (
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
  );
}
