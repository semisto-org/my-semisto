import {
  useEffect,
  useId,
  useRef,
  useState,
  type FormEvent,
  type ReactNode,
  type RefObject,
} from "react";
import { useQueryClient } from "@tanstack/react-query";
import { useNavigate, useSearchParams } from "react-router";
import {
  euros,
  messageRefus,
  refusDe,
  type GroupeOptions,
  type Option,
} from "../../api/administratif";
import {
  ajouterLigne,
  approuverBudget,
  cleBudget,
  creerBudget,
  enregistrerNotes,
  modifierLigne,
  requeteBudget,
  retirerApprobation,
  retirerLigne,
  useBudget,
  type Budget as DonneesBudget,
  type EcranBudget,
  type RangeeBudget,
  type ResultatBudget,
  type SectionBudget,
  type Sens,
} from "../../api/administratifBudget";
import { carte, focus } from "../academy/CadreAcademy";
import {
  CadreAdministratif,
  useLentilleAdministratif,
} from "./CadreAdministratif";
import { ChoixCherche } from "./ChoixCherche";
import { avec as avecBase, lien } from "./PiecesCommunes";

// Le BUDGET ANNUEL d'une structure (v1 `administratio/budget`) : prévu contre
// réalisé, ligne par ligne (pôle × catégorie), en HTVA. Brouillon, ses lignes
// et ses notes se corrigent sur place, par toute la lentille ; approuvé par
// l'AG (geste des admins du hub), il est figé. Pré-remplir un budget existant
// et retirer l'approbation demandent une confirmation.

const BASE = "/administratif/budget";

const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-sm font-bold aria-disabled:cursor-not-allowed aria-disabled:opacity-50 ${focus}`;
const primaire = `${bouton} bg-[var(--color-pole-heroes)] text-white`;
const secondaire = `${bouton} border border-loam-200 bg-white text-loam-800`;
const champ = `min-h-11 rounded-xl border border-loam-200 bg-white px-3 text-[15px] text-loam-900 ${focus}`;

const montant = (cents: number, defavorable = false) => (
  <span
    className={`tabular-nums ${defavorable ? "text-danger-700" : cents < 0 ? "text-danger-700" : ""}`}
  >
    {euros(cents)}
  </span>
);

// Un montant en cents tel qu'on le retape (« 1234,50 », « 1200 »).
const enEuros = (cents: number) =>
  cents % 100
    ? (cents / 100).toFixed(2).replace(".", ",")
    : String(cents / 100);

// Une liste locale se cherche comme les autres (ChoixCherche) : on filtre ici.
const filtrer =
  (options: Option[]) =>
  (q: string): Promise<GroupeOptions[]> => {
    const n = q.trim().toLowerCase();
    return Promise.resolve([
      {
        libelle: null,
        options: options.filter(
          (o) => !n || o.libelle.toLowerCase().includes(n),
        ),
      },
    ]);
  };

type Poser = (r: ResultatBudget) => void;

// Le nom visible d'une liste cherchée : le champ porte le même (`etiquette`).
function Etiquetee({ nom, children }: { nom: string; children: ReactNode }) {
  return (
    <div className="flex flex-col gap-1">
      <span aria-hidden="true" className="text-xs font-bold text-loam-700">
        {nom}
      </span>
      {children}
    </div>
  );
}

export function Budget() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const lentille = useLentilleAdministratif();
  const requete = useBudget(params, lentille === true);
  const client = useQueryClient();
  const [annonce, setAnnonce] = useState("");
  // Après un geste qui change l'état du budget (création, approbation), le
  // focus va au titre de l'état : le bouton cliqué n'existe plus.
  const etat = useRef<HTMLHeadingElement>(null);
  const [versEtat, setVersEtat] = useState(0);
  useEffect(() => {
    if (versEtat) etat.current?.focus();
  }, [versEtat]);

  const poser = (r: ResultatBudget, { focusEtat = false } = {}) => {
    client.setQueryData<EcranBudget>(
      cleBudget(requeteBudget(params)),
      (ancien) => (ancien ? { ...ancien, ...r.budget } : ancien),
    );
    setAnnonce(r.message);
    if (focusEtat) setVersEtat((n) => n + 1);
  };

  return (
    <CadreAdministratif
      titre={requete.data ? `Budget ${requete.data.annee}` : "Budget"}
      ecran="budgets"
      lentille={lentille}
      requete={requete}
      structureRequise
      sousTitre={(d) =>
        `${d.structure.nom} · prévu contre réalisé, en HTVA, par pôle et par catégorie`
      }
      actions={(d) => (
        <ChoixCherche
          valeur={String(d.annee)}
          libelle={String(d.annee)}
          chercher={filtrer(
            d.annees.map((a) => ({ cle: String(a), libelle: String(a) })),
          )}
          onChoisir={(cle) =>
            cle &&
            naviguer(avecBase(BASE, params, { annee: cle }), { replace: true })
          }
          etiquette="Année du budget"
          className="w-36"
          testId="annee"
        />
      )}
    >
      {(d) => (
        <div
          className="flex min-w-0 flex-col gap-6"
          aria-busy={requete.isPlaceholderData || undefined}
        >
          <p role="status" className="sr-only" data-testid="annonce">
            {annonce}
          </p>
          {d.budget ? (
            <BudgetExistant
              ecran={d}
              budget={d.budget}
              etat={etat}
              poser={poser}
            />
          ) : (
            <Vide ecran={d} poser={(r) => poser(r, { focusEtat: true })} />
          )}
        </div>
      )}
    </CadreAdministratif>
  );
}

// Un refus dit à l'endroit du geste, qui prend le focus.
// Dans une rangée, le refus d'un montant enregistré en quittant le champ ne
// reprend pas le focus (la personne est déjà ailleurs) : il est annoncé.
// `tour` change à chaque refus, même quand le texte est le même : le message
// est remis dans la page (donc relu par un lecteur d'écran) et reprend le focus.
function Refus({
  id,
  message,
  tour = 0,
  prendFocus = true,
}: {
  id: string;
  message: string | null;
  tour?: number;
  prendFocus?: boolean;
}) {
  const ref = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (message && prendFocus) ref.current?.focus();
  }, [message, prendFocus, tour]);
  if (!message) return null;
  return (
    <p
      key={tour}
      ref={ref}
      id={id}
      role="alert"
      tabIndex={-1}
      className="m-0 text-sm font-bold text-danger-700 focus:outline-none"
    >
      {message}
    </p>
  );
}

// Un geste qui part au serveur : un seul à la fois, son refus gardé.
function useEnvoi() {
  const [envoi, setEnvoi] = useState(false);
  const [erreur, poserErreur] = useState<string | null>(null);
  // Chaque refus compte, et dit s'il prend le focus (un champ fautif le garde).
  const [tour, setTour] = useState(0);
  const [focusRefus, setFocusRefus] = useState(true);
  const setErreur = (message: string | null, { focus = true } = {}) => {
    poserErreur(message);
    setFocusRefus(focus);
    if (message) setTour((n) => n + 1);
  };
  const lancer = (
    promesse: () => Promise<ResultatBudget>,
    reussi: (r: ResultatBudget) => void,
    defaut?: string,
  ) => {
    if (envoi) return;
    setEnvoi(true);
    setErreur(null);
    promesse().then(
      (r) => {
        setEnvoi(false);
        reussi(r);
      },
      (e) => {
        setEnvoi(false);
        setErreur(messageRefus(refusDe(e), defaut));
      },
    );
  };
  return { envoi, erreur, tour, focusRefus, setErreur, lancer };
}

// ── Pas encore de budget ────────────────────────────────────────────────────

function Vide({ ecran, poser }: { ecran: EcranBudget; poser: Poser }) {
  const { envoi, erreur, tour, focusRefus, lancer } = useEnvoi();
  const id = useId();
  const v = ecran.vide!;
  const creer = (preremplir: boolean) =>
    lancer(
      () => creerBudget(ecran.structure.id, ecran.annee, preremplir),
      poser,
      "La création n'a pas abouti. Réessaie.",
    );
  return (
    <section
      className="flex flex-col gap-3 rounded-2xl border border-dashed border-loam-200 bg-white p-6"
      data-testid="vide"
    >
      <h2 className="m-0 text-base font-black text-loam-900">{v.titre}</h2>
      <p className="m-0 max-w-2xl text-sm text-loam-700">{v.aide}</p>
      <Refus
        id={`${id}-erreur`}
        message={erreur}
        tour={tour}
        prendFocus={focusRefus}
      />
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          aria-disabled={envoi || undefined}
          onClick={() => creer(true)}
          className={primaire}
          data-testid="preremplir"
        >
          {v.preremplir}
        </button>
        <button
          type="button"
          aria-disabled={envoi || undefined}
          onClick={() => creer(false)}
          className={secondaire}
          data-testid="page-blanche"
        >
          {v.page_blanche}
        </button>
      </div>
    </section>
  );
}

// ── Le budget ───────────────────────────────────────────────────────────────

type PoserEtat = (r: ResultatBudget, o?: { focusEtat?: boolean }) => void;

function BudgetExistant({
  ecran,
  budget,
  etat,
  poser,
}: {
  ecran: EcranBudget;
  budget: DonneesBudget;
  etat: RefObject<HTMLHeadingElement | null>;
  poser: PoserEtat;
}) {
  const approuve = budget.statut.cle === "approved";
  return (
    <>
      <section
        className="flex flex-col gap-4"
        aria-labelledby="budget-etat"
        data-testid="etat"
      >
        <div
          className={`flex flex-col gap-1 rounded-2xl p-4 text-sm ${approuve ? "bg-lichen-100/60 text-lichen-700" : "bg-loam-50 text-loam-700"}`}
          data-testid="bandeau"
        >
          <h2
            id="budget-etat"
            ref={etat}
            tabIndex={-1}
            className="m-0 text-base font-black focus:outline-none"
          >
            {budget.statut.libelle}
          </h2>
          <p className="m-0 font-bold">{budget.bandeau.titre}</p>
          {budget.bandeau.effet && (
            <p className="m-0">{budget.bandeau.effet}</p>
          )}
        </div>
        <ul
          className="m-0 grid list-none gap-3 p-0 sm:grid-cols-3"
          data-testid="indicateurs"
        >
          {budget.indicateurs.map((i) => (
            <li key={i.cle} className={`${carte} p-4`}>
              <p className="m-0 text-xs font-bold uppercase tracking-wide text-loam-600">
                {i.libelle}
              </p>
              <p className="m-0 mt-1 text-2xl font-black text-loam-900">
                {montant(i.realise_cents)}
              </p>
              <p className="m-0 text-xs text-loam-600">
                sur {euros(i.budget_cents)} budgétés
              </p>
            </li>
          ))}
        </ul>
        <p className="m-0 text-xs text-loam-600" data-testid="ecoule">
          {budget.ecoule}
        </p>
      </section>

      {budget.sections.map((s) => (
        <Section key={s.cle} section={s} budget={budget} poser={poser} />
      ))}

      {budget.gestes.lignes && <NouvelleLigne budget={budget} poser={poser} />}

      <Approbation budget={budget} poser={poser} />
      <Notes
        budget={budget}
        poser={poser}
        preremplir={() => creerBudget(ecran.structure.id, ecran.annee, true)}
      />
    </>
  );
}

function Section({
  section,
  budget,
  poser,
}: {
  section: SectionBudget;
  budget: DonneesBudget;
  poser: Poser;
}) {
  const titre = useRef<HTMLHeadingElement>(null);
  const corps = useRef<HTMLTableSectionElement>(null);
  // Une ligne retirée part du tableau : le focus va au montant de la rangée
  // qui prend sa place, sinon au titre de la section.
  // Une rangée hors budget budgétée devient une ligne : le focus va à son montant.
  const [apres, setApres] = useState<
    { index: number } | { ligne: number } | null
  >(null);
  useEffect(() => {
    if (!apres) return;
    let cible: HTMLElement | null | undefined;
    if ("ligne" in apres) {
      cible = corps.current?.querySelector<HTMLElement>(
        `tr[data-cle="ligne-${apres.ligne}"] input`,
      );
    } else {
      const rangees = corps.current?.querySelectorAll<HTMLElement>("tr");
      cible =
        rangees?.[
          Math.min(apres.index, rangees.length - 1)
        ]?.querySelector<HTMLElement>("input, button");
    }
    (cible ?? titre.current)?.focus();
    setApres(null);
  }, [section.lignes, apres]);
  const editable = budget.gestes.lignes;

  return (
    <section
      className="flex flex-col gap-2"
      aria-labelledby={`section-${section.cle}`}
      data-testid={`section-${section.cle}`}
    >
      <h2
        id={`section-${section.cle}`}
        ref={titre}
        tabIndex={-1}
        className="m-0 text-lg font-black text-loam-900 focus:outline-none"
      >
        {section.libelle}
      </h2>
      {section.lignes.length === 0 ? (
        <p className="m-0 text-sm text-loam-700">
          Aucune ligne, et rien de réalisé.
        </p>
      ) : (
        <div className={`${carte} overflow-hidden`}>
          <table
            className="w-full border-collapse text-sm"
            data-testid={`tableau-${section.cle}`}
          >
            <caption className="sr-only">
              {section.libelle} : budget contre réalisé, par pôle et par
              catégorie
            </caption>
            <thead>
              <tr className="border-b border-loam-100 text-left text-xs font-bold uppercase tracking-wide text-loam-600">
                <th scope="col" className="px-3 py-2.5">
                  Ligne
                </th>
                <th scope="col" className="px-3 py-2.5 text-right">
                  Budget
                </th>
                <th
                  scope="col"
                  className="hidden px-3 py-2.5 text-right sm:table-cell"
                >
                  Réalisé
                </th>
                <th
                  scope="col"
                  className="hidden px-3 py-2.5 text-right sm:table-cell"
                >
                  Écart
                </th>
                <th
                  scope="col"
                  className="hidden w-40 px-3 py-2.5 md:table-cell"
                >
                  Avancement
                </th>
              </tr>
            </thead>
            <tbody ref={corps}>
              {section.lignes.map((r, index) => (
                <Rangee
                  key={r.cle}
                  rangee={r}
                  budget={budget}
                  editable={editable}
                  poser={poser}
                  retiree={(rr) => {
                    poser(rr);
                    setApres({ index });
                  }}
                  budgetee={(rr) => {
                    poser(rr);
                    if (rr.ligne_id) setApres({ ligne: rr.ligne_id });
                  }}
                />
              ))}
            </tbody>
            <tfoot>
              <tr className="border-t border-loam-200 font-bold text-loam-900">
                <th scope="row" className="px-3 py-2 text-left">
                  Total
                  <span className="block text-xs font-normal text-loam-700 sm:hidden">
                    Réalisé {euros(section.total.realise_cents)}
                  </span>
                </th>
                <td className="whitespace-nowrap px-3 py-2 text-right">
                  {montant(section.total.budget_cents)}
                </td>
                <td className="hidden whitespace-nowrap px-3 py-2 text-right sm:table-cell">
                  {montant(section.total.realise_cents)}
                </td>
                <td className="hidden whitespace-nowrap px-3 py-2 text-right sm:table-cell">
                  {montant(section.total.ecart_cents)}
                </td>
                <td className="hidden md:table-cell" />
              </tr>
            </tfoot>
          </table>
        </div>
      )}
    </section>
  );
}

function Rangee({
  rangee: r,
  budget,
  editable,
  poser,
  retiree,
  budgetee,
}: {
  rangee: RangeeBudget;
  budget: DonneesBudget;
  editable: boolean;
  poser: Poser;
  retiree: Poser;
  budgetee: Poser;
}) {
  const id = useId();
  const [valeur, setValeur] = useState(enEuros(r.budget_cents));
  const [confirmer, setConfirmer] = useState(false);
  const { envoi, erreur, tour, focusRefus, setErreur, lancer } = useEnvoi();
  const declencheur = useRef<HTMLButtonElement>(null);
  const oui = useRef<HTMLButtonElement>(null);
  useEffect(() => setValeur(enEuros(r.budget_cents)), [r.budget_cents]);
  useEffect(() => {
    if (confirmer) oui.current?.focus();
  }, [confirmer]);
  const libelle = r.categorie ?? r.pole_libelle;

  // Ce qui vient de partir ne repart pas en quittant le champ (Entrée, puis Tab).
  const envoye = useRef<string | null>(null);
  useEffect(() => {
    envoye.current = null;
  }, [r.budget_cents]);
  const enregistrer = () => {
    if (
      !r.ligne_id ||
      valeur.trim() === enEuros(r.budget_cents) ||
      valeur === envoye.current
    )
      return;
    const texte = valeur;
    lancer(
      () => modifierLigne(r.ligne_id!, { montant: texte }),
      (rr) => {
        envoye.current = texte;
        poser(rr);
      },
    );
  };

  const ecartDefavorable = r.defavorable;
  return (
    <tr
      data-cle={r.cle}
      data-hors-budget={r.hors_budget || undefined}
      className="border-b border-loam-50 align-top last:border-0"
    >
      <th scope="row" className="px-3 py-2 text-left font-normal">
        <span
          className={`block ${r.categorie ? "text-loam-900" : "italic text-loam-600"}`}
        >
          {r.categorie_libelle}
        </span>
        <span className="block text-xs text-loam-600">{r.pole_libelle}</span>
        <span className="block text-xs text-loam-700 sm:hidden">
          Réalisé {euros(r.realise_cents)}
          {r.pourcent !== null && ` (${r.pourcent} %)`}
        </span>
        {r.hors_budget && (
          <span className="mt-1 inline-block rounded-full bg-humus-100 px-2 py-0.5 text-xs font-bold text-humus-700">
            hors budget
          </span>
        )}
        {editable && r.ligne_id && !confirmer && (
          <button
            ref={declencheur}
            type="button"
            onClick={() => setConfirmer(true)}
            className={`mt-1 inline-flex min-h-11 min-w-11 items-center text-xs font-bold text-danger-700 underline ${focus}`}
            aria-label={`Retirer la ligne ${libelle}`}
          >
            Retirer
          </button>
        )}
        {confirmer && (
          <div className="mt-2 flex flex-col gap-2 rounded-xl border border-danger-500/30 bg-danger-50 p-2">
            <p id={`${id}-confirmation`} className="m-0 text-xs text-loam-900">
              {r.confirmation_retrait}
            </p>
            <div className="flex flex-wrap gap-2">
              <button
                ref={oui}
                type="button"
                aria-disabled={envoi || undefined}
                aria-describedby={`${id}-confirmation`}
                onClick={() => lancer(() => retirerLigne(r.ligne_id!), retiree)}
                className={`${bouton} bg-danger-700 text-white`}
              >
                Oui, retirer
              </button>
              <button
                type="button"
                onClick={() => {
                  setConfirmer(false);
                  setErreur(null);
                  requestAnimationFrame(() => declencheur.current?.focus());
                }}
                className={secondaire}
              >
                Annuler
              </button>
            </div>
          </div>
        )}
        <Refus
          id={`${id}-erreur`}
          message={erreur}
          tour={tour}
          prendFocus={confirmer && focusRefus}
        />
      </th>
      <td className="whitespace-nowrap px-3 py-2 text-right">
        {editable && r.ligne_id ? (
          <form
            onSubmit={(e) => {
              e.preventDefault();
              enregistrer();
            }}
          >
            <input
              value={valeur}
              onChange={(e) => setValeur(e.target.value)}
              onBlur={enregistrer}
              inputMode="decimal"
              aria-label={`Budget de ${libelle}, en euros`}
              aria-invalid={erreur ? true : undefined}
              aria-describedby={erreur ? `${id}-erreur` : undefined}
              className={`${champ} w-24 text-right tabular-nums sm:w-28`}
              data-testid="montant"
            />
          </form>
        ) : editable && r.hors_budget && r.budgeter_cents !== null ? (
          <button
            type="button"
            aria-disabled={envoi || undefined}
            onClick={() =>
              lancer(
                () =>
                  ajouterLigne(budget.id, {
                    sens: r.sens,
                    pole_id: r.pole?.cle ?? null,
                    categorie: r.categorie,
                    montant: enEuros(r.budgeter_cents!),
                  }),
                budgetee,
              )
            }
            aria-label={`Budgéter ${libelle} à ${euros(r.budgeter_cents)}`}
            className={`${bouton} -mr-3 text-[var(--color-pole-heroes)] underline`}
          >
            Budgéter
          </button>
        ) : (
          montant(r.budget_cents)
        )}
      </td>
      <td className="hidden whitespace-nowrap px-3 py-2 text-right text-loam-900 sm:table-cell">
        {montant(r.realise_cents)}
      </td>
      <td
        className={`hidden whitespace-nowrap px-3 py-2 text-right sm:table-cell ${r.ecart_cents === 0 ? "text-loam-600" : ecartDefavorable ? "text-danger-700" : "text-lichen-700"}`}
      >
        {euros(r.ecart_cents)}
        {r.ecart_cents !== 0 && (
          <span className="sr-only">
            {ecartDefavorable ? " (défavorable)" : " (favorable)"}
          </span>
        )}
      </td>
      <td className="hidden px-3 py-2 md:table-cell">
        {r.pourcent !== null && (
          <div className="flex items-center gap-2">
            <div
              className="relative h-1.5 flex-1 overflow-hidden rounded-full bg-loam-100"
              aria-hidden="true"
            >
              <div
                className={`absolute inset-y-0 left-0 rounded-full ${r.defavorable && r.pourcent > 100 ? "bg-danger-500" : "bg-brand-500"}`}
                style={{ width: `${Math.min(r.pourcent, 100)}%` }}
              />
              <div
                className="absolute inset-y-0 w-px bg-loam-500"
                style={{ left: `${budget.ecoule_pourcent}%` }}
              />
            </div>
            <span className="w-11 text-right text-xs tabular-nums text-loam-600">
              {r.pourcent} %
            </span>
          </div>
        )}
      </td>
    </tr>
  );
}

// ── Ajouter une ligne ───────────────────────────────────────────────────────

function NouvelleLigne({
  budget,
  poser,
}: {
  budget: DonneesBudget;
  poser: Poser;
}) {
  const id = useId();
  const [sens, setSens] = useState<Sens>("expense");
  const [pole, setPole] = useState("");
  const [categorie, setCategorie] = useState("");
  const [somme, setSomme] = useState("");
  const { envoi, erreur, tour, focusRefus, setErreur, lancer } = useEnvoi();
  const montantRef = useRef<HTMLInputElement>(null);
  const libellePole = budget.poles.find((p) => p.cle === pole)?.libelle ?? null;

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (!somme.trim()) {
      // Le champ fautif prend le focus, à chaque fois ; le refus est annoncé.
      setErreur("Indique le montant budgété, en euros.", { focus: false });
      montantRef.current?.focus();
      return;
    }
    lancer(
      () =>
        ajouterLigne(budget.id, {
          sens,
          pole_id: pole || null,
          categorie: categorie.trim() || null,
          montant: somme,
        }),
      (r) => {
        poser(r);
        setCategorie("");
        setSomme("");
      },
    );
  };

  return (
    <section
      className="flex flex-col gap-2"
      aria-labelledby={`${id}-titre`}
      data-testid="nouvelle-ligne"
    >
      <h2 id={`${id}-titre`} className="m-0 text-lg font-black text-loam-900">
        Ajouter une ligne
      </h2>
      <form
        onSubmit={envoyer}
        noValidate
        className={`${carte} flex flex-col gap-3 p-4`}
      >
        <fieldset className="m-0 flex flex-wrap gap-x-4 border-0 p-0">
          <legend className="mb-1 p-0 text-xs font-bold text-loam-700">
            Sens
          </legend>
          {(["revenue", "expense"] as const).map((s) => (
            <label
              key={s}
              className="flex min-h-11 items-center gap-2 text-sm text-loam-800"
            >
              <input
                type="radio"
                name={`${id}-sens`}
                checked={sens === s}
                onChange={() => setSens(s)}
                className={`h-5 w-5 ${focus}`}
              />
              {s === "revenue" ? "Recette" : "Dépense"}
            </label>
          ))}
        </fieldset>
        <div className="grid gap-3 sm:grid-cols-3">
          <Etiquetee nom="Pôle">
            <ChoixCherche
              valeur={pole}
              libelle={libellePole}
              chercher={filtrer(budget.poles)}
              vide="Commun"
              onChoisir={(cle) => setPole(cle)}
              etiquette="Pôle"
              testId="pole"
            />
          </Etiquetee>
          <label className="flex flex-col gap-1 text-xs font-bold text-loam-700">
            Catégorie
            <input
              value={categorie}
              onChange={(e) => setCategorie(e.target.value)}
              list={`${id}-categories`}
              placeholder="le reste du pôle"
              className={`${champ} font-normal`}
            />
          </label>
          <datalist id={`${id}-categories`}>
            {budget.categories[sens].map((c) => (
              <option key={c} value={c} />
            ))}
          </datalist>
          <label className="flex flex-col gap-1 text-xs font-bold text-loam-700">
            Budget, en euros
            <input
              ref={montantRef}
              value={somme}
              onChange={(e) => setSomme(e.target.value)}
              inputMode="decimal"
              aria-required="true"
              aria-invalid={erreur ? true : undefined}
              aria-describedby={erreur ? `${id}-erreur` : undefined}
              className={`${champ} text-right font-normal tabular-nums`}
            />
          </label>
        </div>
        <Refus
          id={`${id}-erreur`}
          message={erreur}
          tour={tour}
          prendFocus={focusRefus}
        />
        <div>
          <button
            type="submit"
            aria-disabled={envoi || undefined}
            className={primaire}
          >
            {envoi ? "Ajout…" : "Ajouter la ligne"}
          </button>
        </div>
        <p className="m-0 max-w-3xl text-xs text-loam-600">
          {budget.aide_rapprochement}
        </p>
      </form>
    </section>
  );
}

// ── L'approbation par l'AG ──────────────────────────────────────────────────

function Approbation({
  budget,
  poser,
}: {
  budget: DonneesBudget;
  poser: PoserEtat;
}) {
  const a = budget.approbation;
  const id = useId();
  const [assemblee, setAssemblee] = useState("");
  const [confirmer, setConfirmer] = useState(false);
  const { envoi, erreur, tour, focusRefus, setErreur, lancer } = useEnvoi();
  const declencheur = useRef<HTMLButtonElement>(null);
  const oui = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (confirmer) oui.current?.focus();
  }, [confirmer]);
  const fait = (r: ResultatBudget) => {
    setConfirmer(false);
    poser(r, { focusEtat: true });
  };

  const approuver = (e: FormEvent) => {
    e.preventDefault();
    if (!assemblee) {
      setErreur("Choisis l'AG qui a approuvé le budget.");
      return;
    }
    lancer(() => approuverBudget(budget.id, assemblee), fait);
  };

  return (
    <Bloc titre="Approbation par l'AG" testId="approbation">
      <p className="m-0 max-w-3xl text-sm text-loam-700">{a.aide}</p>
      {budget.gestes.approuver && (
        <form onSubmit={approuver} noValidate className="flex flex-col gap-3">
          <Etiquetee nom="L'AG qui l'a approuvé">
            <ChoixCherche
              valeur={assemblee}
              libelle={
                a.assemblees.find((o) => o.cle === assemblee)?.libelle ?? null
              }
              chercher={filtrer(a.assemblees)}
              onChoisir={(cle) => {
                setAssemblee(cle);
                if (cle) setErreur(null);
              }}
              etiquette="L'AG qui l'a approuvé"
              invalide={Boolean(erreur)}
              decritPar={erreur ? `${id}-erreur` : undefined}
              testId="assemblee"
            />
          </Etiquetee>
          {a.assemblees.length === 0 && (
            <p className="m-0 text-xs text-loam-700">
              Aucune AG pour cette structure.{" "}
              <a
                href={a.nouvelle_assemblee}
                className={`inline-flex min-h-11 items-center ${lien}`}
              >
                Ajouter l'AG
              </a>
            </p>
          )}
          <Refus
            id={`${id}-erreur`}
            message={erreur}
            tour={tour}
            prendFocus={focusRefus}
          />
          <div>
            <button
              type="submit"
              aria-disabled={envoi || undefined}
              className={primaire}
            >
              {envoi ? "Enregistrement…" : "Approuvé par cette AG"}
            </button>
          </div>
        </form>
      )}
      {budget.gestes.retirer &&
        (!confirmer ? (
          <div>
            <button
              ref={declencheur}
              type="button"
              onClick={() => setConfirmer(true)}
              className={`${bouton} border border-danger-500/40 bg-white text-danger-700`}
            >
              Retirer l'approbation
            </button>
          </div>
        ) : (
          <div className="flex flex-col gap-2 rounded-xl border border-danger-500/30 bg-danger-50 p-3">
            <p id={`${id}-confirmation`} className="m-0 text-sm text-loam-900">
              {budget.confirmations.retirer}
            </p>
            <Refus
              id={`${id}-erreur`}
              message={erreur}
              tour={tour}
              prendFocus={focusRefus}
            />
            <div className="flex flex-wrap gap-2">
              <button
                ref={oui}
                type="button"
                aria-disabled={envoi || undefined}
                aria-describedby={`${id}-confirmation`}
                onClick={() =>
                  lancer(() => retirerApprobation(budget.id), fait)
                }
                className={`${bouton} bg-danger-700 text-white`}
              >
                Oui, retirer l'approbation
              </button>
              <button
                type="button"
                onClick={() => {
                  setConfirmer(false);
                  setErreur(null);
                  requestAnimationFrame(() => declencheur.current?.focus());
                }}
                className={secondaire}
              >
                Annuler
              </button>
            </div>
          </div>
        ))}
      {a.admins_seulement && (
        <p className="m-0 text-xs text-loam-600">{a.admins_seulement}</p>
      )}
    </Bloc>
  );
}

// ── Notes et remise à zéro ──────────────────────────────────────────────────

function Notes({
  budget,
  poser,
  preremplir,
}: {
  budget: DonneesBudget;
  poser: PoserEtat;
  preremplir: () => Promise<ResultatBudget>;
}) {
  const id = useId();
  const [notes, setNotes] = useState(budget.notes);
  const [confirmer, setConfirmer] = useState(false);
  const enregistrement = useEnvoi();
  const remplissage = useEnvoi();
  const declencheur = useRef<HTMLButtonElement>(null);
  const oui = useRef<HTMLButtonElement>(null);
  useEffect(() => setNotes(budget.notes), [budget.notes]);
  useEffect(() => {
    if (confirmer) oui.current?.focus();
  }, [confirmer]);

  return (
    <Bloc titre="Notes" testId="notes">
      <form
        onSubmit={(e) => {
          e.preventDefault();
          if (budget.gestes.notes)
            enregistrement.lancer(
              () => enregistrerNotes(budget.id, notes),
              poser,
            );
        }}
        noValidate
        className="flex flex-col gap-2"
      >
        <label className="flex flex-col gap-1 text-xs font-bold text-loam-700">
          Notes du budget
          <textarea
            value={notes}
            onChange={(e) => setNotes(e.target.value)}
            readOnly={!budget.gestes.notes}
            rows={3}
            placeholder="Hypothèses, arbitrages, ce que l'AG a demandé…"
            aria-describedby={
              enregistrement.erreur ? `${id}-erreur` : undefined
            }
            className={`max-w-3xl rounded-xl border border-loam-200 bg-white px-3 py-2 text-[15px] font-normal text-loam-900 read-only:bg-loam-50 ${focus}`}
          />
        </label>
        <Refus
          id={`${id}-erreur`}
          message={enregistrement.erreur}
          tour={enregistrement.tour}
        />
        {budget.gestes.notes && (
          <div>
            <button
              type="submit"
              aria-disabled={enregistrement.envoi || undefined}
              className={secondaire}
            >
              Enregistrer les notes
            </button>
          </div>
        )}
      </form>
      {budget.gestes.preremplir &&
        (!confirmer ? (
          <div>
            <button
              ref={declencheur}
              type="button"
              onClick={() => setConfirmer(true)}
              className={`${bouton} -ml-4 text-[var(--color-pole-heroes)] underline`}
            >
              {budget.preremplir}
            </button>
          </div>
        ) : (
          <div className="flex flex-col gap-2 rounded-xl border border-danger-500/30 bg-danger-50 p-3">
            <p id={`${id}-confirmation`} className="m-0 text-sm text-loam-900">
              {budget.confirmations.preremplir}
            </p>
            <Refus
              id={`${id}-refus`}
              message={remplissage.erreur}
              tour={remplissage.tour}
            />
            <div className="flex flex-wrap gap-2">
              <button
                ref={oui}
                type="button"
                aria-disabled={remplissage.envoi || undefined}
                aria-describedby={`${id}-confirmation`}
                onClick={() =>
                  remplissage.lancer(preremplir, (r) => {
                    setConfirmer(false);
                    poser(r, { focusEtat: true });
                  })
                }
                className={`${bouton} bg-danger-700 text-white`}
              >
                Oui, remplacer les lignes
              </button>
              <button
                type="button"
                onClick={() => {
                  setConfirmer(false);
                  remplissage.setErreur(null);
                  requestAnimationFrame(() => declencheur.current?.focus());
                }}
                className={secondaire}
              >
                Annuler
              </button>
            </div>
          </div>
        ))}
    </Bloc>
  );
}

function Bloc({
  titre,
  testId,
  children,
}: {
  titre: string;
  testId: string;
  children: ReactNode;
}) {
  const id = useId();
  return (
    <section
      className="flex flex-col gap-2"
      aria-labelledby={id}
      data-testid={testId}
    >
      <h2 id={id} className="m-0 text-lg font-black text-loam-900">
        {titre}
      </h2>
      <div className={`${carte} flex flex-col gap-3 p-4`}>{children}</div>
    </section>
  );
}
