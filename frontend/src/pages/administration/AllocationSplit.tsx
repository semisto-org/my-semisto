import { useEffect, useId, useRef, useState, type KeyboardEvent, type ReactNode } from "react";
import { euros, type InputAllocation } from "../../api/administration";
import { allocatedCents, blankAllocation, searchIn, useAllocationTargets, type Target, type TargetGroup, type TargetGroupKey } from "../../api/allocationTargets";
import { readAmount, toInput } from "../../lib/enteredAmount";
import { Icon } from "../../ui/Icon";
import { focus } from "../academy/AcademyLayout";

// « Ventiler sur » (mock-up approved on 2027-01-01): each line puts a part of the
// piece on an Academy activity or on a design project of Terranova. No line: the
// piece stays on its pôle. Shared by the expense and the revenue forms.

const fieldBox = `h-[46px] w-full min-w-0 rounded-xl border bg-white px-3.5 text-[15px] text-encre ${focus}`;

export function AllocationSplit({
  allocations,
  total,
  piece,
  onChange,
  children,
}: {
  allocations: InputAllocation[];
  // The amount excluding VAT to split, null while it cannot be read.
  total: number | null;
  piece: "dépense" | "recette";
  onChange: (allocations: InputAllocation[]) => void;
  // What a line adds under it (« Cette dépense était-elle prévue ? »).
  children?: (allocation: InputAllocation, change: (a: Partial<InputAllocation>) => void) => ReactNode;
}) {
  const uid = useId();
  const box = useRef<HTMLFieldSetElement>(null);
  const shown = allocations.filter((a) => !a._destroy);
  const rest = total === null || total < 0 ? null : total - allocatedCents(allocations);
  const change = (i: number, a: Partial<InputAllocation>) => onChange(allocations.map((x, j) => (j === i ? { ...x, ...a } : x)));

  // An empty amount takes what is left: most pieces go whole on one line.
  const choose = (i: number, target: Target) => {
    const line = allocations[i]!;
    const proposed = !line.amount_euros.trim() && rest !== null && rest > 0 ? { amount_euros: toInput(rest) } : {};
    change(i, { project_id: target.key, project: target.label, budget_line_id: undefined, budget_line_settled: undefined, ...proposed });
  };
  // The line taken off goes with its focus: it moves to the one beside, or to « Ajouter une ligne ».
  const remove = (i: number, button: HTMLElement) => {
    const line = button.closest("[data-line]");
    const beside = [line?.nextElementSibling, line?.previousElementSibling].find((x) => x?.matches("[data-line]"));
    const target = beside?.querySelector<HTMLElement>("button") ?? box.current?.querySelector<HTMLElement>("[data-add]");
    change(i, { _destroy: true });
    requestAnimationFrame(() => target?.focus());
  };

  return (
    <fieldset ref={box} className="m-0 flex min-w-0 flex-col gap-2.5 border-0 p-0" aria-describedby={`${uid}-help`} data-testid="allocation-split">
      <legend className="sr-only">Ventiler sur</legend>
      <div className="flex items-baseline justify-between gap-3">
        <span aria-hidden="true" className="text-lg font-black text-encre">
          Ventiler sur
        </span>
        {rest !== null && shown.some((a) => readAmount(a.amount_euros) !== null) && (
          <span role="status" className={`flex-none text-sm font-bold tabular-nums ${rest === 0 ? "text-ton-succes" : rest < 0 ? "text-ton-erreur" : "text-texte-discret"}`}>
            {rest < 0 ? `${euros(-rest)} de trop` : `Reste ${euros(rest)}`}
          </span>
        )}
      </div>
      <p id={`${uid}-help`} className="m-0 text-[15px] leading-snug text-texte-discret">
        Une activité Academy ou un projet de design. Sinon, laisse vide : la {piece} reste sur le pôle.
      </p>
      {allocations.map((a, i) => {
        if (a._destroy) return null;
        const which = shown.length > 1 ? `, ligne ${shown.indexOf(a) + 1}` : "";
        return (
          <div key={a.id ?? `n${i}`} data-line="" className="grid grid-cols-[minmax(0,1fr)_44px] gap-2 sm:grid-cols-[minmax(0,1fr)_130px_44px]">
            <TargetChoice value={a.project_id} chosen={a.project ?? null} label={`Activité ou projet${which}`} onChoose={(target) => choose(i, target)}>
              <span className="relative min-w-0">
                <input
                  type="text"
                  inputMode="decimal"
                  autoComplete="off"
                  aria-label={`Montant HTVA${which}`}
                  placeholder="0,00"
                  value={a.amount_euros}
                  onChange={(e) => change(i, { amount_euros: e.target.value })}
                  className={`${fieldBox} border-texte-discret/70 pr-8 tabular-nums`}
                />
                {readAmount(a.amount_euros) !== null && (
                  <span aria-hidden="true" className="pointer-events-none absolute right-3.5 top-1/2 -translate-y-1/2 text-[15px] text-texte-discret">
                    €
                  </span>
                )}
              </span>
              <button
                type="button"
                aria-label={a.project ? `Retirer « ${a.project} »` : `Retirer la ligne${which && ` ${shown.indexOf(a) + 1}`}`}
                onClick={(e) => remove(i, e.currentTarget)}
                className={`inline-flex h-[46px] w-11 items-center justify-center rounded-xl border-0 bg-transparent text-texte-discret hover:bg-encre/5 hover:text-encre ${focus}`}
              >
                <Icon name="close" size={16} />
              </button>
            </TargetChoice>
            {a.project_id && children && <div className="col-span-full empty:hidden">{children(a, (x) => change(i, x))}</div>}
          </div>
        );
      })}
      <button
        type="button"
        data-add=""
        onClick={() => onChange([...allocations, blankAllocation(shown.length && rest !== null && rest > 0 ? toInput(rest) : "")])}
        className={`inline-flex min-h-11 items-center gap-2.5 self-start rounded-lg border-0 bg-transparent px-0.5 text-[15px] font-bold text-prune ${focus}`}
      >
        <svg aria-hidden="true" width="14" height="14" viewBox="0 0 14 14" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round">
          <path d="M7 1.5v11M1.5 7h11" />
        </svg>
        <span className="underline decoration-1 underline-offset-4">Ajouter une ligne</span>
      </button>
    </fieldset>
  );
}

const DOTS: Record<TargetGroupKey, string> = { academy: "bg-pole-academy-fort", design: "bg-pole-design-fort", past_activities: "bg-pole-academy-fort", former_projects: "bg-pole-design-fort" };
const FOLDED: TargetGroupKey[] = ["past_activities", "former_projects"];

// The field and its list, which opens under the line (`children`: the rest of
// the line) and pushes what follows: never cut by the drawer. What is over or
// has no map is one step away, and the search finds it all.
function TargetChoice({ value, chosen, label, onChoose, children }: { value: string; chosen: string | null; label: string; onChoose: (target: Target) => void; children: ReactNode }) {
  const id = useId();
  const [open, setOpen] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  const close = (back: boolean) => {
    setOpen(false);
    if (back) trigger.current?.focus();
  };
  return (
    <>
      <button
        ref={trigger}
        type="button"
        aria-label={`${label} : ${chosen ?? "à choisir"}`}
        aria-haspopup="dialog"
        aria-expanded={open}
        aria-controls={open ? id : undefined}
        // The list closes when the focus leaves it: pressing its own field must not open it again.
        onMouseDown={(e) => open && e.preventDefault()}
        onClick={() => setOpen((o) => !o)}
        className={`${fieldBox} col-span-full flex items-center gap-2 text-left sm:col-span-1 ${open ? "border-prune ring-1 ring-inset ring-prune" : "border-texte-discret/70"}`}
      >
        <span className={`min-w-0 flex-1 truncate ${chosen ? "" : "text-texte-discret"}`}>{chosen ?? "Choisir"}</span>
        <span aria-hidden="true" className="inline-flex flex-none text-texte-discret"><Icon name="chevronDown" size={16} /></span>
      </button>
      {children}
      {open && (
        <TargetList
          id={id}
          value={value}
          label={label}
          onClose={close}
          onChoose={(target) => {
            close(true);
            if (target.key !== value) onChoose(target);
          }}
        />
      )}
    </>
  );
}

function TargetList({ id, value, label, onChoose, onClose }: { id: string; value: string; label: string; onChoose: (target: Target) => void; onClose: (back: boolean) => void }) {
  const targets = useAllocationTargets(true);
  const [text, setText] = useState("");
  const [step, setStep] = useState<TargetGroupKey | null>(null);
  const [active, setActive] = useState(0);
  const box = useRef<HTMLDivElement>(null);
  const search = useRef<HTMLInputElement>(null);

  useEffect(() => {
    search.current?.focus();
    box.current?.scrollIntoView?.({ block: "nearest" });
  }, [targets.isSuccess]);

  const all = targets.data?.groups ?? [];
  const searching = text.trim() !== "";
  const groups = (searching ? searchIn(all, text) : all.filter((g) => (step ? g.key === step : !FOLDED.includes(g.key)))).filter((g) => g.options.length > 0);
  const folded = searching || step ? [] : all.filter((g) => FOLDED.includes(g.key) && g.options.length > 0);
  const options = groups.flatMap((g) => g.options);

  useEffect(() => {
    document.getElementById(`${id}-${active}`)?.scrollIntoView?.({ block: "nearest" });
  }, [active, id]);

  const go = (to: TargetGroupKey | null) => {
    setStep(to);
    setActive(0);
    search.current?.focus();
  };
  const keyDown = (e: KeyboardEvent) => {
    if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      onClose(true);
    } else if (e.target !== search.current) return;
    else if (e.key === "ArrowDown" || e.key === "ArrowUp") {
      e.preventDefault();
      setActive((a) => Math.min(Math.max(a + (e.key === "ArrowDown" ? 1 : -1), 0), Math.max(options.length - 1, 0)));
    } else if (e.key === "Enter") {
      // Never the form's « Enregistrer ».
      e.preventDefault();
      if (options[active]) onChoose(options[active]);
    }
  };

  let rank = 0;
  const heading = (g: TargetGroup, n: number) => (
    <div className="flex items-baseline justify-between gap-3 px-3 pb-1 pt-2.5">
      <span id={`${id}-g${n}`} className="text-sm font-black text-encre">
        {g.label}
      </span>
      {g.key === "design" && targets.data?.from_terranova && <span className="text-[13px] text-texte-discret">depuis Terranova</span>}
    </div>
  );
  return (
    <div
      ref={box}
      id={id}
      role="dialog"
      aria-label={label}
      onKeyDown={keyDown}
      onBlur={(e) => {
        if (e.relatedTarget && !e.currentTarget.contains(e.relatedTarget as Node)) onClose(false);
      }}
      className="col-span-full flex min-w-0 flex-col rounded-2xl border border-encre/10 bg-white p-2 shadow-[0_8px_24px_rgba(43,40,64,.12)]"
      data-testid="target-list"
    >
      <div className="relative">
        <span aria-hidden="true" className="inline-flex pointer-events-none absolute left-3.5 top-1/2 -translate-y-1/2 text-texte-discret"><Icon name="search" size={16} /></span>
        <input
          ref={search}
          type="text"
          role="combobox"
          aria-expanded="true"
          aria-controls={`${id}-list`}
          aria-autocomplete="list"
          aria-activedescendant={options[active] ? `${id}-${active}` : undefined}
          aria-label="Chercher une activité ou un projet"
          autoComplete="off"
          placeholder="Chercher une activité ou un projet"
          value={text}
          onChange={(e) => {
            setText(e.target.value);
            setActive(0);
          }}
          className="h-11 w-full rounded-xl border-2 border-prune bg-white pl-10 pr-3 text-[15px] text-encre outline-none"
        />
      </div>
      <span role="status" className="sr-only">
        {targets.isSuccess && searching ? (options.length ? `${options.length} résultat${options.length > 1 ? "s" : ""}` : "Aucun résultat") : ""}
      </span>
      {step && !searching && (
        <button type="button" onClick={() => go(null)} className={`mt-1 inline-flex min-h-11 items-center gap-2 self-start rounded-xl border-0 bg-transparent px-2 text-[15px] text-prune ${focus}`}>
          <Icon name="chevronLeft" size={16} />
          Retour
        </button>
      )}
      <div id={`${id}-list`} role="listbox" aria-label={label} className="max-h-[22.5rem] overflow-y-auto">
        {groups.map((g, n) => (
          <div key={g.key} role="group" aria-labelledby={`${id}-g${n}`}>
            {heading(g, n)}
            {g.options.map((o) => {
              const i = rank++;
              return (
                <div
                  key={o.key}
                  id={`${id}-${i}`}
                  role="option"
                  aria-selected={o.key === value}
                  onMouseDown={(e) => e.preventDefault()}
                  onClick={() => onChoose(o)}
                  onMouseMove={() => i !== active && setActive(i)}
                  className={`flex min-h-[50px] cursor-pointer items-center gap-2.5 rounded-xl px-3 py-2 text-[15px] text-encre ${i === active ? "bg-survol-liste" : ""} ${o.key === value || i === active ? "font-bold" : ""}`}
                >
                  <span aria-hidden="true" className={`h-[9px] w-[9px] flex-none rounded-full ${DOTS[g.key]}`} />
                  <span className="min-w-0 flex-1 truncate">{o.label}</span>
                  {o.detail && <span className="flex-none text-sm font-normal text-texte-discret">{o.detail}</span>}
                </div>
              );
            })}
          </div>
        ))}
      </div>
      {options.length === 0 && (
        <p role={targets.isError ? "alert" : undefined} className={`m-0 flex min-h-11 items-center px-3 text-[15px] ${targets.isError ? "text-ton-erreur" : "text-texte-discret"}`}>
          {targets.isPending ? "Chargement…" : targets.isError ? "La liste ne se charge pas. Réessaie dans un instant." : searching ? "Aucun résultat" : "Rien à proposer pour l'instant."}
        </p>
      )}
      {folded.length > 0 && (
        <div className="mt-2 border-t border-encre/10 pt-1">
          {folded.map((g) => (
            <button key={g.key} type="button" onClick={() => go(g.key)} className={`flex min-h-11 w-full items-center justify-between gap-3 rounded-xl border-0 bg-transparent px-3 text-left text-[15px] text-encre hover:bg-encre/5 ${focus}`}>
              {g.label}
              <span aria-hidden="true" className="inline-flex flex-none text-texte-discret"><Icon name="chevronRight" size={16} /></span>
            </button>
          ))}
        </div>
      )}
    </div>
  );
}
