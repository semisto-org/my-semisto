import type { ReactNode } from "react";
import { useSearchParams } from "react-router";
import {
  euros,
  useAdministrationHome,
  type AdministrationHome,
  type PendingBlock,
  type DueDate,
  type ToProcessRow,
  type RecentRecord,
} from "../../api/administration";
import { card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";

// v2 : l'accueil d'Administratif (v1 `administratio/overview`), avec les mêmes
// chiffres : les indicateurs de la période et leur écart à l'an passé, l'argent
// en suspens, ce qui demande un geste, les échéances et les pièces récentes.
// Chaque chiffre suit la structure et l'exercice choisis dans la barre. Les
// pièces et les listes s'ouvrent en v1 tant que leur écran v2 n'existe pas.

const ACCENT = "var(--color-prune)";
const linkClass = `font-bold text-prune underline ${focus}`;

const plural = (n: number, a: string, several: string) => (n === 1 ? a : several).replace("%{n}", String(n));

const toDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
// « 5 déc » (v1 : `%-d %b`, sans le point).
const monthDay = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: "UTC" }).format(toDate(iso)).replace(".", "");
const dateComplete = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(toDate(iso));

export function HomePage() {
  const [params] = useSearchParams();
  const lens = useAdministrationLens();
  const query = useAdministrationHome(
    { structure_id: params.get("structure_id"), fiscal_year: params.get("fiscal_year"), period: params.get("period") },
    lens === true,
  );

  return (
    <AdministrationFrame
      title="Administratif"
      screen="overview"
      lens={lens}
      query={query}
      subtitle={(a) => [a.context.structure?.name ?? "Toutes les structures", a.period.label].join(" · ")}
      actions={(a) => <PeriodChoice home={a} />}
    >
      {(a) => <Content home={a} loading={query.isPlaceholderData} />}
    </AdministrationFrame>
  );
}

// Ce trimestre ou l'exercice entier, quand le trimestre en cours est dans l'exercice.
function PeriodChoice({ home }: { home: AdministrationHome }) {
  const [params] = useSearchParams();
  const { quarter, active, year } = home.period;
  if (!quarter) return null;
  const to = (period: string | null) => {
    const p = new URLSearchParams(params);
    if (period) p.set("period", period);
    else p.delete("period");
    const q = p.toString();
    return `/app/administration${q ? `?${q}` : ""}`;
  };
  const options = [
    { label: quarter.label, url: to(quarter.key), current: active === "trimestre" },
    { label: `Exercice ${year}`, url: to(null), current: active === "exercice" },
  ];
  return (
    <nav aria-label="Période des indicateurs" className="inline-flex rounded-full bg-encre/5 p-1">
      <ul className="m-0 flex list-none gap-1 p-0">
        {options.map((o) => (
          <li key={o.label}>
            <AppLink
              url={o.url}
              aria-current={o.current ? "page" : undefined}
              className={`inline-flex min-h-11 items-center rounded-full px-4 text-sm no-underline ${focus} ${o.current ? "bg-white font-bold text-encre shadow-sm" : "text-encre-douce"}`}
            >
              {o.label}
            </AppLink>
          </li>
        ))}
      </ul>
    </nav>
  );
}

function Content({ home, loading }: { home: AdministrationHome; loading: boolean }) {
  return (
    <div className="flex min-w-0 flex-col gap-8" aria-busy={loading || undefined}>
      <p role="status" className="sr-only">
        {loading ? "Mise à jour des chiffres…" : ""}
      </p>
      <Indicators home={home} />
      {home.empty ? (
        <div className={`${cardClass} p-6`} data-testid="accueil-vide">
          <h2 className="m-0 text-xl font-black text-encre">Les finances du hub, en un coup d'œil</h2>
          <p className="mb-0 mt-2 text-encre-douce">Ajoute des dépenses et des recettes : le solde, la caisse et l'activité s'afficheront ici.</p>
        </div>
      ) : (
        <>
          {home.on_hold && (
            <div className="grid min-w-0 gap-6 lg:grid-cols-2">
              <Pending block={home.on_hold.to_pay} testid="a-payer" />
              <Pending block={home.on_hold.to_collect} testid="a-encaisser" />
            </div>
          )}
          <div className="grid min-w-0 gap-8 xl:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]">
            {home.to_process && <ToProcess total={home.to_process.total} rows={home.to_process.rows} />}
            <div className="flex min-w-0 flex-col gap-8">
              {home.due_dates.length > 0 && <DueDates due_dates={home.due_dates} />}
              {home.recent && <RecentRecords recent={home.recent} />}
            </div>
          </div>
        </>
      )}
    </div>
  );
}

// ── Indicateurs ──────────────────────────────────────────────────────────────

function Indicators({ home }: { home: AdministrationHome }) {
  const { revenues, expenses, result, cash_register: cashRegister, compared_year } = home.indicators;
  return (
    <section aria-labelledby="indicateurs-titre">
      <h2 id="indicateurs-titre" className="sr-only">
        Indicateurs
      </h2>
      <ul className={`${cardClass} m-0 grid list-none grid-cols-1 gap-px overflow-hidden bg-tuile-lavande p-0 min-[400px]:grid-cols-2 xl:grid-cols-4`} data-testid="indicateurs">
        <Tile label="Recettes" cents={revenues.cents} series={revenues.series} testid="kpi-recettes">
          <Gap pct={revenues.gap} year={compared_year} />
        </Tile>
        <Tile label="Dépenses" cents={expenses.cents} series={expenses.series} testid="kpi-depenses">
          <Gap pct={expenses.gap} year={compared_year} reversed />
        </Tile>
        <Tile label="Résultat" cents={result.cents} series={result.series} testid="kpi-resultat">
          {result.shared_pot_cents > 0 && <p className="mb-0 mt-1 text-xs text-texte-discret">dont pot commun {euros(result.shared_pot_cents)}</p>}
        </Tile>
        <Tile label={cashRegister.until ? `Caisse au ${dateComplete(cashRegister.until)}` : "Caisse"} cents={cashRegister.cents} series={cashRegister.series} url={cashRegister.url} testid="kpi-caisse" />
      </ul>
    </section>
  );
}

function Tile({
  label,
  cents,
  series,
  url,
  testid,
  children,
}: {
  label: string;
  cents: number;
  series: number[];
  url?: string;
  testid: string;
  children?: ReactNode;
}) {
  const body = (
    <>
      <span className="block text-xs font-bold text-texte-discret">{label}</span>
      <span className={`mt-1 block text-2xl font-black tabular-nums ${cents < 0 ? "text-ton-erreur" : "text-encre"}`} data-testid={testid}>
        {euros(cents)}
      </span>
    </>
  );
  return (
    <li className="min-w-0 bg-white">
      {url ? (
        <AppLink url={url} className={`block min-h-full p-5 no-underline hover:bg-survol-liste ${focus}`}>
          {body}
          <Curve series={series} />
        </AppLink>
      ) : (
        <div className="p-5">
          {body}
          {children}
          <Curve series={series} />
        </div>
      )}
    </li>
  );
}

// L'écart à la même période de l'an passé, à date. Pour les dépenses, une
// hausse est une mauvaise nouvelle. Le signe le dit, pas seulement la couleur.
function Gap({ pct, year, reversed = false }: { pct: number | null; year: number; reversed?: boolean }) {
  if (pct === null) return null;
  const voucher = reversed ? pct <= 0 : pct >= 0;
  return (
    <p className={`mb-0 mt-1 text-xs font-bold ${voucher ? "text-encre" : "text-ton-erreur"}`}>
      {pct < 0 ? "−" : "+"}
      {Math.abs(pct)} % vs {year} à date
    </p>
  );
}

// La courbe mensuelle (v1 `administratio_sparkline`) : décorative, le chiffre
// est écrit au-dessus. Rien sous deux mois non nuls.
function Curve({ series }: { series: number[] }) {
  if (series.filter((v) => v !== 0).length < 2) return null;
  const min = Math.min(...series);
  const max = Math.max(...series);
  const extent = max - min || 1;
  const not = series.length > 1 ? 120 / (series.length - 1) : 0;
  const points = series.map((v, i) => `${(i * not).toFixed(1)},${(30 - ((v - min) * 28) / extent).toFixed(1)}`).join(" ");
  return (
    <svg viewBox="0 0 120 32" preserveAspectRatio="none" aria-hidden="true" className="mt-3 block h-8 w-full" style={{ color: ACCENT }}>
      <polyline fill="none" stroke="currentColor" strokeWidth={1.5} vectorEffect="non-scaling-stroke" points={points} />
    </svg>
  );
}

// ── L'argent en suspens ──────────────────────────────────────────────────────

function Pending({ block, testid }: { block: PendingBlock; testid: string }) {
  const titleId = `suspens-${testid}`;
  return (
    <section aria-labelledby={titleId} className={`${cardClass} min-w-0 overflow-hidden`} data-testid={`suspens-${testid}`}>
      <div className="flex flex-wrap items-start justify-between gap-3 px-5 pb-3 pt-4">
        <div className="min-w-0">
          <h2 id={titleId} className="m-0 text-sm font-bold text-encre-douce">
            {block.title}
          </h2>
          <p className="m-0 mt-1 text-2xl font-black tabular-nums text-encre">{euros(block.total_cents)}</p>
          <p className="m-0 mt-0.5 text-xs text-texte-discret">
            {block.number === 0 ? "Aucune pièce" : plural(block.number, "%{n} pièce", "%{n} pièces")}
            {block.being_processed > 0 && ` · dont ${block.being_processed} en traitement`}
            {block.overdue > 0 && (
              <span className="font-bold text-ton-erreur">
                {" · "}
                {block.overdue} en retard ({euros(block.overdue_cents)})
              </span>
            )}
          </p>
        </div>
        <AppLink url={block.url} className={`inline-flex min-h-11 flex-none items-center text-sm ${linkClass}`}>
          Voir la liste<span className="sr-only"> : {block.title}</span>
        </AppLink>
      </div>
      {block.records.length === 0 ? (
        <p className="m-0 border-t border-encre/7 px-5 py-5 text-sm text-texte-discret">{block.empty}</p>
      ) : (
        <>
          <ul className="m-0 list-none divide-y divide-encre/7 border-t border-encre/7 p-0">
            {block.records.map((p) => (
              <li key={p.id}>
                <AppLink url={p.url} data-testid="piece-en-suspens" className={`flex min-h-11 items-center gap-3 px-5 py-2.5 no-underline hover:bg-survol-liste ${focus}`}>
                  <span className={`h-2 w-2 flex-none rounded-full ${p.days_overdue !== null ? "bg-alerte" : "bg-encre/20"}`} aria-hidden="true" />
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-sm font-bold text-encre">{p.label}</span>
                    {(p.detail || p.being_processed) && (
                      <span className="block truncate text-xs text-texte-discret">{[p.detail, p.being_processed ? "En traitement" : null].filter(Boolean).join(" · ")}</span>
                    )}
                  </span>
                  <span className="flex flex-none flex-col items-end">
                    <span className="text-sm font-bold tabular-nums text-encre">{euros(p.amount_cents)}</span>
                    {p.days_overdue !== null ? (
                      <span className="text-xs font-bold text-ton-erreur">{plural(p.days_overdue, "En retard de %{n} jour", "En retard de %{n} jours")}</span>
                    ) : (
                      <span className="text-xs text-texte-discret">Échéance {monthDay(p.due_date)}</span>
                    )}
                  </span>
                </AppLink>
              </li>
            ))}
          </ul>
          {block.other > 0 && (
            <AppLink url={block.url} className={`flex min-h-11 items-center border-t border-encre/7 px-5 text-xs font-bold text-encre-douce no-underline hover:bg-survol-liste ${focus}`}>
              {plural(block.other, "Et %{n} autre pièce", "Et %{n} autres pièces")}
            </AppLink>
          )}
        </>
      )}
    </section>
  );
}

// ── À traiter ────────────────────────────────────────────────────────────────

const TONES: Record<ToProcessRow["tone"], string> = { urgent: "bg-alerte", a_faire: "bg-point-miel ring-[1.5px] ring-encre", association: "bg-prune" };

function ToProcess({ total, rows }: { total: number; rows: ToProcessRow[] }) {
  return (
    <section aria-labelledby="a-traiter-titre" className="min-w-0" data-testid="a-traiter">
      <div className="mb-3 flex flex-wrap items-baseline gap-x-2">
        <h2 id="a-traiter-titre" className="m-0 text-lg font-black text-encre">
          À traiter
        </h2>
        {total > 0 && <span className="text-xs text-texte-discret">{plural(total, "%{n} élément demande un geste", "%{n} éléments demandent un geste")}</span>}
      </div>
      {rows.length === 0 ? (
        <p className={`${cardClass} m-0 px-4 py-5 text-sm text-texte-discret`}>Rien à traiter, tout est à jour.</p>
      ) : (
        <ul className={`${cardClass} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`}>
          {rows.map((l) => (
            <li key={l.key}>
              <AppLink url={l.url} data-testid={`ligne-${l.key}`} className={`flex min-h-14 items-center gap-4 px-4 py-3 no-underline hover:bg-survol-liste ${focus}`}>
                <span className={`h-2 w-2 flex-none rounded-full ${TONES[l.tone]}`} aria-hidden="true" />
                <span className="min-w-0 flex-1">
                  <span className="block text-sm font-bold text-encre">{l.label}</span>
                  {l.hint && <span className="block text-xs text-texte-discret">{l.hint}</span>}
                </span>
                <span className="flex flex-none items-center gap-3">
                  {l.amount_cents !== null && <span className="text-sm font-bold tabular-nums text-encre-douce">{euros(l.amount_cents)}</span>}
                  <span className="rounded-full bg-tuile-lavande px-2 text-xs font-bold leading-5 tabular-nums text-encre-douce">
                    {l.number}
                    <span className="sr-only"> {l.number === 1 ? "élément" : "éléments"}</span>
                  </span>
                </span>
              </AppLink>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

// ── Échéances ────────────────────────────────────────────────────────────────

function DueDates({ due_dates: dueDates }: { due_dates: DueDate[] }) {
  return (
    <section aria-labelledby="echeances-titre" data-testid="echeances">
      <h2 id="echeances-titre" className="mb-3 mt-0 text-lg font-black text-encre">
        Échéances
      </h2>
      <ul className={`${cardClass} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`}>
        {dueDates.map((e) => {
          const near = e.days <= 7;
          return (
            <li key={`${e.key}-${e.date}`}>
              <AppLink url={e.url} data-testid={`echeance-${e.key}`} className={`flex min-h-11 items-center gap-3 px-4 py-3 no-underline hover:bg-survol-liste ${focus}`}>
                <span
                  className={`flex h-11 w-11 flex-none flex-col items-center justify-center rounded-lg border ${near ? "border-ton-attention/20 bg-tuile-ble" : "border-encre/7 bg-fond-vide"}`}
                >
                  <span className="text-base font-black leading-none text-encre">{toDate(e.date).getUTCDate()}</span>
                  <span className="text-xs text-encre-douce">{new Intl.DateTimeFormat("fr-BE", { month: "short", timeZone: "UTC" }).format(toDate(e.date)).replace(".", "")}</span>
                </span>
                <span className="min-w-0 flex-1">
                  <span className="block truncate text-sm font-bold text-encre">{e.title}</span>
                  {e.detail && <span className="block truncate text-xs text-texte-discret">{e.detail}</span>}
                </span>
                {near && (
                  <span className="flex-none rounded-full bg-tuile-ble px-2 text-xs font-bold leading-5 text-ton-attention">
                    {e.days <= 0 ? "Aujourd'hui" : `Dans ${e.days} j`}
                  </span>
                )}
              </AppLink>
            </li>
          );
        })}
      </ul>
    </section>
  );
}

// ── Pièces récentes ──────────────────────────────────────────────────────────

function RecentRecords({ recent }: { recent: NonNullable<AdministrationHome["recent"]> }) {
  const blocks = [
    { key: "recettes", title: "Recettes récentes", empty: "Aucune recette récente.", ...recent.revenues },
    { key: "depenses", title: "Dépenses récentes", empty: "Aucune dépense récente.", ...recent.expenses },
  ];
  return (
    <section aria-labelledby="pieces-titre" data-testid="pieces-recentes">
      <h2 id="pieces-titre" className="mb-3 mt-0 text-lg font-black text-encre">
        Pièces récentes
      </h2>
      <div className="flex flex-col gap-5">
        {blocks.map((b) => (
          <div key={b.key}>
            <div className="mb-2 flex items-center justify-between gap-3">
              <h3 id={`recentes-${b.key}`} className="m-0 text-xs font-bold text-texte-discret">
                {b.title}
              </h3>
              <AppLink url={b.url} className={`inline-flex min-h-11 items-center text-xs ${linkClass}`}>
                Tout voir<span className="sr-only"> : {b.title}</span>
              </AppLink>
            </div>
            {b.records.length === 0 ? (
              <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">{b.empty}</p>
            ) : (
              <ul aria-labelledby={`recentes-${b.key}`} className={`${cardClass} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`} data-testid={`recentes-${b.key}`}>
                {b.records.map((p) => (
                  <RowRecentRecord key={p.id} record={p} />
                ))}
              </ul>
            )}
          </div>
        ))}
      </div>
    </section>
  );
}

function RowRecentRecord({ record }: { record: RecentRecord }) {
  const date = record.date ? monthDay(record.date) : null;
  return (
    <li>
      <AppLink url={record.url} className={`flex min-h-11 items-center justify-between gap-3 px-4 py-2.5 no-underline hover:bg-survol-liste ${focus}`}>
        <span className="min-w-0">
          <span className="block truncate text-sm font-bold text-encre">{record.label ?? "Sans libellé"}</span>
          {(date || record.detail) && <span className="block truncate text-xs text-texte-discret">{[date && date.charAt(0).toUpperCase() + date.slice(1), record.detail].filter(Boolean).join(" · ")}</span>}
        </span>
        <span className="flex-none text-sm font-bold tabular-nums text-encre">{euros(record.amount_cents)}</span>
      </AppLink>
    </li>
  );
}
