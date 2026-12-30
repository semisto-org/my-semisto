import { useEffect, useId, useRef } from "react";

// Une confirmation dans la page, à la place de `window.confirm` : le texte,
// le geste et « Annuler » (ou `backLabel`, quand le geste dit déjà
// « Annuler… »), posés sous le bouton qui l'a ouverte. Le geste
// prend le focus à l'ouverture ; Échap ou « Annuler » referment, et l'écran
// rend alors le focus au bouton d'origine (`onCancel`).
const base =
  "inline-flex min-h-11 min-w-11 items-center justify-center rounded-full px-4 text-sm font-bold focus-visible:outline-2 focus-visible:outline-prune";

export function ConfirmationOnline({
  texte: text,
  libelle: label,
  envoi: sending = false,
  danger = false,
  onConfirm,
  onCancel,
  testId,
  namedByQuestion = false,
  backLabel = "Annuler",
}: {
  texte: string;
  libelle: string;
  envoi?: boolean;
  danger?: boolean;
  onConfirm: () => void;
  onCancel: () => void;
  testId?: string;
  // Le groupe prend la question pour nom (aria-labelledby) plutôt que le geste.
  namedByQuestion?: boolean;
  backLabel?: string;
}) {
  const action = useRef<HTMLButtonElement>(null);
  const question = useId();
  useEffect(() => action.current?.focus(), []);
  return (
    <div
      role="group"
      aria-label={namedByQuestion ? undefined : label}
      aria-labelledby={namedByQuestion ? question : undefined}
      data-testid={testId}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onCancel();
        }
      }}
      className="flex max-w-md flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/80 p-3 text-left"
    >
      <p id={question} className="m-0 break-words text-sm font-normal normal-case tracking-normal text-encre [overflow-wrap:anywhere]">
        {text}
      </p>
      <div className="flex flex-wrap gap-2">
        <button
          ref={action}
          type="button"
          aria-disabled={sending || undefined}
          onClick={() => {
            if (!sending) onConfirm();
          }}
          className={`${base} aria-disabled:opacity-60 ${danger ? "border-2 border-alerte bg-white text-alerte" : "bg-encre text-white"}`}
        >
          {sending ? "En cours…" : label}
        </button>
        <button type="button" onClick={onCancel} className={`${base} border border-encre/20 text-encre`}>
          {backLabel}
        </button>
      </div>
    </div>
  );
}
