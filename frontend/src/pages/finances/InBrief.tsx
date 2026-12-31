import type { ReactNode } from "react";
import { Navigate, useLocation, useNavigate, useSearchParams } from "react-router";
import { useFinancesOverview, type FinancesOverview, type Verdict } from "../../api/finances";
import { useMe } from "../../api/me";
import { FOCUS } from "../../ui/Button";
import { Card } from "../../ui/Card";
import { Icon } from "../../ui/Icon";
import { CardHead, HeadLink, homeCard, line, muted } from "../home/parts";
import { AppLink } from "../academy/AcademyLayout";
import { FinanceFrame, PillChoice, useFinanceLens } from "./FinancesLayout";
import { PopoverCalculation } from "./CalculationPopover";

// « Chiffres », the first screen (mock-up of 2026-12-30): the answer in one line,
// four figures, the months, the pôles, what there is to decide and where the time
// goes. The server computes and words everything; the PDF sheet prints the same page.

const DOTS: Record<Verdict, string> = { ok: "bg-vert-action", watch: "bg-point-miel ring-[1.5px] ring-encre", tight: "bg-alerte", unknown: "bg-piste-switch" };
const ACTIONS = { late: "Voir", quotes: "Voir", documents: "Voir", without_pole: "Voir", budget: "Ouvrir" } as const;
const pill = `inline-flex min-h-11 flex-none items-center justify-center gap-2 rounded-full border border-encre/15 bg-white px-4 text-courant font-bold text-encre no-underline hover:bg-canevas ${FOCUS}`;

export function InBrief() {
  const lens = useFinanceLens();
  const me = useMe();
  const [params] = useSearchParams();
  const query = useFinancesOverview(params.get("structure_id"), params.get("year"), lens === true);
  // Without the finance right, « Chiffres » opens on what every member can read.
  if (lens === false && me.data?.reports_preview) return <Navigate to="/finances/timesheets" replace />;
  return (
    <FinanceFrame
      title="Chiffres"
      lens={lens}
      query={query}
      actions={(page) => (
        <>
          <FiscalYearChoice page={page} className="w-[158px] max-md:hidden" />
          <BoardSheet page={page} className="max-md:hidden" />
        </>
      )}
    >
      {(page) => <Content page={page} />}
    </FinanceFrame>
  );
}

function FiscalYearChoice({ page, className }: { page: FinancesOverview; className: string }) {
  const { pathname, search } = useLocation();
  const navigate = useNavigate();
  if (page.years.length < 2) return null;
  return (
    <PillChoice
      label="Exercice"
      options={page.years.map((y) => ({ value: String(y), label: `Exercice ${y}` }))}
      value={String(page.year)}
      onChoose={(year) => {
        const next = new URLSearchParams(search);
        next.set("year", year);
        void navigate(`${pathname}?${next}`);
      }}
      testId="finances-year"
      className={className}
    />
  );
}

function BoardSheet({ page, className }: { page: FinancesOverview; className: string }) {
  if (!page.board_sheet_url) return null;
  return (
    <a href={page.board_sheet_url} download className={`${pill} md:h-10! md:px-4! md:text-courant! ${className}`} data-testid="finances-board-sheet">
      <Icon name="download" size={17} />
      Fiche pour le CA
    </a>
  );
}

function Content({ page }: { page: FinancesOverview }) {
  const { verdict, kpis, months, poles, decide: decided, time } = page;
  if (!verdict || !kpis || !months) return null;
  const aside = Boolean(decided?.length || time);
  return (
    <>
      <div className="flex items-start gap-3 md:items-center" data-testid="finances-verdict" data-verdict={verdict.key}>
        <span aria-hidden="true" className={`mt-1.5 size-3 flex-none rounded-full md:mt-0 ${DOTS[verdict.key]}`} />
        <p className="m-0 text-corps leading-snug text-encre md:text-lg">
          <strong className="font-black">{verdict.title}.</strong> {verdict.text}
          {verdict.consolidated && <span className={`mt-1 block ${muted}`}>{verdict.consolidated}</span>}
        </p>
      </div>

      <dl className="m-0 grid grid-cols-2 gap-2.5 md:gap-4 lg:grid-cols-4">
        <Figure id="available" kpi={kpis.available} />
        <Figure id="autonomy" kpi={kpis.autonomy} />
        <Figure id="result" kpi={kpis.result} red={kpis.result.negative} />
        <Figure id="to-collect" kpi={kpis.to_collect} late={kpis.to_collect.late} />
      </dl>

      {/* On a phone the two columns dissolve: months, to decide, pôles, time. */}
      <div className={`flex flex-col gap-4 lg:gap-5 ${aside ? "lg:grid lg:grid-cols-[minmax(0,2.15fr)_minmax(0,1fr)] lg:items-start" : ""}`}>
        <div className="flex min-w-0 flex-col gap-4 max-lg:contents lg:gap-5">
          <Months months={months} />
          {poles && <PolesTable poles={poles} structureId={page.frame.structure_id} />}
        </div>
        {aside && (
          <div className="flex min-w-0 flex-col gap-4 max-lg:contents lg:gap-5">
            {!!decided?.length && <Decided items={decided} />}
            {time && <Time time={time} />}
          </div>
        )}
      </div>
      <div className="flex flex-wrap items-center gap-2 md:hidden">
        <FiscalYearChoice page={page} className="w-[158px]" />
        <BoardSheet page={page} className="" />
      </div>
    </>
  );
}

function Figure({ id, kpi, red = false, late = false }: { id: string; kpi: NonNullable<FinancesOverview["kpis"]>["available"]; red?: boolean; late?: boolean }) {
  return (
    <div className="flex min-w-0 flex-col gap-1 rounded-carte bg-white px-4 py-4 shadow-carte-douce md:px-[22px] md:py-[18px]" data-testid={`kpi-${id}`}>
      <dt className="text-secondaire font-bold text-texte-discret">{kpi.label}</dt>
      <dd className={`m-0 text-[clamp(1.35rem,5.6vw,1.9rem)] font-black leading-tight tracking-tight tabular-nums ${red ? "text-ton-erreur" : "text-encre"}`}>
        <PopoverCalculation calculation={kpi.calculation} value={kpi.value} align="left" quiet />
      </dd>
      {kpi.sub && <dd className={`m-0 text-secondaire leading-snug ${late ? "font-bold text-ton-erreur" : "text-texte-discret"}`}>{kpi.sub}</dd>}
    </div>
  );
}

function Months({ months }: { months: NonNullable<FinancesOverview["months"]> }) {
  const legend: [string, string][] = [
    [months.revenues, "bg-data-recettes"],
    [months.expenses, "bg-data-depenses"],
    ...(months.projected ? ([[months.projected, "bg-data-recettes/50"]] as [string, string][]) : []),
  ];
  const ahead = months.items.filter((m) => m.projected).length;
  return (
    <Card className={`${homeCard} max-lg:order-1 md:pb-5!`} aria-labelledby="finances-months-title" data-testid="finances-months">
      <CardHead id="finances-months-title" title={<><span className="max-md:sr-only">Recettes et dépenses, mois</span><span aria-hidden="true" className="md:hidden">Mois</span> par mois</>}>
        <span aria-hidden="true" className="flex flex-wrap gap-x-4 text-secondaire text-encre max-md:mt-2 max-md:w-full">
          {legend.map(([label, look]) => (
            <span key={label} className="inline-flex items-center gap-1.5">
              <span className={`size-3 rounded-[4px] ${look}`} />
              {label}
            </span>
          ))}
        </span>
      </CardHead>
      <div className="relative mt-5 h-[230px] pl-9 md:pl-11">
        <div aria-hidden="true" className="absolute inset-y-0 left-9 right-0 md:left-11">
          {ahead > 0 && <div className="absolute -top-4 bottom-0 right-0 rounded-lg bg-tuile-lavande/50" style={{ width: `${(ahead * 100) / months.items.length}%` }} />}
          {months.ticks.map((tick) => (
            <div key={tick.label} className="absolute inset-x-0 border-t border-encre/10" style={{ bottom: `${tick.percent}%` }}>
              <span className="absolute right-full top-0 mr-2 -translate-y-1/2 whitespace-nowrap text-libelle text-texte-discret">{tick.label}</span>
            </div>
          ))}
        </div>
        <ul className="relative m-0 flex h-full list-none p-0" aria-label={months.title}>
          {months.items.map((m, i) => (
            <li key={i} className={`flex h-full min-w-0 flex-1 items-end justify-center gap-px md:gap-0.5 ${m.projected ? "[&>i]:opacity-50" : ""}`} title={m.tip}>
              <span className="sr-only">{m.tip}</span>
              <i aria-hidden="true" className="w-[34%] max-w-[22px] rounded-[4px] bg-data-recettes" style={{ height: `${m.revenues}%` }} />
              <i aria-hidden="true" className="w-[34%] max-w-[22px] rounded-[4px] bg-data-depenses" style={{ height: `${m.expenses}%` }} />
            </li>
          ))}
        </ul>
      </div>
      <div aria-hidden="true" className="mt-1.5 flex pl-9 md:pl-11">
        {months.items.map((m, i) => (
          <span key={i} className="min-w-0 flex-1 text-center text-libelle text-texte-discret">
            {m.letter}
          </span>
        ))}
      </div>
      {months.note && <p className={`mt-3! ${muted}`}>{months.note}</p>}
    </Card>
  );
}

function PolesTable({ poles, structureId }: { poles: NonNullable<FinancesOverview["poles"]>; structureId: string }) {
  const number = "py-3.5 pl-3 text-right tabular-nums whitespace-nowrap";
  const wide = "max-md:hidden";
  const head = "pb-2.5 text-secondaire font-bold text-texte-discret";
  return (
    <Card className={`${homeCard} max-lg:order-3`} aria-labelledby="finances-poles-title" data-testid="finances-poles">
      <CardHead id="finances-poles-title" title={poles.title}>
        <HeadLink to={`/finances/poles?structure_id=${structureId}`}>Détail</HeadLink>
      </CardHead>
      <table className="w-full border-collapse text-base">
        <caption className="sr-only">{poles.title}</caption>
        <thead>
          <tr className="text-left">
            <th scope="col" className={head}>{poles.columns.pole}</th>
            <th scope="col" className={`${head} pl-3 text-right ${wide}`}>{poles.columns.revenues}</th>
            <th scope="col" className={`${head} pl-3 text-right ${wide}`}>{poles.columns.expenses}</th>
            <th scope="col" className={`${head} pl-3 text-right`}>{poles.columns.result}</th>
          </tr>
        </thead>
        <tbody>
          {poles.rows.map((row) => (
            <tr key={row.label} className={line} data-testid="finances-pole-row">
              <th scope="row" className="py-3.5 text-left font-bold text-encre">
                <span className="flex items-center gap-2.5">
                  <span aria-hidden="true" className="size-2.5 flex-none rounded-full" style={{ backgroundColor: row.color ?? "var(--color-data-prevu)" }} />
                  {row.label}
                </span>
              </th>
              <td className={`${number} ${wide}`}>{row.revenues}</td>
              <td className={`${number} ${wide}`}>{row.expenses}</td>
              <td className={`${number} font-black text-encre`}>{row.result}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </Card>
  );
}

function Decided({ items }: { items: NonNullable<FinancesOverview["decide"]> }) {
  return (
    <SideCard id="finances-to-decide" title="À décider" order="max-lg:order-2">
      <ul className="m-0 list-none p-0">
        {items.map((item) => (
          <li key={item.key} className={`flex items-center gap-3 py-3 ${line}`} data-testid={`decide-${item.key}`}>
            <span className="min-w-0 flex-1">
              <span className="block text-base font-bold leading-snug text-encre">{item.title}</span>
              <span className={`block ${muted}`}>{item.detail}</span>
            </span>
            <AppLink url={item.url} aria-label={`${ACTIONS[item.key]} : ${item.title}`} className={`${pill} md:min-h-[38px]`}>
              {ACTIONS[item.key]}
            </AppLink>
          </li>
        ))}
      </ul>
    </SideCard>
  );
}

function Time({ time }: { time: NonNullable<FinancesOverview["time"]> }) {
  return (
    <SideCard id="finances-time" title={time.title} order="max-lg:order-4" link={<HeadLink to="/finances/timesheets">Détail</HeadLink>}>
      <ul className="m-0 list-none p-0">
        {time.rows.map((row) => (
          <li key={row.label} className={`py-3 ${line}`} data-testid="finances-time-row">
            <span className="flex items-baseline justify-between gap-3 text-base text-encre">
              <span className="font-bold">{row.label}</span>
              <span className="tabular-nums">{row.hours}</span>
            </span>
            <span aria-hidden="true" className="mt-2 block h-2 rounded-full bg-prune/15">
              <span className="block h-2 rounded-full bg-prune" style={{ width: `${row.share}%` }} />
            </span>
          </li>
        ))}
      </ul>
    </SideCard>
  );
}

function SideCard({ id, title, order, link, children }: { id: string; title: string; order: string; link?: ReactNode; children: ReactNode }) {
  return (
    <Card className={`${homeCard} [&>div:first-child]:flex-nowrap [&>div:first-child]:gap-x-2 [&_h2]:tracking-tight ${order}`} aria-labelledby={`${id}-title`} data-testid={id}>
      <CardHead id={`${id}-title`} title={title}>
        {link}
      </CardHead>
      {children}
    </Card>
  );
}
