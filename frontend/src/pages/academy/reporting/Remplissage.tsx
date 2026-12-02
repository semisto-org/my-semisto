import type { ReactNode } from "react";
import { useRemplissageAcademy, type GroupeRemplissage, type LigneRemplissage, type RemplissageAcademy } from "../../../api/academyReporting";
import { ChromeReporting, Lien, Pastille, SansTaux, Tuile, carte, focus, pluriel, taux } from "./Commun";

// Reporting › Remplissage, d'après l'écran v1 `/academio/reporting` : « est-ce que
// ça se remplit ? ». En tête, les totaux du hub ; puis les activités groupées par
// type (chaque groupe porte son propre remplissage), dans l'ordre des dates. Une
// activité annulée reste visible, barrée et marquée « Annulée ». Lecture seule :
// chaque chiffre est celui du service v1 (Academio::Remplissage).

export function Remplissage() {
  return (
    <ChromeReporting sousOnglet="filling" requete={useRemplissageAcademy} charger="Chargement du remplissage…">
      {(r) => <Contenu r={r} />}
    </ChromeReporting>
  );
}

function Contenu({ r }: { r: RemplissageAcademy }) {
  if (r.groupes.length === 0) {
    return (
      <div className={`${carte} flex flex-col gap-2 p-6`} data-testid="vide">
        <h2 className="m-0 text-xl font-black text-loam-900">Rien à agréger pour l'instant</h2>
        <p className="m-0 text-loam-700">Crée une activité de formation (projet Academy) dans ce hub pour voir ses chiffres apparaître ici.</p>
      </div>
    );
  }
  const t = r.totaux;
  return (
    <div className="flex min-w-0 flex-col gap-6">
      <section aria-labelledby="remplissage-totaux">
        <h2 id="remplissage-totaux" className="sr-only">
          Totaux du hub
        </h2>
        <dl className="m-0 grid grid-cols-2 gap-3 lg:grid-cols-4" data-testid="totaux">
          <Tuile libelle="Activités actives" valeur={String(t.activites)} teinte="text-brand-700" />
          <Tuile libelle="Total inscrits" valeur={String(t.inscrits)} teinte="text-brand-700" />
          <Tuile libelle="Remplissage moyen" valeur={t.remplissage === null ? <span aria-hidden="true">–</span> : taux(t.remplissage)} teinte="text-brand-700" aide={t.remplissage === null ? "Non calculable." : undefined} />
          <Tuile libelle="Présence moyenne" valeur={t.presence === null ? <span aria-hidden="true">–</span> : taux(t.presence)} teinte="text-brand-700" aide={t.presence === null ? "Non calculable." : undefined} />
        </dl>
      </section>

      {r.groupes.map((g) => (
        <Groupe key={g.type?.id ?? "sans-type"} g={g} />
      ))}

      <div className="flex flex-col items-start gap-1 text-sm leading-relaxed text-loam-600">
        <p className="m-0">Les « places » sont celles déclarées sur l'activité ; à défaut, la somme des quotas de catégories.</p>
        <Lien url={r.liens.finances} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline underline-offset-2 ${focus}`}>
          L'argent attendu et encaissé est dans Finances.
        </Lien>
      </div>
    </div>
  );
}

// Un taux en pourcentage, et sa barre (décorative) ; la barre du remplissage est
// bornée à 100 %, le chiffre ne l'est pas.
function Taux({ valeur, borne }: { valeur: number | null; borne: boolean }) {
  if (valeur === null) return <SansTaux />;
  const largeur = Math.round((borne ? Math.min(valeur, 1) : valeur) * 100);
  return (
    <span className="inline-flex items-center gap-2 md:justify-end">
      <span aria-hidden="true" className="inline-block h-1.5 w-12 overflow-hidden rounded-full bg-loam-900/10">
        <span className="block h-full rounded-full bg-brand-600" style={{ width: `${largeur}%` }} />
      </span>
      <span className="font-bold tabular-nums text-loam-900">{taux(valeur)}</span>
    </span>
  );
}

// Un lieu qui est un lien de visio ne s'affiche pas tel quel (comme la frise et
// le Jour J) : le lien d'une séance ne fuit pas dans un tableau d'agrégats.
const enLigne = (lieu: string) => /^https?:\/\//i.test(lieu.trim());

function InscritsSurPlaces({ inscrits, places }: { inscrits: number; places: number }) {
  return (
    <>
      {inscrits}
      {places > 0 && (
        <span className="text-loam-600">
          <span aria-hidden="true"> / </span>
          <span className="sr-only"> sur </span>
          {places}
        </span>
      )}
    </>
  );
}

const colonnes = "grid grid-cols-2 gap-x-4 gap-y-2 md:grid-cols-[minmax(0,2fr)_minmax(0,1.3fr)_minmax(0,1fr)_minmax(0,0.9fr)_minmax(0,1fr)_minmax(0,0.6fr)_minmax(0,1fr)] md:items-baseline";
const libelleColonne = "text-xs font-bold uppercase tracking-[0.08em] text-loam-600 md:sr-only";
const ENTETES = ["Dates", "Lieu", "Inscrits", "Remplissage", "Séances", "Présence"];

function Cellule({ libelle, children, droite = false }: { libelle: string; children: ReactNode; droite?: boolean }) {
  return (
    <div className={`flex min-w-0 flex-col ${droite ? "md:text-right" : ""}`}>
      <dt className={libelleColonne}>{libelle}</dt>
      <dd className="m-0 tabular-nums text-loam-800 [overflow-wrap:anywhere]">{children}</dd>
    </div>
  );
}

function Groupe({ g }: { g: GroupeRemplissage }) {
  const nom = g.type?.nom ?? "Sans type";
  return (
    <section aria-labelledby={`groupe-${g.type?.id ?? "sans-type"}`} className={`${carte} overflow-hidden`} data-testid="groupe">
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 border-b border-loam-900/10 bg-loam-900/[.03] px-5 py-3">
        <h2 id={`groupe-${g.type?.id ?? "sans-type"}`} className="m-0 flex min-w-0 items-center gap-2 text-lg font-black text-loam-900">
          <Pastille couleur={g.type?.couleur ?? null} />
          <span className="[overflow-wrap:anywhere]">{nom}</span>
          <span className="text-sm font-normal text-loam-600">
            {g.activites} {pluriel(g.activites, "activité", "activités")}
          </span>
        </h2>
        <dl className="m-0 flex flex-wrap items-center gap-x-5 gap-y-1 text-[15px]">
          <div className="flex items-baseline gap-1.5">
            <dt className="text-sm text-loam-600">Inscrits</dt>
            <dd className="m-0 font-bold tabular-nums text-loam-900" data-testid="groupe-inscrits">
              <InscritsSurPlaces inscrits={g.inscrits} places={g.places} />
            </dd>
          </div>
          <div className="flex items-baseline gap-1.5">
            <dt className="text-sm text-loam-600">Remplissage</dt>
            <dd className="m-0">
              <Taux valeur={g.remplissage} borne />
            </dd>
          </div>
        </dl>
      </div>
      <div aria-hidden="true" className={`${colonnes} hidden border-b border-loam-900/10 px-5 py-2 text-xs font-bold uppercase tracking-[0.08em] text-loam-600 md:grid`}>
        <span>Activité</span>
        {ENTETES.map((e, i) => (
          <span key={e} className={i >= 2 ? "text-right" : ""}>
            {e}
          </span>
        ))}
      </div>
      <ul className="m-0 list-none p-0">
        {g.lignes.map((l) => (
          <Ligne key={l.id} l={l} />
        ))}
      </ul>
    </section>
  );
}

function Ligne({ l }: { l: LigneRemplissage }) {
  return (
    <li className={`border-b border-loam-900/10 px-5 py-3 last:border-0 ${l.annulee ? "bg-loam-900/[.03]" : ""}`} data-testid="ligne" data-annulee={l.annulee || undefined}>
      <dl className={`m-0 ${colonnes}`}>
        <div className="col-span-2 min-w-0 md:col-span-1">
          <dt className="sr-only">Activité</dt>
          <dd className="m-0 flex flex-wrap items-center gap-x-2">
            <Lien
              url={l.url}
              className={`inline-flex min-h-11 items-center font-bold underline-offset-2 hover:underline [overflow-wrap:anywhere] ${focus} ${
                l.annulee ? "text-loam-600 line-through decoration-loam-400" : "text-loam-900"
              }`}
            >
              {l.nom}
            </Lien>
            {l.annulee && <span className="whitespace-nowrap rounded-full bg-loam-900/10 px-2 py-0.5 text-xs font-bold text-loam-700">Annulée</span>}
          </dd>
        </div>
        <Cellule libelle="Dates">{l.dates ?? <span className="text-loam-600">Pas de date</span>}</Cellule>
        <Cellule libelle="Lieu">
          {l.lieu ? (
            enLigne(l.lieu) ? (
              "En visio"
            ) : (
              l.lieu
            )
          ) : (
            <span className="text-loam-400">
              <span aria-hidden="true">–</span>
              <span className="sr-only">non renseigné</span>
            </span>
          )}
        </Cellule>
        <Cellule libelle="Inscrits" droite>
          <InscritsSurPlaces inscrits={l.inscrits} places={l.places} />
          {l.en_attente_acompte > 0 && (
            <span className="block text-sm text-humus-700">
              +{l.en_attente_acompte} en attente d'acompte
            </span>
          )}
        </Cellule>
        <Cellule libelle="Remplissage" droite>
          <Taux valeur={l.remplissage} borne />
        </Cellule>
        <Cellule libelle="Séances" droite>
          {l.seances}
        </Cellule>
        <Cellule libelle="Présence" droite>
          <Taux valeur={l.presence} borne={false} />
        </Cellule>
      </dl>
    </li>
  );
}
