import { useEffect, useRef, type ReactNode, type RefObject } from "react";
import { Link } from "react-router";
import type { Onglet } from "../../../api/academy";
import { ApiError } from "../../../api/client";
import { useMe } from "../../../api/me";

// Le chrome d'un onglet de la lentille Academy, d'après l'en-tête v1
// `academio/_header` : le fil d'Ariane « Academy › rubrique », le titre
// « Academy » (et ses actions), les onglets de la lentille, puis les
// sous-onglets de la rubrique quand elle en a. Pas de texte d'intro (v1,
// 2026-10-28). Sans la lentille, ni requête ni écran.

export const focus = "focus-visible:outline-2 focus-visible:outline-brand-600";
export const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
export const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold no-underline ${focus}`;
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

type Etat<T> = { data: T | undefined; isError: boolean; error: unknown; refetch: () => Promise<unknown> };

export function ChromeLentille<T extends { onglets: Onglet[]; sous_onglets?: Onglet[] }>({
  onglet,
  sousOnglet,
  rubrique,
  requete,
  charger,
  echec,
  actions,
  titre: titreExterne,
  introuvable,
  children,
}: {
  onglet: string;
  sousOnglet?: string;
  rubrique: ReactNode;
  requete: (active: boolean) => Etat<T>;
  charger: string;
  echec: string;
  actions?: (donnees: T) => ReactNode;
  titre?: RefObject<HTMLHeadingElement | null>;
  // Une page d'un seul objet : ce qu'elle dit quand l'API répond 404.
  introuvable?: string;
  children: (donnees: T) => ReactNode;
}) {
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const etat = requete(lentille === true);
  const titreInterne = useRef<HTMLHeadingElement>(null);
  const titre = titreExterne ?? titreInterne;
  const refuse = lentille === false || (etat.error instanceof ApiError && etat.error.status === 403);
  const absent = introuvable !== undefined && etat.error instanceof ApiError && etat.error.status === 404;

  return (
    <div className="flex min-w-0 max-w-[1280px] flex-col gap-6 pb-10">
      <nav aria-label="Fil d'Ariane" className="text-sm text-loam-600">
        <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
          <li>
            <Link to="/academy" className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
              Academy
            </Link>
          </li>
          {rubrique}
        </ol>
      </nav>

      <header className="flex flex-wrap items-end justify-between gap-4">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight focus:outline-none" style={{ color: ACCENT }}>
          Academy
        </h1>
        {etat.data && actions && <div className="flex flex-wrap items-center gap-2">{actions(etat.data)}</div>}
      </header>

      {refuse ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-brand-800">Accès réservé</h2>
          <p className="mb-0 mt-2 text-loam-700">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
        </div>
      ) : absent ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-brand-800">Introuvable</h2>
          <p className="mb-0 mt-2 text-loam-700">{introuvable}</p>
        </div>
      ) : etat.data ? (
        <>
          <Onglets onglets={etat.data.onglets} onglet={onglet} sous={etat.data.sous_onglets} sousOnglet={sousOnglet} />
          {children(etat.data)}
        </>
      ) : etat.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">{echec}</p>
          <button
            type="button"
            onClick={() => {
              void etat.refetch().then(() => titre.current?.focus());
            }}
            className={`${bouton} bg-brand-600 text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="m-0 text-loam-600">
          {charger}
        </p>
      )}
    </div>
  );
}

// Un maillon du fil d'Ariane après « Academy ». Le dernier porte aria-current.
export function Maillon({ children, url, courant = false }: { children: ReactNode; url?: string; courant?: boolean }) {
  return (
    <>
      <li aria-hidden="true">›</li>
      <li className="min-w-0 [overflow-wrap:anywhere]">
        {url && !courant ? (
          <Lien url={url} className={`inline-flex min-h-11 min-w-11 items-center justify-center font-bold text-brand-700 underline ${focus}`}>
            {children}
          </Lien>
        ) : (
          <span aria-current={courant ? "page" : undefined}>{children}</span>
        )}
      </li>
    </>
  );
}

function Onglets({ onglets, onglet, sous, sousOnglet }: { onglets: Onglet[]; onglet: string; sous?: Onglet[]; sousOnglet?: string }) {
  const ligne = (liste: Onglet[], actif: string | undefined, petit: boolean) =>
    liste.map((o) => {
      const courant = o.cle === actif;
      return (
        <li key={o.cle} className="flex-none">
          <Lien
            url={o.url}
            aria-current={courant ? "page" : undefined}
            className={`inline-flex min-h-11 items-center whitespace-nowrap rounded-full px-3 no-underline ${focus} ${
              petit ? "text-sm" : "text-[15px]"
            } ${courant ? "bg-encre font-bold text-white" : "text-loam-700 hover:bg-loam-900/5"}`}
          >
            {o.libelle}
          </Lien>
        </li>
      );
    });
  // À l'étroit, l'onglet courant peut être hors de vue : on fait défiler la
  // barre jusqu'à lui, sans bouger la page.
  const barre = useRef<HTMLElement>(null);
  useEffect(() => {
    const nav = barre.current;
    const courant = nav?.querySelector<HTMLElement>('[aria-current="page"]');
    if (nav && courant && courant.offsetLeft + courant.offsetWidth > nav.clientWidth) nav.scrollLeft = courant.offsetLeft - 8;
  }, []);
  const nomRubrique = onglets.find((o) => o.cle === onglet)?.libelle ?? "";
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <nav ref={barre} aria-label="Sections de l'Academy" className="relative -mx-1 scroll-px-4 overflow-x-auto px-1">
        <ul className="m-0 flex list-none gap-1 p-0">{ligne(onglets, onglet, false)}</ul>
      </nav>
      {sous && sous.length > 0 && (
        <nav aria-label={nomRubrique} className="-mx-1 scroll-px-4 overflow-x-auto px-1">
          <ul className="m-0 flex list-none gap-1 border-t border-loam-900/10 p-0 pt-1">{ligne(sous, sousOnglet, true)}</ul>
        </nav>
      )}
    </div>
  );
}
