import type { ReactNode } from "react";
import { useSearchParams } from "react-router";
import { useFinancesAcademy, type ActivitySummary, type FinancesAcademy, type RemainderRow, type Season } from "../../../api/academyReporting";
import { ChromeReporting, AppLink, Badge, Tile, card as cardClass, euros, focus, plural, amountTint, balanceTint } from "./Shared";

// Reporting › Finances. First, what the Academy could pay a coordinator, season by
// season (Academio::CoordinationEnvelope): finished activities only, after their
// costs and the common pot. Then the activities behind that figure, and last what
// participants have paid and still owe. Read only: no amount is computed here.

export function Finances() {
  return (
    <ChromeReporting subtab="finances" query={useFinancesAcademy} load="Chargement des finances…">
      {(f) => <Content f={f} />}
    </ChromeReporting>
  );
}

const sectionTitleClass = "m-0 text-xl font-black text-encre";

function Content({ f }: { f: FinancesAcademy }) {
  const { statut: status, totaux: totals, pot_commun: pot } = f;
  const [params, setParams] = useSearchParams();
  const season = f.seasons.find((s) => seasonKey(s) === params.get("season")) ?? f.seasons.find((s) => s.default);
  const select = (s: Season) =>
    setParams(
      (p) => {
        const next = new URLSearchParams(p);
        next.set("season", seasonKey(s));
        return next;
      },
      { replace: true, preventScrollReset: true },
    );
  const overdue = status.en_retard_cents > 0;
  return (
    <div className="flex min-w-0 flex-col gap-6">
      {season && <Coordination seasons={f.seasons} season={season} onSelect={select} />}
      {season && <ByActivity season={season} rows={f.par_activite.filter((r) => r.season === season.year)} />}
      {season && season.by_type.length > 1 && <ByType groups={season.by_type} />}

      <section aria-labelledby="argent-etat" className="flex flex-col gap-3">
        <h2 id="argent-etat" className={sectionTitleClass}>
          Paiements des participant·es, toutes saisons
        </h2>
        <dl className="m-0 grid gap-3 sm:grid-cols-3" data-testid="statut">
          <Tile libelle="Encaissé" valeur={euros(status.encaisse_cents)} tint="text-encre" aide="Payé par les participant·es, TVA comprise." />
          <Tile libelle="Attendu" valeur={euros(status.attendu_cents)} tint={amountTint(status.attendu_cents, "text-encre")} aide="Pas encore exigible, TVA comprise." />
          <Tile
            libelle="En retard"
            valeur={euros(status.en_retard_cents)}
            tint={amountTint(status.en_retard_cents, "text-ton-erreur")}
            alerte={overdue}
            aide={
              status.en_retard_personnes > 0
                ? `${status.en_retard_personnes} ${plural(status.en_retard_personnes, "personne à relancer", "personnes à relancer")}`
                : "Rien en retard."
            }
          />
        </dl>
      </section>

      {pot.bilans_clotures + pot.bilans_ouverts > 0 && (
        <p className={`${cardClass} m-0 px-5 py-3 text-[15px] text-encre-douce`} data-testid="pot-commun">
          <strong className="text-encre">Pot commun :</strong>{" "}
          {pot.bilans_clotures > 0
            ? `${euros(pot.verse_cents)} versés (${pot.bilans_clotures} ${plural(pot.bilans_clotures, "bilan clôturé", "bilans clôturés")})`
            : "rien de versé encore"}
          {pot.bilans_ouverts > 0 &&
            ` · ${euros(pot.estime_cents)} estimés sur ${pot.bilans_ouverts} ${plural(pot.bilans_ouverts, "bilan à clôturer", "bilans à clôturer")}`}
        </p>
      )}

      {totals.remises_cents > 0 && (
        <p className="m-0 text-[15px] text-texte-discret" data-testid="remises">
          Les codes promo ont retiré {euros(totals.remises_cents)} aux inscriptions (déjà déduits de l'attendu).
        </p>
      )}

      {totals.reste_a_encaisser_cents > 0 && <RemainderToCollect f={f} />}

      {f.vide && (
        <div className={`${cardClass} flex flex-col items-start gap-3 p-6`} data-testid="vide">
          <h2 className={sectionTitleClass}>Pas encore de données financières</h2>
          <p className="m-0 text-encre-douce">
            Les recettes viennent des inscriptions payées ; rattache des dépenses/recettes à une activité dans Administratif pour compléter le bilan.
          </p>
          <AppLink
            url={f.liens.administratif_depenses}
            className={`inline-flex min-h-11 items-center rounded-full border border-encre/20 px-4 font-bold text-encre no-underline ${focus}`}
          >
            Rattacher une dépense dans Administratif
          </AppLink>
        </div>
      )}

    </div>
  );
}

function RemainderToCollect({ f }: { f: FinancesAcademy }) {
  return (
    <section aria-labelledby="argent-reste" className="flex flex-col gap-3 rounded-[22px] border border-ton-attention/20 bg-tuile-ble p-5" data-testid="reste">
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <h2 id="argent-reste" className="m-0 text-xl font-black text-ton-attention">
          Reste à encaisser
        </h2>
        <p className="m-0 text-2xl font-black tabular-nums text-ton-attention">{euros(f.totaux.reste_a_encaisser_cents)}</p>
      </div>
      <p className="m-0 text-[15px] text-encre-douce">
        {euros(f.totaux.attendu_cents)} engagés par les inscriptions, {euros(f.statut.encaisse_cents)} encaissés, TVA comprise.
      </p>
      <ul className="m-0 flex list-none flex-col overflow-hidden rounded-2xl bg-white p-0">
        {f.reste_a_encaisser.map((r) => (
          <RemainderRowToCollect key={r.id} r={r} />
        ))}
      </ul>
    </section>
  );
}

function RemainderRowToCollect({ r }: { r: RemainderRow }) {
  return (
    <li className="border-b border-encre/10 last:border-0">
      <AppLink url={r.url} className={`flex min-h-11 flex-col gap-1 px-4 py-3 text-encre sm:flex-row sm:items-center sm:gap-3 no-underline hover:bg-survol-liste ${focus}`} data-testid="reste-ligne">
        <span className="min-w-0 flex-1">
          <span className="block font-bold [overflow-wrap:anywhere]">{r.nom}</span>
          <span className="block text-sm text-texte-discret">
            {euros(r.attendu_cents)} attendus · {euros(r.encaisse_cents)} encaissés
          </span>
          {r.en_retard_cents > 0 && (
            <span className="block text-sm font-bold tabular-nums text-ton-erreur">
              dont {euros(r.en_retard_cents)} en retard ({r.en_retard_personnes} {plural(r.en_retard_personnes, "personne", "personnes")})
            </span>
          )}
        </span>
        <span className="flex-none font-black tabular-nums text-ton-attention">{euros(r.reste_cents)}</span>
      </AppLink>
    </li>
  );
}

// Les colonnes d'un bilan : à l'écran large, une ligne d'en-têtes (décorative)
// au-dessus de lignes alignées ; à l'étroit, chaque montant porte son libellé.
// Dans les deux cas, chaque montant est nommé pour un lecteur d'écran (dt).
const columnsClass = "grid grid-cols-2 gap-x-4 gap-y-2 md:grid-cols-[minmax(0,2.2fr)_repeat(4,minmax(0,1fr))] md:items-baseline";
const columnLabelClass = "text-xs font-bold uppercase tracking-[0.08em] text-texte-discret md:sr-only";

function Amount({ libelle: label, children, className = "" }: { libelle: string; children: ReactNode; className?: string }) {
  return (
    <div className="flex min-w-0 flex-col md:text-right">
      <dt className={columnLabelClass}>{label}</dt>
      <dd className={`m-0 tabular-nums ${className}`}>{children}</dd>
    </div>
  );
}

function Headers({ first, autres: other }: { first: string; autres: string[] }) {
  return (
    <div aria-hidden="true" className={`${columnsClass} hidden border-b border-encre/10 px-5 py-2.5 text-xs font-bold uppercase tracking-[0.08em] text-texte-discret md:grid`}>
      <span>{first}</span>
      {other.map((a) => (
        <span key={a} className="text-right">
          {a}
        </span>
      ))}
    </div>
  );
}

const seasonKey = (s: Season) => (s.year === null ? "undated" : String(s.year));
const seasonLabel = (s: Season) => s.label ?? "Sans date";

function Coordination({ seasons, season, onSelect }: { seasons: Season[]; season: Season; onSelect: (s: Season) => void }) {
  const e = season.finished;
  const next = season.upcoming;
  return (
    <section aria-labelledby="coordination" className="flex flex-col gap-3" data-testid="coordination">
      <div>
        <h2 id="coordination" className={sectionTitleClass}>
          De quoi rémunérer la coordination
        </h2>
        <p className="m-0 mt-1 max-w-[68ch] text-[15px] text-encre-douce">
          Ce que laissent les activités terminées, une fois leurs dépenses et le pot commun déduits. Une saison va de septembre à août.
        </p>
      </div>
      <div role="group" aria-label="Saison" className="flex flex-wrap gap-2">
        {seasons.map((s) => {
          const on = s === season;
          return (
            <button
              key={seasonKey(s)}
              type="button"
              aria-pressed={on}
              onClick={() => onSelect(s)}
              className={`inline-flex min-h-11 cursor-pointer items-center rounded-full border px-4 text-[15px] font-bold tabular-nums md:min-h-[38px] ${focus} ${
                on ? "border-encre bg-encre text-white" : "border-encre/15 bg-white text-encre hover:bg-survol-liste"
              }`}
            >
              {seasonLabel(s)}
            </button>
          );
        })}
      </div>
      <div className={`${cardClass} grid overflow-hidden md:grid-cols-[minmax(0,1fr)_minmax(0,1.1fr)]`}>
        <div className="flex flex-col justify-center gap-1 bg-tuile-lavande p-6" data-testid="available">
          <p className="m-0 text-sm font-bold text-encre-douce">{season.over ? "Disponible pour la saison" : "Disponible à ce jour"}</p>
          <p className={`m-0 text-[clamp(2rem,7vw,2.9rem)] font-black leading-tight tabular-nums ${balanceTint(e.available_cents)}`}>{euros(e.available_cents)}</p>
          {season.over && e.available_cents > 0 && (
            <p className="m-0 text-[15px] text-encre-douce">soit {euros(e.available_cents / 12)} par mois sur un an, hors TVA</p>
          )}
        </div>
        <dl className="m-0 flex flex-col justify-center p-6 text-[15px]">
          <Step label="Recettes" cents={e.revenue_cents} />
          <Step label="Dépenses des activités" cents={-e.expenses_cents} />
          <Step label="Pot commun et partages" cents={-e.shared_cents} />
        </dl>
      </div>
      {next.activities > 0 && (
        <p className="m-0 text-[15px] text-encre-douce" data-testid="upcoming">
          {next.activities} {plural(next.activities, "activité en cours ou à venir n'est pas comptée", "activités en cours ou à venir ne sont pas comptées")} : <span className="whitespace-nowrap">{euros(next.revenue_cents)}</span> de recettes et{" "}
          <span className="whitespace-nowrap">{euros(next.expenses_cents)}</span> de dépenses à ce jour.
        </p>
      )}
    </section>
  );
}

function Step({ label, cents }: { label: string; cents: number }) {
  return (
    <div className="flex items-baseline justify-between gap-4 border-b border-encre/10 py-2.5 last:border-0">
      <dt className="text-encre-douce">{label}</dt>
      <dd className={`m-0 whitespace-nowrap font-bold tabular-nums ${amountTint(cents, "text-encre")}`}>{euros(cents)}</dd>
    </div>
  );
}

const amountHeads = ["Recettes", "Dépenses", "Pot commun", "Disponible"];

function Amounts({ e }: { e: { revenue_cents: number; expenses_cents: number; shared_cents: number; available_cents: number } }) {
  return (
    <>
      <Amount libelle="Recettes" className={amountTint(e.revenue_cents, "text-encre")}>
        {euros(e.revenue_cents)}
      </Amount>
      <Amount libelle="Dépenses" className={amountTint(e.expenses_cents, "text-encre")}>
        {euros(e.expenses_cents)}
      </Amount>
      <Amount libelle="Pot commun" className={amountTint(e.shared_cents, "text-encre")}>
        {euros(e.shared_cents)}
      </Amount>
      <Amount libelle="Disponible" className={`font-black ${balanceTint(e.available_cents)}`}>
        {euros(e.available_cents)}
      </Amount>
    </>
  );
}

function ByType({ groups }: { groups: Season["by_type"] }) {
  return (
    <section aria-labelledby="argent-par-type" className="flex flex-col gap-3">
      <h2 id="argent-par-type" className={sectionTitleClass}>
        Par type d'activité
      </h2>
      <div className={`${cardClass} overflow-hidden`}>
        <Headers first="Type" autres={amountHeads} />
        <ul className="m-0 list-none p-0">
          {groups.map((g) => (
            <li key={g.type?.id ?? "sans-type"} className="border-b border-encre/10 px-5 py-3 last:border-0" data-testid="par-type">
              <dl className={`m-0 ${columnsClass}`}>
                <div className="col-span-2 min-w-0 md:col-span-1">
                  <dt className="sr-only">Type</dt>
                  <dd className="m-0 flex min-w-0 items-center gap-2 font-bold text-encre">
                    <Badge couleur={g.type?.couleur ?? null} />
                    <span className={`[overflow-wrap:anywhere] ${g.type ? "" : "text-texte-discret"}`}>{g.type?.nom ?? "Sans type"}</span>
                    <span className="flex-none text-sm font-normal text-texte-discret">
                      {g.activities} {plural(g.activities, "activité", "activités")}
                    </span>
                  </dd>
                </div>
                <Amounts e={g} />
              </dl>
            </li>
          ))}
        </ul>
      </div>
    </section>
  );
}

// Finished activities first (they make the figure above), then the others, named
// as not counted. An activity where no money moved has nothing to say here.
function ByActivity({ season, rows }: { season: Season; rows: ActivitySummary[] }) {
  const moved = rows.filter((r) => r.inscriptions_cents || r.autres_recettes_cents || r.depenses_cents);
  const ordered = [...moved.filter((r) => r.finished), ...moved.filter((r) => !r.finished)];
  return (
    <section aria-labelledby="argent-par-activite" className="flex flex-col gap-3">
      <h2 id="argent-par-activite" className={sectionTitleClass}>
        Activités {season.label ? `de la saison ${season.label}` : "sans date"}
      </h2>
      <div className={`${cardClass} overflow-hidden`}>
        <Headers first="Activité" autres={amountHeads} />
        <ul className="m-0 list-none p-0">
          {ordered.map((r) => (
            <li key={r.id} className="border-b border-encre/10 px-5 py-3 last:border-0" data-testid="par-activite">
              <dl className={`m-0 ${columnsClass}`}>
                <div className="col-span-2 min-w-0 md:col-span-1">
                  <dt className="sr-only">Activité</dt>
                  <dd className="m-0">
                    <AppLink url={r.url} className={`inline-flex min-h-11 items-center font-bold text-encre underline-offset-2 hover:underline [overflow-wrap:anywhere] md:min-h-0 ${focus}`}>
                      {r.nom}
                    </AppLink>
                    <span className="block text-sm text-texte-discret">
                      {[r.type, r.finished ? null : "pas encore comptée"].filter(Boolean).join(" · ")}
                    </span>
                  </dd>
                </div>
                <Amounts
                  e={{ revenue_cents: r.inscriptions_cents + r.autres_recettes_cents, expenses_cents: r.depenses_cents, shared_cents: r.shared_cents, available_cents: r.available_cents }}
                />
              </dl>
            </li>
          ))}
        </ul>
      </div>
      <p className="m-0 text-sm text-texte-discret">
        Montants hors TVA. Les dépenses du pôle qui ne sont liées à aucune activité, comme la rémunération de la coordination, ne sont pas déduites.
      </p>
    </section>
  );
}
