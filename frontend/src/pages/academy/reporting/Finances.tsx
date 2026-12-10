import type { ReactNode } from "react";
import { useFinancesAcademy, type BilanActivite, type BilanType, type FinancesAcademy, type LigneReste } from "../../../api/academyReporting";
import { ChromeReporting, Lien, Pastille, Tuile, carte, euros, focus, pluriel, teinteMontant, teinteSolde } from "./Commun";

// Reporting › Finances (ex-« Argent »), d'après l'écran v1 `/academio/finances` et
// la maquette AcademyArgent : en tête, encaissé · attendu · en retard ; puis
// recettes, dépenses et solde ; le pot commun ; le reste à encaisser par session ;
// et les bilans par type et par activité, seulement si de l'argent a circulé.
// Lecture seule : chaque montant est celui du service v1 (Academio::FinancialReport).

export function Finances() {
  return (
    <ChromeReporting sousOnglet="finances" requete={useFinancesAcademy} charger="Chargement des finances…">
      {(f) => <Contenu f={f} />}
    </ChromeReporting>
  );
}

const titreSection = "m-0 text-xl font-black text-loam-900";

function Contenu({ f }: { f: FinancesAcademy }) {
  const { statut, totaux, pot_commun: pot } = f;
  const enRetard = statut.en_retard_cents > 0;
  return (
    <div className="flex min-w-0 flex-col gap-6">
      <section aria-labelledby="argent-etat">
        <h2 id="argent-etat" className="sr-only">
          Où en est l'argent
        </h2>
        <dl className="m-0 grid gap-3 sm:grid-cols-3" data-testid="statut">
          <Tuile libelle="Encaissé" valeur={euros(statut.encaisse_cents)} teinte="text-feuille-600" />
          <Tuile libelle="Attendu" valeur={euros(statut.attendu_cents)} teinte={teinteMontant(statut.attendu_cents, "text-loam-900")} aide="Pas encore exigible." />
          <Tuile
            libelle="En retard"
            valeur={euros(statut.en_retard_cents)}
            teinte={teinteMontant(statut.en_retard_cents, "text-danger-700")}
            alerte={enRetard}
            aide={
              statut.en_retard_personnes > 0
                ? `${statut.en_retard_personnes} ${pluriel(statut.en_retard_personnes, "personne à relancer", "personnes à relancer")}`
                : "Rien en retard."
            }
          />
        </dl>
      </section>

      <section aria-labelledby="argent-bilan">
        <h2 id="argent-bilan" className="sr-only">
          Bilan du hub
        </h2>
        <dl className="m-0 grid gap-3 sm:grid-cols-3" data-testid="totaux">
          <Tuile libelle="Recettes" valeur={euros(totaux.recettes_cents)} teinte="text-feuille-600" />
          <Tuile libelle="Dépenses" valeur={euros(totaux.depenses_cents)} teinte="text-danger-700" />
          <Tuile libelle="Solde net" valeur={euros(totaux.solde_cents)} teinte={teinteSolde(totaux.solde_cents)} testid="solde" />
        </dl>
      </section>

      {pot.bilans_clotures + pot.bilans_ouverts > 0 && (
        <p className={`${carte} m-0 px-5 py-3 text-[15px] text-loam-700`} data-testid="pot-commun">
          <strong className="text-loam-900">Pot commun :</strong>{" "}
          {pot.bilans_clotures > 0
            ? `${euros(pot.verse_cents)} versés (${pot.bilans_clotures} ${pluriel(pot.bilans_clotures, "bilan clôturé", "bilans clôturés")})`
            : "rien de versé encore"}
          {pot.bilans_ouverts > 0 &&
            ` · ${euros(pot.estime_cents)} estimés sur ${pot.bilans_ouverts} ${pluriel(pot.bilans_ouverts, "bilan à clôturer", "bilans à clôturer")}`}
        </p>
      )}

      {totaux.remises_cents > 0 && (
        <p className="m-0 text-[15px] text-loam-600" data-testid="remises">
          Les codes promo ont retiré {euros(totaux.remises_cents)} aux inscriptions (déjà déduits de l'attendu).
        </p>
      )}

      {totaux.reste_a_encaisser_cents > 0 && <ResteAEncaisser f={f} />}

      {f.vide && (
        <div className={`${carte} flex flex-col items-start gap-3 p-6`} data-testid="vide">
          <h2 className={titreSection}>Pas encore de données financières</h2>
          <p className="m-0 text-loam-700">
            Les recettes viennent des inscriptions payées ; rattache des dépenses/recettes à une activité dans Administratif pour compléter le bilan.
          </p>
          <Lien
            url={f.liens.administratif_depenses}
            className={`inline-flex min-h-11 items-center rounded-full border border-loam-900/20 px-4 font-bold text-loam-900 no-underline ${focus}`}
          >
            Rattacher une dépense dans Administratif
          </Lien>
        </div>
      )}

      {f.argent_a_circule && f.par_type.length > 0 && <ParType groupes={f.par_type} />}
      {f.argent_a_circule && f.par_activite.length > 0 && <ParActivite lignes={f.par_activite} />}
    </div>
  );
}

function ResteAEncaisser({ f }: { f: FinancesAcademy }) {
  return (
    <section aria-labelledby="argent-reste" className="flex flex-col gap-3 rounded-[22px] border border-humus-200 bg-humus-50 p-5" data-testid="reste">
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <h2 id="argent-reste" className="m-0 text-xl font-black text-humus-700">
          Reste à encaisser
        </h2>
        <p className="m-0 text-2xl font-black tabular-nums text-humus-700">{euros(f.totaux.reste_a_encaisser_cents)}</p>
      </div>
      <p className="m-0 text-[15px] text-loam-700">
        {euros(f.totaux.attendu_cents)} engagés par les inscriptions, {euros(f.totaux.inscriptions_cents)} encaissés.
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
    <li className="border-b border-loam-900/10 last:border-0">
      <Lien url={r.url} className={`flex min-h-11 flex-col gap-1 px-4 py-3 text-loam-900 sm:flex-row sm:items-center sm:gap-3 no-underline hover:bg-loam-900/5 ${focus}`} data-testid="reste-ligne">
        <span className="min-w-0 flex-1">
          <span className="block font-bold [overflow-wrap:anywhere]">{r.nom}</span>
          <span className="block text-sm text-loam-600">
            {euros(r.attendu_cents)} attendus · {euros(r.encaisse_cents)} encaissés
          </span>
          {r.en_retard_cents > 0 && (
            <span className="block text-sm font-bold tabular-nums text-danger-700">
              dont {euros(r.en_retard_cents)} en retard ({r.en_retard_personnes} {pluriel(r.en_retard_personnes, "personne", "personnes")})
            </span>
          )}
        </span>
        <span className="flex-none font-black tabular-nums text-humus-700">{euros(r.reste_cents)}</span>
      </Lien>
    </li>
  );
}

// Les colonnes d'un bilan : à l'écran large, une ligne d'en-têtes (décorative)
// au-dessus de lignes alignées ; à l'étroit, chaque montant porte son libellé.
// Dans les deux cas, chaque montant est nommé pour un lecteur d'écran (dt).
const colonnes = "grid grid-cols-2 gap-x-4 gap-y-2 md:grid-cols-[minmax(0,2.2fr)_repeat(4,minmax(0,1fr))] md:items-baseline";
const libelleColonne = "text-xs font-bold uppercase tracking-[0.08em] text-loam-600 md:sr-only";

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
    <div aria-hidden="true" className={`${colonnes} hidden border-b border-loam-900/10 px-5 py-2.5 text-xs font-bold uppercase tracking-[0.08em] text-loam-600 md:grid`}>
      <span>{premiere}</span>
      {autres.map((a) => (
        <span key={a} className="text-right">
          {a}
        </span>
      ))}
    </div>
  );
}

function ParType({ groupes }: { groupes: BilanType[] }) {
  return (
    <section aria-labelledby="argent-par-type" className="flex flex-col gap-3">
      <h2 id="argent-par-type" className={titreSection}>
        Par type d'activité
      </h2>
      <div className={`${carte} overflow-hidden`}>
        <EnTetes premiere="Type" autres={["Activités", "Recettes", "Dépenses", "Solde net"]} />
        <ul className="m-0 list-none p-0">
          {groupes.map((g) => (
            <li key={g.type?.id ?? "sans-type"} className="border-b border-loam-900/10 px-5 py-3 last:border-0" data-testid="par-type">
              <dl className={`m-0 ${colonnes}`}>
                <div className="col-span-2 flex min-w-0 items-center gap-2 md:col-span-1">
                  <dt className="sr-only">Type</dt>
                  <dd className="m-0 flex min-w-0 items-center gap-2 font-bold text-loam-900">
                    <Pastille couleur={g.type?.couleur ?? null} />
                    <span className={`[overflow-wrap:anywhere] ${g.type ? "" : "text-loam-600"}`}>{g.type?.nom ?? "Sans type"}</span>
                  </dd>
                </div>
                <Montant libelle="Activités" className="text-loam-700">
                  {g.activites}
                </Montant>
                <Montant libelle="Recettes" className={teinteMontant(g.recettes_cents, "text-feuille-600")}>
                  {euros(g.recettes_cents)}
                </Montant>
                <Montant libelle="Dépenses" className={teinteMontant(g.depenses_cents, "text-danger-700")}>
                  {euros(g.depenses_cents)}
                </Montant>
                <Montant libelle="Solde net" className={`font-black ${teinteSolde(g.solde_cents)}`}>
                  {euros(g.solde_cents)}
                </Montant>
              </dl>
            </li>
          ))}
        </ul>
      </div>
    </section>
  );
}

function ParActivite({ lignes }: { lignes: BilanActivite[] }) {
  return (
    <section aria-labelledby="argent-par-activite" className="flex flex-col gap-3">
      <h2 id="argent-par-activite" className={titreSection}>
        Par activité
      </h2>
      <div className={`${carte} overflow-hidden`}>
        <EnTetes premiere="Activité" autres={["Inscriptions", "Autres recettes", "Dépenses", "Solde net"]} />
        <ul className="m-0 list-none p-0">
          {lignes.map((r) => (
            <li key={r.id} className="border-b border-loam-900/10 px-5 py-3 last:border-0" data-testid="par-activite">
              <dl className={`m-0 ${colonnes}`}>
                <div className="col-span-2 min-w-0 md:col-span-1">
                  <dt className="sr-only">Activité</dt>
                  <dd className="m-0">
                    <Lien url={r.url} className={`inline-flex min-h-11 items-center font-bold text-loam-900 underline-offset-2 hover:underline [overflow-wrap:anywhere] ${focus}`}>
                      {r.nom}
                    </Lien>
                    {r.type && <span className="block text-sm text-loam-600">{r.type}</span>}
                  </dd>
                </div>
                <Montant libelle="Inscriptions" className={teinteMontant(r.inscriptions_cents, "text-feuille-600")}>
                  {euros(r.inscriptions_cents)}
                  {r.en_attente_cents > 0 && <span className="block text-sm text-humus-700">+ {euros(r.en_attente_cents)} en attente</span>}
                </Montant>
                <Montant libelle="Autres recettes" className={teinteMontant(r.autres_recettes_cents, "text-loam-800")}>
                  {euros(r.autres_recettes_cents)}
                </Montant>
                <Montant libelle="Dépenses" className={teinteMontant(r.depenses_cents, "text-danger-700")}>
                  {euros(r.depenses_cents)}
                </Montant>
                <Montant libelle="Solde net" className={`font-black ${teinteSolde(r.solde_cents)}`}>
                  {euros(r.solde_cents)}
                  {r.pot_commun && (
                    <span className="block text-sm font-normal text-loam-600" data-testid="pot-commun-activite">
                      {r.pot_commun.cloture ? (
                        `Pot commun ${euros(r.pot_commun.cents)}`
                      ) : (
                        <>
                          Pot commun <span aria-hidden="true">≈</span>
                          <span className="sr-only">environ</span> {euros(r.pot_commun.cents)}
                        </>
                      )}
                    </span>
                  )}
                </Montant>
              </dl>
            </li>
          ))}
        </ul>
      </div>
      <p className="m-0 text-sm text-loam-600">
        Recettes = inscriptions encaissées + recettes de l'Administratif rattachées à l'activité. Dépenses = dépenses de l'Administratif rattachées.
      </p>
    </section>
  );
}
