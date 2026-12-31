import { useRef } from "react";

// L'échec d'un premier chargement, et son « Réessayer », pour tout écran v2
// (même règle que l'échec de « La totale », pages/All.tsx).
//
// L'écran le choisit sur `errorUpdateCount > 0 && !data`, AVANT `isPending` :
// TanStack v5 remet le statut à « pending » quand une requête sans données
// repart, si bien qu'un échec choisi sur `isError` disparaîtrait sous le doigt
// pendant le nouvel essai et emporterait le focus. Ici le bouton reste monté
// (aria-disabled plutôt que disabled) et dit qu'il travaille ; un nouvel échec
// redit l'alerte (le paragraphe `role="alert"`, clé sur le nombre d'échecs,
// est remonté ; le bouton n'y est pas, ses libellés ne sont pas lus) et le
// focus reste sur le bouton.
export type RemindableQuery = { refetch: () => Promise<unknown>; isFetching: boolean; errorUpdateCount: number };

export const initialFailure = (query: { errorUpdateCount: number; data: unknown }) => query.errorUpdateCount > 0 && query.data === undefined;

export function Failure({ what: what, query, testId }: { what: string; query: RemindableQuery; testId?: string }) {
  const button = useRef<HTMLButtonElement>(null);
  const inProgress = query.isFetching;
  const remind = () => {
    if (inProgress) return;
    void query.refetch().then(() => button.current?.focus());
  };
  return (
    <div className="flex flex-wrap items-center gap-3" data-testid={testId}>
      <p key={query.errorUpdateCount} role="alert" className="m-0">
        Impossible de charger {what}.
      </p>
      <button
        ref={button}
        type="button"
        onClick={remind}
        aria-disabled={inProgress || undefined}
        className="inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-[15px] font-bold text-white focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-60"
      >
        {inProgress ? "Nouvel essai…" : "Réessayer"}
      </button>
    </div>
  );
}
