import { useId, useMemo, useRef, useState, type KeyboardEvent } from "react";

// Une liste déroulante qu'on filtre en tapant (motif « combobox » de l'ARIA
// APG, liste à sélection unique) : toute liste de données dynamiques (sessions,
// types, étiquettes) doit se chercher. Le choix se fait par un clic, ou par les
// flèches puis Entrée ; Échap referme et rend le libellé choisi. Le focus reste
// sur le champ.

export type Option = { valeur: string; libelle: string };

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
}) {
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
        className="min-h-11 w-full rounded-full border border-loam-900/20 bg-white py-2 pl-4 pr-9 text-[15px] text-loam-800 focus:outline-2 focus:outline-brand-600"
      />
      <span aria-hidden="true" className="pointer-events-none absolute bottom-0 right-3 flex h-11 items-center text-loam-500">
        ▾
      </span>
      <ul
        id={liste}
        role="listbox"
        aria-label={etiquette}
        hidden={!ouverte}
        className="absolute left-0 right-0 top-full z-20 m-0 mt-1 max-h-72 list-none overflow-y-auto rounded-2xl border border-loam-900/10 bg-white p-1 shadow-[0_8px_24px_rgba(43,40,64,.12)]"
      >
        {filtrees.map((o, i) => (
          <li
            key={o.valeur || "tout"}
            id={`${id}-${i}`}
            role="option"
            aria-selected={o.valeur === valeur}
            onMouseDown={(e) => e.preventDefault()}
            onClick={() => choisir(o)}
            onMouseEnter={() => setActive(i)}
            className={`flex min-h-11 cursor-pointer items-center rounded-xl px-3 text-[15px] ${i === active ? "bg-loam-900/5" : ""} ${
              o.valeur === valeur ? "font-bold text-loam-900" : "text-loam-700"
            }`}
          >
            {o.libelle}
          </li>
        ))}
        {filtrees.length === 0 && <li role="option" aria-disabled="true" aria-selected={false} className="flex min-h-11 items-center px-3 text-[15px] text-loam-600">Aucun résultat</li>}
      </ul>
    </div>
  );
}
