import { useHauteurClavier } from "../../lib/clavier";
import { useEffect, useLayoutEffect, useRef, useState, type CSSProperties, type RefObject } from "react";
import { createPortal } from "react-dom";
import type { Message } from "../../api/messagerie";
import { GrilleEmojis } from "./GrilleEmojis";
import { EMOJIS } from "./Pieces";

// Les réactions d'un message, comme en v1 (`shared/_boost_bar`, la grille du
// menu ··· de `campfire_lines/_menu`) et comme chez Slack : les pastilles sous
// le message (l'emoji, combien, qui), un clic ajoute la sienne ou la retire ;
// « + » ouvre le sélecteur complet, avec sa recherche par nom.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";

// `Boost::QUICK_MENU` de la v1 : les huit de la grille en tête du menu ···.
export const REACTIONS_RAPIDES = ["🙌", "👍", "👏", "👋", "❤️", "😂", "😊", "🎉"] as const;

type Groupe = { emoji: string; noms: string[]; mienne: boolean };

export function grouperReactions(m: Message): Groupe[] {
  const groupes: Groupe[] = [];
  for (const b of m.boosts) {
    let g = groupes.find((x) => x.emoji === b.contenu);
    if (!g) groupes.push((g = { emoji: b.contenu, noms: [], mienne: false }));
    g.noms.push(b.mien ? "toi" : b.auteur.name);
    if (b.mien) g.mienne = true;
  }
  return groupes;
}

const liste = (noms: string[]) => (noms.length < 2 ? (noms[0] ?? "") : `${noms.slice(0, -1).join(", ")} et ${noms[noms.length - 1]}`);

export function PastillesReactions({ m, ecriture, reagir }: { m: Message; ecriture: boolean; reagir?: (emoji: string) => void }) {
  const groupes = grouperReactions(m);
  const plus = useRef<HTMLButtonElement>(null);
  const [choix, setChoix] = useState(false);
  if (groupes.length === 0) return null;
  const actif = ecriture && Boolean(reagir);

  return (
    <ul aria-label="Réactions" className="m-0 mt-1 flex list-none flex-wrap items-center gap-1 p-0">
      {groupes.map((g) => {
        const qui = `${g.noms.length} ${g.noms.length > 1 ? "réactions" : "réaction"} ${g.emoji} de ${liste(g.noms)}`;
        const habit = `inline-flex h-8 min-w-11 items-center justify-center gap-1 rounded-full border px-2 text-sm ${
          g.mienne ? "border-prune/40 bg-tuile-lavande text-encre" : "border-encre/10 bg-white text-encre-douce"
        }`;
        return (
          <li key={g.emoji}>
            {actif ? (
              <button
                type="button"
                aria-pressed={g.mienne}
                aria-label={`${qui}. ${g.mienne ? "Retirer la tienne" : "Réagir aussi"}`}
                title={qui}
                onClick={() => reagir!(g.emoji)}
                className={`${habit} hover:border-prune/40 ${focus}`}
              >
                <span aria-hidden="true" className="text-base leading-none">{g.emoji}</span>
                <span aria-hidden="true" className="font-bold">{g.noms.length}</span>
              </button>
            ) : (
              <span title={qui} className={habit}>
                <span aria-hidden="true" className="text-base leading-none">{g.emoji}</span>
                <span aria-hidden="true" className="font-bold">{g.noms.length}</span>
                <span className="sr-only">{qui}</span>
              </span>
            )}
          </li>
        );
      })}
      {actif && (
        <li>
          <button
            ref={plus}
            type="button"
            aria-label="Ajouter une réaction"
            title="Ajouter une réaction"
            aria-haspopup="dialog"
            aria-expanded={choix}
            onClick={() => setChoix((c) => !c)}
            className={`inline-flex h-8 min-w-11 items-center justify-center rounded-full border border-encre/10 bg-white px-2 text-sm text-texte-discret hover:border-prune/40 ${focus}`}
          >
            <span aria-hidden="true">☺+</span>
          </button>
          {choix && (
            <ChoixReaction
              ancre={plus}
              onChoisir={(e) => {
                setChoix(false);
                reagir!(e);
              }}
              onFermer={() => {
                setChoix(false);
                plus.current?.focus();
              }}
            />
          )}
        </li>
      )}
    </ul>
  );
}

const PETIT_ECRAN = "(max-width: 639px)";
const petitEcran = () => typeof window.matchMedia === "function" && window.matchMedia(PETIT_ECRAN).matches;

// Le sélecteur complet d'une réaction, en portail, calé sur `ancre` ; une
// feuille en bas de l'écran sur un téléphone.
export function ChoixReaction({ ancre, onChoisir, onFermer }: { ancre: RefObject<HTMLElement | null>; onChoisir: (emoji: string) => void; onFermer: () => void }) {
  const [feuille] = useState(petitEcran);
  const clavier = useHauteurClavier();
  const [place, setPlace] = useState<CSSProperties>({ visibility: "hidden" });
  const boite = useRef<HTMLDivElement>(null);

  useLayoutEffect(() => {
    if (feuille) return;
    const caler = () => {
      const b = ancre.current?.getBoundingClientRect();
      const h = boite.current?.offsetHeight ?? 0;
      const l = boite.current?.offsetWidth ?? 0;
      if (!b) return;
      const marge = 8;
      const top = window.innerHeight - b.bottom - marge >= h + 4 ? b.bottom + 4 : Math.max(marge, b.top - h - 4);
      const left = Math.min(Math.max(marge, b.right - l), window.innerWidth - l - marge);
      setPlace({ position: "fixed", top, left });
    };
    caler();
    window.addEventListener("resize", caler);
    return () => window.removeEventListener("resize", caler);
  }, [feuille]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    const dehors = (e: PointerEvent) => {
      if (!boite.current?.contains(e.target as Node) && !ancre.current?.contains(e.target as Node)) onFermer();
    };
    document.addEventListener("pointerdown", dehors);
    return () => document.removeEventListener("pointerdown", dehors);
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  const colonnes = feuille ? 6 : 8;
  return createPortal(
    <>
      {feuille && <div aria-hidden="true" className="fixed inset-0 z-40 bg-encre/30" onClick={onFermer} />}
      <div
        ref={boite}
        role="dialog"
        aria-label="Choisir une réaction"
        onKeyDown={(e) => {
          if (e.key === "Escape" || e.key === "Tab") {
            e.preventDefault();
            e.stopPropagation();
            onFermer();
          }
        }}
        className={`z-50 border border-encre/10 bg-white p-1 shadow-lg ${feuille ? "fixed inset-x-0 bottom-0 rounded-t-2xl pb-[max(0.5rem,env(safe-area-inset-bottom))]" : "w-[24rem] max-w-[calc(100vw-1rem)] rounded-xl"}`}
        style={feuille ? { bottom: clavier } : place}
      >
        <GrilleEmojis sansClavier={feuille} palette={EMOJIS} colonnes={colonnes} onChoisir={onChoisir} onFermer={onFermer} libelle={(e) => `Réagir avec ${e}`} />
      </div>
    </>,
    document.body,
  );
}
