import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import type { Calcul, ChampsCalcul, PagePrix } from "../../api/academyPrix";
import { euros } from "./EnteteSession";
import { aide, Bloc, bouton, champ, danger, etiquette, Fait, focus, principal, Refus, secondaire, type Agir } from "./PrixCommun";

// Le calcul du prix d'une session, d'après la section « Calcul du prix » de
// l'écran v1 `trainings#edit` (`price_estimates/_calculator`) : les coûts de la
// session et par participant·e, le remplissage visé, la marge, le prix pratiqué,
// et le prix conseillé qui se recalcule pendant qu'on tape. Le calcul est celui
// de `PriceEstimate` (et de `price_calculator_controller.js`), au centime près.
// « Enregistrer le calcul » et « Appliquer ce prix » partent à leur bouton.

const ARRONDI = 500;

// Ce que la v1 dit après chaque geste (`price_estimate.flash`).
const ENREGISTRE = "Calcul du prix enregistré.";
const REPARTI = "Le calcul repart du modèle de coûts du type.";

type Ligne = { cle: string; kind: string; per: "session" | "participant"; label: string; quantity: string; unit: string };

// Comme la v1 : virgule acceptée, tout le reste vaut 0.
const nombre = (v: string) => parseFloat(v.replace(",", ".")) || 0;
// La v1 affiche ses montants à deux décimales (« 1 550,00 € »).
const eur = (cents: number) => (cents / 100).toLocaleString("fr-BE", { style: "currency", currency: "EUR" });
const pourcent = (v: number) => String(v).replace(".", ",");

let suivant = 0;
const nouvelleCle = () => `l${++suivant}`;

export type Resultat = {
  totaux: number[];
  fixes: number;
  variables: number;
  participants: number;
  coutPlace: number | null;
  coutTotal: number | null;
  conseille: { ttc: number; htva: number } | null;
  pratique: { ttc: number; htva: number } | null;
  seuil: number | null | "jamais";
  retenuHtva: number | null;
  benefice: number | null;
  marge: number | null;
  potCommun: number | null;
};

// LE CALCUL, en direct : la même suite d'arrondis que la v1.
export function calculer(lignes: Ligne[], participantsTexte: string, margeTexte: string, pratiqueTexte: string, tva: number, taux: number | null): Resultat {
  const totaux = lignes.map((l) => Math.round(Math.max(nombre(l.quantity), 0) * Math.max(Math.round(nombre(l.unit) * 100), 0)));
  const somme = (per: string) => lignes.reduce((s, l, i) => (l.per === per ? s + totaux[i]! : s), 0);
  const fixes = somme("session");
  const variables = somme("participant");
  const participants = Math.max(parseInt(participantsTexte, 10) || 0, 0);
  const marge = Math.min(Math.max(nombre(margeTexte), 0), 95);
  const facteur = 1 + tva / 100;
  const coutPlace = participants > 0 ? Math.round(fixes / participants) + variables : null;
  const coutTotal = participants > 0 ? fixes + variables * participants : null;
  const vide = { totaux, fixes, variables, participants, coutPlace, coutTotal, conseille: null, pratique: null, seuil: null, retenuHtva: null, benefice: null, marge: null, potCommun: null };
  if (!coutPlace || coutPlace <= 0) return vide;

  const exact = Math.round(coutPlace / (1 - marge / 100));
  let ttc = Math.round((exact * facteur) / ARRONDI) * ARRONDI;
  if (ttc <= 0) ttc = ARRONDI;
  const htva = Math.round(ttc / facteur);
  const pratiqueTtc = Math.round(nombre(pratiqueTexte) * 100);
  const pratique = pratiqueTtc > 0 ? { ttc: pratiqueTtc, htva: Math.round(pratiqueTtc / facteur) } : null;
  const retenuHtva = pratique ? pratique.htva : htva;
  const unite = retenuHtva - variables;
  const benefice = participants * unite - fixes;
  const recette = participants * retenuHtva;
  return {
    ...vide,
    conseille: { ttc, htva },
    pratique,
    seuil: unite > 0 ? (fixes === 0 ? 0 : Math.ceil(fixes / unite)) : "jamais",
    retenuHtva,
    benefice,
    marge: recette > 0 ? Math.round((benefice * 1000) / recette) / 10 : null,
    potCommun: taux !== null ? (benefice > 0 && taux > 0 ? Math.round((benefice * taux) / 100) : 0) : null,
  };
}

const seuilTexte = (s: Resultat["seuil"]) =>
  s === null ? "" : s === "jamais" ? "jamais à ce prix" : s === 0 ? "dès la première inscription" : s === 1 ? "1 inscrit·e" : `${s} inscrit·es`;

function lignesDe(calcul: Calcul): Ligne[] {
  return calcul.estimation.lines.map((l) => ({
    cle: nouvelleCle(),
    kind: l.kind,
    per: l.per,
    label: l.label,
    quantity: l.quantity,
    unit: (l.unit_cents / 100).toFixed(2),
  }));
}

export function BlocCalcul({ page, occupe, agir, echos }: { page: PagePrix; occupe: boolean; agir: Agir; echos: (cle: string) => { refus: string | null; ok: string } }) {
  const c = page.calcul;
  const e = c.estimation;
  const ids = useId();
  const [lignes, setLignes] = useState<Ligne[]>(() => lignesDe(c));
  const [participants, setParticipants] = useState(e.participants ? String(e.participants) : "");
  const [marge, setMarge] = useState(String(e.margin_percent));
  const [pratique, setPratique] = useState(e.practiced_price_incl_vat_cents ? String(e.practiced_price_incl_vat_cents / 100) : "");
  const [confirmeRepartir, setConfirmeRepartir] = useState(false);
  const aFocaliser = useRef<string | null>(null);
  const echo = echos("calcul");

  // « Repartir du modèle » relit un autre calcul : le formulaire le reprend.
  const source = e.source;
  const dernier = useRef(c);
  useEffect(() => {
    if (dernier.current === c) return;
    dernier.current = c;
    if (source !== "session") {
      setLignes(lignesDe(c));
      setParticipants(c.estimation.participants ? String(c.estimation.participants) : "");
      setMarge(String(c.estimation.margin_percent));
      setPratique("");
    }
  }, [c, source]);

  useEffect(() => {
    const id = aFocaliser.current;
    if (!id) return;
    aFocaliser.current = null;
    document.getElementById(id)?.focus();
  }, [lignes]);
  useEffect(() => {
    if (!confirmeRepartir) return;
    const r = requestAnimationFrame(() => document.getElementById(`${ids}-question`)?.focus());
    return () => cancelAnimationFrame(r);
  }, [confirmeRepartir, ids]);

  const r = calculer(lignes, participants, marge, pratique, e.vat_rate, c.taux_pot_commun);
  const changer = (cle: string, champ: "label" | "quantity" | "unit", valeur: string) =>
    setLignes((ls) => ls.map((l) => (l.cle === cle ? { ...l, [champ]: valeur } : l)));
  const ajouter = (per: "session" | "participant") => {
    const cle = nouvelleCle();
    aFocaliser.current = `${ids}-${cle}-poste`;
    setLignes((ls) => [...ls, { cle, kind: "other", per, label: "", quantity: "1", unit: "" }]);
  };
  const retirer = (cle: string, per: string) => {
    // Le focus va à la ligne d'après dans le groupe, sinon au bouton d'ajout.
    const groupe = lignes.filter((l) => l.per === per);
    const i = groupe.findIndex((l) => l.cle === cle);
    const voisine = groupe[i + 1] ?? groupe[i - 1];
    aFocaliser.current = voisine ? `${ids}-${voisine.cle}-poste` : `${ids}-ajouter-${per}`;
    setLignes((ls) => ls.filter((l) => l.cle !== cle));
  };
  const champs = (): ChampsCalcul => ({
    participants,
    margin_percent: marge,
    practiced_price_euros: pratique,
    lines: lignes.map((l) => ({ kind: l.kind, per: l.per, label: l.label.trim(), quantity: l.quantity, unit_euros: l.unit })),
  });
  const envoyer = (ev: FormEvent<HTMLFormElement>) => {
    ev.preventDefault();
    if (occupe) return;
    const appliquer = (ev.nativeEvent as SubmitEvent).submitter?.getAttribute("value") === "appliquer";
    agir(
      { geste: "calcul", champs: champs(), appliquer },
      appliquer
        ? (rep) => `Prix de la session mis à ${euros((rep as { applied?: { price_cents?: number } }).applied?.price_cents ?? 0)} TVAC.`
        : ENREGISTRE,
      "calcul",
      "prix-calcul",
    );
  };

  const groupes = [
    { per: "session" as const, titre: "Coûts de la session", aide: "Payés une fois, quel que soit le nombre d'inscrit·es.", ajouter: "Ajouter un coût de la session" },
    { per: "participant" as const, titre: "Coûts par participant·e", aide: "Payés pour chaque inscrit·e.", ajouter: "Ajouter un coût par participant·e" },
  ];
  const grille = "sm:grid-cols-[minmax(0,1fr)_7.5rem_8.5rem_6.5rem_2.75rem]";

  return (
    <Bloc id="prix-calcul" titre="Calcul du prix">
      <p className="m-0 text-sm text-loam-600">Pars des coûts prévus pour fixer le prix demandé à chaque participant·e. Montants HTVA : la TVA de nos achats se récupère.</p>
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1 rounded-lg bg-brand-50 px-3 py-2 text-sm text-brand-800">
        <span>{c.source}</span>
        {c.repartir && !confirmeRepartir && (
          <button id={`${ids}-repartir`} type="button" onClick={() => setConfirmeRepartir(true)} className={`inline-flex min-h-11 items-center font-semibold underline ${focus}`}>
            Repartir du modèle du type
          </button>
        )}
      </div>
      {confirmeRepartir && (
        <div className="flex flex-wrap items-center gap-3 rounded-lg bg-danger-50 p-3">
          <p id={`${ids}-question`} tabIndex={-1} className="m-0 min-w-0 text-sm font-semibold text-danger-700 outline-none">
            Oublier le calcul de cette session et repartir du modèle de coûts du type ?
          </p>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={occupe}
              onClick={() => agir({ geste: "calcul_repartir" }, REPARTI, "calcul", "prix-calcul", () => setConfirmeRepartir(false))}
              className={danger}
            >
              Repartir du modèle
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirmeRepartir(false);
                requestAnimationFrame(() => document.getElementById(`${ids}-repartir`)?.focus());
              }}
              className={`${bouton} text-loam-700 hover:bg-loam-100`}
            >
              Annuler
            </button>
          </div>
        </div>
      )}

      <form onSubmit={envoyer} className="grid gap-6 lg:grid-cols-[minmax(0,1fr)_19rem]">
        <div className="flex min-w-0 flex-col gap-6">
          {groupes.map((g) => {
            const membres = lignes.map((l, i) => ({ l, total: r.totaux[i]! })).filter(({ l }) => l.per === g.per);
            return (
              <fieldset key={g.per} className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0" aria-describedby={`${ids}-${g.per}-aide`}>
                <legend className="p-0 text-sm font-bold text-loam-800">{g.titre}</legend>
                <p id={`${ids}-${g.per}-aide`} className={aide}>
                  {g.aide}
                </p>
                <div aria-hidden="true" className={`hidden gap-2 text-xs font-bold uppercase tracking-wide text-loam-600 sm:grid ${grille}`}>
                  <span>Poste</span>
                  <span>Quantité</span>
                  <span className="text-right">Montant unitaire HTVA</span>
                  <span className="text-right">Total</span>
                  <span />
                </div>
                <ul className="m-0 flex list-none flex-col gap-3 p-0 sm:gap-2">
                  {membres.map(({ l, total }) => {
                    const nom = l.label.trim() || c.genres[l.kind]?.libelle || "cette ligne";
                    return (
                      <li key={l.cle} className={`grid grid-cols-2 items-end gap-2 border-b border-loam-100 pb-3 sm:items-center sm:border-0 sm:pb-0 ${grille}`}>
                        <label className={`${etiquette} col-span-2 sm:col-span-1`}>
                          <span className="sm:sr-only">Poste</span>
                          <input
                            id={`${ids}-${l.cle}-poste`}
                            value={l.label}
                            onChange={(ev) => changer(l.cle, "label", ev.target.value)}
                            required
                            placeholder={c.genres.other?.libelle}
                            className={champ}
                          />
                        </label>
                        <label className={etiquette}>
                          <span className="sm:sr-only">Quantité</span>
                          <span className="flex items-center gap-1.5">
                            <input
                              type="number"
                              inputMode="decimal"
                              step="any"
                              min="0"
                              value={l.quantity}
                              onChange={(ev) => changer(l.cle, "quantity", ev.target.value)}
                              aria-describedby={`${ids}-${l.cle}-unite`}
                              className={`${champ} text-right tabular-nums`}
                            />
                            <span id={`${ids}-${l.cle}-unite`} className="w-9 flex-none text-xs font-normal text-loam-600">
                              {c.genres[l.kind]?.unite ?? "×"}
                            </span>
                          </span>
                        </label>
                        <label className={etiquette}>
                          <span className="sm:sr-only">Montant unitaire HTVA (€)</span>
                          <input
                            type="number"
                            inputMode="decimal"
                            step="0.01"
                            min="0"
                            value={l.unit}
                            onChange={(ev) => changer(l.cle, "unit", ev.target.value)}
                            placeholder="0,00"
                            className={`${champ} text-right tabular-nums`}
                          />
                        </label>
                        <p className="m-0 flex min-h-11 items-center justify-start text-sm font-semibold tabular-nums text-loam-800 sm:justify-end">
                          <span className="sr-only">Total : </span>
                          {eur(total)}
                        </p>
                        <button
                          type="button"
                          onClick={() => retirer(l.cle, l.per)}
                          aria-label={`Retirer la ligne ${nom}`}
                          className={`inline-flex h-11 w-11 items-center justify-center justify-self-end rounded-lg text-loam-600 hover:bg-loam-100 hover:text-danger-700 ${focus}`}
                        >
                          <span aria-hidden="true">×</span>
                        </button>
                      </li>
                    );
                  })}
                </ul>
                <p className="m-0">
                  <button id={`${ids}-ajouter-${g.per}`} type="button" onClick={() => ajouter(g.per)} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
                    {g.ajouter}
                  </button>
                </p>
              </fieldset>
            );
          })}

          <div className="grid gap-4 border-t border-loam-200 pt-4 sm:grid-cols-3">
            <div className="flex min-w-0 flex-col gap-1">
              <label className={etiquette}>
                Participant·es visé·es
                <input type="number" inputMode="numeric" min="1" step="1" value={participants} onChange={(ev) => setParticipants(ev.target.value)} aria-describedby={`${ids}-p-aide`} className={`${champ} tabular-nums`} />
              </label>
              <p id={`${ids}-p-aide`} className={aide}>
                Le remplissage sur lequel on répartit les coûts de la session.
              </p>
            </div>
            <div className="flex min-w-0 flex-col gap-1">
              <label className={etiquette}>
                Marge visée (%)
                <input type="number" inputMode="decimal" min="0" max="95" step="any" value={marge} onChange={(ev) => setMarge(ev.target.value)} aria-describedby={`${ids}-m-aide`} className={`${champ} tabular-nums`} />
              </label>
              <p id={`${ids}-m-aide`} className={aide}>
                Part du prix HTVA qui reste une fois les coûts payés.
              </p>
            </div>
            <div className="flex min-w-0 flex-col gap-1">
              <label className={etiquette}>
                Prix pratiqué TVAC (€)
                <input
                  type="number"
                  inputMode="decimal"
                  min="0"
                  step="any"
                  value={pratique}
                  onChange={(ev) => setPratique(ev.target.value)}
                  placeholder={r.conseille ? String(r.conseille.ttc / 100) : undefined}
                  aria-describedby={`${ids}-pp-aide`}
                  className={`${champ} tabular-nums`}
                />
              </label>
              <p id={`${ids}-pp-aide`} className={aide}>
                Le prix qu'on demanderait vraiment. Vide : on suit le prix conseillé.
              </p>
            </div>
          </div>
        </div>

        <aside aria-labelledby={`${ids}-resultat`} className="flex h-fit min-w-0 flex-col gap-4 rounded-xl border border-brand-100 bg-brand-50/40 p-4 lg:sticky lg:top-4">
          <div>
            <h3 id={`${ids}-resultat`} className="m-0 text-xs font-bold uppercase tracking-[0.13em] text-brand-700">
              Prix conseillé
            </h3>
            {r.conseille ? (
              <>
                <p className="m-0 mt-1 flex flex-wrap items-baseline gap-2">
                  <span className="text-4xl font-semibold tabular-nums text-brand-700">{eur(r.conseille.ttc)}</span>
                  <span className="text-sm font-semibold text-brand-700">TVAC</span>
                </p>
                <p className="m-0 text-sm text-loam-700">
                  <span className="tabular-nums">{eur(r.conseille.htva)}</span> HTVA · TVA {pourcent(e.vat_rate)} %
                </p>
                <p className="m-0 text-xs text-loam-600">Arrondi aux 5 €.</p>
                {r.pratique && (
                  <div className="mt-3 rounded-lg border border-brand-200 bg-white px-3 py-2">
                    <p className="m-0 text-xs font-bold uppercase tracking-[0.13em] text-loam-600">Prix pratiqué</p>
                    <p className="m-0 mt-0.5 flex items-baseline gap-2">
                      <span className="text-2xl font-semibold tabular-nums text-loam-800">{eur(r.pratique.ttc)}</span>
                      <span className="text-sm text-loam-700">TVAC</span>
                    </p>
                    <p className="m-0 text-sm text-loam-700">
                      <span className="tabular-nums">{eur(r.pratique.htva)}</span> HTVA
                    </p>
                  </div>
                )}
              </>
            ) : (
              <p className="m-0 mt-1 text-sm text-loam-700">Indique des coûts et un nombre de participant·es visé·es pour obtenir un prix.</p>
            )}
          </div>

          <dl className="m-0 flex flex-col gap-1.5 border-t border-brand-100 pt-3 text-sm">
            {(
              [
                ["Coûts de la session", eur(r.fixes)],
                ["Coûts par participant·e", eur(r.variables)],
                ["Coût de revient d'une place", r.coutPlace === null ? "" : eur(r.coutPlace)],
                [`Coût total (${r.participants} inscrit·es)`, r.coutTotal === null ? "" : eur(r.coutTotal)],
              ] as const
            ).map(([terme, valeur]) => (
              <div key={terme.slice(0, 12)} className="flex justify-between gap-3">
                <dt className="text-loam-600">{terme}</dt>
                <dd className="m-0 font-semibold tabular-nums text-loam-800">{valeur}</dd>
              </div>
            ))}
            <div>
              <div className="flex justify-between gap-3">
                <dt className="text-loam-600">Seuil de rentabilité</dt>
                <dd className="m-0 text-right font-semibold tabular-nums text-loam-800">{seuilTexte(r.seuil)}</dd>
              </div>
              {r.retenuHtva !== null && (
                <p className="m-0 mt-0.5 text-xs text-loam-600">
                  {r.pratique
                    ? `Au prix pratiqué de ${eur(r.retenuHtva)} HTVA.`
                    : `Au prix conseillé de ${eur(r.retenuHtva)} HTVA. Ce prix dépend du nombre visé : viser plus d'inscrit·es baisse le prix, il en faut alors davantage pour couvrir les coûts de la session.`}
                </p>
              )}
            </div>
            <div className="flex justify-between gap-3">
              <dt className="text-loam-600">Bénéfice attendu ({r.participants} inscrit·es)</dt>
              <dd className={`m-0 font-semibold tabular-nums ${r.benefice !== null && r.benefice < 0 ? "text-danger-700" : "text-feuille-700"}`}>
                {r.benefice === null ? "" : eur(r.benefice)}
              </dd>
            </div>
            <div className="flex justify-between gap-3">
              <dt className="text-loam-600">Marge réelle à ce prix</dt>
              <dd className="m-0 tabular-nums text-loam-800">
                {r.marge === null ? "" : `${r.marge.toLocaleString("fr-BE", { minimumFractionDigits: 1, maximumFractionDigits: 1 })} %`}
              </dd>
            </div>
            {c.taux_pot_commun !== null && (
              <div className="flex justify-between gap-3">
                <dt className="text-loam-600">Dont pot commun ({pourcent(c.taux_pot_commun)} %)</dt>
                <dd className="m-0 tabular-nums text-loam-800">{r.potCommun === null ? "" : eur(r.potCommun)}</dd>
              </div>
            )}
          </dl>

          {page.base && <p className="m-0 text-xs text-loam-600">Prix actuel de la session : {eur(page.base.prix_cents)}</p>}

          <div className="flex flex-col gap-2 border-t border-brand-100 pt-3">
            <button type="submit" value="appliquer" aria-disabled={occupe} aria-describedby={`${ids}-appliquer-aide`} className={`${principal} w-full`}>
              Appliquer ce prix
            </button>
            <p id={`${ids}-appliquer-aide`} className={aide}>
              Le prix pratiqué (ou, à défaut, le prix conseillé) devient le prix de base de la session, celui que paient les inscrit·es.
            </p>
            <button type="submit" value="enregistrer" aria-disabled={occupe} className={`${secondaire} w-full`}>
              Enregistrer le calcul
            </button>
            <Fait message={echo.ok} />
            <Refus message={echo.refus} />
          </div>
        </aside>
      </form>
    </Bloc>
  );
}
