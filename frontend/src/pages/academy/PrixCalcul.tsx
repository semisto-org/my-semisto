import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import type { Calcul, ChampsCalcul, PagePrix } from "../../api/academyPrix";
import { euros } from "./EnteteSession";
import { aide, Bloc, bouton, champ, danger, ERREUR_MONTANT, etiquette, Fait, focus, lireNombre, principal, Refus, secondaire, verifier, versChamp, type Agir, type Erreurs } from "./PrixCommun";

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
const MODELE_ENREGISTRE = "Modèle de coûts enregistré.";

type Ligne = { cle: string; id?: string; kind: string; per: "session" | "participant"; label: string; quantity: string; unit: string };

// Le calcul en direct lit comme la v1 : virgule acceptée, ce qui n'est pas un
// nombre vaut 0. L'envoi, lui, refuse une saisie qui n'est pas un nombre.
const nombre = (v: string) => parseFloat(v.replace(/[\s\u00a0\u202f]/g, "").replace(",", ".")) || 0;
const virgule = (v: string | number) => String(v).replace(".", ",");

const ERREUR_POSTE = "Indique le poste.";
const ERREUR_QUANTITE = "Indique une quantité, par exemple 2 ou 1,5.";
const ERREUR_PARTICIPANTS = "Indique un nombre entier de participant·es, ou laisse vide.";
const ERREUR_MARGE = "Indique une marge en pourcent, de 0 à 95.";
// La v1 affiche ses montants à deux décimales (« 1 550,00 € »).
const eur = (cents: number) => (cents / 100).toLocaleString("fr-BE", { style: "currency", currency: "EUR" });
const pourcent = (v: number) => virgule(v);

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
    id: l.id,
    kind: l.kind,
    per: l.per,
    label: l.label,
    quantity: virgule(l.quantity),
    unit: virgule((l.unit_cents / 100).toFixed(2)),
  }));
}

// `modele` : le même calculateur règle le modèle de coûts d'un TYPE d'activité
// (`/academy/types/:id/couts`). Là, pas de session : ni prix actuel, ni « Appliquer
// ce prix » ; un seul bouton enregistre le modèle.
export function BlocCalcul({
  page,
  occupe,
  agir,
  echos,
  modele = false,
}: {
  page: Pick<PagePrix, "calcul" | "base">;
  occupe: boolean;
  agir: Agir;
  echos: (cle: string) => { refus: string | null; ok: string };
  modele?: boolean;
}) {
  const c = page.calcul;
  const e = c.estimation;
  const ids = useId();
  const [lignes, setLignes] = useState<Ligne[]>(() => lignesDe(c));
  const [participants, setParticipants] = useState(e.participants ? String(e.participants) : "");
  const [marge, setMarge] = useState(virgule(e.margin_percent));
  const [pratique, setPratique] = useState(versChamp(e.practiced_price_incl_vat_cents ?? 0));
  const [erreurs, setErreurs] = useState<Erreurs>({});
  const [confirmeRepartir, setConfirmeRepartir] = useState(false);
  const aFocaliser = useRef<string | null>(null);
  const echo = echos("calcul");

  // « Repartir du modèle » relit un autre calcul : le formulaire le reprend.
  const source = e.source;
  const dernier = useRef(c);
  useEffect(() => {
    if (dernier.current === c) return;
    dernier.current = c;
    if (source !== "session" || modele) {
      setLignes(lignesDe(c));
      setParticipants(c.estimation.participants ? String(c.estimation.participants) : "");
      setMarge(virgule(c.estimation.margin_percent));
      setPratique(modele ? versChamp(c.estimation.practiced_price_incl_vat_cents ?? 0) : "");
      setErreurs({});
    }
  }, [c, source, modele]);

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

  // Le prix conseillé se recalcule en tapant : une région discrète l'annonce
  // après une pause, et seulement quand il change (l'aside n'est pas live).
  const conseille = r.conseille?.ttc ?? null;
  const [annonce, setAnnonce] = useState("");
  const annonceInitiale = useRef(conseille);
  useEffect(() => {
    if (annonceInitiale.current === conseille) return;
    const t = setTimeout(() => {
      annonceInitiale.current = conseille;
      setAnnonce(conseille === null ? "Pas encore de prix." : `Prix conseillé : ${eur(conseille)} TVAC.`);
    }, 800);
    return () => clearTimeout(t);
  }, [conseille]);
  // Corriger un champ en erreur efface son erreur.
  const oublier = (id: string) => {
    if (erreurs[id]) setErreurs(({ [id]: _, ...reste }) => reste);
  };
  const SUFFIXE = { label: "poste", quantity: "quantite", unit: "montant" } as const;
  const changer = (cle: string, champ: "label" | "quantity" | "unit", valeur: string) => {
    oublier(`${ids}-${cle}-${SUFFIXE[champ]}`);
    setLignes((ls) => ls.map((l) => (l.cle === cle ? { ...l, [champ]: valeur } : l)));
  };
  const saisir = (id: string, set: (v: string) => void) => (ev: { target: { value: string } }) => {
    oublier(`${ids}-${id}`);
    set(ev.target.value);
  };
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
  // Les champs dans l'ordre de l'écran ; null si l'un n'est pas valide (le
  // premier en erreur prend le focus), sinon ce que l'API lit, avec des points.
  const champs = (): ChampsCalcul | null => {
    const lues = lignes.map((l) => ({ l, q: lireNombre(l.quantity), u: lireNombre(l.unit, 4) }));
    const [m, pp] = [lireNombre(marge), lireNombre(pratique)];
    const trouvees = verifier([
      ...lues.flatMap(({ l, q, u }): [string, string | null][] => [
        [`${ids}-${l.cle}-poste`, l.kind === "other" && !l.label.trim() ? ERREUR_POSTE : null],
        [`${ids}-${l.cle}-quantite`, q === null || q === "" ? ERREUR_QUANTITE : null],
        [`${ids}-${l.cle}-montant`, u === null ? ERREUR_MONTANT : null],
      ]),
      [`${ids}-participants`, /^\d*$/.test(participants.trim()) ? null : ERREUR_PARTICIPANTS],
      [`${ids}-marge`, m === null || Number(m) > 95 ? ERREUR_MARGE : null],
      [`${ids}-pratique`, pp === null ? ERREUR_MONTANT : null],
    ]);
    setErreurs(trouvees);
    if (Object.keys(trouvees).length || m === null || pp === null) return null;
    return {
      participants: participants.trim(),
      margin_percent: m === "" ? "0" : m,
      practiced_price_euros: pp,
      lines: lues.map(({ l, q, u }) => ({ ...(l.id ? { id: l.id } : {}), kind: l.kind, per: l.per, label: l.label.trim(), quantity: q ?? "1", unit_euros: u || "0" })),
    };
  };
  const envoyer = (ev: FormEvent<HTMLFormElement>) => {
    ev.preventDefault();
    if (occupe) return;
    const appliquer = !modele && (ev.nativeEvent as SubmitEvent).submitter?.getAttribute("value") === "appliquer";
    const lus = champs();
    if (!lus) return;
    agir(
      { geste: "calcul", champs: lus, appliquer },
      appliquer
        ? (rep) => `Prix de la session mis à ${euros((rep as { applied?: { price_cents?: number } }).applied?.price_cents ?? 0)} TVAC.`
        : modele
          ? MODELE_ENREGISTRE
          : ENREGISTRE,
      "calcul",
      "prix-calcul",
    );
  };
  // Les attributs d'un champ validé : son erreur, reliée et annoncée.
  const etat = (id: string, autres?: string) => ({
    id: `${ids}-${id}`,
    "aria-invalid": erreurs[`${ids}-${id}`] ? true : undefined,
    "aria-describedby": [autres, erreurs[`${ids}-${id}`] ? `${ids}-${id}-erreur` : null].filter(Boolean).join(" ") || undefined,
  });
  const erreur = (id: string, className = "") =>
    erreurs[`${ids}-${id}`] ? (
      <p id={`${ids}-${id}-erreur`} className={`m-0 text-sm font-semibold text-alerte ${className}`}>
        {erreurs[`${ids}-${id}`]}
      </p>
    ) : null;

  const groupes = [
    { per: "session" as const, titre: "Coûts de la session", aide: "Payés une fois, quel que soit le nombre d'inscrit·es.", ajouter: "Ajouter un coût de la session" },
    { per: "participant" as const, titre: "Coûts par participant·e", aide: "Payés pour chaque inscrit·e.", ajouter: "Ajouter un coût par participant·e" },
  ];
  const grille = "sm:grid-cols-[minmax(0,1fr)_7.5rem_8.5rem_6.5rem_2.75rem]";

  return (
    <Bloc id="prix-calcul" titre={modele ? "Coûts habituels et prix conseillé" : "Calcul du prix"}>
      <p className="m-0 text-sm text-texte-discret">Montants HTVA : la TVA de nos achats se récupère.</p>
      {(c.source || (c.repartir && !confirmeRepartir)) && (
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1 rounded-lg bg-tuile-lavande px-3 py-2 text-sm text-encre">
        {c.source && <span>{c.source}</span>}
        {c.repartir && !confirmeRepartir && (
          <button id={`${ids}-repartir`} type="button" onClick={() => setConfirmeRepartir(true)} className={`inline-flex min-h-11 items-center font-semibold underline ${focus}`}>
            Repartir du modèle du type
          </button>
        )}
      </div>
      )}
      {confirmeRepartir && (
        <div className="flex flex-wrap items-center gap-3 rounded-lg bg-tuile-rose p-3">
          <p id={`${ids}-question`} tabIndex={-1} className="m-0 min-w-0 text-sm font-semibold text-alerte outline-none">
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
              className={`${bouton} text-encre-douce hover:bg-survol-liste`}
            >
              Annuler
            </button>
          </div>
        </div>
      )}

      <form onSubmit={envoyer} noValidate className="grid gap-6 lg:grid-cols-[minmax(0,1fr)_19rem]">
        <div className="flex min-w-0 flex-col gap-6">
          {groupes.map((g) => {
            const membres = lignes.map((l, i) => ({ l, total: r.totaux[i]! })).filter(({ l }) => l.per === g.per);
            return (
              <fieldset key={g.per} className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0" aria-describedby={`${ids}-${g.per}-aide`}>
                <legend className="p-0 text-sm font-bold text-encre">{g.titre}</legend>
                <p id={`${ids}-${g.per}-aide`} className={aide}>
                  {g.aide}
                </p>
                <div aria-hidden="true" className={`hidden gap-2 text-xs font-bold uppercase tracking-wide text-texte-discret sm:grid ${grille}`}>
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
                      <li key={l.cle} className={`grid grid-cols-2 items-end gap-2 border-b border-encre/7 pb-3 sm:items-center sm:border-0 sm:pb-0 ${grille}`}>
                        <label className={`${etiquette} col-span-2 sm:col-span-1`}>
                          <span className="sm:sr-only">Poste</span>
                          <input
                            {...etat(`${l.cle}-poste`)}
                            value={l.label}
                            onChange={(ev) => changer(l.cle, "label", ev.target.value)}
                            placeholder={c.genres[l.kind]?.libelle}
                            className={champ}
                          />
                        </label>
                        <div className={etiquette}>
                          <label htmlFor={`${ids}-${l.cle}-quantite`} className="sm:sr-only">
                            Quantité
                          </label>
                          <span className="flex items-center gap-1.5">
                            <input
                              {...etat(`${l.cle}-quantite`, `${ids}-${l.cle}-unite`)}
                              aria-label={`Quantité, ${nom}`}
                              inputMode="decimal"
                              value={l.quantity}
                              onChange={(ev) => changer(l.cle, "quantity", ev.target.value)}
                              className={`${champ} text-right tabular-nums`}
                            />
                            <span id={`${ids}-${l.cle}-unite`} className="w-9 flex-none text-xs font-normal text-texte-discret">
                              {c.genres[l.kind]?.unite ?? "×"}
                            </span>
                          </span>
                        </div>
                        <label className={etiquette}>
                          <span className="sm:sr-only">Montant unitaire HTVA (€)</span>
                          <input
                            {...etat(`${l.cle}-montant`)}
                            aria-label={`Montant unitaire HTVA (€), ${nom}`}
                            inputMode="decimal"
                            value={l.unit}
                            onChange={(ev) => changer(l.cle, "unit", ev.target.value)}
                            placeholder="0,00"
                            className={`${champ} text-right tabular-nums`}
                          />
                        </label>
                        <p className="m-0 flex min-h-11 items-center justify-start text-sm font-semibold tabular-nums text-encre sm:justify-end">
                          <span className="sr-only">Total : </span>
                          {eur(total)}
                        </p>
                        <button
                          type="button"
                          onClick={() => retirer(l.cle, l.per)}
                          aria-label={`Retirer la ligne ${nom}`}
                          className={`inline-flex h-11 w-11 items-center justify-center justify-self-end rounded-lg text-texte-discret hover:bg-survol-liste hover:text-alerte ${focus}`}
                        >
                          <span aria-hidden="true">×</span>
                        </button>
                        {erreur(`${l.cle}-poste`, "col-span-2 sm:col-span-5")}
                        {erreur(`${l.cle}-quantite`, "col-span-2 sm:col-span-5")}
                        {erreur(`${l.cle}-montant`, "col-span-2 sm:col-span-5")}
                      </li>
                    );
                  })}
                </ul>
                <p className="m-0">
                  <button id={`${ids}-ajouter-${g.per}`} type="button" onClick={() => ajouter(g.per)} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                    {g.ajouter}
                  </button>
                </p>
              </fieldset>
            );
          })}

          <div className="grid gap-4 border-t border-encre/10 pt-4 sm:grid-cols-3">
            <div className="flex min-w-0 flex-col gap-1">
              <label className={etiquette}>
                Participant·es visé·es
                <input {...etat("participants", `${ids}-p-aide`)} inputMode="numeric" value={participants} onChange={saisir("participants", setParticipants)} className={`${champ} tabular-nums`} />
              </label>
              <p id={`${ids}-p-aide`} className={aide}>
                Le remplissage sur lequel on répartit les coûts de la session.
              </p>
              {erreur("participants")}
            </div>
            <div className="flex min-w-0 flex-col gap-1">
              <label className={etiquette}>
                Marge visée (%)
                <input {...etat("marge", `${ids}-m-aide`)} inputMode="decimal" value={marge} onChange={saisir("marge", setMarge)} className={`${champ} tabular-nums`} />
              </label>
              <p id={`${ids}-m-aide`} className={aide}>
                Part du prix HTVA qui reste une fois les coûts payés.
              </p>
              {erreur("marge")}
            </div>
            <div className="flex min-w-0 flex-col gap-1">
              <label className={etiquette}>
                Prix pratiqué TVAC (€)
                <input
                  {...etat("pratique", `${ids}-pp-aide`)}
                  inputMode="decimal"
                  value={pratique}
                  onChange={saisir("pratique", setPratique)}
                  placeholder={r.conseille ? versChamp(r.conseille.ttc) : undefined}
                  className={`${champ} tabular-nums`}
                />
              </label>
              <p id={`${ids}-pp-aide`} className={aide}>
                Le prix qu'on demanderait vraiment. Vide : on suit le prix conseillé.
              </p>
              {erreur("pratique")}
            </div>
          </div>
        </div>

        <p role="status" className="sr-only">
          {annonce}
        </p>
        <aside aria-labelledby={`${ids}-resultat`} className="flex h-fit min-w-0 flex-col gap-4 rounded-xl border border-prune/15 bg-tuile-lavande/40 p-4 lg:sticky lg:top-4">
          <div>
            <h3 id={`${ids}-resultat`} className="m-0 text-xs font-bold uppercase tracking-[0.13em] text-prune">
              Prix conseillé
            </h3>
            {r.conseille ? (
              <>
                <p className="m-0 mt-1 flex flex-wrap items-baseline gap-2">
                  <span className="text-4xl font-semibold tabular-nums text-prune">{eur(r.conseille.ttc)}</span>
                  <span className="text-sm font-semibold text-prune">TVAC</span>
                </p>
                <p className="m-0 text-sm text-encre-douce">
                  <span className="tabular-nums">{eur(r.conseille.htva)}</span> HTVA · TVA {pourcent(e.vat_rate)} %
                </p>
                <p className="m-0 text-xs text-texte-discret">Arrondi aux 5 €.</p>
                {r.pratique && (
                  <div className="mt-3 rounded-lg border border-prune/20 bg-white px-3 py-2">
                    <p className="m-0 text-xs font-bold uppercase tracking-[0.13em] text-texte-discret">Prix pratiqué</p>
                    <p className="m-0 mt-0.5 flex items-baseline gap-2">
                      <span className="text-2xl font-semibold tabular-nums text-encre">{eur(r.pratique.ttc)}</span>
                      <span className="text-sm text-encre-douce">TVAC</span>
                    </p>
                    <p className="m-0 text-sm text-encre-douce">
                      <span className="tabular-nums">{eur(r.pratique.htva)}</span> HTVA
                    </p>
                  </div>
                )}
              </>
            ) : (
              <p className="m-0 mt-1 text-sm text-encre-douce">Indique des coûts et un nombre de participant·es visé·es pour obtenir un prix.</p>
            )}
          </div>

          <dl className="m-0 flex flex-col gap-1.5 border-t border-prune/15 pt-3 text-sm">
            {(
              [
                ["Coûts de la session", eur(r.fixes)],
                ["Coûts par participant·e", eur(r.variables)],
                ["Coût de revient d'une place", r.coutPlace === null ? "" : eur(r.coutPlace)],
                [`Coût total (${r.participants} inscrit·es)`, r.coutTotal === null ? "" : eur(r.coutTotal)],
              ] as const
            ).map(([terme, valeur]) => (
              <div key={terme.slice(0, 12)} className="flex justify-between gap-3">
                <dt className="text-texte-discret">{terme}</dt>
                <dd className="m-0 font-semibold tabular-nums text-encre">{valeur}</dd>
              </div>
            ))}
            <div className="grid grid-cols-[minmax(0,1fr)_auto] gap-x-3">
              <dt className="text-texte-discret">Seuil de rentabilité</dt>
              <dd className="m-0 text-right font-semibold tabular-nums text-encre">{seuilTexte(r.seuil)}</dd>
              {r.retenuHtva !== null && (
                <dd className="col-span-2 m-0 mt-0.5 text-xs text-texte-discret">
                  {r.pratique
                    ? `Au prix pratiqué de ${eur(r.retenuHtva)} HTVA.`
                    : `Au prix conseillé de ${eur(r.retenuHtva)} HTVA. Ce prix dépend du nombre visé : viser plus d'inscrit·es baisse le prix, il en faut alors davantage pour couvrir les coûts de la session.`}
                </dd>
              )}
            </div>
            <div className="flex justify-between gap-3">
              <dt className="text-texte-discret">Bénéfice attendu ({r.participants} inscrit·es)</dt>
              <dd className={`m-0 font-semibold tabular-nums ${r.benefice !== null && r.benefice < 0 ? "text-ton-erreur" : "text-encre"}`}>
                {r.benefice === null ? "" : eur(r.benefice)}
              </dd>
            </div>
            <div className="flex justify-between gap-3">
              <dt className="text-texte-discret">Marge réelle à ce prix</dt>
              <dd className="m-0 tabular-nums text-encre">
                {r.marge === null ? "" : `${r.marge.toLocaleString("fr-BE", { minimumFractionDigits: 1, maximumFractionDigits: 1 })} %`}
              </dd>
            </div>
            {c.taux_pot_commun !== null && (
              <div className="flex justify-between gap-3">
                <dt className="text-texte-discret">Dont pot commun ({pourcent(c.taux_pot_commun)} %)</dt>
                <dd className="m-0 tabular-nums text-encre">{r.potCommun === null ? "" : eur(r.potCommun)}</dd>
              </div>
            )}
          </dl>

          {!modele && page.base && <p className="m-0 text-xs text-texte-discret">Prix actuel de la session : {eur(page.base.prix_cents)}</p>}

          <div className="flex flex-col gap-2 border-t border-prune/15 pt-3">
            {!modele && (
              <>
                <button type="submit" value="appliquer" aria-disabled={occupe} aria-describedby={`${ids}-appliquer-aide`} className={`${principal} w-full`}>
                  Appliquer ce prix
                </button>
                <p id={`${ids}-appliquer-aide`} className={aide}>
                  Le prix pratiqué (ou, à défaut, le prix conseillé) devient le prix de base de la session, celui que paient les inscrit·es.
                </p>
              </>
            )}
            <button type="submit" value="enregistrer" aria-disabled={occupe} className={`${modele ? principal : secondaire} w-full`}>
              {modele ? "Enregistrer le modèle de coûts" : "Enregistrer le calcul"}
            </button>
            <Fait message={echo.ok} />
            <Refus message={echo.refus} />
          </div>
        </aside>
      </form>
    </Bloc>
  );
}
