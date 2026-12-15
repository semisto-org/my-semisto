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

const sansAccents = (texte: string) =>
  texte
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

export function ListeCherchable({
  etiquette,
  options,
  valeur,
  onChoisir,
  testId,
  className = "",
  inputId,
  invalid,
  describedBy,
  etiquetteVisible,
  compact = false,
}: {
  etiquette: string;
  // La première option est celle de « tout » (valeur vide).
  options: Option[];
  valeur: string;
  onChoisir: (valeur: string) => void;
  testId?: string;
  className?: string;
  // For a form that refuses a choice: the input's own id (so a refusal can
  // focus it), and its invalid state with the message that says why.
  inputId?: string;
  invalid?: boolean;
  describedBy?: string;
  // The label shown above the field (its classes); by default it is only read.
  etiquetteVisible?: string;
  // 40 px sur bureau, la hauteur des champs du kit (SearchSelect). Sans lui, 44 px
  // partout, pour rester aligné sur les champs des écrans pas encore migrés.
  compact?: boolean;
}) {
  const hauteur = compact ? "h-11 md:h-10" : "h-11";
  const id = useId();
  const champId = inputId ?? `${id}-champ`;
  const liste = `${id}-liste`;
  const choisie = options.find((o) => o.valeur === valeur) ?? options[0];
  const [ouverte, setOuverte] = useState(false);
  const [texte, setTexte] = useState<string | null>(null);
  const [active, setActive] = useState(0);
  const champ = useRef<HTMLInputElement>(null);

  const filtrees = useMemo(() => {
    if (texte === null || texte.trim() === "") return options;
    const cherche = sansAccents(texte.trim());
    return options.filter((o) => sansAccents(o.libelle).includes(cherche));
  }, [options, texte]);

  const fermer = () => {
    setOuverte(false);
    setTexte(null);
  };
  const choisir = (o: Option) => {
    fermer();
    if (o.valeur !== valeur) onChoisir(o.valeur);
  };
  const ouvrir = () => {
    setOuverte(true);
    const i = filtrees.findIndex((o) => o.valeur === valeur);
    setActive(i < 0 ? 0 : i);
  };

  const touche = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key === "ArrowDown" || e.key === "ArrowUp") {
      e.preventDefault();
      if (!ouverte) return ouvrir();
      const pas = e.key === "ArrowDown" ? 1 : -1;
      setActive((a) => Math.min(Math.max(a + pas, 0), Math.max(filtrees.length - 1, 0)));
    } else if (e.key === "Enter") {
      // An open list owns Enter, even when nothing matches: it never submits the form.
      if (ouverte) {
        e.preventDefault();
        if (filtrees[active]) choisir(filtrees[active]);
      }
    } else if (e.key === "Escape") {
      if (ouverte) {
        e.preventDefault();
        fermer();
        // The chosen label comes back selected, ready to be typed over.
        const c = champ.current;
        window.setTimeout(() => c?.select(), 0);
      }
    }
  };

  const actif = ouverte && filtrees[active] ? `${id}-${active}` : undefined;

  return (
    <div className={`relative min-w-0 ${etiquetteVisible ? "flex flex-col gap-1" : ""} ${className}`} data-testid={testId}>
      <label htmlFor={champId} className={etiquetteVisible ?? "sr-only"}>
        {etiquette}
      </label>
      <input
        ref={champ}
        id={champId}
        type="text"
        role="combobox"
        autoComplete="off"
        aria-expanded={ouverte}
        aria-controls={liste}
        aria-autocomplete="list"
        aria-activedescendant={actif}
        aria-invalid={invalid || undefined}
        aria-describedby={describedBy}
        value={texte ?? choisie?.libelle ?? ""}
        onChange={(e) => {
          setTexte(e.target.value);
          setOuverte(true);
          setActive(0);
        }}
        onFocus={(e) => e.currentTarget.select()}
        onClick={(e) => {
          // Un clic remplace aussi le libellé choisi : on tape par-dessus.
          e.currentTarget.select();
          if (!ouverte) ouvrir();
        }}
        onKeyDown={touche}
        onBlur={() => window.setTimeout(fermer, 120)}
        className={`${compact ? "h-11 md:h-10" : "min-h-11"} w-full rounded-champ border border-filet-champ bg-white py-2 pl-9 pr-9 text-courant text-encre focus:border-prune focus:outline-1 focus:outline-prune aria-[invalid=true]:border-alerte`}
      />
      <span aria-hidden="true" className={`pointer-events-none absolute bottom-0 left-3 flex ${hauteur} items-center text-texte-discret`}>
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round"><circle cx="11" cy="11" r="7" /><path d="m21 21-4.3-4.3" /></svg>
      </span>
      <span aria-hidden="true" className={`pointer-events-none absolute bottom-0 right-3 flex ${hauteur} items-center text-texte-discret`}>
        ▾
      </span>
      <ul
        id={liste}
        role="listbox"
        aria-label={etiquette}
        hidden={!ouverte}
        className="absolute left-0 right-0 top-full z-20 m-0 mt-1 max-h-72 list-none overflow-y-auto rounded-menu bg-white p-1.5 shadow-menu"
      >
        {rendreGroupes(filtrees, (o, i) => (
          <li
            key={o.valeur || "tout"}
            id={`${id}-${i}`}
            role="option"
            aria-selected={o.valeur === valeur}
            onMouseDown={(e) => e.preventDefault()}
            onClick={() => choisir(o)}
            onMouseEnter={() => setActive(i)}
            className={`flex min-h-11 cursor-pointer items-center rounded-ligne px-2.5 text-bouton text-encre md:min-h-9 ${i === active ? "bg-survol-liste shadow-[inset_3px_0_0_var(--color-prune)]" : ""} ${
              i === active || o.valeur === valeur ? "font-bold" : ""
            }`}
          >
            {o.libelle}
          </li>
        ), id)}
        {filtrees.length === 0 && <li role="option" aria-disabled="true" aria-selected={false} className="flex min-h-11 items-center px-2.5 text-bouton text-texte-discret">Aucun résultat</li>}
      </ul>
    </div>
  );
}

function rendreGroupes(options: Option[], option: (o: Option, i: number) => ReactNode, id: string): ReactNode {
  const avecGroupes = options.some((o) => o.groupe);
  if (!avecGroupes) return options.map((o, i) => option(o, i));

  const blocs: { titre: string | null; debut: number; items: Option[] }[] = [];
  for (let i = 0; i < options.length; i++) {
    const o = options[i]!;
    const titre = o.groupe ?? null;
    const dernier = blocs[blocs.length - 1];
    if (dernier && dernier.titre === titre) dernier.items.push(o);
    else blocs.push({ titre, debut: i, items: [o] });
  }

  return blocs.map((b, n) => {
    const corps = b.items.map((o, k) => option(o, b.debut + k));
    if (!b.titre) return <Fragment key={`seul-${n}`}>{corps}</Fragment>;
    const titreId = `${id}-g${n}`;
    return (
      <li key={b.titre} role="group" aria-labelledby={titreId} className="m-0 list-none p-0">
        <span id={titreId} role="presentation" className="block px-2.5 pb-1 pt-2 text-xs font-bold uppercase tracking-wide text-texte-discret">
          {b.titre}
        </span>
        <ul role="presentation" className="m-0 list-none p-0">
          {corps}
        </ul>
      </li>
    );
  });
}
