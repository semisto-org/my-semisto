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
  refusalMessage,
  refusalOf,
  type OptionGroup,
  type Option,
} from "../../api/administration";
import {
  addRow,
  approveBudget,
  budgetKey,
  createBudget,
  saveNotes,
  editRow,
  budgetQuery,
  removeApproval,
  removeRow,
  useBudget,
  type Budget as BudgetData,
  type BudgetScreen,
  type BudgetRow,
  type BudgetResult,
  type SectionBudget,
  type Direction,
} from "../../api/administrationBudget";
import { toShortInput } from "../../lib/enteredAmount";
import { card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import {
  AdministrationFrame,
  useAdministrationLens,
} from "./AdministrationLayout";
import { SearchedChoice } from "./SearchSelect";
import { withIt as withBase, link as linkClass } from "./SharedRecords";

// Le BUDGET ANNUEL d'une structure (v1 `administratio/budget`) : prévu contre
// réalisé, ligne par ligne (pôle × catégorie), en HTVA. Brouillon, ses lignes
// et ses notes se corrigent sur place, par toute la lentille ; approuvé par
// l'AG (geste des admins du hub), il est figé. Pré-remplir un budget existant
// et retirer l'approbation demandent une confirmation.

const BASE = "/administration/budget";

const buttonClass = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-sm font-bold aria-disabled:cursor-not-allowed aria-disabled:opacity-50 ${focus}`;
const primaryClass = `${buttonClass} bg-encre text-white hover:bg-encre-douce`;
const secondaryClass = `${buttonClass} border border-encre/10 bg-white text-encre`;
const fieldClass = `min-h-11 rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;

const amount = (cents: number, unfavourable = false) => (
  <span
    className={`tabular-nums ${unfavourable ? "text-ton-erreur" : cents < 0 ? "text-ton-erreur" : ""}`}
  >
    {euros(cents)}
  </span>
);


// Une liste locale se cherche comme les autres (ChoixCherche) : on filtre ici.
const filter =
  (options: Option[]) =>
  (q: string): Promise<OptionGroup[]> => {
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

type Set = (r: BudgetResult) => void;

// Le nom visible d'une liste cherchée : le champ porte le même (`etiquette`).
function Labelled({ nom: name, children }: { nom: string; children: ReactNode }) {
  return (
    <div className="flex flex-col gap-1">
      <span aria-hidden="true" className="text-xs font-bold text-encre-douce">
        {name}
      </span>
      {children}
    </div>
  );
}

export function Budget() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const query = useBudget(params, lens === true);
  const client = useQueryClient();
  const [announcement, setAnnouncement] = useState("");
  // Après un geste qui change l'état du budget (création, approbation), le
  // focus va au titre de l'état : le bouton cliqué n'existe plus.
  const state = useRef<HTMLHeadingElement>(null);
  const [toState, setToState] = useState(0);
  useEffect(() => {
    if (toState) state.current?.focus();
  }, [toState]);

  const set = (r: BudgetResult, { focusEtat: focusState = false } = {}) => {
    client.setQueryData<BudgetScreen>(
      budgetKey(budgetQuery(params)),
      (former) => (former ? { ...former, ...r.budget } : former),
    );
    setAnnouncement(r.message);
    if (focusState) setToState((n) => n + 1);
  };

  return (
    <AdministrationFrame
      titre={query.data ? `Budget ${query.data.annee}` : "Budget"}
      screen="budgets"
      lentille={lens}
      query={query}
      structureRequired
      subtitle={(d) =>
        `${d.structure.nom} · prévu contre réalisé, en HTVA, par pôle et par catégorie`
      }
      actions={(d) => (
        <SearchedChoice
          valeur={String(d.annee)}
          libelle={String(d.annee)}
          search={filter(
            d.annees.map((a) => ({ cle: String(a), libelle: String(a) })),
          )}
          onChoose={(key) =>
            key &&
            navigate(withBase(BASE, params, { year: key }), { replace: true })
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
          aria-busy={query.isPlaceholderData || undefined}
        >
          <p role="status" className="sr-only" data-testid="annonce">
            {announcement}
          </p>
          {d.budget ? (
            <BudgetExisting
              screen={d}
              budget={d.budget}
              etat={state}
              set={set}
            />
          ) : (
            <EmptyState screen={d} set={(r) => set(r, { focusEtat: true })} />
          )}
        </div>
      )}
    </AdministrationFrame>
  );
}

// Un refus dit à l'endroit du geste, qui prend le focus.
// Dans une rangée, le refus d'un montant enregistré en quittant le champ ne
// reprend pas le focus (la personne est déjà ailleurs) : il est annoncé.
// `tour` change à chaque refus, même quand le texte est le même : le message
// est remis dans la page (donc relu par un lecteur d'écran) et reprend le focus.
function Refusal({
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
      className="m-0 text-sm font-bold text-ton-erreur focus:outline-none"
    >
      {message}
    </p>
  );
}

// Un geste qui part au serveur : un seul à la fois, son refus gardé.
function useSending() {
  const [sending, setSending] = useState(false);
  const [error, showError] = useState<string | null>(null);
  // Chaque refus compte, et dit s'il prend le focus (un champ fautif le garde).
  const [tour, setTour] = useState(0);
  const [focusRefusal, setFocusRefusal] = useState(true);
  const setError = (message: string | null, { focus = true } = {}) => {
    showError(message);
    setFocusRefusal(focus);
    if (message) setTour((n) => n + 1);
  };
  const launch = (
    promise: () => Promise<BudgetResult>,
    successful: (r: BudgetResult) => void,
    defaultValue?: string,
  ) => {
    if (sending) return;
    setSending(true);
    setError(null);
    promise().then(
      (r) => {
        setSending(false);
        successful(r);
      },
      (e) => {
        setSending(false);
        setError(refusalMessage(refusalOf(e), defaultValue));
      },
    );
  };
  return { envoi: sending, erreur: error, tour, focusRefusal, setError, launch };
}

// ── Pas encore de budget ────────────────────────────────────────────────────

function EmptyState({ screen, set }: { screen: BudgetScreen; set: Set }) {
  const { envoi: sending, erreur: error, tour, focusRefusal, launch } = useSending();
  const id = useId();
  const v = screen.vide!;
  const create = (prefill: boolean) =>
    launch(
      () => createBudget(screen.structure.id, screen.annee, prefill),
      set,
      "La création n'a pas abouti. Réessaie.",
    );
  return (
    <section
      className="flex flex-col gap-3 rounded-vide bg-fond-vide p-6"
      data-testid="vide"
    >
      <h2 className="m-0 text-base font-black text-encre">{v.titre}</h2>
      <p className="m-0 max-w-2xl text-sm text-encre-douce">{v.aide}</p>
      <Refusal
        id={`${id}-erreur`}
        message={error}
        tour={tour}
        prendFocus={focusRefusal}
      />
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          aria-disabled={sending || undefined}
          onClick={() => create(true)}
          className={primaryClass}
          data-testid="preremplir"
        >
          {v.preremplir}
        </button>
        <button
          type="button"
          aria-disabled={sending || undefined}
          onClick={() => create(false)}
          className={secondaryClass}
          data-testid="page-blanche"
        >
          {v.page_blanche}
        </button>
      </div>
    </section>
  );
}

// ── Le budget ───────────────────────────────────────────────────────────────

type SetState = (r: BudgetResult, o?: { focusEtat?: boolean }) => void;

function BudgetExisting({
  screen,
  budget,
  etat: state,
  set,
}: {
  screen: BudgetScreen;
  budget: BudgetData;
  etat: RefObject<HTMLHeadingElement | null>;
  set: SetState;
}) {
  const approved = budget.statut.cle === "approved";
  return (
    <>
      <section
        className="flex flex-col gap-4"
        aria-labelledby="budget-etat"
        data-testid="etat"
      >
        <div
          className={`flex flex-col gap-1 rounded-2xl p-4 text-sm ${approved ? "bg-tuile-pousse/60 text-ton-succes" : "bg-fond-vide text-encre-douce"}`}
          data-testid="bandeau"
        >
          <h2
            id="budget-etat"
            ref={state}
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
            <li key={i.cle} className={`${cardClass} p-4`}>
              <p className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">
                {i.libelle}
              </p>
              <p className="m-0 mt-1 text-2xl font-black text-encre">
                {amount(i.realise_cents)}
              </p>
              <p className="m-0 text-xs text-texte-discret">
                sur {euros(i.budget_cents)} budgétés
              </p>
            </li>
          ))}
        </ul>
        <p className="m-0 text-xs text-texte-discret" data-testid="ecoule">
          {budget.ecoule}
        </p>
      </section>

      {budget.sections.map((s) => (
        <Section key={s.cle} section={s} budget={budget} set={set} />
      ))}

      {budget.gestes.lignes && <NewRow budget={budget} set={set} />}

      <Approval budget={budget} set={set} />
      <Notes
        budget={budget}
        set={set}
        preremplir={() => createBudget(screen.structure.id, screen.annee, true)}
      />
    </>
  );
}

function Section({
  section,
  budget,
  set,
}: {
  section: SectionBudget;
  budget: BudgetData;
  set: Set;
}) {
  const title = useRef<HTMLHeadingElement>(null);
  const body = useRef<HTMLTableSectionElement>(null);
  // Une ligne retirée part du tableau : le focus va au montant de la rangée
  // qui prend sa place, sinon au titre de la section.
  // Une rangée hors budget budgétée devient une ligne : le focus va à son montant.
  const [after, setAfter] = useState<
    { index: number } | { ligne: number } | null
  >(null);
  useEffect(() => {
    if (!after) return;
    let target: HTMLElement | null | undefined;
    if ("ligne" in after) {
      target = body.current?.querySelector<HTMLElement>(
        `tr[data-cle="ligne-${after.ligne}"] input`,
      );
    } else {
      const rows = body.current?.querySelectorAll<HTMLElement>("tr");
      target =
        rows?.[
          Math.min(after.index, rows.length - 1)
        ]?.querySelector<HTMLElement>("input, button");
    }
    (target ?? title.current)?.focus();
    setAfter(null);
  }, [section.lignes, after]);
  const editable = budget.gestes.lignes;

  return (
    <section
      className="flex flex-col gap-2"
      aria-labelledby={`section-${section.cle}`}
      data-testid={`section-${section.cle}`}
    >
      <h2
        id={`section-${section.cle}`}
        ref={title}
        tabIndex={-1}
        className="m-0 text-lg font-black text-encre focus:outline-none"
      >
        {section.libelle}
      </h2>
      {section.lignes.length === 0 ? (
        <p className="m-0 text-sm text-encre-douce">
          Aucune ligne, et rien de réalisé.
        </p>
      ) : (
        <div className={`${cardClass} overflow-hidden`}>
          <table
            className="w-full border-collapse text-sm"
            data-testid={`tableau-${section.cle}`}
          >
            <caption className="sr-only">
              {section.libelle} : budget contre réalisé, par pôle et par
              catégorie
            </caption>
            <thead>
              <tr className="border-b border-encre/7 text-left text-xs font-bold uppercase tracking-wide text-texte-discret">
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
            <tbody ref={body}>
              {section.lignes.map((r, index) => (
                <LineRow
                  key={r.cle}
                  row={r}
                  budget={budget}
                  editable={editable}
                  set={set}
                  removed={(rr) => {
                    set(rr);
                    setAfter({ index });
                  }}
                  budgetee={(rr) => {
                    set(rr);
                    if (rr.ligne_id) setAfter({ ligne: rr.ligne_id });
                  }}
                />
              ))}
            </tbody>
            <tfoot>
              <tr className="border-t border-encre/10 font-bold text-encre">
                <th scope="row" className="px-3 py-2 text-left">
                  Total
                  <span className="block text-xs font-normal text-encre-douce sm:hidden">
                    Réalisé {euros(section.total.realise_cents)}
                  </span>
                </th>
                <td className="whitespace-nowrap px-3 py-2 text-right">
                  {amount(section.total.budget_cents)}
                </td>
                <td className="hidden whitespace-nowrap px-3 py-2 text-right sm:table-cell">
                  {amount(section.total.realise_cents)}
                </td>
                <td className="hidden whitespace-nowrap px-3 py-2 text-right sm:table-cell">
                  {amount(section.total.ecart_cents)}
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

function LineRow({
  row: r,
  budget,
  editable,
  set,
  removed,
  budgetee,
}: {
  row: BudgetRow;
  budget: BudgetData;
  editable: boolean;
  set: Set;
  removed: Set;
  budgetee: Set;
}) {
  const id = useId();
  const [value, setValue] = useState(toShortInput(r.budget_cents));
  const [confirm, setConfirm] = useState(false);
  const { envoi: sending, erreur: error, tour, focusRefusal, setError, launch } = useSending();
  const trigger = useRef<HTMLButtonElement>(null);
  const yes = useRef<HTMLButtonElement>(null);
  useEffect(() => setValue(toShortInput(r.budget_cents)), [r.budget_cents]);
  useEffect(() => {
    if (confirm) yes.current?.focus();
  }, [confirm]);
  const label = r.categorie ?? r.pole_libelle;

  // Ce qui vient de partir ne repart pas en quittant le champ (Entrée, puis Tab).
  const sent = useRef<string | null>(null);
  useEffect(() => {
    sent.current = null;
  }, [r.budget_cents]);
  const save = () => {
    if (
      !r.ligne_id ||
      value.trim() === toShortInput(r.budget_cents) ||
      value === sent.current
    )
      return;
    const text = value;
    launch(
      () => editRow(r.ligne_id!, { montant: text }),
      (rr) => {
        sent.current = text;
        set(rr);
      },
    );
  };

  const unfavourableGap = r.defavorable;
  return (
    <tr
      data-cle={r.cle}
      data-outside-budget={r.hors_budget || undefined}
      className="border-b border-encre/5 align-top last:border-0"
    >
      <th scope="row" className="px-3 py-2 text-left font-normal">
        <span
          className={`block ${r.categorie ? "text-encre" : "italic text-texte-discret"}`}
        >
          {r.categorie_libelle}
        </span>
        <span className="block text-xs text-texte-discret">{r.pole_libelle}</span>
        <span className="block text-xs text-encre-douce sm:hidden">
          Réalisé {euros(r.realise_cents)}
          {r.pourcent !== null && ` (${r.pourcent} %)`}
        </span>
        {r.hors_budget && (
          <span className="mt-1 inline-block rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-bold text-ton-attention">
            hors budget
          </span>
        )}
        {editable && r.ligne_id && !confirm && (
          <button
            ref={trigger}
            type="button"
            onClick={() => setConfirm(true)}
            className={`mt-1 inline-flex min-h-11 min-w-11 items-center text-xs font-bold text-ton-erreur underline ${focus}`}
            aria-label={`Retirer la ligne ${label}`}
          >
            Retirer
          </button>
        )}
        {confirm && (
          <div className="mt-2 flex flex-col gap-2 rounded-xl border border-alerte/30 bg-tuile-rose p-2">
            <p id={`${id}-confirmation`} className="m-0 text-xs text-encre">
              {r.confirmation_retrait}
            </p>
            <div className="flex flex-wrap gap-2">
              <button
                ref={yes}
                type="button"
                aria-disabled={sending || undefined}
                aria-describedby={`${id}-confirmation`}
                onClick={() => launch(() => removeRow(r.ligne_id!), removed)}
                className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}
              >
                Oui, retirer
              </button>
              <button
                type="button"
                onClick={() => {
                  setConfirm(false);
                  setError(null);
                  requestAnimationFrame(() => trigger.current?.focus());
                }}
                className={secondaryClass}
              >
                Annuler
              </button>
            </div>
          </div>
        )}
        <Refusal
          id={`${id}-erreur`}
          message={error}
          tour={tour}
          prendFocus={confirm && focusRefusal}
        />
      </th>
      <td className="whitespace-nowrap px-3 py-2 text-right">
        {editable && r.ligne_id ? (
          <form
            onSubmit={(e) => {
              e.preventDefault();
              save();
            }}
          >
            <input
              value={value}
              onChange={(e) => setValue(e.target.value)}
              onBlur={save}
              inputMode="decimal"
              aria-label={`Budget de ${label}, en euros`}
              aria-invalid={error ? true : undefined}
              aria-describedby={error ? `${id}-erreur` : undefined}
              className={`${fieldClass} w-24 text-right tabular-nums sm:w-28`}
              data-testid="montant"
            />
          </form>
        ) : editable && r.hors_budget && r.budgeter_cents !== null ? (
          <button
            type="button"
            aria-disabled={sending || undefined}
            onClick={() =>
              launch(
                () =>
                  addRow(budget.id, {
                    sens: r.sens,
                    pole_id: r.pole?.cle ?? null,
                    categorie: r.categorie,
                    montant: toShortInput(r.budgeter_cents!),
                  }),
                budgetee,
              )
            }
            aria-label={`Budgéter ${label} à ${euros(r.budgeter_cents)}`}
            className={`${buttonClass} -mr-3 text-prune underline`}
          >
            Budgéter
          </button>
        ) : (
          amount(r.budget_cents)
        )}
      </td>
      <td className="hidden whitespace-nowrap px-3 py-2 text-right text-encre sm:table-cell">
        {amount(r.realise_cents)}
      </td>
      <td
        className={`hidden whitespace-nowrap px-3 py-2 text-right sm:table-cell ${r.ecart_cents === 0 ? "text-texte-discret" : unfavourableGap ? "text-ton-erreur" : "text-encre"}`}
      >
        {euros(r.ecart_cents)}
        {r.ecart_cents !== 0 && (
          <span className="sr-only">
            {unfavourableGap ? " (défavorable)" : " (favorable)"}
          </span>
        )}
      </td>
      <td className="hidden px-3 py-2 md:table-cell">
        {r.pourcent !== null && (
          <div className="flex items-center gap-2">
            <div
              className="relative h-1.5 flex-1 overflow-hidden rounded-full bg-tuile-lavande"
              aria-hidden="true"
            >
              <div
                className={`absolute inset-y-0 left-0 rounded-full ${r.defavorable && r.pourcent > 100 ? "bg-alerte" : "bg-prune"}`}
                style={{ width: `${Math.min(r.pourcent, 100)}%` }}
              />
              <div
                className="absolute inset-y-0 w-px bg-encre-douce"
                style={{ left: `${budget.ecoule_pourcent}%` }}
              />
            </div>
            <span className="w-11 text-right text-xs tabular-nums text-texte-discret">
              {r.pourcent} %
            </span>
          </div>
        )}
      </td>
    </tr>
  );
}

// ── Ajouter une ligne ───────────────────────────────────────────────────────

function NewRow({
  budget,
  set,
}: {
  budget: BudgetData;
  set: Set;
}) {
  const id = useId();
  const [direction, setDirection] = useState<Direction>("expense");
  const [pole, setPole] = useState("");
  const [category, setCategory] = useState("");
  const [sum, setSum] = useState("");
  const { envoi: sending, erreur: error, tour, focusRefusal, setError, launch } = useSending();
  const amountRef = useRef<HTMLInputElement>(null);
  const poleLabel = budget.poles.find((p) => p.cle === pole)?.libelle ?? null;

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (!sum.trim()) {
      // Le champ fautif prend le focus, à chaque fois ; le refus est annoncé.
      setError("Indique le montant budgété, en euros.", { focus: false });
      amountRef.current?.focus();
      return;
    }
    launch(
      () =>
        addRow(budget.id, {
          sens: direction,
          pole_id: pole || null,
          categorie: category.trim() || null,
          montant: sum,
        }),
      (r) => {
        set(r);
        setCategory("");
        setSum("");
      },
    );
  };

  return (
    <section
      className="flex flex-col gap-2"
      aria-labelledby={`${id}-titre`}
      data-testid="nouvelle-ligne"
    >
      <h2 id={`${id}-titre`} className="m-0 text-lg font-black text-encre">
        Ajouter une ligne
      </h2>
      <form
        onSubmit={send}
        noValidate
        className={`${cardClass} flex flex-col gap-3 p-4`}
      >
        <fieldset className="m-0 flex flex-wrap gap-x-4 border-0 p-0">
          <legend className="mb-1 p-0 text-xs font-bold text-encre-douce">
            Sens
          </legend>
          {(["revenue", "expense"] as const).map((s) => (
            <label
              key={s}
              className="flex min-h-11 items-center gap-2 text-sm text-encre"
            >
              <input
                type="radio"
                name={`${id}-sens`}
                checked={direction === s}
                onChange={() => setDirection(s)}
                className={`h-5 w-5 ${focus}`}
              />
              {s === "revenue" ? "Recette" : "Dépense"}
            </label>
          ))}
        </fieldset>
        <div className="grid gap-3 sm:grid-cols-3">
          <Labelled nom="Pôle">
            <SearchedChoice
              valeur={pole}
              libelle={poleLabel}
              search={filter(budget.poles)}
              vide="Commun"
              onChoose={(key) => setPole(key)}
              etiquette="Pôle"
              testId="pole"
            />
          </Labelled>
          <label className="flex flex-col gap-1 text-xs font-bold text-encre-douce">
            Catégorie
            <input
              value={category}
              onChange={(e) => setCategory(e.target.value)}
              list={`${id}-categories`}
              placeholder="le reste du pôle"
              className={`${fieldClass} font-normal`}
            />
          </label>
          <datalist id={`${id}-categories`}>
            {budget.categories[direction].map((c) => (
              <option key={c} value={c} />
            ))}
          </datalist>
          <label className="flex flex-col gap-1 text-xs font-bold text-encre-douce">
            Budget, en euros
            <input
              ref={amountRef}
              value={sum}
              onChange={(e) => setSum(e.target.value)}
              inputMode="decimal"
              aria-required="true"
              aria-invalid={error ? true : undefined}
              aria-describedby={error ? `${id}-erreur` : undefined}
              className={`${fieldClass} text-right font-normal tabular-nums`}
            />
          </label>
        </div>
        <Refusal
          id={`${id}-erreur`}
          message={error}
          tour={tour}
          prendFocus={focusRefusal}
        />
        <div>
          <button
            type="submit"
            aria-disabled={sending || undefined}
            className={primaryClass}
          >
            {sending ? "Ajout…" : "Ajouter la ligne"}
          </button>
        </div>
        <p className="m-0 max-w-3xl text-xs text-texte-discret">
          {budget.aide_rapprochement}
        </p>
      </form>
    </section>
  );
}

// ── L'approbation par l'AG ──────────────────────────────────────────────────

function Approval({
  budget,
  set,
}: {
  budget: BudgetData;
  set: SetState;
}) {
  const a = budget.approbation;
  const id = useId();
  const [assembly, setAssembly] = useState("");
  const [confirm, setConfirm] = useState(false);
  const { envoi: sending, erreur: error, tour, focusRefusal, setError, launch } = useSending();
  const trigger = useRef<HTMLButtonElement>(null);
  const yes = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (confirm) yes.current?.focus();
  }, [confirm]);
  const done = (r: BudgetResult) => {
    setConfirm(false);
    set(r, { focusEtat: true });
  };

  const approve = (e: FormEvent) => {
    e.preventDefault();
    if (!assembly) {
      setError("Choisis l'AG qui a approuvé le budget.");
      return;
    }
    launch(() => approveBudget(budget.id, assembly), done);
  };

  return (
    <Block titre="Approbation par l'AG" testId="approbation">
      <p className="m-0 max-w-3xl text-sm text-encre-douce">{a.aide}</p>
      {budget.gestes.approuver && (
        <form onSubmit={approve} noValidate className="flex flex-col gap-3">
          <Labelled nom="L'AG qui l'a approuvé">
            <SearchedChoice
              valeur={assembly}
              libelle={
                a.assemblees.find((o) => o.cle === assembly)?.libelle ?? null
              }
              search={filter(a.assemblees)}
              onChoose={(key) => {
                setAssembly(key);
                if (key) setError(null);
              }}
              etiquette="L'AG qui l'a approuvé"
              invalid={Boolean(error)}
              describedBy={error ? `${id}-erreur` : undefined}
              testId="assemblee"
            />
          </Labelled>
          {a.assemblees.length === 0 && (
            <p className="m-0 text-xs text-encre-douce">
              Aucune AG pour cette structure.{" "}
              <AppLink url={a.nouvelle_assemblee} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                Ajouter l'AG
              </AppLink>
            </p>
          )}
          <Refusal
            id={`${id}-erreur`}
            message={error}
            tour={tour}
            prendFocus={focusRefusal}
          />
          <div>
            <button
              type="submit"
              aria-disabled={sending || undefined}
              className={primaryClass}
            >
              {sending ? "Enregistrement…" : "Approuvé par cette AG"}
            </button>
          </div>
        </form>
      )}
      {budget.gestes.retirer &&
        (!confirm ? (
          <div>
            <button
              ref={trigger}
              type="button"
              onClick={() => setConfirm(true)}
              className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}
            >
              Retirer l'approbation
            </button>
          </div>
        ) : (
          <div className="flex flex-col gap-2 rounded-xl border border-alerte/30 bg-tuile-rose p-3">
            <p id={`${id}-confirmation`} className="m-0 text-sm text-encre">
              {budget.confirmations.retirer}
            </p>
            <Refusal
              id={`${id}-erreur`}
              message={error}
              tour={tour}
              prendFocus={focusRefusal}
            />
            <div className="flex flex-wrap gap-2">
              <button
                ref={yes}
                type="button"
                aria-disabled={sending || undefined}
                aria-describedby={`${id}-confirmation`}
                onClick={() =>
                  launch(() => removeApproval(budget.id), done)
                }
                className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}
              >
                Oui, retirer l'approbation
              </button>
              <button
                type="button"
                onClick={() => {
                  setConfirm(false);
                  setError(null);
                  requestAnimationFrame(() => trigger.current?.focus());
                }}
                className={secondaryClass}
              >
                Annuler
              </button>
            </div>
          </div>
        ))}
      {a.admins_seulement && (
        <p className="m-0 text-xs text-texte-discret">{a.admins_seulement}</p>
      )}
    </Block>
  );
}

// ── Notes et remise à zéro ──────────────────────────────────────────────────

function Notes({
  budget,
  set,
  preremplir: prefill,
}: {
  budget: BudgetData;
  set: SetState;
  preremplir: () => Promise<BudgetResult>;
}) {
  const id = useId();
  const [notes, setNotes] = useState(budget.notes);
  const [confirm, setConfirm] = useState(false);
  const recording = useSending();
  const fill = useSending();
  const trigger = useRef<HTMLButtonElement>(null);
  const yes = useRef<HTMLButtonElement>(null);
  useEffect(() => setNotes(budget.notes), [budget.notes]);
  useEffect(() => {
    if (confirm) yes.current?.focus();
  }, [confirm]);

  return (
    <Block titre="Notes" testId="notes">
      <form
        onSubmit={(e) => {
          e.preventDefault();
          if (budget.gestes.notes)
            recording.launch(
              () => saveNotes(budget.id, notes),
              set,
            );
        }}
        noValidate
        className="flex flex-col gap-2"
      >
        <label className="flex flex-col gap-1 text-xs font-bold text-encre-douce">
          Notes du budget
          <textarea
            value={notes}
            onChange={(e) => setNotes(e.target.value)}
            readOnly={!budget.gestes.notes}
            rows={3}
            placeholder="Hypothèses, arbitrages, ce que l'AG a demandé…"
            aria-describedby={
              recording.erreur ? `${id}-erreur` : undefined
            }
            className={`max-w-3xl rounded-xl border border-filet-champ bg-white px-3 py-2 text-[15px] font-normal text-encre read-only:bg-fond-vide ${focus}`}
          />
        </label>
        <Refusal
          id={`${id}-erreur`}
          message={recording.erreur}
          tour={recording.tour}
        />
        {budget.gestes.notes && (
          <div>
            <button
              type="submit"
              aria-disabled={recording.envoi || undefined}
              className={secondaryClass}
            >
              Enregistrer les notes
            </button>
          </div>
        )}
      </form>
      {budget.gestes.preremplir &&
        (!confirm ? (
          <div>
            <button
              ref={trigger}
              type="button"
              onClick={() => setConfirm(true)}
              className={`${buttonClass} -ml-4 text-prune underline`}
            >
              {budget.preremplir}
            </button>
          </div>
        ) : (
          <div className="flex flex-col gap-2 rounded-xl border border-alerte/30 bg-tuile-rose p-3">
            <p id={`${id}-confirmation`} className="m-0 text-sm text-encre">
              {budget.confirmations.preremplir}
            </p>
            <Refusal
              id={`${id}-refus`}
              message={fill.erreur}
              tour={fill.tour}
            />
            <div className="flex flex-wrap gap-2">
              <button
                ref={yes}
                type="button"
                aria-disabled={fill.envoi || undefined}
                aria-describedby={`${id}-confirmation`}
                onClick={() =>
                  fill.launch(prefill, (r) => {
                    setConfirm(false);
                    set(r, { focusEtat: true });
                  })
                }
                className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}
              >
                Oui, remplacer les lignes
              </button>
              <button
                type="button"
                onClick={() => {
                  setConfirm(false);
                  fill.setError(null);
                  requestAnimationFrame(() => trigger.current?.focus());
                }}
                className={secondaryClass}
              >
                Annuler
              </button>
            </div>
          </div>
        ))}
    </Block>
  );
}

function Block({
  titre: title,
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
      <h2 id={id} className="m-0 text-lg font-black text-encre">
        {title}
      </h2>
      <div className={`${cardClass} flex flex-col gap-3 p-4`}>{children}</div>
    </section>
  );
}
