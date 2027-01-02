import { useRef } from "react";
import { Link, useSearchParams } from "react-router";
import { useFinances, type FinanceRow } from "../../api/reports";
import { Failure } from "../../ui/Failure";
import { SearchableList } from "../../ui/SearchableList";
import { useFinanceLens } from "../finances/FinancesLayout";
import { card as cardClass, ReportFrame, inFailure } from "./shared";

// « Finances » (v1 `reports/finance`) : recettes, dépenses et solde de
// l'exercice, global, par pôle et par projet, hors TVA. Lecture seule, avec le
// droit de la v1 (tout membre du hub). Le bilan par activité reste dans Academy.

// « 1 234,56 € », « −40,00 € » : l'écriture de la v1 (`eur_cents`), avec le vrai signe moins.
function euros(cents: number): string {
  const sign = cents < 0 ? "−" : "";
  const abs = Math.abs(Math.round(cents));
  const integers = Math.floor(abs / 100).toString().replace(/\B(?=(\d{3})+(?!\d))/g, " ");
  return `${sign}${integers},${String(abs % 100).padStart(2, "0")} €`;
}
const tint = (cents: number) => (cents < 0 ? "text-ton-erreur" : "text-encre");

export function FinanceReport() {
  const [params, setParams] = useSearchParams();
  const year = /^\d{4}$/.test(params.get("year") ?? "") ? params.get("year")! : undefined;
  const finance = useFinanceLens() === true;
  const query = useFinances(year);
  const d = query.data;
  // Le sélecteur reste monté après un échec : on garde les dernières années reçues.
  const lastYears = useRef<number[]>([]);
  if (d) lastYears.current = d.years;
  const currentYear = String(d?.year ?? year ?? new Date().getFullYear());
  const years = lastYears.current.length > 0 ? lastYears.current : [Number(currentYear)];

  return (
    <ReportFrame section="figures" title="Par design ou activité" intro="Recettes, dépenses et solde de l'exercice, par design et par activité, hors TVA." ready={!!d} itemKey="finances" busy={query.isPlaceholderData}>
      <SearchableList
        label="Exercice"
        visibleLabel="text-sm font-bold text-encre"
        options={years.map((a) => ({ value: String(a), label: String(a) }))}
        value={currentYear}
        onChoose={(v) => setParams((p) => { const n = new URLSearchParams(p); n.set("year", v); return n; }, { replace: true })}
        testId="finances-annee"
        className="w-[180px]"
      />
      {inFailure(query) ? (
        <Failure what="ce rapport" query={query} testId="rapports-echec" />
      ) : !d ? null : (
        <>
          <dl className="m-0 grid gap-4 sm:grid-cols-3">
            <div className={`${cardClass} flex flex-col-reverse p-5`}>
              <dt className="text-sm text-texte-discret">Recettes</dt>
              <dd className="m-0 text-2xl font-black text-encre" data-testid="finances-recettes">{euros(d.total_revenues_cents)}</dd>
            </div>
            <div className={`${cardClass} flex flex-col-reverse p-5`}>
              <dt className="text-sm text-texte-discret">Dépenses</dt>
              <dd className="m-0 text-2xl font-black text-encre" data-testid="finances-depenses">{euros(d.total_expenses_cents)}</dd>
            </div>
            <div className={`${cardClass} flex flex-col-reverse p-5`}>
              <dt className="text-sm text-texte-discret">Solde</dt>
              <dd className={`m-0 text-2xl font-black ${tint(d.balance_cents)}`} data-testid="finances-solde">{euros(d.balance_cents)}</dd>
            </div>
          </dl>
          {/* With the finance right, the pôles have their own page next to this one. */}
          {!finance && <Table title="Par pôle" column="Pôle" rows={d.by_pole} testId="finances-par-pole" />}
          <Table title="Par design ou activité" column="Design ou activité" rows={d.by_project} testId="finances-par-projet" />
          <section className={`${cardClass} p-5`} data-testid="finances-academy">
            <h2 className="m-0 text-lg font-black text-encre">Activités</h2>
            <p className="m-0 mt-1 text-sm text-encre-douce">
              Le bilan par activité et par type (remplissage, inscriptions encaissées, recettes rattachées) vit dans Academy, au plus près des données.
            </p>
            <Link to="/academy/reporting/finances" className="mt-3 inline-flex min-h-11 items-center rounded-full px-4 text-[15px] font-bold text-encre ring-1 ring-inset ring-encre/15 hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune">
              Ouvrir le bilan Academy
            </Link>
          </section>
          {!finance && <div className="flex flex-col gap-1 rounded-xl bg-tuile-lavande p-3 text-xs text-encre-douce">
            <p className="m-0">Une dépense rattachée à plusieurs pôles est répartie à parts égales entre eux, sans quoi la somme des pôles dépasserait le total.</p>
            {d.unallocated_expenses_cents > 0 && (
              <p className="m-0" data-testid="finances-sans-pole">
                {euros(d.unallocated_expenses_cents)} de dépenses ne sont rattachées à aucun pôle et n'apparaissent donc pas dans la répartition par pôle.
              </p>
            )}
          </div>}
        </>
      )}
    </ReportFrame>
  );
}

function Table({ title: title, column: column, rows: rows, testId }: { title: string; column: string; rows: FinanceRow[]; testId: string }) {
  return (
    <section className="flex flex-col gap-2" data-testid={testId}>
      <h2 className="m-0 text-lg font-black text-encre">{title}</h2>
      {rows.length === 0 ? (
        <p className={`m-0 ${cardClass} p-5 text-encre-douce`}>Aucune écriture sur cet exercice.</p>
      ) : (
        <div className={`${cardClass} overflow-x-auto p-2`}>
          <table className="w-full text-left text-sm md:text-courant">
            <caption className="sr-only">{title}</caption>
            <thead>
              <tr className="text-texte-discret">
                <th scope="col" className="px-1.5 py-2 md:px-3 font-bold">{column}</th>
                <th scope="col" className="px-1.5 py-2 md:px-3 whitespace-nowrap text-right font-bold">Recettes</th>
                <th scope="col" className="px-1.5 py-2 md:px-3 whitespace-nowrap text-right font-bold">Dépenses</th>
                <th scope="col" className="px-1.5 py-2 md:px-3 whitespace-nowrap text-right font-bold">Solde</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((l, i) => (
                <tr key={`${l.label}-${i}`} data-testid="finances-ligne" className="border-t border-encre/10">
                  <th scope="row" className="px-1.5 py-2 md:px-3 font-bold text-encre">{l.label}</th>
                  <td className="px-1.5 py-2 md:px-3 whitespace-nowrap text-right text-encre-douce">{euros(l.revenues_cents)}</td>
                  <td className="px-1.5 py-2 md:px-3 whitespace-nowrap text-right text-encre-douce">{euros(l.expenses_cents)}</td>
                  <td className={`px-1.5 py-2 md:px-3 whitespace-nowrap text-right font-bold ${tint(l.balance_cents)}`}>{euros(l.balance_cents)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
