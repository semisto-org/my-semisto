import { useEffect, useRef, useState, type KeyboardEvent } from "react";
import { chargerEmojis, chercherEmojis, emojisCharges, type Emoji } from "../../lib/emojis";

// Le contenu d'un sélecteur d'emoji, « comme sur Slack » : un champ « Chercher
// un emoji » (par son nom : « coeur », « tada », « thumbsup »), et dessous la
// palette courte de la v1 tant que rien n'est tapé, ou ce que la recherche
// trouve. Servi au composer (insérer) et aux réactions (réagir).
//
// Le focus arrive dans le champ ; flèche bas descend dans la grille, les
// flèches s'y déplacent, Échap et Tab referment (la grille vit en portail : un
// Tab filerait en haut de la page).

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const MAX_RESULTATS = 48;

type Props = {
  palette: readonly string[];
  colonnes: number;
  onChoisir: (emoji: string) => void;
  onFermer: () => void;
  // Le nom accessible d'un bouton (« Réagir avec 👍 »), l'emoji seul par défaut.
  libelle?: (emoji: string) => string;
  // Sur un téléphone (la feuille du bas), le focus va au premier emoji et non
  // au champ : le clavier montait et cachait la grille (Éric, 2026-12-16).
  sansClavier?: boolean;
};

export function GrilleEmojis({ palette, colonnes, onChoisir, onFermer, libelle = (e) => e, sansClavier = false }: Props) {
  const [q, setQ] = useState("");
  const [table, setTable] = useState<Emoji[] | null>(emojisCharges);
  const champ = useRef<HTMLInputElement>(null);
  const grille = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (sansClavier) grille.current?.querySelector<HTMLElement>("button")?.focus({ preventScroll: true });
    else champ.current?.focus({ preventScroll: true });
    if (!table) void chargerEmojis().then(setTable);
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  const cherche = q.trim() !== "";
  const resultats = cherche && table ? chercherEmojis(table, q, MAX_RESULTATS) : [];
  const boutons = cherche ? resultats.map((e) => ({ car: e.car, nom: e.nom })) : palette.map((car) => ({ car, nom: null as string | null }));

  const items = () => [...(grille.current?.querySelectorAll<HTMLElement>("button") ?? [])];
  const clavier = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.key === "Escape" || e.key === "Tab") {
      e.preventDefault();
      e.stopPropagation();
      onFermer();
      return;
    }
    const l = items();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const dansLeChamp = document.activeElement === champ.current;
    const aller = (j: number) => {
      e.preventDefault();
      if (j < 0 && i < colonnes) return champ.current?.focus();
      l[(j + l.length) % l.length]?.focus();
    };
    if (dansLeChamp) {
      if (e.key === "ArrowDown") aller(0);
      else if (e.key === "Enter" && l[0]) {
        // Entrée dans le champ prend le premier résultat, comme chez Slack.
        e.preventDefault();
        l[0].click();
      }
      return;
    }
    if (e.key === "ArrowRight") aller(i + 1);
    else if (e.key === "ArrowLeft") aller(i - 1);
    else if (e.key === "ArrowDown") aller(Math.min(i + colonnes, l.length - 1));
    else if (e.key === "ArrowUp") aller(i - colonnes);
  };

  return (
    <div onKeyDown={clavier} className="flex flex-col gap-1">
      <input
        ref={champ}
        type="search"
        value={q}
        onChange={(e) => setQ(e.target.value)}
        aria-label="Chercher un emoji"
        placeholder="Chercher un emoji (ex. coeur, tada)"
        autoComplete="off"
        className={`h-11 w-full rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focus}`}
      />
      <div ref={grille} className="grid max-h-64 gap-0.5 overflow-y-auto" style={{ gridTemplateColumns: `repeat(${colonnes}, minmax(2.75rem, 1fr))` }}>
        {boutons.map((b) => (
          <button
            key={b.nom ?? b.car}
            type="button"
            onClick={() => onChoisir(b.car)}
            aria-label={libelle(b.car)}
            title={b.nom ? `:${b.nom}:` : undefined}
            className={`h-11 min-w-11 rounded-lg text-xl hover:bg-survol-liste ${focus}`}
          >
            {b.car}
          </button>
        ))}
      </div>
      {cherche && table && resultats.length === 0 && <p className="m-0 px-2 py-3 text-sm text-texte-discret">Aucun emoji ne porte ce nom.</p>}
      {cherche && !table && <p className="m-0 px-2 py-3 text-sm text-texte-discret">Chargement des emojis…</p>}
    </div>
  );
}
