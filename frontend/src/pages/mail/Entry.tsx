import { Button } from "../../ui/Button";
import { Icon } from "../../ui/Icon";

// Where one starts writing. `answer`: what the button says instead of « Répondre »,
// undefined when one cannot answer now.
export function Entry({ answer, to, onAnswer, onComment }: { answer: string | null | undefined; to: string; onAnswer: () => void; onComment?: () => void }) {
  if (answer === undefined && !onComment) return null;
  const field = "hidden h-12 items-center rounded-2xl border border-encre/20 bg-white px-4 text-corps hover:border-filet-champ focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune @min-[44rem]/mail:flex";
  return (
    <div className="flex flex-none items-center gap-2 border-t border-encre/10 px-3 pb-3 pt-2.5 @min-[44rem]/mail:border-0 @min-[44rem]/mail:px-6 @min-[44rem]/mail:pb-5 @min-[44rem]/mail:pt-0">
      {answer !== undefined && (
        <>
          <Button variant="primary" className="min-w-0 flex-1 justify-between! @max-[44rem]/mail:h-11 @min-[44rem]/mail:hidden" onClick={onAnswer}>{answer ?? "Répondre"}</Button>
          <button type="button" onClick={onAnswer} className={`${field} min-w-0 flex-1 cursor-text text-left text-texte-discret`}>
            <span className="truncate">{answer ?? `Répondre à ${to}`}</span>
          </button>
        </>
      )}
      {onComment && <button
        type="button"
        data-comment-button=""
        onClick={onComment}
        className={`inline-flex h-11 items-center justify-center gap-2 rounded-full border border-encre/15 bg-white text-courant font-bold text-encre hover:bg-canevas focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune @min-[44rem]/mail:h-12 @min-[44rem]/mail:rounded-2xl @min-[44rem]/mail:border-encre/20 @min-[44rem]/mail:px-4 ${answer === undefined ? "flex-1 px-4" : "w-11 flex-none @min-[44rem]/mail:w-auto"}`}
      >
        <Icon name="thread" size={18} />
        <span className={answer === undefined ? "" : "sr-only @min-[44rem]/mail:not-sr-only"}>Commenter</span>
      </button>}
    </div>
  );
}
