import { useRef } from "react";

// L'échec d'un premier chargement, et son « Réessayer », pour tout écran v2
// (même règle que l'échec de « La totale », pages/Tout.tsx).
//
// L'écran le choisit sur `errorUpdateCount > 0 && !data`, AVANT `isPending` :
// TanStack v5 remet le statut à « pending » quand une requête sans données
// repart, si bien qu'un échec choisi sur `isError` disparaîtrait sous le doigt
// pendant le nouvel essai et emporterait le focus. Ici le bouton reste monté
// (aria-disabled plutôt que disabled) et dit qu'il travaille ; un nouvel échec
// redit l'alerte (le paragraphe `role="alert"`, clé sur le nombre d'échecs,
// est remonté ; le bouton n'y est pas, ses libellés ne sont pas lus) et le
// focus reste sur le bouton.
export type RequeteRelancable = { refetch: () => Promise<unknown>; isFetching: boolean; errorUpdateCount: number };

export const echecInitial = (requete: { errorUpdateCount: number; data: unknown }) => requete.errorUpdateCount > 0 && requete.data === undefined;

export function Echec({ quoi, requete, testId }: { quoi: string; requete: RequeteRelancable; testId?: string }) {
  const bouton = useRef<HTMLButtonElement>(null);
  const enCours = requete.isFetching;
  const relancer = () => {
    if (enCours) return;
    void requete.refetch().then(() => bouton.current?.focus());
  };
  return (
    <div className="flex flex-wrap items-center gap-3" data-testid={testId}>
      <p key={requete.errorUpdateCount} role="alert" className="m-0">
        Impossible de charger {quoi}.
      </p>
      <button
        ref={bouton}
        type="button"
        onClick={relancer}
        aria-disabled={enCours || undefined}
        className="inline-flex min-h-11 items-center rounded-lg bg-brand-600 px-4 text-[15px] font-bold text-white focus-visible:outline-2 focus-visible:outline-brand-600 aria-disabled:opacity-60"
      >
        {enCours ? "Nouvel essai…" : "Réessayer"}
      </button>
    </div>
  );
}
