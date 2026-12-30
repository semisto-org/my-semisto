import { useCallback, useEffect, useRef, useState, type RefObject } from "react";
import { ApiError } from "../../api/client";
import { Failure, type RemindableQuery } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";

// Ce que partagent les écrans des carnets (proposer, sujets demandés, atelier) :
// les boutons, le retour vers la liste et ce qu'on dit quand l'écran est fermé.

const pillClass =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full border px-4 text-sm font-semibold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune aria-disabled:opacity-60";
export const fullPill = `${pillClass} border-encre bg-encre text-white hover:bg-encre-douce`;
export const lightPill = `${pillClass} border-encre/10 bg-white text-encre-douce hover:border-prune hover:text-encre`;
export const sheetPill = `${pillClass} border-vert-action bg-vert-action text-white hover:bg-vert-action-fort`;
export const subtleLink =
  "inline-flex min-h-11 items-center px-2 text-sm font-medium text-texte-discret hover:text-alerte focus-visible:outline-2 focus-visible:outline-prune";
export const field =
  "block min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 py-2 text-encre focus-visible:outline-2 focus-visible:outline-prune aria-[invalid=true]:border-alerte";
export const fieldError = "m-0 mt-1 text-sm font-semibold text-alerte";
export const card = "min-w-0 rounded-2xl border border-encre/10 bg-white p-5";

// Donner le focus à un élément qui vient d'apparaître (une alerte, un bouton
// revenu après une confirmation) : la demande se pose, le rendu monte
// l'élément, puis l'effet le focalise. Un `requestAnimationFrame` passait
// parfois avant le rendu et laissait le focus sur la page.
export function useFocusAfterRender<K extends string>() {
  const refs = useRef<Partial<Record<K, HTMLElement | null>>>({});
  const [request, setRequest] = useState<{ cle: K; n: number } | null>(null);
  useEffect(() => {
    if (request) refs.current[request.cle]?.focus();
  }, [request]);
  const focus = useCallback((key: K) => setRequest((d) => ({ cle: key, n: (d?.n ?? 0) + 1 })), []);
  const link = useCallback(
    (key: K) => (el: HTMLElement | null) => {
      refs.current[key] = el;
    },
    [],
  );
  return { lier: link, focus, refs };
}

export function NotebookTitle({ titre: title, h1, intro }: { titre: string; h1: RefObject<HTMLHeadingElement | null>; intro?: string }) {
  return (
    <header className="mt-2 flex flex-col gap-1">
      <Breadcrumb items={[{ libelle: "Accueil", to: "/" }, { libelle: "Carnets", to: "/member/notebooks" }, { libelle: title }]} />
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
        {title}
      </h1>
      {intro && <p className="m-0 text-encre-douce">{intro}</p>}
    </header>
  );
}

// L'écran ne s'ouvre pas : sans fiche membre, hors de l'association, hors de
// l'équipe éditoriale (l'atelier), ou une panne. L'écran la choisit sur
// `echecInitial(requete)` : le « Réessayer » d'`ui/Echec` reste monté pendant
// le nouvel essai, le focus avec lui.
export function ClosedNotebooks({ query, quoi: what }: { query: RemindableQuery & { error: unknown }; quoi: string }) {
  const refusal = query.error instanceof ApiError ? query.error : null;
  if (refusal?.status === 404 && refusal.code === "no_member")
    return <p className={`${card} m-0 text-encre-douce`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>;
  if (refusal?.code === "not_a_member")
    return (
      <p className={`${card} m-0 text-encre-douce`} data-testid="carnets-reserve">
        Les carnets sont réservés aux membres de l'association.
      </p>
    );
  if (refusal?.code === "not_in_team")
    return (
      <p className={`${card} m-0 text-encre-douce`} data-testid="carnets-hors-equipe">
        L'atelier est réservé à l'équipe éditoriale des carnets : les relecteurs, le graphiste et les admins du hub.
      </p>
    );
  return <Failure quoi={what} query={query} testId="carnets-echec" />;
}
