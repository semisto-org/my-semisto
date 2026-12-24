import { useEffect, useId, useRef } from "react";
import { useOpenBudgetLines, type OpenBudgetLine, type VentilationSaisie } from "../../api/administratif";
import { euros } from "../academy/EnteteSession";
import { lireNombre } from "../academy/PrixCommun";

// « Cette dépense était-elle prévue ? » (mock-up approved on 2026-12-24): when an
// expense goes to an Academy session that still has planned costs, the person says
// which one it pays. The real amount then replaces the planned one in the session's
// budget. Any other project shows nothing.

const same = (a: string | null, b: string | null) => Boolean(a && b && a.trim().toLowerCase() === b.trim().toLowerCase());

export function PlannedCostQuestion({
  allocation,
  expenseId,
  supplier,
  isNew,
  onChange,
}: {
  allocation: VentilationSaisie;
  expenseId: number | null;
  supplier: { id: string; name: string | null };
  // A new share proposes the only cost of the same supplier; a saved one is left as is.
  isNew: boolean;
  onChange: (change: Partial<VentilationSaisie>) => void;
}) {
  const name = useId();
  const { data: lines } = useOpenBudgetLines(allocation.project_id, expenseId);
  const matches = (l: OpenBudgetLine) => (supplier.id !== "" && String(l.supplier_contact_id ?? "") === supplier.id) || same(l.supplier, supplier.name);
  const proposed = lines?.filter(matches) ?? [];
  const only = proposed.length === 1 ? proposed[0]!.id : null;

  // The proposal is chosen for them until they answer; `undefined` is « not answered yet ».
  const answered = useRef(!isNew || allocation.budget_line_id !== undefined);
  useEffect(() => {
    if (!answered.current && (allocation.budget_line_id ?? null) !== only) onChange({ budget_line_id: only, budget_line_settled: true });
  }, [only]); // eslint-disable-line react-hooks/exhaustive-deps

  if (!lines?.length) return null;

  const chosen = lines.find((l) => l.id === allocation.budget_line_id) ?? null;
  const settled = allocation.budget_line_settled ?? true;
  const choose = (id: string | null) => {
    answered.current = true;
    onChange({ budget_line_id: id, budget_line_settled: true });
  };
  const amount = lireNombre(allocation.amount_euros);
  const gap = chosen && amount ? Math.round(Number(amount) * 100) - chosen.remaining_cents : null;

  const option = (id: string | null, title: string, detail: string, tag?: boolean) => {
    const on = (chosen?.id ?? null) === id;
    return (
      <label key={id ?? "none"} className={`flex min-h-11 cursor-pointer items-center gap-3 rounded-menu bg-white px-3.5 py-3 ring-inset has-focus-visible:outline-2 has-focus-visible:outline-prune ${on ? "ring-2 ring-prune" : "ring-1 ring-encre/20"}`}>
        <input type="radio" name={name} checked={on} onChange={() => choose(id)} className="m-0 h-4 w-4 flex-none accent-prune outline-none" />
        <span className="min-w-0 flex-1">
          <span className="block text-[15px] font-bold text-encre [overflow-wrap:anywhere]">{title}</span>
          <span className="mt-0.5 block text-secondaire text-texte-discret">{detail}</span>
        </span>
        {tag && <span className="flex-none rounded-full bg-tuile-pousse px-2.5 py-1 text-pastille font-bold text-ton-succes">Proposée</span>}
      </label>
    );
  };

  return (
    <div className="flex flex-col gap-3 sm:col-span-full" data-testid="planned-cost-question">
      <fieldset className="m-0 flex flex-col gap-2.5 border-0 p-0">
        <legend className="mb-2 p-0 text-base font-black text-encre">Cette dépense était-elle prévue ?</legend>
        {[...proposed, ...lines.filter((l) => !matches(l))].map((l) =>
          option(l.id, l.label, `${l.real_cents > 0 ? `${euros(l.remaining_cents)} encore à venir` : `${euros(l.planned_cents)} prévus`}${matches(l) ? " · même fournisseur" : ""}`, matches(l)),
        )}
        {option(null, "Non, elle n'était pas prévue", "Elle s'ajoute au budget comme imprévu")}
      </fieldset>
      {chosen && (
        <label className="flex min-h-11 items-center gap-3 text-[15px] text-encre">
          <input type="checkbox" checked={settled} onChange={(e) => onChange({ budget_line_settled: e.target.checked })} className="m-0 h-[18px] w-[18px] flex-none accent-prune" />
          C'est tout pour ce poste, il n'y a plus rien à venir
        </label>
      )}
      {chosen && gap !== null && (
        <p className="m-0 rounded-vide bg-tuile-ble px-4 py-3.5 text-courant text-ton-attention" data-testid="planned-cost-effect">
          {gap > 0 ? `${euros(gap)} de plus que prévu. ` : gap < 0 && settled ? `${euros(-gap)} de moins que prévu. ` : gap < 0 ? `Encore ${euros(-gap)} à venir pour ce poste. ` : "Comme prévu. "}
          Le réel remplace le prévu : la dépense n'est jamais comptée deux fois.
        </p>
      )}
    </div>
  );
}
