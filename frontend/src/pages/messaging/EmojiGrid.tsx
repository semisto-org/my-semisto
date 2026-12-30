import { useEffect, useRef, useState, type KeyboardEvent } from "react";
import { loadEmojis, searchEmojis, emojisCharges, type Emoji } from "../../lib/emojis";

// Le contenu d'un sélecteur d'emoji, « comme sur Slack » : un champ « Chercher
// un emoji » (par son nom : « coeur », « tada », « thumbsup »), et dessous la
// palette courte de la v1 tant que rien n'est tapé, ou ce que la recherche
// trouve. Servi au composer (insérer) et aux réactions (réagir).
//
// Le focus arrive dans le champ ; flèche bas descend dans la grille, les
// flèches s'y déplacent, Échap et Tab referment (la grille vit en portail : un
// Tab filerait en haut de la page).

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const MAX_RESULTS = 48;

type Props = {
  palette: readonly string[];
  colonnes: number;
  onChoose: (emoji: string) => void;
  onClose: () => void;
  // Le nom accessible d'un bouton (« Réagir avec 👍 »), l'emoji seul par défaut.
  libelle?: (emoji: string) => string;
  // Sur un téléphone (la feuille du bas), le focus va au premier emoji et non
  // au champ : le clavier montait et cachait la grille (Éric, 2026-12-16).
  withoutKeyboard?: boolean;
};

export function EmojisGrid({ palette, colonnes: columns, onChoose, onClose, libelle: label = (e) => e, withoutKeyboard = false }: Props) {
  const [q, setQ] = useState("");
  const [table, setTable] = useState<Emoji[] | null>(emojisCharges);
  const field = useRef<HTMLInputElement>(null);
  const grid = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (withoutKeyboard) grid.current?.querySelector<HTMLElement>("button")?.focus({ preventScroll: true });
    else field.current?.focus({ preventScroll: true });
    if (!table) void loadEmojis().then(setTable);
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  const searched = q.trim() !== "";
  const results = searched && table ? searchEmojis(table, q, MAX_RESULTS) : [];
  const buttons = searched ? results.map((e) => ({ car: e.car, nom: e.nom })) : palette.map((car) => ({ car, nom: null as string | null }));

  const items = () => [...(grid.current?.querySelectorAll<HTMLElement>("button") ?? [])];
  const keyboard = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.key === "Escape" || e.key === "Tab") {
      e.preventDefault();
      e.stopPropagation();
      onClose();
      return;
    }
    const l = items();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const inField = document.activeElement === field.current;
    const go = (j: number) => {
      e.preventDefault();
      if (j < 0 && i < columns) return field.current?.focus();
      l[(j + l.length) % l.length]?.focus();
    };
    if (inField) {
      if (e.key === "ArrowDown") go(0);
      else if (e.key === "Enter" && l[0]) {
        // Entrée dans le champ prend le premier résultat, comme chez Slack.
        e.preventDefault();
        l[0].click();
      }
      return;
    }
    if (e.key === "ArrowRight") go(i + 1);
    else if (e.key === "ArrowLeft") go(i - 1);
    else if (e.key === "ArrowDown") go(Math.min(i + columns, l.length - 1));
    else if (e.key === "ArrowUp") go(i - columns);
  };

  return (
    <div onKeyDown={keyboard} className="flex flex-col gap-1">
      <input
        ref={field}
        type="search"
        value={q}
        onChange={(e) => setQ(e.target.value)}
        aria-label="Chercher un emoji"
        placeholder="Chercher un emoji (ex. coeur, tada)"
        autoComplete="off"
        className={`h-11 w-full rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focus}`}
      />
      <div ref={grid} className="grid max-h-64 gap-0.5 overflow-y-auto" style={{ gridTemplateColumns: `repeat(${columns}, minmax(2.75rem, 1fr))` }}>
        {buttons.map((b) => (
          <button
            key={b.nom ?? b.car}
            type="button"
            onClick={() => onChoose(b.car)}
            aria-label={label(b.car)}
            title={b.nom ? `:${b.nom}:` : undefined}
            className={`h-11 min-w-11 rounded-lg text-xl hover:bg-survol-liste ${focus}`}
          >
            {b.car}
          </button>
        ))}
      </div>
      {searched && table && results.length === 0 && <p className="m-0 px-2 py-3 text-sm text-texte-discret">Aucun emoji ne porte ce nom.</p>}
      {searched && !table && <p className="m-0 px-2 py-3 text-sm text-texte-discret">Chargement des emojis…</p>}
    </div>
  );
}
