import { useId, useMemo, useRef, useState, type KeyboardEvent, type ReactNode } from "react";

// Une liste déroulante où l'on cherche en tapant (combobox ARIA 1.2) : le type
// d'activité, le lieu, les animateur·rices. Une seule valeur (`SearchField`)
// ou plusieurs (`MultipleSearchField`, choisies en pastilles retirables).
// Clavier : flèches pour parcourir, Entrée pour choisir, Échap pour refermer.
// Choisir ne sauve rien : le formulaire part au bouton « Créer l'activité ».

export type Choice = { id: number; libelle: string; detail?: string | null; couleur?: string | null };

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const fieldClass = `min-h-11 w-full min-w-0 rounded-xl border border-filet-champ bg-white px-3 text-[16px] text-encre ${focus}`;

export const withoutAccents = (s: string) =>
  s
    .normalize("NFD")
    .replace(/\p{Diacritic}/gu, "")
    .toLowerCase();

function Badge({ couleur: color }: { couleur?: string | null }) {
  if (color === undefined) return null;
  return <span aria-hidden="true" className="inline-block size-3 flex-none rounded-full bg-piste-switch" style={color ? { background: color } : undefined} />;
}

type Engine = {
  ouvert: boolean;
  actif: number;
  filtres: (Choice | null)[];
  query: string;
};

function useList(options: Choice[], empty: string | undefined, query: string) {
  return useMemo(() => {
    const q = withoutAccents(query.trim());
    const found = q ? options.filter((o) => withoutAccents(`${o.libelle} ${o.detail ?? ""}`).includes(q)) : options;
    return empty !== undefined && !q ? [null, ...found] : found;
  }, [options, empty, query]);
}

function List({
  id,
  engine,
  chosen: chosenItems,
  vide: empty,
  choose,
  aucun: no,
}: {
  id: string;
  engine: Engine;
  chosen: (number | null)[];
  vide?: string;
  choose: (o: Choice | null) => void;
  aucun: string;
}) {
  if (!engine.ouvert) return null;
  return (
    <ul id={id} role="listbox" className="absolute inset-x-0 top-full z-20 m-0 mt-1 max-h-72 list-none overflow-y-auto rounded-xl bg-white p-1 shadow-[0_8px_24px_rgba(43,40,64,.18)] ring-1 ring-encre/10">
      {engine.filtres.length === 0 && (
        // Une listbox ne contient que des options : « aucun résultat » en est une, inerte.
        <li role="option" aria-disabled="true" aria-selected="false" className="px-3 py-2.5 text-texte-discret">
          {no}
        </li>
      )}
      {engine.filtres.map((o, i) => {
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
            className={`flex min-h-11 cursor-pointer items-center gap-2 rounded-lg px-3 py-2 ${i === engine.actif ? "bg-survol-liste text-encre" : "text-encre"}`}
          >
            {o ? <Badge couleur={o.couleur} /> : null}
            <span className="min-w-0 flex-1 [overflow-wrap:anywhere]">
              <span className={chosen ? "font-bold" : ""}>{o ? o.libelle : empty}</span>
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
  const engine: Engine = { ouvert: isOpen, actif: Math.min(active, Math.max(filters.length - 1, 0)), filtres: filters, query };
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
      const o = filters[engine.actif];
      if (o !== undefined) choose(o);
    } else if (e.key === "Escape") {
      if (isOpen) {
        e.preventDefault();
        close();
      }
    }
  };
  return { engine, setQuery: (v: string) => (setQuery(v), setActive(0), setOpen(true)), ouvrir: open, fermer: close, keyboard };
}

function Announcement({ engine, aucun: no }: { engine: Engine; aucun: string }) {
  const n = engine.filtres.filter(Boolean).length;
  return (
    <span role="status" className="sr-only">
      {engine.ouvert && engine.query ? (n === 0 ? no : `${n} ${n > 1 ? "résultats" : "résultat"}`) : ""}
    </span>
  );
}

export function SearchField({
  libelle: label,
  aide: help,
  options,
  valeur: value,
  onChange,
  vide: empty,
  aucun: no = "Aucun résultat.",
  testid,
}: {
  libelle: string;
  aide?: ReactNode;
  options: Choice[];
  valeur: number | null;
  onChange: (id: number | null) => void;
  vide?: string;
  aucun?: string;
  testid?: string;
}) {
  const id = useId();
  const { engine, setQuery, ouvrir: open, fermer: close, keyboard } = useEngine(options, empty);
  const chosen = options.find((o) => o.id === value) ?? null;
  const choose = (o: Choice | null) => {
    onChange(o ? o.id : null);
    close();
  };
  const active = engine.filtres[engine.actif];
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={`${id}-champ`} className="font-bold text-encre">
        {label}
      </label>
      <div className="relative">
        <div className="relative flex items-center">
          {chosen && !engine.ouvert && (
            <span className="pointer-events-none absolute left-3">
              <Badge couleur={chosen.couleur} />
            </span>
          )}
          <input
            id={`${id}-champ`}
            type="text"
            role="combobox"
            autoComplete="off"
            aria-expanded={engine.ouvert}
            aria-controls={`${id}-liste`}
            aria-autocomplete="list"
            aria-activedescendant={engine.ouvert && active !== undefined ? `${id}-liste-${active ? active.id : "vide"}` : undefined}
            aria-describedby={help ? `${id}-aide` : undefined}
            value={engine.ouvert ? engine.query : chosen ? chosen.libelle : (empty ?? "")}
            placeholder={engine.ouvert ? (chosen?.libelle ?? "Chercher…") : "Chercher…"}
            onChange={(e) => setQuery(e.target.value)}
            onFocus={open}
            onClick={open}
            onBlur={close}
            onKeyDown={(e) => keyboard(e, choose)}
            className={`${fieldClass} pr-10 ${chosen && !engine.ouvert && chosen.couleur !== undefined ? "pl-8" : ""}`}
            data-testid={testid}
          />
          <span aria-hidden="true" className="pointer-events-none absolute right-3 text-texte-discret">
            ▾
          </span>
        </div>
        <List id={`${id}-liste`} engine={engine} chosen={[value]} vide={empty} choose={choose} aucun={no} />
      </div>
      <Announcement engine={engine} aucun={no} />
      {help && (
        <p id={`${id}-aide`} className="m-0 text-sm text-texte-discret">
          {help}
        </p>
      )}
    </div>
  );
}

export function MultipleSearchField({
  libelle: label,
  aide: help,
  options,
  valeurs: values,
  onChange,
  aucun: no = "Aucun résultat.",
  testid,
  placeholder = "Chercher dans l'annuaire Academy…",
}: {
  libelle: string;
  aide?: ReactNode;
  options: Choice[];
  valeurs: number[];
  onChange: (ids: number[]) => void;
  aucun?: string;
  testid?: string;
  placeholder?: string;
}) {
  const id = useId();
  const { engine, setQuery, ouvrir: open, fermer: close, keyboard } = useEngine(options);
  const fieldRef = useRef<HTMLInputElement>(null);
  const badges = useRef<(HTMLButtonElement | null)[]>([]);
  const chosenItems = values.map((v) => options.find((o) => o.id === v)).filter((o): o is Choice => Boolean(o));
  const [announcement, setAnnouncement] = useState("");

  const toggle = (o: Choice | null) => {
    if (!o) return;
    const already = values.includes(o.id);
    onChange(already ? values.filter((v) => v !== o.id) : [...values, o.id]);
    setAnnouncement(already ? `${o.libelle} retiré·e.` : `${o.libelle} ajouté·e.`);
    setQuery("");
  };
  const remove = (o: Choice, i: number) => {
    onChange(values.filter((v) => v !== o.id));
    setAnnouncement(`${o.libelle} retiré·e.`);
    // Le focus va à la pastille suivante, sinon au champ : jamais au corps de page.
    requestAnimationFrame(() => {
      const next = badges.current[i] ?? badges.current[i - 1];
      (next ?? fieldRef.current)?.focus();
    });
  };
  const active = engine.filtres[engine.actif];

  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={`${id}-champ`} className="font-bold text-encre">
        {label}
      </label>
      {chosenItems.length > 0 && (
        <ul aria-label={`${label} choisi·es`} className="m-0 flex list-none flex-wrap gap-2 p-0" data-testid={testid ? `${testid}-choisis` : undefined}>
          {chosenItems.map((o, i) => (
            <li key={o.id} className="flex min-h-11 items-center gap-1 rounded-full bg-encre/5 pl-3">
              <span className="[overflow-wrap:anywhere]">{o.libelle}</span>
              <button
                ref={(el) => {
                  badges.current[i] = el;
                }}
                type="button"
                aria-label={`Retirer ${o.libelle}`}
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
          aria-expanded={engine.ouvert}
          aria-controls={`${id}-liste`}
          aria-autocomplete="list"
          aria-activedescendant={engine.ouvert && active ? `${id}-liste-${active.id}` : undefined}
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
        <List id={`${id}-liste`} engine={engine} chosen={values} choose={toggle} aucun={no} />
      </div>
      <Announcement engine={engine} aucun={no} />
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
