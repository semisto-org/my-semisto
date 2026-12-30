import { useId, useRef, useState, type FormEvent } from "react";
import { searchContacts, createContact } from "../../api/administration";
import { useBudgetLineChange, type BudgetLineInput, type BudgetRow, type BudgetScenario, type SessionBudget } from "../../api/academyBudget";
import { ApiError } from "../../api/client";
import { TextField } from "../../ui/Fields";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { SearchableList } from "../../ui/SearchableList";
import { SearchedChoice } from "../administration/SearchSelect";
import { focus } from "./AcademyLayout";
import { euros } from "./SessionHeader";
import { danger, readNumber, main as mainClass, secondary as secondaryClass, check, toField } from "./PriceShared";

// The drawer that plans a cost, or corrects one: what, once or per participant,
// how much excluding VAT, then what helps later (category, supplier, date). The
// callout says what it changes to the expected result before anything is saved.

const labelClass = "text-libelle font-black text-encre";

export function BudgetLineForm({
  budget,
  scenario,
  row,
  onClose,
  onDone,
}: {
  budget: SessionBudget;
  scenario: BudgetScenario;
  // The planned cost to correct; none to add one.
  row: BudgetRow | undefined;
  onClose: () => void;
  onDone: (text: string) => void;
}) {
  const line = row?.line ?? null;
  const ids = useId();
  const change = useBudgetLineChange(budget.project_id);
  const [label, setLabel] = useState(line?.label ?? "");
  const [per, setPer] = useState(line?.per ?? "session");
  const [quantity, setQuantity] = useState((line?.quantity ?? "1").replace(".", ","));
  const [amount, setAmount] = useState(toField(line?.unit_cents ?? 0));
  const [category, setCategory] = useState(line?.category ?? "");
  const [supplier, setSupplier] = useState({ id: line?.supplier_contact_id ? String(line.supplier_contact_id) : "", name: line?.supplier ?? "" });
  const [dueOn, setDueOn] = useState(line?.due_on ?? "");
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [refusal, setRefusal] = useState<string | null>(null);
  const [removing, setRemoving] = useState(false);
  const remover = useRef<HTMLButtonElement>(null);

  // What the result becomes: a cost already settled by a real expense does not move it.
  const [q, u] = [readNumber(quantity), readNumber(amount)];
  const planned = q && u ? Math.round(Number(q) * Math.round(Number(u) * 100)) * (per === "participant" ? scenario.count : 1) : 0;
  const before = scenario.result_cents;
  const final = !row ? planned : row.state === "done" ? row.real_cents : Math.max(row.real_cents, planned);
  const after = before + (row ? row.real_cents + row.remaining_cents : 0) - final;

  const fail = (e: unknown) => {
    const error = e instanceof ApiError ? (e.details as { error?: { fields?: Record<string, string> } }).error : undefined;
    setRemoving(false);
    if (error?.fields) {
      setErrors(error.fields);
      document.getElementById(`${ids}-${Object.keys(error.fields)[0]}`)?.focus();
    } else if (e instanceof ApiError && e.code === "read_only_project") setRefusal("Tu ne fais que lire cette session : son budget ne se modifie pas d'ici.");
    else if (e instanceof ApiError && e.status === 404) setRefusal("Cette dépense prévue vient d'être supprimée.");
    else setRefusal("L'enregistrement n'a pas abouti. Réessaie dans un instant.");
  };

  const save = (e: FormEvent) => {
    e.preventDefault();
    if (change.isPending) return;
    setRefusal(null);
    const found = check([
      [`${ids}-label`, label.trim() ? null : "Indique de quoi il s'agit."],
      [`${ids}-quantity`, q && Number(q) > 0 ? null : "Indique une quantité, par exemple 2 ou 1,5."],
      [`${ids}-unit_euros`, u && Number(u) > 0 ? null : "Indique un montant en euros, par exemple 150 ou 12,50."],
    ]);
    setErrors(Object.fromEntries(Object.entries(found).map(([k, v]) => [k.slice(ids.length + 1), v])));
    if (Object.keys(found).length || !q || !u) return;
    const input: BudgetLineInput = { label: label.trim(), per, quantity: q, unit_euros: u, category, supplier: supplier.name.trim(), due_on: dueOn };
    if (budget.search_suppliers) input.supplier_contact_id = supplier.id;
    change.mutate(line ? { action: "update", id: line.id, input } : { action: "create", input }, {
      onSuccess: () => onDone(line ? `${input.label} : dépense prévue modifiée.` : `${input.label} : dépense prévue ajoutée.`),
      onError: fail,
    });
  };
  const remove = () => line && change.mutate({ action: "remove", id: line.id }, { onSuccess: () => onDone(`${line.label} : dépense prévue supprimée.`), onError: fail });

  const categories = category && !budget.categories.includes(category) ? [category, ...budget.categories] : budget.categories;

  return (
    <form onSubmit={save} noValidate className="flex min-h-full flex-col gap-5 px-5 pb-[max(1.5rem,env(safe-area-inset-bottom))] pt-[max(1.75rem,env(safe-area-inset-top))] sm:px-7" data-testid="budget-line-form">
      <header className="flex items-start justify-between gap-3">
        <div>
          <h2 id="budget-line-title" className="m-0 text-2xl font-black leading-tight text-encre">
            {line ? "Modifier la dépense prévue" : "Ajouter une dépense prévue"}
          </h2>
          <p className="m-0 mt-1 text-courant text-texte-discret">{budget.entete.session.nom}</p>
        </div>
        <button type="button" onClick={onClose} aria-label="Fermer" className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-full bg-fond-vide text-xl text-prune ${focus}`}>
          <span aria-hidden="true">×</span>
        </button>
      </header>

      {refusal && (
        <p role="alert" className="m-0 rounded-champ bg-tuile-rose px-4 py-3 text-courant font-bold text-ton-erreur">
          {refusal}
        </p>
      )}

      <TextField id={`${ids}-label`} label="Quoi ?" value={label} onChange={(e) => setLabel(e.target.value)} erreur={errors.label} maxLength={120} autoComplete="off" />

      <fieldset className="m-0 border-0 p-0">
        <legend className={`${labelClass} mb-1.5 p-0`}>Ça se paie</legend>
        <div className="grid grid-cols-2 gap-2.5">
          {(
            [
              ["session", "Une fois"],
              ["participant", "Par participant·e"],
            ] as const
          ).map(([value, text]) => (
            <label key={value} className={`flex min-h-11 cursor-pointer items-center gap-2.5 rounded-champ px-3 py-2.5 text-courant font-bold text-encre ring-inset has-focus-visible:outline-2 has-focus-visible:outline-prune ${per === value ? "ring-2 ring-prune" : "ring-1 ring-encre/20"}`}>
              <input type="radio" name={`${ids}-per`} checked={per === value} onChange={() => setPer(value)} className="m-0 h-4 w-4 flex-none accent-prune outline-none" />
              {text}
            </label>
          ))}
        </div>
      </fieldset>

      <div className="grid grid-cols-2 items-start gap-3.5">
        <TextField id={`${ids}-quantity`} label="Quantité" value={quantity} onChange={(e) => setQuantity(e.target.value)} erreur={errors.quantity} inputMode="decimal" autoComplete="off" />
        <TextField id={`${ids}-unit_euros`} label="Montant hors TVA (€)" value={amount} onChange={(e) => setAmount(e.target.value)} erreur={errors.unit_euros} inputMode="decimal" autoComplete="off" />
      </div>

      <SearchableList
        etiquette="Catégorie (facultatif)"
        visibleLabel={labelClass}
        compact
        options={[{ valeur: "", libelle: "Sans catégorie" }, ...categories.map((c) => ({ valeur: c, libelle: c }))]}
        valeur={category}
        onChoose={setCategory}
      />

      {budget.search_suppliers ? (
        <div className="flex flex-col gap-1.5">
          <span className={labelClass} aria-hidden="true">
            Fournisseur (facultatif)
          </span>
          <SearchedChoice
            // A supplier typed by name, without a contact, still shows.
            valeur={supplier.id || (supplier.name ? "typed" : "")}
            libelle={supplier.name || null}
            search={searchContacts}
            creer={createContact}
            vide="Aucun fournisseur"
            etiquette="Fournisseur (facultatif)"
            onChoose={(id, name) => setSupplier({ id, name: name ?? "" })}
          />
        </div>
      ) : (
        <TextField label="Fournisseur (facultatif)" value={supplier.name} onChange={(e) => setSupplier({ id: "", name: e.target.value })} maxLength={200} autoComplete="off" />
      )}

      <TextField id={`${ids}-due_on`} label="Quand ? (facultatif)" type="date" value={dueOn} onChange={(e) => setDueOn(e.target.value)} erreur={errors.due_on} aide="La trésorerie prévue en tiendra compte à cette date." />

      <div className="mt-auto flex flex-col gap-5">
        <p className="m-0 rounded-vide bg-tuile-lavande px-4 py-3.5 text-courant text-encre" data-testid="budget-line-effect">
          Résultat prévu : <strong className="tabular-nums">{euros(before)}</strong>{" "}
          {after === before ? (
            row ? "sans changement." : "pour l'instant."
          ) : (
            <>
              avant, <strong className="tabular-nums">{euros(after)}</strong> {row ? "avec ce changement." : "avec cette dépense."}
            </>
          )}
        </p>
        {removing ? (
          <ConfirmationOnline
            danger
            envoi={change.isPending}
            libelle="Supprimer"
            texte={row && row.real_cents > 0 ? "Les dépenses déjà saisies restent, comme imprévues. Supprimer ce qui était prévu ?" : "Supprimer cette dépense prévue ? Elle sort aussi du calcul du prix."}
            onConfirm={remove}
            onCancel={() => {
              setRemoving(false);
              window.setTimeout(() => remover.current?.focus(), 0);
            }}
          />
        ) : (
          <div className="flex flex-wrap justify-end gap-2.5">
            {line && (
              <button type="button" ref={remover} onClick={() => setRemoving(true)} className={`${danger} mr-auto`}>
                Supprimer
              </button>
            )}
            <button type="button" onClick={onClose} className={secondaryClass}>
              Annuler
            </button>
            <button type="submit" aria-disabled={change.isPending || undefined} className={mainClass}>
              {change.isPending ? "Enregistrement…" : line ? "Enregistrer" : "Ajouter"}
            </button>
          </div>
        )}
      </div>
    </form>
  );
}
