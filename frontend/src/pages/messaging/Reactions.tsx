import { useKeyboardHeight } from "../../lib/keyboard";
import { useEffect, useLayoutEffect, useRef, useState, type CSSProperties, type RefObject } from "react";
import { createPortal } from "react-dom";
import type { Message } from "../../api/messaging";
import { EmojisGrid } from "./EmojiGrid";
import { EMOJIS } from "./Records";

// Les réactions d'un message, comme en v1 (`shared/_boost_bar`, la grille du
// menu ··· de `campfire_lines/_menu`) et comme chez Slack : les pastilles sous
// le message (l'emoji, combien, qui), un clic ajoute la sienne ou la retire ;
// « + » ouvre le sélecteur complet, avec sa recherche par nom.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";

// `Boost::QUICK_MENU` de la v1 : les huit de la grille en tête du menu ···.
export const REACTIONS_QUICK = ["🙌", "👍", "👏", "👋", "❤️", "😂", "😊", "🎉"] as const;

type Group = { emoji: string; noms: string[]; mine: boolean };

export function groupReactions(m: Message): Group[] {
  const groups: Group[] = [];
  for (const b of m.boosts) {
    let g = groups.find((x) => x.emoji === b.contenu);
    if (!g) groups.push((g = { emoji: b.contenu, noms: [], mine: false }));
    g.noms.push(b.mine ? "toi" : b.author.name);
    if (b.mine) g.mine = true;
  }
  return groups;
}

const list = (names: string[]) => (names.length < 2 ? (names[0] ?? "") : `${names.slice(0, -1).join(", ")} et ${names[names.length - 1]}`);

export function ReactionBadges({ m, ecriture: writing, react }: { m: Message; ecriture: boolean; react?: (emoji: string) => void }) {
  const groups = groupReactions(m);
  const more = useRef<HTMLButtonElement>(null);
  const [choice, setChoice] = useState(false);
  if (groups.length === 0) return null;
  const active = writing && Boolean(react);

  return (
    <ul aria-label="Réactions" className="m-0 mt-1 flex list-none flex-wrap items-center gap-1 p-0">
      {groups.map((g) => {
        const who = `${g.noms.length} ${g.noms.length > 1 ? "réactions" : "réaction"} ${g.emoji} de ${list(g.noms)}`;
        const habit = `inline-flex h-8 min-w-11 items-center justify-center gap-1 rounded-full border px-2 text-sm ${
          g.mine ? "border-prune/40 bg-tuile-lavande text-encre" : "border-encre/10 bg-white text-encre-douce"
        }`;
        return (
          <li key={g.emoji}>
            {active ? (
              <button
                type="button"
                aria-pressed={g.mine}
                aria-label={`${who}. ${g.mine ? "Retirer la tienne" : "Réagir aussi"}`}
                title={who}
                onClick={() => react!(g.emoji)}
                className={`${habit} hover:border-prune/40 ${focus}`}
              >
                <span aria-hidden="true" className="text-base leading-none">{g.emoji}</span>
                <span aria-hidden="true" className="font-bold">{g.noms.length}</span>
              </button>
            ) : (
              <span title={who} className={habit}>
                <span aria-hidden="true" className="text-base leading-none">{g.emoji}</span>
                <span aria-hidden="true" className="font-bold">{g.noms.length}</span>
                <span className="sr-only">{who}</span>
              </span>
            )}
          </li>
        );
      })}
      {active && (
        <li>
          <button
            ref={more}
            type="button"
            aria-label="Ajouter une réaction"
            title="Ajouter une réaction"
            aria-haspopup="dialog"
            aria-expanded={choice}
            onClick={() => setChoice((c) => !c)}
            className={`inline-flex h-8 min-w-11 items-center justify-center rounded-full border border-encre/10 bg-white px-2 text-sm text-texte-discret hover:border-prune/40 ${focus}`}
          >
            <span aria-hidden="true">☺+</span>
          </button>
          {choice && (
            <ReactionChoice
              anchor={more}
              onChoose={(e) => {
                setChoice(false);
                react!(e);
              }}
              onClose={() => {
                setChoice(false);
                more.current?.focus();
              }}
            />
          )}
        </li>
      )}
    </ul>
  );
}

const SMALL_SCREEN = "(max-width: 639px)";
const smallScreen = () => typeof window.matchMedia === "function" && window.matchMedia(SMALL_SCREEN).matches;

// Le sélecteur complet d'une réaction, en portail, calé sur `ancre` ; une
// feuille en bas de l'écran sur un téléphone.
export function ReactionChoice({ anchor: anchor, onChoose, onClose }: { anchor: RefObject<HTMLElement | null>; onChoose: (emoji: string) => void; onClose: () => void }) {
  const [sheet] = useState(smallScreen);
  const keyboard = useKeyboardHeight();
  const [place, setPlace] = useState<CSSProperties>({ visibility: "hidden" });
  const box = useRef<HTMLDivElement>(null);

  useLayoutEffect(() => {
    if (sheet) return;
    const align = () => {
      const b = anchor.current?.getBoundingClientRect();
      const h = box.current?.offsetHeight ?? 0;
      const l = box.current?.offsetWidth ?? 0;
      if (!b) return;
      const margin = 8;
      const top = window.innerHeight - b.bottom - margin >= h + 4 ? b.bottom + 4 : Math.max(margin, b.top - h - 4);
      const left = Math.min(Math.max(margin, b.right - l), window.innerWidth - l - margin);
      setPlace({ position: "fixed", top, left });
    };
    align();
    window.addEventListener("resize", align);
    return () => window.removeEventListener("resize", align);
  }, [sheet]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    const outside = (e: PointerEvent) => {
      if (!box.current?.contains(e.target as Node) && !anchor.current?.contains(e.target as Node)) onClose();
    };
    document.addEventListener("pointerdown", outside);
    return () => document.removeEventListener("pointerdown", outside);
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  const columns = sheet ? 6 : 8;
  return createPortal(
    <>
      {sheet && <div aria-hidden="true" className="fixed inset-0 z-40 bg-encre/30" onClick={onClose} />}
      <div
        ref={box}
        role="dialog"
        aria-label="Choisir une réaction"
        onKeyDown={(e) => {
          if (e.key === "Escape" || e.key === "Tab") {
            e.preventDefault();
            e.stopPropagation();
            onClose();
          }
        }}
        className={`z-50 border border-encre/10 bg-white p-1 shadow-lg ${sheet ? "fixed inset-x-0 bottom-0 rounded-t-2xl pb-[max(0.5rem,env(safe-area-inset-bottom))]" : "w-[24rem] max-w-[calc(100vw-1rem)] rounded-xl"}`}
        style={sheet ? { bottom: keyboard } : place}
      >
        <EmojisGrid withoutKeyboard={sheet} palette={EMOJIS} colonnes={columns} onChoose={onChoose} onClose={onClose} libelle={(e) => `Réagir avec ${e}`} />
      </div>
    </>,
    document.body,
  );
}
