import type { ReactNode } from "react";
import { useSearchParams } from "react-router";
import {
  euros,
  useAccueilAdministratif,
  type AccueilAdministratif,
  type BlocEnSuspens,
  type Echeance,
  type LigneATraiter,
  type PieceRecente,
} from "../../api/administratif";
import { carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";

// v2 : l'accueil d'Administratif (v1 `administratio/overview`), avec les mêmes
// chiffres : les indicateurs de la période et leur écart à l'an passé, l'argent
// en suspens, ce qui demande un geste, les échéances et les pièces récentes.
// Chaque chiffre suit la structure et l'exercice choisis dans la barre. Les
// pièces et les listes s'ouvrent en v1 tant que leur écran v2 n'existe pas.

const ACCENT = "var(--color-pole-heroes)";
const lien = `font-bold text-[var(--color-pole-heroes)] underline ${focus}`;

const pluriel = (n: number, un: string, plusieurs: string) => (n === 1 ? un : plusieurs).replace("%{n}", String(n));

const versDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
// « 5 déc » (v1 : `%-d %b`, sans le point).
const jourMois = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: "UTC" }).format(versDate(iso)).replace(".", "");
const dateComplete = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(versDate(iso));

export function Accueil() {
  const [params] = useSearchParams();
  const lentille = useLentilleAdministratif();
  const requete = useAccueilAdministratif(
    { structure_id: params.get("structure_id"), exercice: params.get("exercice"), periode: params.get("periode") },
    lentille === true,
  );

  return (
    <CadreAdministratif
      titre="Accueil"
      ecran="overview"
      lentille={lentille}
      requete={requete}
      sousTitre={(a) => [a.contexte.structure?.nom ?? "Toutes les structures", a.periode.libelle].join(" · ")}
      actions={(a) => <ChoixPeriode accueil={a} />}
    >
      {(a) => <Contenu accueil={a} chargement={requete.isPlaceholderData} />}
    </CadreAdministratif>
  );
}

// Ce trimestre ou l'exercice entier, quand le trimestre en cours est dans l'exercice.
function ChoixPeriode({ accueil }: { accueil: AccueilAdministratif }) {
  const [params] = useSearchParams();
  const { trimestre, actif, annee } = accueil.periode;
  if (!trimestre) return null;
  const vers = (periode: string | null) => {
    const p = new URLSearchParams(params);
    if (periode) p.set("periode", periode);
    else p.delete("periode");
    const q = p.toString();
    return `/app/administratif${q ? `?${q}` : ""}`;
  };
  const options = [
    { libelle: trimestre.libelle, url: vers(trimestre.cle), courant: actif === "trimestre" },
    { libelle: `Exercice ${annee}`, url: vers(null), courant: actif === "exercice" },
  ];
  return (
    <nav aria-label="Période des indicateurs" className="inline-flex rounded-full bg-loam-900/5 p-1">
      <ul className="m-0 flex list-none gap-1 p-0">
        {options.map((o) => (
          <li key={o.libelle}>
            <Lien
              url={o.url}
              aria-current={o.courant ? "page" : undefined}
              className={`inline-flex min-h-11 items-center rounded-full px-4 text-sm no-underline ${focus} ${o.courant ? "bg-white font-bold text-loam-900 shadow-sm" : "text-loam-700"}`}
            >
              {o.libelle}
            </Lien>
          </li>
        ))}
      </ul>
    </nav>
  );
}

function Contenu({ accueil, chargement }: { accueil: AccueilAdministratif; chargement: boolean }) {
  return (
    <div className="flex min-w-0 flex-col gap-8" aria-busy={chargement || undefined}>
      <p role="status" className="sr-only">
        {chargement ? "Mise à jour des chiffres…" : ""}
      </p>
      <Indicateurs accueil={accueil} />
      {accueil.vide ? (
        <div className={`${carte} p-6`} data-testid="accueil-vide">
          <h2 className="m-0 text-xl font-black text-loam-900">Les finances du hub, en un coup d'œil</h2>
          <p className="mb-0 mt-2 text-loam-700">Ajoute des dépenses et des recettes : le solde, la caisse et l'activité s'afficheront ici.</p>
        </div>
      ) : (
        <>
          {accueil.en_suspens && (
            <div className="grid min-w-0 gap-6 lg:grid-cols-2">
              <EnSuspens bloc={accueil.en_suspens.a_payer} testid="a-payer" />
              <EnSuspens bloc={accueil.en_suspens.a_encaisser} testid="a-encaisser" />
            </div>
          )}
          <div className="grid min-w-0 gap-8 xl:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]">
            {accueil.a_traiter && <ATraiter total={accueil.a_traiter.total} lignes={accueil.a_traiter.lignes} />}
            <div className="flex min-w-0 flex-col gap-8">
              {accueil.echeances.length > 0 && <Echeances echeances={accueil.echeances} />}
              {accueil.recentes && <PiecesRecentes recentes={accueil.recentes} />}
            </div>
          </div>
        </>
      )}
    </div>
  );
}

// ── Indicateurs ──────────────────────────────────────────────────────────────

function Indicateurs({ accueil }: { accueil: AccueilAdministratif }) {
  const { recettes, depenses, resultat, caisse, annee_comparee } = accueil.indicateurs;
  return (
    <section aria-labelledby="indicateurs-titre">
      <h2 id="indicateurs-titre" className="sr-only">
        Indicateurs
      </h2>
      <ul className={`${carte} m-0 grid list-none grid-cols-1 gap-px overflow-hidden bg-loam-100 p-0 min-[400px]:grid-cols-2 xl:grid-cols-4`} data-testid="indicateurs">
        <Tuile libelle="Recettes" cents={recettes.cents} serie={recettes.serie} testid="kpi-recettes">
          <Ecart pct={recettes.ecart} annee={annee_comparee} />
        </Tuile>
        <Tuile libelle="Dépenses" cents={depenses.cents} serie={depenses.serie} testid="kpi-depenses">
          <Ecart pct={depenses.ecart} annee={annee_comparee} inverse />
        </Tuile>
        <Tuile libelle="Résultat" cents={resultat.cents} serie={resultat.serie} testid="kpi-resultat">
          {resultat.pot_commun_cents > 0 && <p className="mb-0 mt-1 text-xs text-loam-600">dont pot commun {euros(resultat.pot_commun_cents)}</p>}
        </Tuile>
        <Tuile libelle={caisse.au ? `Caisse au ${dateComplete(caisse.au)}` : "Caisse"} cents={caisse.cents} serie={caisse.serie} url={caisse.url} testid="kpi-caisse" />
      </ul>
    </section>
  );
}

function Tuile({
  libelle,
  cents,
  serie,
  url,
  testid,
  children,
}: {
  libelle: string;
  cents: number;
  serie: number[];
  url?: string;
  testid: string;
  children?: ReactNode;
}) {
  const corps = (
    <>
      <span className="block text-xs font-bold text-loam-600">{libelle}</span>
      <span className={`mt-1 block text-2xl font-black tabular-nums ${cents < 0 ? "text-danger-700" : "text-loam-900"}`} data-testid={testid}>
        {euros(cents)}
      </span>
    </>
  );
  return (
    <li className="min-w-0 bg-white">
      {url ? (
        <Lien url={url} className={`block min-h-full p-5 no-underline hover:bg-loam-50 ${focus}`}>
          {corps}
          <Courbe serie={serie} />
        </Lien>
      ) : (
        <div className="p-5">
          {corps}
          {children}
          <Courbe serie={serie} />
        </div>
      )}
    </li>
  );
}

// L'écart à la même période de l'an passé, à date. Pour les dépenses, une
// hausse est une mauvaise nouvelle. Le signe le dit, pas seulement la couleur.
function Ecart({ pct, annee, inverse = false }: { pct: number | null; annee: number; inverse?: boolean }) {
  if (pct === null) return null;
  const bon = inverse ? pct <= 0 : pct >= 0;
  return (
    <p className={`mb-0 mt-1 text-xs font-bold ${bon ? "text-feuille-700" : "text-danger-700"}`}>
      {pct < 0 ? "−" : "+"}
      {Math.abs(pct)} % vs {annee} à date
    </p>
  );
}

// La courbe mensuelle (v1 `administratio_sparkline`) : décorative, le chiffre
// est écrit au-dessus. Rien sous deux mois non nuls.
function Courbe({ serie }: { serie: number[] }) {
  if (serie.filter((v) => v !== 0).length < 2) return null;
  const min = Math.min(...serie);
  const max = Math.max(...serie);
  const etendue = max - min || 1;
  const pas = serie.length > 1 ? 120 / (serie.length - 1) : 0;
  const points = serie.map((v, i) => `${(i * pas).toFixed(1)},${(30 - ((v - min) * 28) / etendue).toFixed(1)}`).join(" ");
  return (
    <svg viewBox="0 0 120 32" preserveAspectRatio="none" aria-hidden="true" className="mt-3 block h-8 w-full" style={{ color: ACCENT }}>
      <polyline fill="none" stroke="currentColor" strokeWidth={1.5} vectorEffect="non-scaling-stroke" points={points} />
    </svg>
  );
}

// ── L'argent en suspens ──────────────────────────────────────────────────────

function EnSuspens({ bloc, testid }: { bloc: BlocEnSuspens; testid: string }) {
  const titreId = `suspens-${testid}`;
  return (
    <section aria-labelledby={titreId} className={`${carte} min-w-0 overflow-hidden`} data-testid={`suspens-${testid}`}>
      <div className="flex flex-wrap items-start justify-between gap-3 px-5 pb-3 pt-4">
        <div className="min-w-0">
          <h2 id={titreId} className="m-0 text-sm font-bold text-loam-700">
            {bloc.titre}
          </h2>
          <p className="m-0 mt-1 text-2xl font-black tabular-nums text-loam-900">{euros(bloc.total_cents)}</p>
          <p className="m-0 mt-0.5 text-xs text-loam-600">
            {bloc.nombre === 0 ? "Aucune pièce" : pluriel(bloc.nombre, "%{n} pièce", "%{n} pièces")}
            {bloc.en_traitement > 0 && ` · dont ${bloc.en_traitement} en traitement`}
            {bloc.en_retard > 0 && (
              <span className="font-bold text-danger-700">
                {" · "}
                {bloc.en_retard} en retard ({euros(bloc.en_retard_cents)})
              </span>
            )}
          </p>
        </div>
        <Lien url={bloc.url} className={`inline-flex min-h-11 flex-none items-center text-sm ${lien}`}>
          Voir la liste<span className="sr-only"> : {bloc.titre}</span>
        </Lien>
      </div>
      {bloc.pieces.length === 0 ? (
        <p className="m-0 border-t border-loam-100 px-5 py-5 text-sm text-loam-600">{bloc.vide}</p>
      ) : (
        <>
          <ul className="m-0 list-none divide-y divide-loam-100 border-t border-loam-100 p-0">
            {bloc.pieces.map((p) => (
              <li key={p.id}>
                <Lien url={p.url} data-testid="piece-en-suspens" className={`flex min-h-11 items-center gap-3 px-5 py-2.5 no-underline hover:bg-loam-50 ${focus}`}>
                  <span className={`h-2 w-2 flex-none rounded-full ${p.jours_de_retard !== null ? "bg-danger-500" : "bg-loam-200"}`} aria-hidden="true" />
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-sm font-bold text-loam-900">{p.libelle}</span>
                    {(p.detail || p.en_traitement) && (
                      <span className="block truncate text-xs text-loam-600">{[p.detail, p.en_traitement ? "En traitement" : null].filter(Boolean).join(" · ")}</span>
                    )}
                  </span>
                  <span className="flex flex-none flex-col items-end">
                    <span className="text-sm font-bold tabular-nums text-loam-900">{euros(p.montant_cents)}</span>
                    {p.jours_de_retard !== null ? (
                      <span className="text-xs font-bold text-danger-700">{pluriel(p.jours_de_retard, "En retard de %{n} jour", "En retard de %{n} jours")}</span>
                    ) : (
                      <span className="text-xs text-loam-600">Échéance {jourMois(p.echeance)}</span>
                    )}
                  </span>
                </Lien>
              </li>
            ))}
          </ul>
          {bloc.autres > 0 && (
            <Lien url={bloc.url} className={`flex min-h-11 items-center border-t border-loam-100 px-5 text-xs font-bold text-loam-700 no-underline hover:bg-loam-50 ${focus}`}>
              {pluriel(bloc.autres, "Et %{n} autre pièce", "Et %{n} autres pièces")}
            </Lien>
          )}
        </>
      )}
    </section>
  );
}

// ── À traiter ────────────────────────────────────────────────────────────────

const TONS: Record<LigneATraiter["ton"], string> = { urgent: "bg-danger-500", a_faire: "bg-humus-400", association: "bg-brand-400" };

function ATraiter({ total, lignes }: { total: number; lignes: LigneATraiter[] }) {
  return (
    <section aria-labelledby="a-traiter-titre" className="min-w-0" data-testid="a-traiter">
      <div className="mb-3 flex flex-wrap items-baseline gap-x-2">
        <h2 id="a-traiter-titre" className="m-0 text-lg font-black text-loam-900">
          À traiter
        </h2>
        {total > 0 && <span className="text-xs text-loam-600">{pluriel(total, "%{n} élément demande un geste", "%{n} éléments demandent un geste")}</span>}
      </div>
      {lignes.length === 0 ? (
        <p className={`${carte} m-0 px-4 py-5 text-sm text-loam-600`}>Rien à traiter, tout est à jour.</p>
      ) : (
        <ul className={`${carte} m-0 list-none divide-y divide-loam-100 overflow-hidden p-0`}>
          {lignes.map((l) => (
            <li key={l.cle}>
              <Lien url={l.url} data-testid={`ligne-${l.cle}`} className={`flex min-h-14 items-center gap-4 px-4 py-3 no-underline hover:bg-loam-50 ${focus}`}>
                <span className={`h-2 w-2 flex-none rounded-full ${TONS[l.ton]}`} aria-hidden="true" />
                <span className="min-w-0 flex-1">
                  <span className="block text-sm font-bold text-loam-900">{l.libelle}</span>
                  {l.indice && <span className="block text-xs text-loam-600">{l.indice}</span>}
                </span>
                <span className="flex flex-none items-center gap-3">
                  {l.montant_cents !== null && <span className="text-sm font-bold tabular-nums text-loam-700">{euros(l.montant_cents)}</span>}
                  <span className="rounded-full bg-loam-100 px-2 text-xs font-bold leading-5 tabular-nums text-loam-700">
                    {l.nombre}
                    <span className="sr-only"> {l.nombre === 1 ? "élément" : "éléments"}</span>
                  </span>
                </span>
              </Lien>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

// ── Échéances ────────────────────────────────────────────────────────────────

function Echeances({ echeances }: { echeances: Echeance[] }) {
  return (
    <section aria-labelledby="echeances-titre" data-testid="echeances">
      <h2 id="echeances-titre" className="mb-3 mt-0 text-lg font-black text-loam-900">
        Échéances
      </h2>
      <ul className={`${carte} m-0 list-none divide-y divide-loam-100 overflow-hidden p-0`}>
        {echeances.map((e) => {
          const proche = e.jours <= 7;
          return (
            <li key={`${e.cle}-${e.date}`}>
              <Lien url={e.url} data-testid={`echeance-${e.cle}`} className={`flex min-h-11 items-center gap-3 px-4 py-3 no-underline hover:bg-loam-50 ${focus}`}>
                <span
                  className={`flex h-11 w-11 flex-none flex-col items-center justify-center rounded-lg border ${proche ? "border-humus-200 bg-humus-50" : "border-loam-100 bg-loam-50"}`}
                >
                  <span className="text-base font-black leading-none text-loam-900">{versDate(e.date).getUTCDate()}</span>
                  <span className="text-xs text-loam-600">{new Intl.DateTimeFormat("fr-BE", { month: "short", timeZone: "UTC" }).format(versDate(e.date)).replace(".", "")}</span>
                </span>
                <span className="min-w-0 flex-1">
                  <span className="block truncate text-sm font-bold text-loam-900">{e.titre}</span>
                  {e.detail && <span className="block truncate text-xs text-loam-600">{e.detail}</span>}
                </span>
                {proche && (
                  <span className="flex-none rounded-full bg-humus-100 px-2 text-xs font-bold leading-5 text-humus-700">
                    {e.jours <= 0 ? "Aujourd'hui" : `Dans ${e.jours} j`}
                  </span>
                )}
              </Lien>
            </li>
          );
        })}
      </ul>
    </section>
  );
}

// ── Pièces récentes ──────────────────────────────────────────────────────────

function PiecesRecentes({ recentes }: { recentes: NonNullable<AccueilAdministratif["recentes"]> }) {
  const blocs = [
    { cle: "recettes", titre: "Recettes récentes", vide: "Aucune recette récente.", ...recentes.recettes },
    { cle: "depenses", titre: "Dépenses récentes", vide: "Aucune dépense récente.", ...recentes.depenses },
  ];
  return (
    <section aria-labelledby="pieces-titre" data-testid="pieces-recentes">
      <h2 id="pieces-titre" className="mb-3 mt-0 text-lg font-black text-loam-900">
        Pièces récentes
      </h2>
      <div className="flex flex-col gap-5">
        {blocs.map((b) => (
          <div key={b.cle}>
            <div className="mb-2 flex items-center justify-between gap-3">
              <h3 id={`recentes-${b.cle}`} className="m-0 text-xs font-bold text-loam-600">
                {b.titre}
              </h3>
              <Lien url={b.url} className={`inline-flex min-h-11 items-center text-xs ${lien}`}>
                Tout voir<span className="sr-only"> : {b.titre}</span>
              </Lien>
            </div>
            {b.pieces.length === 0 ? (
              <p className="m-0 rounded-xl border border-dashed border-loam-200 px-4 py-5 text-center text-sm text-loam-600">{b.vide}</p>
            ) : (
              <ul aria-labelledby={`recentes-${b.cle}`} className={`${carte} m-0 list-none divide-y divide-loam-100 overflow-hidden p-0`} data-testid={`recentes-${b.cle}`}>
                {b.pieces.map((p) => (
                  <PieceRecenteLigne key={p.id} piece={p} />
                ))}
              </ul>
            )}
          </div>
        ))}
      </div>
    </section>
  );
}

function PieceRecenteLigne({ piece }: { piece: PieceRecente }) {
  const date = piece.date ? jourMois(piece.date) : null;
  return (
    <li>
      <Lien url={piece.url} className={`flex min-h-11 items-center justify-between gap-3 px-4 py-2.5 no-underline hover:bg-loam-50 ${focus}`}>
        <span className="min-w-0">
          <span className="block truncate text-sm font-bold text-loam-800">{piece.libelle ?? "Sans libellé"}</span>
          {(date || piece.detail) && <span className="block truncate text-xs text-loam-600">{[date && date.charAt(0).toUpperCase() + date.slice(1), piece.detail].filter(Boolean).join(" · ")}</span>}
        </span>
        <span className="flex-none text-sm font-bold tabular-nums text-loam-900">{euros(piece.montant_cents)}</span>
      </Lien>
    </li>
  );
}
