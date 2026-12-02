import { useEffect, useRef, type ReactNode } from "react";
import { Link } from "react-router";
import type { Onglet } from "../../../api/academy";
import { ApiError } from "../../../api/client";
import { useMe } from "../../../api/me";

// Le chrome commun des deux sous-onglets du Reporting de l'Academy (Finances,
// Remplissage), d'après l'en-tête v1 `academio/_header` : le fil d'Ariane
// « Academy › Reporting », le titre « Academy », les onglets de la lentille puis
// les sous-onglets du Reporting. Pas de texte d'intro (v1, 2026-10-28).

export const focus = "focus-visible:outline-2 focus-visible:outline-brand-600";
export const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold no-underline ${focus}`;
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

// « 1 234,56 € », « −40,00 € » : l'écriture de la v1 (`eur_cents`), avec le vrai
// signe moins (U+2212), que les lecteurs d'écran lisent « moins ».
export function euros(cents: number): string {
  const signe = cents < 0 ? "\u2212" : "";
  const abs = Math.abs(Math.round(cents));
  const entiers = Math.floor(abs / 100)
    .toString()
    .replace(/\B(?=(\d{3})+(?!\d))/g, " ");
  return `${signe}${entiers},${String(abs % 100).padStart(2, "0")} €`;
}

// « 46 % », avec l'espace fine insécable de la typographie française.
export const taux = (valeur: number) => `${Math.round(valeur * 100)}\u202f%`;

// Un taux qui n'existe pas (aucune place déclarée, aucune séance évaluable) : un
// tiret à l'œil, « non calculable » à l'oreille.
export function SansTaux() {
  return (
    <span className="text-loam-400">
      <span aria-hidden="true">–</span>
      <span className="sr-only">non calculable</span>
    </span>
  );
}

export const pluriel = (n: number, un: string, plusieurs: string) => (n > 1 ? plusieurs : un);

// Zéro est NEUTRE (v1 `finance_amount_class`, `finance_net_class`) : un montant
// nul peint en vert ou en rouge affirmerait une information qui n'existe pas.
export const teinteMontant = (cents: number, teinte: string) => (cents === 0 ? "text-loam-400" : teinte);
export const teinteSolde = (cents: number) => (cents === 0 ? "text-loam-400" : cents < 0 ? "text-danger-700" : "text-feuille-600");

type Etat<T> = { data: T | undefined; isPending: boolean; isError: boolean; error: unknown; refetch: () => Promise<unknown> };

export function ChromeReporting<T extends { onglets: Onglet[]; sous_onglets: Onglet[] }>({
  sousOnglet,
  requete,
  charger,
  children,
}: {
  sousOnglet: "finances" | "filling";
  requete: (active: boolean) => Etat<T>;
  charger: string;
  children: (donnees: T) => ReactNode;
}) {
  const me = useMe();
  // Sans la lentille, ni requête ni écran (le serveur refuserait de toute façon).
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const etat = requete(lentille === true);
  const titre = useRef<HTMLHeadingElement>(null);
  const refuse = lentille === false || (etat.error instanceof ApiError && etat.error.status === 403);

  return (
    <div className="flex min-w-0 max-w-[1280px] flex-col gap-6">
      <nav aria-label="Fil d'Ariane" className="text-sm text-loam-600">
        <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
          <li>
            <Link to="/academy" className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
              Academy
            </Link>
          </li>
          <li aria-hidden="true">›</li>
          <li>
            <span aria-current="page">Reporting</span>
          </li>
        </ol>
      </nav>

      <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight focus:outline-none" style={{ color: ACCENT }}>
        Academy
      </h1>

      {refuse ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-brand-800">Accès réservé</h2>
          <p className="mb-0 mt-2 text-loam-700">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
        </div>
      ) : etat.data ? (
        <>
          <Onglets onglets={etat.data.onglets} sous={etat.data.sous_onglets} sousOnglet={sousOnglet} />
          {children(etat.data)}
        </>
      ) : etat.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le reporting.</p>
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

function Onglets({ onglets, sous, sousOnglet }: { onglets: Onglet[]; sous: Onglet[]; sousOnglet: string }) {
  const ligne = (liste: Onglet[], actif: string, petit: boolean) =>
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
  // À l'étroit, l'onglet courant (Reporting) est hors de vue : on fait défiler la
  // barre jusqu'à lui, sans bouger la page.
  const barre = useRef<HTMLElement>(null);
  useEffect(() => {
    const nav = barre.current;
    const courant = nav?.querySelector<HTMLElement>('[aria-current="page"]');
    if (nav && courant && courant.offsetLeft + courant.offsetWidth > nav.clientWidth) nav.scrollLeft = courant.offsetLeft - 8;
  }, []);
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <nav ref={barre} aria-label="Sections de l'Academy" className="relative -mx-1 scroll-px-4 overflow-x-auto px-1">
        <ul className="m-0 flex list-none gap-1 p-0">{ligne(onglets, "reporting", false)}</ul>
      </nav>
      <nav aria-label="Reporting" className="-mx-1 scroll-px-4 overflow-x-auto px-1">
        <ul className="m-0 flex list-none gap-1 border-t border-loam-900/10 p-0 pt-1">{ligne(sous, sousOnglet, true)}</ul>
      </nav>
    </div>
  );
}

// Un chiffre de tête : libellé, montant, et une ligne d'aide facultative.
export function Tuile({ libelle, valeur, teinte, aide, alerte = false, testid }: { libelle: string; valeur: ReactNode; teinte: string; aide?: string; alerte?: boolean; testid?: string }) {
  return (
    <div className={`${carte} p-5 ${alerte ? "ring-1 ring-danger-500/40" : ""}`} data-testid={testid}>
      <dt className={`text-xs font-bold uppercase tracking-[0.12em] ${alerte ? "text-danger-700" : "text-loam-600"}`}>{libelle}</dt>
      <dd className={`m-0 mt-1 text-[1.7rem] font-black tabular-nums leading-tight ${teinte}`}>{valeur}</dd>
      {aide && <dd className="m-0 mt-1 text-sm text-loam-600">{aide}</dd>}
    </div>
  );
}

// La pastille d'un type d'activité (sa couleur), décorative : le nom suit.
export function Pastille({ couleur }: { couleur: string | null }) {
  return <span aria-hidden="true" className="inline-block size-2.5 flex-none rounded-full bg-loam-300" style={couleur ? { background: couleur } : undefined} />;
}
