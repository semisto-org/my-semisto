import { useCallback, useEffect, useRef, useState, type RefObject } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { Echec, type RequeteRelancable } from "../../ui/Echec";

// Ce que partagent les écrans des carnets (proposer, sujets demandés, atelier) :
// les boutons, le retour vers la liste et ce qu'on dit quand l'écran est fermé.

const pilule =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full border px-4 text-sm font-semibold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 aria-disabled:opacity-60";
export const pilulePleine = `${pilule} border-brand-600 bg-brand-600 text-white hover:bg-brand-700`;
export const piluleClaire = `${pilule} border-loam-200 bg-white text-loam-700 hover:border-brand-600 hover:text-brand-700`;
export const piluleFeuille = `${pilule} border-feuille-600 bg-feuille-600 text-white hover:bg-feuille-700`;
export const lienDiscret =
  "inline-flex min-h-11 items-center px-2 text-sm font-medium text-loam-600 hover:text-danger-700 focus-visible:outline-2 focus-visible:outline-brand-600";
export const champ =
  "block min-h-11 w-full rounded-xl border border-loam-200 bg-white px-3 py-2 text-loam-900 focus-visible:outline-2 focus-visible:outline-brand-600 aria-[invalid=true]:border-danger-700";
export const erreurDeChamp = "m-0 mt-1 text-sm font-semibold text-danger-700";
export const carte = "min-w-0 rounded-2xl border border-loam-900/10 bg-white p-5";

// Donner le focus à un élément qui vient d'apparaître (une alerte, un bouton
// revenu après une confirmation) : la demande se pose, le rendu monte
// l'élément, puis l'effet le focalise. Un `requestAnimationFrame` passait
// parfois avant le rendu et laissait le focus sur la page.
export function useFocusApresRendu<K extends string>() {
  const refs = useRef<Partial<Record<K, HTMLElement | null>>>({});
  const [demande, setDemande] = useState<{ cle: K; n: number } | null>(null);
  useEffect(() => {
    if (demande) refs.current[demande.cle]?.focus();
  }, [demande]);
  const focaliser = useCallback((cle: K) => setDemande((d) => ({ cle, n: (d?.n ?? 0) + 1 })), []);
  const lier = useCallback(
    (cle: K) => (el: HTMLElement | null) => {
      refs.current[cle] = el;
    },
    [],
  );
  return { lier, focaliser, refs };
}

export function RetourAuxCarnets() {
  return (
    <Link
      to="/member/notebooks"
      className="inline-flex min-h-11 items-center gap-1.5 text-sm font-medium text-loam-600 hover:text-brand-700 focus-visible:outline-2 focus-visible:outline-brand-600"
    >
      <span aria-hidden="true">‹</span> Tous les carnets
    </Link>
  );
}

export function TitreDeCarnets({ titre, h1, intro }: { titre: string; h1: RefObject<HTMLHeadingElement | null>; intro?: string }) {
  return (
    <header className="mt-2 flex flex-col gap-1">
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
        {titre}
      </h1>
      {intro && <p className="m-0 text-loam-700">{intro}</p>}
    </header>
  );
}

// L'écran ne s'ouvre pas : sans fiche membre, hors de l'association, hors de
// l'équipe éditoriale (l'atelier), ou une panne. L'écran la choisit sur
// `echecInitial(requete)` : le « Réessayer » d'`ui/Echec` reste monté pendant
// le nouvel essai, le focus avec lui.
export function CarnetsFermes({ requete, quoi }: { requete: RequeteRelancable & { error: unknown }; quoi: string }) {
  const refus = requete.error instanceof ApiError ? requete.error : null;
  if (refus?.status === 404 && refus.code === "no_member")
    return <p className={`${carte} m-0 text-loam-700`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>;
  if (refus?.code === "not_a_member")
    return (
      <p className={`${carte} m-0 text-loam-700`} data-testid="carnets-reserve">
        Les carnets sont réservés aux membres de l'association.
      </p>
    );
  if (refus?.code === "not_in_team")
    return (
      <p className={`${carte} m-0 text-loam-700`} data-testid="carnets-hors-equipe">
        L'atelier est réservé à l'équipe éditoriale des carnets : les relecteurs, le graphiste et les admins du hub.
      </p>
    );
  return <Echec quoi={quoi} requete={requete} testId="carnets-echec" />;
}
