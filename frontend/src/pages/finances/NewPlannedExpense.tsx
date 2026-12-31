import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useCreatePlannedExpense, usePlannedExpenseForm, type PlannedExpenseForm } from "../../api/finances";
import { readPositifAmount, toInput } from "../../lib/enteredAmount";
import { SearchableList } from "../../ui/SearchableList";
import { button as buttonClass, focus } from "../academy/AcademyLayout";
import { FinanceFrame, useFinanceLens } from "./FinancesLayout";

// « Signaler une dépense prévue » (v1 `financio/planned_expenses/new`,
// ISC-1546) : la seule écriture de la lentille. Le montant se saisit TVA
// comprise et se relit avec `readPositifAmount`, le jumeau du `EnteredAmount`
// du serveur ; pôle, structure et catégorie se cherchent. Envoyée, la dépense
// entre dans la projection : retour à la Trésorerie de sa structure, qui le dit.

type Field = "name" | "amount" | "date";
const ORDER: Field[] = ["name", "amount", "date"];
const fieldClass = `min-h-11 w-full rounded-xl border bg-white px-3 text-[15px] text-encre ${focus}`;
const labelClass = "block text-sm font-semibold text-encre";

export function NewPlannedExpense() {
  const lens = useFinanceLens();
  const [params] = useSearchParams();
  const query = usePlannedExpenseForm(params.get("structure_id"), lens === true);
  return (
    <FinanceFrame titre="Signaler une dépense prévue" lentille={lens} query={query} sameEmpty>
      {(page) => <Form key={page.frame.structure_id} page={page} />}
    </FinanceFrame>
  );
}

function Form({ page }: { page: PlannedExpenseForm }) {
  const id = useId();
  const navigate = useNavigate();
  const create = useCreatePlannedExpense();
  const L = page.labels;
  const [v, setV] = useState({ name: "", amount: "", date: "", pole_id: "", structure_id: page.default_structure_id ?? "", category: "" });
  const [errors, setErrors] = useState<Partial<Record<Field, string>>>({});
  const [general, setGeneral] = useState<string | null>(null);
  const [refusal, setRefusal] = useState(0);
  const fields = useRef<Partial<Record<Field, HTMLInputElement | null>>>({});
  const summary = useRef<HTMLParagraphElement>(null);
  // Chaque refus : le focus va au premier champ en faute, sinon au message.
  useEffect(() => {
    if (!refusal) return;
    const first = ORDER.find((c) => errors[c] && fields.current[c]?.isConnected);
    (first ? fields.current[first] : summary.current)?.focus();
  }, [refusal]); // eslint-disable-line react-hooks/exhaustive-deps

  const refuse = (byField: Partial<Record<Field, string>>, other: string | null) => {
    setErrors(byField);
    setGeneral(other);
    setRefusal((n) => n + 1);
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    const missing: Partial<Record<Field, string>> = {};
    if (!v.name.trim()) missing.name = "Dis ce que c'est.";
    const cents = readPositifAmount(v.amount);
    if (cents === null) missing.amount = v.amount.trim() ? "Ce montant ne se lit pas : écris par exemple 1 200 ou 1 200,50." : "Indique le montant estimé.";
    if (!v.date) missing.date = "Choisis la date prévue.";
    else if (v.date < page.min_date) missing.date = "Une dépense prévue est pour aujourd'hui ou plus tard.";
    if (Object.keys(missing).length) return refuse(missing, null);
    create.mutate(
      {
        name: v.name.trim(),
        amount_excl_vat_euros: toInput(cents as number),
        payment_date: v.date,
        structure_id: v.structure_id,
        pole_id: v.pole_id,
        category: v.category,
      },
      {
        onSuccess: (expense) =>
          void navigate(`/finances/treasury?${new URLSearchParams({ structure_id: String(expense.structure_id) })}`, { state: { annonce: page.created } }),
        onError: (err) => {
          const messages = err instanceof ApiError ? (err.details as { error?: { messages?: string[] } }).error?.messages : undefined;
          refuse({}, messages?.length ? messages.join(" ") : "La dépense n'a pas pu être signalée. Réessaie dans un instant.");
        },
      },
    );
  };

  // Écrire dans un champ en faute retire son message.
  const change = (c: "name" | "amount" | "date", value: string) => {
    setV({ ...v, [c]: value });
    if (errors[c]) setErrors({ ...errors, [c]: undefined });
  };

  const properties = (c: Field, help?: string) => ({
    id: `${id}-${c}`,
    ref: (el: HTMLInputElement | null) => {
      fields.current[c] = el;
    },
    "aria-invalid": errors[c] ? true : undefined,
    "aria-describedby": [errors[c] ? `${id}-${c}-erreur` : null, help].filter(Boolean).join(" ") || undefined,
    className: `${fieldClass} ${errors[c] ? "border-alerte" : "border-filet-champ"}`,
  });
  const message = (c: Field) =>
    errors[c] ? (
      <span key={refusal} id={`${id}-${c}-erreur`} role="alert" className="block text-sm text-alerte">
        {errors[c]}
      </span>
    ) : null;

  const poles = [{ valeur: "", libelle: L.no_pole }, ...page.poles.map((p) => ({ valeur: p.id, libelle: p.label }))];
  const structures = page.structures.map((s) => ({ valeur: s.id, libelle: s.name }));
  const categories = [{ valeur: "", libelle: L.no_category }, ...page.categories.map((c) => ({ valeur: c, libelle: c }))];
  const back = `/finances/treasury?${new URLSearchParams({ structure_id: page.frame.structure_id })}`;

  return (
    <form
      noValidate
      onSubmit={send}
      className="flex max-w-xl flex-col gap-5 rounded-2xl border border-encre/10 bg-white p-5 sm:p-6"
      data-testid="finances-planned-form"
    >
      {general && (
        <p key={refusal} ref={summary} role="alert" tabIndex={-1} className="m-0 rounded-lg bg-tuile-rose px-3 py-2 text-sm text-ton-erreur focus:outline-none">
          {general}
        </p>
      )}
      <div className="flex flex-col gap-1.5">
        <label htmlFor={`${id}-name`} className={labelClass}>
          {L.name}
        </label>
        <input type="text" value={v.name} placeholder={L.name_placeholder} onChange={(e) => change("name", e.target.value)} {...properties("name")} />
        {message("name")}
      </div>
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
        <div className="flex min-w-0 flex-col gap-1.5">
          <label htmlFor={`${id}-amount`} className={labelClass}>
            {L.amount}
          </label>
          <input
            type="text"
            inputMode="decimal"
            autoComplete="off"
            value={v.amount}
            onChange={(e) => change("amount", e.target.value)}
            {...properties("amount", `${id}-amount-aide`)}
          />
          <span id={`${id}-amount-aide`} className="text-xs text-texte-discret">
            {L.amount_hint}
          </span>
          {message("amount")}
        </div>
        <div className="flex min-w-0 flex-col gap-1.5">
          <label htmlFor={`${id}-date`} className={labelClass}>
            {L.date}
          </label>
          <input type="date" min={page.min_date} value={v.date} onChange={(e) => change("date", e.target.value)} {...properties("date")} />
          {message("date")}
        </div>
      </div>
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
        <div className="flex min-w-0 flex-col gap-1.5">
          <SearchableList
            etiquette={L.pole}
            visibleLabel={labelClass}
            options={poles}
            valeur={v.pole_id}
            onChoose={(pole_id) => setV({ ...v, pole_id })}
            testId="finances-planned-pole"
          />
        </div>
        {structures.length > 1 && (
          <div className="flex min-w-0 flex-col gap-1.5">
            <SearchableList
              etiquette={L.structure}
              visibleLabel={labelClass}
              options={structures}
              valeur={v.structure_id}
              onChoose={(structure_id) => setV({ ...v, structure_id })}
              testId="finances-planned-structure"
            />
          </div>
        )}
      </div>
      <div className="flex min-w-0 flex-col gap-1.5">
        <SearchableList
          etiquette={L.category}
          visibleLabel={labelClass}
          options={categories}
          valeur={v.category}
          onChoose={(category) => setV({ ...v, category })}
          testId="finances-planned-category"
        />
      </div>
      <p className="m-0 text-sm leading-relaxed text-texte-discret">{L.explain}</p>
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={create.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {create.isPending ? "En cours…" : L.submit}
        </button>
        <Link to={back} className={`${buttonClass} text-encre-douce hover:text-encre`}>
          {L.cancel}
        </Link>
      </div>
    </form>
  );
}
