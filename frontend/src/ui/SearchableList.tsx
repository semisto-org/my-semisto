import { Fragment, useId, useMemo, useRef, useState, type KeyboardEvent, type ReactNode } from "react";

// Une liste déroulante qu'on filtre en tapant (motif « combobox » de l'ARIA
// APG, liste à sélection unique) : toute liste de données dynamiques (sessions,
// types, étiquettes) doit se chercher. Le choix se fait par un clic, ou par les
// flèches puis Entrée ; Échap referme et rend le libellé choisi. Le focus reste
// sur le champ.
// `groupe` optionnel : titres de section dans la liste ouverte (ex. « À venir »
// / « Passées »). Ils ne sont pas sélectionnables et restent visibles tant que
// le groupe a au moins une option filtrée.

export type Option = { valeur: string; libelle: string; groupe?: string };

const withoutAccents = (text: string) =>
  text
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

export function SearchableList({
  etiquette: label,
  options,
  valeur: value,
  onChoose,
  testId,
  className = "",
  inputId,
  invalid,
  describedBy,
  visibleLabel,
  compact = false,
}: {
  etiquette: string;
  // La première option est celle de « tout » (valeur vide).
  options: Option[];
  valeur: string;
  onChoose: (value: string) => void;
  testId?: string;
  className?: string;
  // For a form that refuses a choice: the input's own id (so a refusal can
  // focus it), and its invalid state with the message that says why.
  inputId?: string;
  invalid?: boolean;
  describedBy?: string;
  // The label shown above the field (its classes); by default it is only read.
  visibleLabel?: string;
  // 40 px sur bureau, la hauteur des champs du kit (SearchSelect). Sans lui, 44 px
  // partout, pour rester aligné sur les champs des écrans pas encore migrés.
  compact?: boolean;
}) {
  const height = compact ? "h-11 md:h-10" : "h-11";
  const id = useId();
  const fieldId = inputId ?? `${id}-champ`;
  const list = `${id}-liste`;
  const chosen = options.find((o) => o.valeur === value) ?? options[0];
  const [isOpen, setOpen] = useState(false);
  const [text, setText] = useState<string | null>(null);
  const [active, setActive] = useState(0);
  const field = useRef<HTMLInputElement>(null);

  const filtered = useMemo(() => {
    if (text === null || text.trim() === "") return options;
    const searched = withoutAccents(text.trim());
    return options.filter((o) => withoutAccents(o.libelle).includes(searched));
  }, [options, text]);

  const close = () => {
    setOpen(false);
    setText(null);
  };
  const choose = (o: Option) => {
    close();
    if (o.valeur !== value) onChoose(o.valeur);
  };
  const open = () => {
    setOpen(true);
    const i = filtered.findIndex((o) => o.valeur === value);
    setActive(i < 0 ? 0 : i);
  };

  const key = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key === "ArrowDown" || e.key === "ArrowUp") {
      e.preventDefault();
      if (!isOpen) return open();
      const not = e.key === "ArrowDown" ? 1 : -1;
      setActive((a) => Math.min(Math.max(a + not, 0), Math.max(filtered.length - 1, 0)));
    } else if (e.key === "Enter") {
      // An open list owns Enter, even when nothing matches: it never submits the form.
      if (isOpen) {
        e.preventDefault();
        if (filtered[active]) choose(filtered[active]);
      }
    } else if (e.key === "Escape") {
      if (isOpen) {
        e.preventDefault();
        close();
        // The chosen label comes back selected, ready to be typed over.
        const c = field.current;
        window.setTimeout(() => c?.select(), 0);
      }
    }
  };

  const isActive = isOpen && filtered[active] ? `${id}-${active}` : undefined;

  return (
    <div className={`relative min-w-0 ${visibleLabel ? "flex flex-col gap-1" : ""} ${className}`} data-testid={testId}>
      <label htmlFor={fieldId} className={visibleLabel ?? "sr-only"}>
        {label}
      </label>
      <input
        ref={field}
        id={fieldId}
        type="text"
        role="combobox"
        autoComplete="off"
        aria-expanded={isOpen}
        aria-controls={list}
        aria-autocomplete="list"
        aria-activedescendant={isActive}
        aria-invalid={invalid || undefined}
        aria-describedby={describedBy}
        value={text ?? chosen?.libelle ?? ""}
        onChange={(e) => {
          setText(e.target.value);
          setOpen(true);
          setActive(0);
        }}
        onFocus={(e) => e.currentTarget.select()}
        onClick={(e) => {
          // Un clic remplace aussi le libellé choisi : on tape par-dessus.
          e.currentTarget.select();
          if (!isOpen) open();
        }}
        onKeyDown={key}
        onBlur={() => window.setTimeout(close, 120)}
        className={`${compact ? "h-11 md:h-10" : "min-h-11"} w-full rounded-champ border border-filet-champ bg-white py-2 pl-9 pr-9 text-courant text-encre focus:border-prune focus:outline-1 focus:outline-prune aria-[invalid=true]:border-alerte`}
      />
      <span aria-hidden="true" className={`pointer-events-none absolute bottom-0 left-3 flex ${height} items-center text-texte-discret`}>
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round"><circle cx="11" cy="11" r="7" /><path d="m21 21-4.3-4.3" /></svg>
      </span>
      <span aria-hidden="true" className={`pointer-events-none absolute bottom-0 right-3 flex ${height} items-center text-texte-discret`}>
        ▾
      </span>
      <ul
        id={list}
        role="listbox"
        aria-label={label}
        hidden={!isOpen}
        className="absolute left-0 right-0 top-full z-20 m-0 mt-1 max-h-72 list-none overflow-y-auto rounded-menu bg-white p-1.5 shadow-menu"
      >
        {renderGroups(filtered, (o, i) => (
          <li
            key={o.valeur || "tout"}
            id={`${id}-${i}`}
            role="option"
            aria-selected={o.valeur === value}
            onMouseDown={(e) => e.preventDefault()}
            onClick={() => choose(o)}
            onMouseEnter={() => setActive(i)}
            className={`flex min-h-11 cursor-pointer items-center rounded-ligne px-2.5 text-bouton text-encre md:min-h-9 ${i === active ? "bg-survol-liste shadow-[inset_3px_0_0_var(--color-prune)]" : ""} ${
              i === active || o.valeur === value ? "font-bold" : ""
            }`}
          >
            {o.libelle}
          </li>
        ), id)}
        {filtered.length === 0 && <li role="option" aria-disabled="true" aria-selected={false} className="flex min-h-11 items-center px-2.5 text-bouton text-texte-discret">Aucun résultat</li>}
      </ul>
    </div>
  );
}

function renderGroups(options: Option[], option: (o: Option, i: number) => ReactNode, id: string): ReactNode {
  const withGroups = options.some((o) => o.groupe);
  if (!withGroups) return options.map((o, i) => option(o, i));

  const blocks: { titre: string | null; debut: number; items: Option[] }[] = [];
  for (let i = 0; i < options.length; i++) {
    const o = options[i]!;
    const title = o.groupe ?? null;
    const last = blocks[blocks.length - 1];
    if (last && last.titre === title) last.items.push(o);
    else blocks.push({ titre: title, debut: i, items: [o] });
  }

  return blocks.map((b, n) => {
    const body = b.items.map((o, k) => option(o, b.debut + k));
    if (!b.titre) return <Fragment key={`seul-${n}`}>{body}</Fragment>;
    const titleId = `${id}-g${n}`;
    return (
      <li key={b.titre} role="group" aria-labelledby={titleId} className="m-0 list-none p-0">
        <span id={titleId} role="presentation" className="block px-2.5 pb-1 pt-2 text-xs font-bold uppercase tracking-wide text-texte-discret">
          {b.titre}
        </span>
        <ul role="presentation" className="m-0 list-none p-0">
          {body}
        </ul>
      </li>
    );
  });
}
