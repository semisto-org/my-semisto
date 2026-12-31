import { useCallback, useEffect, useId, useRef, useState, type InputHTMLAttributes, type ReactNode } from "react";

// Les champs du guide de style (DESIGN.md, « Inputs ») : libellé au-dessus,
// toujours visible ; contour du filet de champ (3,48:1) ; anneau prune au focus ;
// en erreur, `aria-invalid`, contour alerte et le message sous le champ.

export const CLASSES_FIELD =
  "h-11 w-full rounded-champ border border-filet-champ bg-white px-3 text-courant text-encre placeholder:text-texte-discret focus:border-prune focus:outline-1 focus:outline-offset-0 focus:outline-prune aria-[invalid=true]:border-alerte md:h-10";

type FieldProps = Omit<InputHTMLAttributes<HTMLInputElement>, "id"> & { label: string; erreur?: string; help?: ReactNode; id?: string };

export function TextField({ label, erreur: error, help: help, id, className = "", ...remainder }: FieldProps) {
  const auto = useId();
  const fieldId = id ?? auto;
  const helpId = `${fieldId}-aide`;
  const errorId = `${fieldId}-erreur`;
  const described = [help ? helpId : null, error ? errorId : null].filter(Boolean).join(" ") || undefined;
  return (
    <div className={`flex flex-col gap-1.5 ${className}`}>
      <label htmlFor={fieldId} className="text-libelle font-black text-encre">
        {label}
      </label>
      <input id={fieldId} aria-invalid={error ? true : undefined} aria-describedby={described} className={CLASSES_FIELD} {...remainder} />
      {help && <p id={helpId} className="m-0 text-secondaire text-texte-discret">{help}</p>}
      {error && <p id={errorId} className="m-0 text-secondaire font-bold text-alerte">{error}</p>}
    </div>
  );
}

const MAGNIFIER = (
  <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <circle cx="11" cy="11" r="7" />
    <path d="m21 21-4.3-4.3" />
  </svg>
);

// Filtrer une liste : champ pilule avec loupe. Le nom se lit même sans libellé visible.
export function SearchInput({ label, className = "", ...remainder }: Omit<InputHTMLAttributes<HTMLInputElement>, "type"> & { label: string }) {
  return (
    <span className={`relative inline-flex items-center ${className}`}>
      <span className="pointer-events-none absolute left-3 text-texte-discret">{MAGNIFIER}</span>
      <input type="search" aria-label={label} className={`${CLASSES_FIELD} rounded-full pl-9`} {...remainder} />
    </span>
  );
}

export function Switch({ label, checked, onChange, disabled }: { label: string; checked: boolean; onChange: (v: boolean) => void; disabled?: boolean }) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      disabled={disabled}
      onClick={() => onChange(!checked)}
      className="inline-flex min-h-11 items-center gap-2 text-bouton font-bold text-encre focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune disabled:opacity-50"
    >
      <span
        aria-hidden="true"
        className={`relative inline-block h-[22px] w-9 shrink-0 rounded-full transition-colors motion-reduce:transition-none ${checked ? "bg-vert-action" : "bg-piste-switch shadow-[inset_0_0_0_1px_var(--color-filet-champ)]"}`}
      >
        <span className={`absolute top-[3px] h-4 w-4 rounded-full bg-white transition-[left] motion-reduce:transition-none ${checked ? "left-[17px]" : "left-[3px] shadow-[0_0_0_1px_var(--color-filet-champ)]"}`} />
      </span>
      {label}
    </button>
  );
}

// `ariaLabel`: the accessible name when the visible label carries a count (« Toutes 8 » read as « Toutes, 8 tâches »).
export type Choice<T extends string> = { valeur: T; libelle: ReactNode; ariaLabel?: string };

// Un choix exclusif de vue. Le segment actif est en prune plein. On a phone each segment is 44 px high and the
// control scrolls sideways instead of wrapping a lone segment onto a second line. When it overflows, the cut
// edge fades out so the hidden segments are discoverable, and the current segment is scrolled into view.
const FADE_MARGIN = 32;

export function SegmentedControl<T extends string>({
  label,
  choix: choice,
  valeur: value,
  onChange,
  id,
  invalid,
  describedBy,
}: {
  label: string;
  choix: Choice<T>[];
  valeur: T;
  onChange: (v: T) => void;
  // Quand un refus doit retrouver le groupe et lui rendre le focus.
  id?: string;
  invalid?: boolean;
  describedBy?: string;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const [edges, setEdges] = useState({ start: false, end: false });
  const measure = useCallback(() => {
    const el = ref.current;
    if (!el) return;
    const start = el.scrollLeft > 1;
    const end = el.scrollLeft + el.clientWidth < el.scrollWidth - 1;
    setEdges((e) => (e.start === start && e.end === end ? e : { start, end }));
  }, []);
  // Brings a segment (the active one by default, or the one that just took focus) fully out from under the fade.
  const reveal = useCallback((target?: HTMLElement) => {
    const el = ref.current;
    const active = target ?? el?.querySelector<HTMLElement>("[aria-pressed=true]");
    if (el && active && el.scrollWidth > el.clientWidth) {
      // Horizontal only: scrollIntoView would also scroll the page vertically. The group is `relative`, so
      // offsetLeft is already measured from it. The margin clears the 28 px fade on the cut edge.
      const left = active.offsetLeft;
      const right = left + active.offsetWidth;
      if (left < el.scrollLeft + FADE_MARGIN) el.scrollLeft = left - FADE_MARGIN;
      else if (right > el.scrollLeft + el.clientWidth - FADE_MARGIN) el.scrollLeft = right - el.clientWidth + FADE_MARGIN;
    }
    measure();
  }, [measure]);
  useEffect(() => reveal(), [value, reveal]);
  // Labels can widen after the first paint (a count that loads late): watch the segments too.
  useEffect(() => {
    const el = ref.current;
    if (typeof ResizeObserver === "undefined" || !el) return;
    const ro = new ResizeObserver(() => reveal());
    ro.observe(el);
    for (const child of el.children) ro.observe(child);
    return () => ro.disconnect();
  }, [reveal, choice.length]);
  const fade = edges.start || edges.end
    ? `linear-gradient(to right, ${edges.start ? "transparent, #000 28px" : "#000"}, ${edges.end ? "#000 calc(100% - 28px), transparent" : "#000"})`
    : undefined;
  return (
    <div
      ref={ref}
      id={id}
      role="group"
      tabIndex={id ? -1 : undefined}
      aria-label={label}
      aria-invalid={invalid || undefined}
      aria-describedby={describedBy}
      onScroll={measure}
      data-overflow={edges.end ? "end" : edges.start ? "start" : undefined}
      style={fade ? { maskImage: fade, WebkitMaskImage: fade } : undefined}
      className="relative inline-flex w-fit max-w-full shrink-0 gap-0.5 self-start overflow-x-auto rounded-full bg-white p-1 ring-1 ring-inset ring-encre/14 [scrollbar-width:none] md:overflow-visible md:p-[3px]"
    >
      {choice.map((c) => (
        <button
          key={c.valeur}
          type="button"
          aria-pressed={c.valeur === value}
          aria-label={c.ariaLabel}
          onClick={() => onChange(c.valeur)}
          onFocus={(e) => reveal(e.currentTarget)}
          className={`inline-flex h-11 flex-none items-center whitespace-nowrap rounded-full px-[13px] text-secondaire font-bold md:h-[30px] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune ${
            c.valeur === value ? "bg-prune text-white" : "text-texte-discret hover:text-encre"
          }`}
        >
          {c.libelle}
        </button>
      ))}
    </div>
  );
}

// Les filtres d'une liste ; la pastille active est en encre pleine.
export function FilterChips<T extends string>({ label, choix: choice, valeur: value, onChange }: { label: string; choix: Choice<T>[]; valeur: T; onChange: (v: T) => void }) {
  return (
    <div role="group" aria-label={label} className="flex flex-wrap gap-1.5">
      {choice.map((c) => (
        <button
          key={c.valeur}
          type="button"
          aria-pressed={c.valeur === value}
          onClick={() => onChange(c.valeur)}
          className={`inline-flex h-8 items-center rounded-full px-[13px] text-secondaire font-bold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune ${
            c.valeur === value ? "bg-encre text-white" : "bg-white text-encre-douce ring-1 ring-encre/12 hover:bg-canevas"
          }`}
        >
          {c.libelle}
        </button>
      ))}
    </div>
  );
}
