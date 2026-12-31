import { useId, useMemo, useRef, useState, type KeyboardEvent, type ReactNode } from "react";

// Une liste déroulante où l'on cherche en tapant (combobox ARIA 1.2) : le type
// d'activité, le lieu, les animateur·rices. Une seule valeur (`SearchField`)
// ou plusieurs (`MultipleSearchField`, choisies en pastilles retirables).
// Clavier : flèches pour parcourir, Entrée pour choisir, Échap pour refermer.
// Choisir ne sauve rien : le formulaire part au bouton « Créer l'activité ».

export type Choice = { id: number; label: string; detail?: string | null; color?: string | null };

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const fieldClass = `min-h-11 w-full min-w-0 rounded-xl border border-filet-champ bg-white px-3 text-[16px] text-encre ${focus}`;

export const withoutAccents = (s: string) =>
  s
    .normalize("NFD")
    .replace(/\p{Diacritic}/gu, "")
    .toLowerCase();

function Badge({ color: color }: { color?: string | null }) {
  if (color === undefined) return null;
  return <span aria-hidden="true" className="inline-block size-3 flex-none rounded-full bg-piste-switch" style={color ? { background: color } : undefined} />;
}

type Engine = {
  opened: boolean;
  active: number;
  filters: (Choice | null)[];
  query: string;
};

function useList(options: Choice[], empty: string | undefined, query: string) {
  return useMemo(() => {
    const q = withoutAccents(query.trim());
    const found = q ? options.filter((o) => withoutAccents(`${o.label} ${o.detail ?? ""}`).includes(q)) : options;
    return empty !== undefined && !q ? [null, ...found] : found;
  }, [options, empty, query]);
}

function List({
  id,
  engine,
  chosen: chosenItems,
  empty: empty,
  choose,
  none: no,
}: {
  id: string;
  engine: Engine;
  chosen: (number | null)[];
  empty?: string;
  choose: (o: Choice | null) => void;
  none: string;
}) {
  if (!engine.opened) return null;
  return (
    <ul id={id} role="listbox" className="absolute inset-x-0 top-full z-20 m-0 mt-1 max-h-72 list-none overflow-y-auto rounded-xl bg-white p-1 shadow-[0_8px_24px_rgba(43,40,64,.18)] ring-1 ring-encre/10">
      {engine.filters.length === 0 && (
        // Une listbox ne contient que des options : « aucun résultat » en est une, inerte.
        <li role="option" aria-disabled="true" aria-selected="false" className="px-3 py-2.5 text-texte-discret">
          {no}
        </li>
      )}
      {engine.filters.map((o, i) => {
        const key = o ? o.id : "vide";
        const chosen = chosenItems.includes(o ? o.id : null);
        return (
          <li
            key={key}
            id={`${id}-${key}`}
            role="option"
            aria-selected={chosen}
            // Garder le focus dans le champ pendant le clic.
            onMouseDown={(e) => e.preventDefault()}
            onClick={() => choose(o)}
            className={`flex min-h-11 cursor-pointer items-center gap-2 rounded-lg px-3 py-2 ${i === engine.active ? "bg-survol-liste text-encre" : "text-encre"}`}
          >
            {o ? <Badge color={o.color} /> : null}
            <span className="min-w-0 flex-1 [overflow-wrap:anywhere]">
              <span className={chosen ? "font-bold" : ""}>{o ? o.label : empty}</span>
              {o?.detail && <span className="block text-sm text-texte-discret">{o.detail}</span>}
            </span>
            {chosen && (
              <span aria-hidden="true" className="flex-none font-bold text-prune">
                ✓
              </span>
            )}
          </li>
        );
      })}
    </ul>
  );
}

function useEngine(options: Choice[], empty?: string) {
  const [isOpen, setOpen] = useState(false);
  const [query, setQuery] = useState("");
  const [active, setActive] = useState(0);
  const filters = useList(options, empty, query);
  const engine: Engine = { opened: isOpen, active: Math.min(active, Math.max(filters.length - 1, 0)), filters: filters, query };
  const open = () => {
    setOpen(true);
  };
  const close = () => {
    setOpen(false);
    setQuery("");
    setActive(0);
  };
  const keyboard = (e: KeyboardEvent<HTMLInputElement>, choose: (o: Choice | null) => void) => {
    if (e.key === "ArrowDown") {
      e.preventDefault();
      if (!isOpen) return open();
      setActive((a) => Math.min(a + 1, filters.length - 1));
    } else if (e.key === "ArrowUp") {
      e.preventDefault();
      setActive((a) => Math.max(a - 1, 0));
    } else if (e.key === "Enter") {
      if (!isOpen) return;
      e.preventDefault();
      const o = filters[engine.active];
      if (o !== undefined) choose(o);
    } else if (e.key === "Escape") {
      if (isOpen) {
        e.preventDefault();
        close();
      }
    }
  };
  return { engine, setQuery: (v: string) => (setQuery(v), setActive(0), setOpen(true)), open_action: open, close: close, keyboard };
}

function Announcement({ engine, none: no }: { engine: Engine; none: string }) {
  const n = engine.filters.filter(Boolean).length;
  return (
    <span role="status" className="sr-only">
      {engine.opened && engine.query ? (n === 0 ? no : `${n} ${n > 1 ? "résultats" : "résultat"}`) : ""}
    </span>
  );
}

export function SearchField({
  label: label,
  help: help,
  options,
  value: value,
  onChange,
  empty: empty,
  none: no = "Aucun résultat.",
  testid,
}: {
  label: string;
  help?: ReactNode;
  options: Choice[];
  value: number | null;
  onChange: (id: number | null) => void;
  empty?: string;
  none?: string;
  testid?: string;
}) {
  const id = useId();
  const { engine, setQuery, open_action: open, close: close, keyboard } = useEngine(options, empty);
  const chosen = options.find((o) => o.id === value) ?? null;
  const choose = (o: Choice | null) => {
    onChange(o ? o.id : null);
    close();
  };
  const active = engine.filters[engine.active];
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={`${id}-champ`} className="font-bold text-encre">
        {label}
      </label>
      <div className="relative">
        <div className="relative flex items-center">
          {chosen && !engine.opened && (
            <span className="pointer-events-none absolute left-3">
              <Badge color={chosen.color} />
            </span>
          )}
          <input
            id={`${id}-champ`}
            type="text"
            role="combobox"
            autoComplete="off"
            aria-expanded={engine.opened}
            aria-controls={`${id}-liste`}
            aria-autocomplete="list"
            aria-activedescendant={engine.opened && active !== undefined ? `${id}-liste-${active ? active.id : "vide"}` : undefined}
            aria-describedby={help ? `${id}-aide` : undefined}
            value={engine.opened ? engine.query : chosen ? chosen.label : (empty ?? "")}
            placeholder={engine.opened ? (chosen?.label ?? "Chercher…") : "Chercher…"}
            onChange={(e) => setQuery(e.target.value)}
            onFocus={open}
            onClick={open}
            onBlur={close}
            onKeyDown={(e) => keyboard(e, choose)}
            className={`${fieldClass} pr-10 ${chosen && !engine.opened && chosen.color !== undefined ? "pl-8" : ""}`}
            data-testid={testid}
          />
          <span aria-hidden="true" className="pointer-events-none absolute right-3 text-texte-discret">
            ▾
          </span>
        </div>
        <List id={`${id}-liste`} engine={engine} chosen={[value]} empty={empty} choose={choose} none={no} />
      </div>
      <Announcement engine={engine} none={no} />
      {help && (
        <p id={`${id}-aide`} className="m-0 text-sm text-texte-discret">
          {help}
        </p>
      )}
    </div>
  );
}

export function MultipleSearchField({
  label: label,
  help: help,
  options,
  field_values: values,
  onChange,
  none: no = "Aucun résultat.",
  testid,
  placeholder = "Chercher dans l'annuaire Academy…",
}: {
  label: string;
  help?: ReactNode;
  options: Choice[];
  field_values: number[];
  onChange: (ids: number[]) => void;
  none?: string;
  testid?: string;
  placeholder?: string;
}) {
  const id = useId();
  const { engine, setQuery, open_action: open, close: close, keyboard } = useEngine(options);
  const fieldRef = useRef<HTMLInputElement>(null);
  const badges = useRef<(HTMLButtonElement | null)[]>([]);
  const chosenItems = values.map((v) => options.find((o) => o.id === v)).filter((o): o is Choice => Boolean(o));
  const [announcement, setAnnouncement] = useState("");

  const toggle = (o: Choice | null) => {
    if (!o) return;
    const already = values.includes(o.id);
    onChange(already ? values.filter((v) => v !== o.id) : [...values, o.id]);
    setAnnouncement(already ? `${o.label} retiré·e.` : `${o.label} ajouté·e.`);
    setQuery("");
  };
  const remove = (o: Choice, i: number) => {
    onChange(values.filter((v) => v !== o.id));
    setAnnouncement(`${o.label} retiré·e.`);
    // Le focus va à la pastille suivante, sinon au champ : jamais au corps de page.
    requestAnimationFrame(() => {
      const next = badges.current[i] ?? badges.current[i - 1];
      (next ?? fieldRef.current)?.focus();
    });
  };
  const active = engine.filters[engine.active];

  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={`${id}-champ`} className="font-bold text-encre">
        {label}
      </label>
      {chosenItems.length > 0 && (
        <ul aria-label={`${label} choisi·es`} className="m-0 flex list-none flex-wrap gap-2 p-0" data-testid={testid ? `${testid}-choisis` : undefined}>
          {chosenItems.map((o, i) => (
            <li key={o.id} className="flex min-h-11 items-center gap-1 rounded-full bg-encre/5 pl-3">
              <span className="[overflow-wrap:anywhere]">{o.label}</span>
              <button
                ref={(el) => {
                  badges.current[i] = el;
                }}
                type="button"
                aria-label={`Retirer ${o.label}`}
                onClick={() => remove(o, i)}
                className={`inline-flex size-11 flex-none items-center justify-center rounded-full text-encre-douce hover:bg-encre/10 ${focus}`}
              >
                <span aria-hidden="true">×</span>
              </button>
            </li>
          ))}
        </ul>
      )}
      <div className="relative">
        <input
          ref={fieldRef}
          id={`${id}-champ`}
          type="text"
          role="combobox"
          autoComplete="off"
          aria-expanded={engine.opened}
          aria-controls={`${id}-liste`}
          aria-autocomplete="list"
          aria-activedescendant={engine.opened && active ? `${id}-liste-${active.id}` : undefined}
          aria-describedby={help ? `${id}-aide` : undefined}
          value={engine.query}
          placeholder={placeholder}
          onChange={(e) => setQuery(e.target.value)}
          onFocus={open}
          onClick={open}
          onBlur={close}
          onKeyDown={(e) => keyboard(e, toggle)}
          className={fieldClass}
          data-testid={testid}
        />
        <List id={`${id}-liste`} engine={engine} chosen={values} choose={toggle} none={no} />
      </div>
      <Announcement engine={engine} none={no} />
      <span role="status" className="sr-only">
        {announcement}
      </span>
      {help && (
        <p id={`${id}-aide`} className="m-0 text-sm text-texte-discret">
          {help}
        </p>
      )}
    </div>
  );
}
