import type { ReactNode } from "react";
import { useSearchParams } from "react-router";
import { useFinancesAcademy, type BilanActivite, type FinancesAcademy, type LigneReste, type Season } from "../../../api/academyReporting";
import { ChromeReporting, Lien, Pastille, Tuile, carte, euros, focus, pluriel, teinteMontant, teinteSolde } from "./Commun";

// Reporting › Finances. First, what the Academy could pay a coordinator, season by
// season (Academio::CoordinationEnvelope): finished activities only, after their
// costs and the common pot. Then the activities behind that figure, and last what
// participants have paid and still owe. Read only: no amount is computed here.

export function Finances() {
  return (
    <ChromeReporting sousOnglet="finances" requete={useFinancesAcademy} charger="Chargement des finances…">
      {(f) => <Contenu f={f} />}
    </ChromeReporting>
  );
}

const titreSection = "m-0 text-xl font-black text-encre";

function Contenu({ f }: { f: FinancesAcademy }) {
  const { statut, totaux, pot_commun: pot } = f;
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
  const enRetard = statut.en_retard_cents > 0;
  return (
    <div className="flex min-w-0 flex-col gap-6">
      {season && <Coordination seasons={f.seasons} season={season} onSelect={select} />}
      {season && <ByActivity season={season} rows={f.par_activite.filter((r) => r.season === season.year)} />}
      {season && season.by_type.length > 1 && <ByType groups={season.by_type} />}

      <section aria-labelledby="argent-etat" className="flex flex-col gap-3">
        <h2 id="argent-etat" className={titreSection}>
          Paiements des participant·es, toutes saisons
        </h2>
        <dl className="m-0 grid gap-3 sm:grid-cols-3" data-testid="statut">
          <Tuile libelle="Encaissé" valeur={euros(statut.encaisse_cents)} teinte="text-encre" aide="Payé par les participant·es, TVA comprise." />
          <Tuile libelle="Attendu" valeur={euros(statut.attendu_cents)} teinte={teinteMontant(statut.attendu_cents, "text-encre")} aide="Pas encore exigible, TVA comprise." />
          <Tuile
            libelle="En retard"
            valeur={euros(statut.en_retard_cents)}
            teinte={teinteMontant(statut.en_retard_cents, "text-ton-erreur")}
            alerte={enRetard}
            aide={
              statut.en_retard_personnes > 0
                ? `${statut.en_retard_personnes} ${pluriel(statut.en_retard_personnes, "personne à relancer", "personnes à relancer")}`
                : "Rien en retard."
            }
          />
        </dl>
      </section>

      {pot.bilans_clotures + pot.bilans_ouverts > 0 && (
        <p className={`${carte} m-0 px-5 py-3 text-[15px] text-encre-douce`} data-testid="pot-commun">
          <strong className="text-encre">Pot commun :</strong>{" "}
          {pot.bilans_clotures > 0
            ? `${euros(pot.verse_cents)} versés (${pot.bilans_clotures} ${pluriel(pot.bilans_clotures, "bilan clôturé", "bilans clôturés")})`
            : "rien de versé encore"}
          {pot.bilans_ouverts > 0 &&
            ` · ${euros(pot.estime_cents)} estimés sur ${pot.bilans_ouverts} ${pluriel(pot.bilans_ouverts, "bilan à clôturer", "bilans à clôturer")}`}
        </p>
      )}

      {totaux.remises_cents > 0 && (
        <p className="m-0 text-[15px] text-texte-discret" data-testid="remises">
          Les codes promo ont retiré {euros(totaux.remises_cents)} aux inscriptions (déjà déduits de l'attendu).
        </p>
      )}

      {totaux.reste_a_encaisser_cents > 0 && <ResteAEncaisser f={f} />}

      {f.vide && (
        <div className={`${carte} flex flex-col items-start gap-3 p-6`} data-testid="vide">
          <h2 className={titreSection}>Pas encore de données financières</h2>
          <p className="m-0 text-encre-douce">
            Les recettes viennent des inscriptions payées ; rattache des dépenses/recettes à une activité dans Administratif pour compléter le bilan.
          </p>
          <Lien
            url={f.liens.administratif_depenses}
            className={`inline-flex min-h-11 items-center rounded-full border border-encre/20 px-4 font-bold text-encre no-underline ${focus}`}
          >
            Rattacher une dépense dans Administratif
          </Lien>
        </div>
      )}

    </div>
  );
}

function ResteAEncaisser({ f }: { f: FinancesAcademy }) {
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
          <LigneResteAEncaisser key={r.id} r={r} />
        ))}
      </ul>
    </section>
  );
}

function LigneResteAEncaisser({ r }: { r: LigneReste }) {
  return (
    <li className="border-b border-encre/10 last:border-0">
      <Lien url={r.url} className={`flex min-h-11 flex-col gap-1 px-4 py-3 text-encre sm:flex-row sm:items-center sm:gap-3 no-underline hover:bg-survol-liste ${focus}`} data-testid="reste-ligne">
        <span className="min-w-0 flex-1">
          <span className="block font-bold [overflow-wrap:anywhere]">{r.nom}</span>
          <span className="block text-sm text-texte-discret">
            {euros(r.attendu_cents)} attendus · {euros(r.encaisse_cents)} encaissés
          </span>
          {r.en_retard_cents > 0 && (
            <span className="block text-sm font-bold tabular-nums text-ton-erreur">
              dont {euros(r.en_retard_cents)} en retard ({r.en_retard_personnes} {pluriel(r.en_retard_personnes, "personne", "personnes")})
            </span>
          )}
        </span>
        <span className="flex-none font-black tabular-nums text-ton-attention">{euros(r.reste_cents)}</span>
      </Lien>
    </li>
  );
}

// Les colonnes d'un bilan : à l'écran large, une ligne d'en-têtes (décorative)
// au-dessus de lignes alignées ; à l'étroit, chaque montant porte son libellé.
// Dans les deux cas, chaque montant est nommé pour un lecteur d'écran (dt).
const colonnes = "grid grid-cols-2 gap-x-4 gap-y-2 md:grid-cols-[minmax(0,2.2fr)_repeat(4,minmax(0,1fr))] md:items-baseline";
const libelleColonne = "text-xs font-bold uppercase tracking-[0.08em] text-texte-discret md:sr-only";

function Montant({ libelle, children, className = "" }: { libelle: string; children: ReactNode; className?: string }) {
  return (
    <div className="flex min-w-0 flex-col md:text-right">
      <dt className={libelleColonne}>{libelle}</dt>
      <dd className={`m-0 tabular-nums ${className}`}>{children}</dd>
    </div>
  );
}

function EnTetes({ premiere, autres }: { premiere: string; autres: string[] }) {
  return (
    <div aria-hidden="true" className={`${colonnes} hidden border-b border-encre/10 px-5 py-2.5 text-xs font-bold uppercase tracking-[0.08em] text-texte-discret md:grid`}>
      <span>{premiere}</span>
      {autres.map((a) => (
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
        <h2 id="coordination" className={titreSection}>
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
      <div className={`${carte} grid overflow-hidden md:grid-cols-[minmax(0,1fr)_minmax(0,1.1fr)]`}>
        <div className="flex flex-col justify-center gap-1 bg-tuile-lavande p-6" data-testid="available">
          <p className="m-0 text-sm font-bold text-encre-douce">{season.over ? "Disponible pour la saison" : "Disponible à ce jour"}</p>
          <p className={`m-0 text-[clamp(2rem,7vw,2.9rem)] font-black leading-tight tabular-nums ${teinteSolde(e.available_cents)}`}>{euros(e.available_cents)}</p>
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
          {next.activities} {pluriel(next.activities, "activité en cours ou à venir n'est pas comptée", "activités en cours ou à venir ne sont pas comptées")} : <span className="whitespace-nowrap">{euros(next.revenue_cents)}</span> de recettes et{" "}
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
      <dd className={`m-0 whitespace-nowrap font-bold tabular-nums ${teinteMontant(cents, "text-encre")}`}>{euros(cents)}</dd>
    </div>
  );
}

const amountHeads = ["Recettes", "Dépenses", "Pot commun", "Disponible"];

function Amounts({ e }: { e: { revenue_cents: number; expenses_cents: number; shared_cents: number; available_cents: number } }) {
  return (
    <>
      <Montant libelle="Recettes" className={teinteMontant(e.revenue_cents, "text-encre")}>
        {euros(e.revenue_cents)}
      </Montant>
      <Montant libelle="Dépenses" className={teinteMontant(e.expenses_cents, "text-encre")}>
        {euros(e.expenses_cents)}
      </Montant>
      <Montant libelle="Pot commun" className={teinteMontant(e.shared_cents, "text-encre")}>
        {euros(e.shared_cents)}
      </Montant>
      <Montant libelle="Disponible" className={`font-black ${teinteSolde(e.available_cents)}`}>
        {euros(e.available_cents)}
      </Montant>
    </>
  );
}

function ByType({ groups }: { groups: Season["by_type"] }) {
  return (
    <section aria-labelledby="argent-par-type" className="flex flex-col gap-3">
      <h2 id="argent-par-type" className={titreSection}>
        Par type d'activité
      </h2>
      <div className={`${carte} overflow-hidden`}>
        <EnTetes premiere="Type" autres={amountHeads} />
        <ul className="m-0 list-none p-0">
          {groups.map((g) => (
            <li key={g.type?.id ?? "sans-type"} className="border-b border-encre/10 px-5 py-3 last:border-0" data-testid="par-type">
              <dl className={`m-0 ${colonnes}`}>
                <div className="col-span-2 min-w-0 md:col-span-1">
                  <dt className="sr-only">Type</dt>
                  <dd className="m-0 flex min-w-0 items-center gap-2 font-bold text-encre">
                    <Pastille couleur={g.type?.couleur ?? null} />
                    <span className={`[overflow-wrap:anywhere] ${g.type ? "" : "text-texte-discret"}`}>{g.type?.nom ?? "Sans type"}</span>
                    <span className="flex-none text-sm font-normal text-texte-discret">
                      {g.activities} {pluriel(g.activities, "activité", "activités")}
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
function ByActivity({ season, rows }: { season: Season; rows: BilanActivite[] }) {
  const moved = rows.filter((r) => r.inscriptions_cents || r.autres_recettes_cents || r.depenses_cents);
  const ordered = [...moved.filter((r) => r.finished), ...moved.filter((r) => !r.finished)];
  return (
    <section aria-labelledby="argent-par-activite" className="flex flex-col gap-3">
      <h2 id="argent-par-activite" className={titreSection}>
        Activités {season.label ? `de la saison ${season.label}` : "sans date"}
      </h2>
      <div className={`${carte} overflow-hidden`}>
        <EnTetes premiere="Activité" autres={amountHeads} />
        <ul className="m-0 list-none p-0">
          {ordered.map((r) => (
            <li key={r.id} className="border-b border-encre/10 px-5 py-3 last:border-0" data-testid="par-activite">
              <dl className={`m-0 ${colonnes}`}>
                <div className="col-span-2 min-w-0 md:col-span-1">
                  <dt className="sr-only">Activité</dt>
                  <dd className="m-0">
                    <Lien url={r.url} className={`inline-flex min-h-11 items-center font-bold text-encre underline-offset-2 hover:underline [overflow-wrap:anywhere] md:min-h-0 ${focus}`}>
                      {r.nom}
                    </Lien>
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
