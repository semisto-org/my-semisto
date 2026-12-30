import { useRef } from "react";
import { Link, useSearchParams } from "react-router";
import { useFinances, type LigneFinances } from "../../api/rapports";
import { Echec } from "../../ui/Echec";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { useLentilleFinances } from "../finances/CadreFinances";
import { carte, CadreRapport, enEchec } from "./commun";

// « Finances » (v1 `reports/finance`) : recettes, dépenses et solde de
// l'exercice, global, par pôle et par projet, hors TVA. Lecture seule, avec le
// droit de la v1 (tout membre du hub). Le bilan par activité reste dans Academy.

// « 1 234,56 € », « −40,00 € » : l'écriture de la v1 (`eur_cents`), avec le vrai signe moins.
function euros(cents: number): string {
  const signe = cents < 0 ? "−" : "";
  const abs = Math.abs(Math.round(cents));
  const entiers = Math.floor(abs / 100).toString().replace(/\B(?=(\d{3})+(?!\d))/g, " ");
  return `${signe}${entiers},${String(abs % 100).padStart(2, "0")} €`;
}
const teinte = (cents: number) => (cents < 0 ? "text-ton-erreur" : "text-encre");

export function RapportFinances() {
  const [params, setParams] = useSearchParams();
  const annee = /^\d{4}$/.test(params.get("year") ?? "") ? params.get("year")! : undefined;
  const finance = useLentilleFinances() === true;
  const requete = useFinances(annee);
  const d = requete.data;
  // Le sélecteur reste monté après un échec : on garde les dernières années reçues.
  const dernieresAnnees = useRef<number[]>([]);
  if (d) dernieresAnnees.current = d.years;
  const anneeCourante = String(d?.year ?? annee ?? new Date().getFullYear());
  const annees = dernieresAnnees.current.length > 0 ? dernieresAnnees.current : [Number(anneeCourante)];

  return (
    <CadreRapport section="figures" titre="Par projet" intro="Recettes, dépenses et solde de l'exercice, projet par projet, hors TVA." pret={!!d} cle="finances" occupe={requete.isPlaceholderData}>
      <ListeCherchable
        etiquette="Exercice"
        etiquetteVisible="text-sm font-bold text-encre"
        options={annees.map((a) => ({ valeur: String(a), libelle: String(a) }))}
        valeur={anneeCourante}
        onChoisir={(v) => setParams((p) => { const n = new URLSearchParams(p); n.set("year", v); return n; }, { replace: true })}
        testId="finances-annee"
        className="w-[180px]"
      />
      {enEchec(requete) ? (
        <Echec quoi="ce rapport" requete={requete} testId="rapports-echec" />
      ) : !d ? null : (
        <>
          <dl className="m-0 grid gap-4 sm:grid-cols-3">
            <div className={`${carte} flex flex-col-reverse p-5`}>
              <dt className="text-sm text-texte-discret">Recettes</dt>
              <dd className="m-0 text-2xl font-black text-encre" data-testid="finances-recettes">{euros(d.total_revenues_cents)}</dd>
            </div>
            <div className={`${carte} flex flex-col-reverse p-5`}>
              <dt className="text-sm text-texte-discret">Dépenses</dt>
              <dd className="m-0 text-2xl font-black text-encre" data-testid="finances-depenses">{euros(d.total_expenses_cents)}</dd>
            </div>
            <div className={`${carte} flex flex-col-reverse p-5`}>
              <dt className="text-sm text-texte-discret">Solde</dt>
              <dd className={`m-0 text-2xl font-black ${teinte(d.balance_cents)}`} data-testid="finances-solde">{euros(d.balance_cents)}</dd>
            </div>
          </dl>
          {/* With the finance right, the pôles have their own page next to this one. */}
          {!finance && <Tableau titre="Par pôle" colonne="Pôle" lignes={d.by_pole} testId="finances-par-pole" />}
          <Tableau titre="Par projet" colonne="Projet" lignes={d.by_project} testId="finances-par-projet" />
          <section className={`${carte} p-5`} data-testid="finances-academy">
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
    </CadreRapport>
  );
}

function Tableau({ titre, colonne, lignes, testId }: { titre: string; colonne: string; lignes: LigneFinances[]; testId: string }) {
  return (
    <section className="flex flex-col gap-2" data-testid={testId}>
      <h2 className="m-0 text-lg font-black text-encre">{titre}</h2>
      {lignes.length === 0 ? (
        <p className={`m-0 ${carte} p-5 text-encre-douce`}>Aucune écriture sur cet exercice.</p>
      ) : (
        <div className={`${carte} overflow-x-auto p-2`}>
          <table className="w-full text-left text-sm md:text-courant">
            <caption className="sr-only">{titre}</caption>
            <thead>
              <tr className="text-texte-discret">
                <th scope="col" className="px-1.5 py-2 md:px-3 font-bold">{colonne}</th>
                <th scope="col" className="px-1.5 py-2 md:px-3 whitespace-nowrap text-right font-bold">Recettes</th>
                <th scope="col" className="px-1.5 py-2 md:px-3 whitespace-nowrap text-right font-bold">Dépenses</th>
                <th scope="col" className="px-1.5 py-2 md:px-3 whitespace-nowrap text-right font-bold">Solde</th>
              </tr>
            </thead>
            <tbody>
              {lignes.map((l, i) => (
                <tr key={`${l.label}-${i}`} data-testid="finances-ligne" className="border-t border-encre/10">
                  <th scope="row" className="px-1.5 py-2 md:px-3 font-bold text-encre">{l.label}</th>
                  <td className="px-1.5 py-2 md:px-3 whitespace-nowrap text-right text-encre-douce">{euros(l.revenues_cents)}</td>
                  <td className="px-1.5 py-2 md:px-3 whitespace-nowrap text-right text-encre-douce">{euros(l.expenses_cents)}</td>
                  <td className={`px-1.5 py-2 md:px-3 whitespace-nowrap text-right font-bold ${teinte(l.balance_cents)}`}>{euros(l.balance_cents)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
