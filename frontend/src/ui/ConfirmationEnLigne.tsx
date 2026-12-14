import { useEffect, useId, useRef } from "react";

// Une confirmation dans la page, à la place de `window.confirm` : le texte,
// le geste et « Annuler » (ou `libelleRetour`, quand le geste dit déjà
// « Annuler… »), posés sous le bouton qui l'a ouverte. Le geste
// prend le focus à l'ouverture ; Échap ou « Annuler » referment, et l'écran
// rend alors le focus au bouton d'origine (`onAnnuler`).
const base =
  "inline-flex min-h-11 min-w-11 items-center justify-center rounded-full px-4 text-sm font-bold focus-visible:outline-2 focus-visible:outline-prune";

export function ConfirmationEnLigne({
  texte,
  libelle,
  envoi = false,
  danger = false,
  onConfirmer,
  onAnnuler,
  testId,
  nommeeParLaQuestion = false,
  libelleRetour = "Annuler",
}: {
  texte: string;
  libelle: string;
  envoi?: boolean;
  danger?: boolean;
  onConfirmer: () => void;
  onAnnuler: () => void;
  testId?: string;
  // Le groupe prend la question pour nom (aria-labelledby) plutôt que le geste.
  nommeeParLaQuestion?: boolean;
  libelleRetour?: string;
}) {
  const geste = useRef<HTMLButtonElement>(null);
  const question = useId();
  useEffect(() => geste.current?.focus(), []);
  return (
    <div
      role="group"
      aria-label={nommeeParLaQuestion ? undefined : libelle}
      aria-labelledby={nommeeParLaQuestion ? question : undefined}
      data-testid={testId}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onAnnuler();
        }
      }}
      className="flex max-w-md flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/80 p-3 text-left"
    >
      <p id={question} className="m-0 break-words text-sm font-normal normal-case tracking-normal text-encre [overflow-wrap:anywhere]">
        {texte}
      </p>
      <div className="flex flex-wrap gap-2">
        <button
          ref={geste}
          type="button"
          aria-disabled={envoi || undefined}
          onClick={() => {
            if (!envoi) onConfirmer();
          }}
          className={`${base} aria-disabled:opacity-60 ${danger ? "border-2 border-alerte bg-white text-alerte" : "bg-encre text-white"}`}
        >
          {envoi ? "En cours…" : libelle}
        </button>
        <button type="button" onClick={onAnnuler} className={`${base} border border-encre/20 text-encre`}>
          {libelleRetour}
        </button>
      </div>
    </div>
  );
}
