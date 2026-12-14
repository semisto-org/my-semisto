import { useRef, type ReactNode } from "react";
import { Link, useLocation } from "react-router";
import type { UseQueryResult } from "@tanstack/react-query";
import { ApiError } from "../../api/client";
import type { Onglet } from "../../api/academy";
import { useMe } from "../../api/me";

// Le cadre d'un onglet de l'Academy (v1 `academio/_header` + `_nav`) : fil
// d'Ariane « Academy › rubrique », le titre « Academy », les gestes de l'en-tête,
// les onglets de la lentille et, s'il y a lieu, les sous-onglets. Pas de texte
// d'intro (v1, 2026-10-28). Il dit aussi l'accès réservé, le chargement et
// l'échec, comme l'accueil « Activités ».

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold no-underline ${focus}`;
// The create gesture (DESIGN.md, Button variant="create"): action green, 8 px radius, not the pill.
export const boutonCreer = `inline-flex min-h-11 items-center justify-center rounded-icone bg-vert-action px-4 text-[15px] font-bold text-white no-underline hover:bg-vert-action-fort ${focus}`;
export const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const ACCENT = "var(--color-pole-academy)";

// Un lien de l'API : l'écran v2 par le routeur, l'écran v1 par un rechargement.
export function Lien({ url, className, children, ...reste }: { url: string; className?: string; children: ReactNode } & Record<string, unknown>) {
  if (url.startsWith("/app/")) {
    return (
      <Link to={url.slice(4) || "/"} className={className} {...reste}>
        {children}
      </Link>
    );
  }
  return (
    <a href={url} className={className} {...reste}>
      {children}
    </a>
  );
}

// Sans la lentille, ni requête ni écran (le serveur refuserait de toute façon).
export function useLentille() {
  const me = useMe();
  return me.data ? me.data.grants.includes("academio") : null;
}

type Donnees = { onglets: Onglet[]; sous_onglets?: Onglet[] };

export function CadreAcademy<T extends Donnees>({
  rubrique,
  onglet,
  sousOnglet,
  lentille,
  requete,
  actions,
  children,
}: {
  rubrique: string;
  onglet: string;
  sousOnglet?: string;
  lentille: boolean | null;
  requete: UseQueryResult<T>;
  actions?: (donnees: T) => ReactNode;
  children: (donnees: T) => ReactNode;
}) {
  const titre = useRef<HTMLHeadingElement>(null);
  const refuse = lentille === false || (requete.error instanceof ApiError && requete.error.status === 403);
  const donnees = requete.data;
  // Retour d'une fiche (idée, code promo) : ce qui vient de se passer, annoncé aux lecteurs d'écran.
  const annonce = (useLocation().state as { annonce?: string } | null)?.annonce;

  return (
    <div className="flex min-w-0 max-w-[1280px] flex-col gap-6">
      <nav aria-label="Fil d'Ariane" className="text-sm text-texte-discret">
        <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
          <li>
            <Link to="/academy" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
              Academy
            </Link>
          </li>
          <li aria-hidden="true">›</li>
          <li>
            <span aria-current="page">{rubrique}</span>
          </li>
        </ol>
      </nav>

      <header className="flex flex-wrap items-end justify-between gap-4">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight focus:outline-none" style={{ color: ACCENT }}>
          Academy
        </h1>
        {donnees && !refuse && actions && <div className="flex flex-wrap items-center gap-2">{actions(donnees)}</div>}
      </header>

      {annonce && (
        <p role="status" className="m-0 rounded-lg bg-tuile-lavande px-3 py-2 text-sm font-bold text-encre" data-testid="annonce">
          {annonce}
        </p>
      )}

      {refuse ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
        </div>
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : requete.isError && !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger cette page.</p>
          <button
            type="button"
            onClick={() => {
              void requete.refetch().then(() => titre.current?.focus());
            }}
            className={`${bouton} bg-encre text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : donnees ? (
        <>
          <Onglets onglets={donnees.onglets} actif={onglet} sous={donnees.sous_onglets} sousActif={sousOnglet} rubrique={rubrique} />
          {children(donnees)}
        </>
      ) : null}
    </div>
  );
}

function Onglets({ onglets, actif, sous, sousActif, rubrique }: { onglets: Onglet[]; actif: string; sous?: Onglet[]; sousActif?: string; rubrique: string }) {
  const ligne = (liste: Onglet[], cle: string | undefined, petit: boolean) =>
    liste.map((o) => {
      const courant = o.cle === cle;
      return (
        <li key={o.cle} className="flex-none">
          <Lien
            url={o.url}
            aria-current={courant ? "page" : undefined}
            className={`inline-flex min-h-11 items-center whitespace-nowrap rounded-full px-3 no-underline ${focus} ${
              petit ? "text-sm" : "text-[15px]"
            } ${courant ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"}`}
          >
            {o.libelle}
          </Lien>
        </li>
      );
    });
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <nav aria-label="Sections de l'Academy" className="-mx-1 overflow-x-auto px-1">
        <ul className="m-0 flex list-none gap-1 p-0">{ligne(onglets, actif, false)}</ul>
      </nav>
      {sous && sous.length > 0 && (
        <nav aria-label={rubrique} className="-mx-1 overflow-x-auto px-1">
          <ul className="m-0 flex list-none gap-1 border-t border-encre/10 p-0 pt-1">{ligne(sous, sousActif, true)}</ul>
        </nav>
      )}
    </div>
  );
}
