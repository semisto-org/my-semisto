import { useRef, type ReactNode, type RefObject } from "react";
import { Link } from "react-router";
import type { Onglet } from "../../../api/academy";
import { ApiError } from "../../../api/client";
import { useMe } from "../../../api/me";
import { Breadcrumb, StackedSectionTabs } from "../../../ui/Navigation";

// Le chrome d'un onglet de la lentille Academy, d'après l'en-tête v1
// `academio/_header` : le titre « Academy » (et ses actions), les onglets de
// la lentille, puis les sous-onglets de la rubrique quand elle en a. Le fil
// d'Ariane n'apparaît que s'il va plus loin que la section (une fiche, Réglages
// › Lieux). Pas de texte d'intro (v1, 2026-10-28). Sans la lentille, ni requête
// ni écran.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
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
type Fil = { libelle: string; to?: string };

export function ChromeLentille<T extends { onglets: Onglet[]; sous_onglets?: Onglet[] }>({
  onglet,
  sousOnglet,
  fil,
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
  /** Crumbs after « Academy ». A single current crumb is the section root and is omitted. */
  fil: Fil[];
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
  // « Academy › Tâches » only repeats the tab. A longer trail (a fiche, Réglages › Lieux) stays.
  const sectionRoot = fil.length <= 1;

  return (
    <div className="flex min-w-0 max-w-[1280px] flex-col gap-6 pb-10">
      {sectionRoot ? null : <Breadcrumb items={[{ libelle: "Academy", to: "/academy" }, ...fil]} />}

      <header className="flex flex-wrap items-end justify-between gap-4">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight focus:outline-none" style={{ color: ACCENT }}>
          Academy
        </h1>
        {etat.data && actions && <div className="flex flex-wrap items-center gap-2">{actions(etat.data)}</div>}
      </header>

      {refuse ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
        </div>
      ) : absent ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Introuvable</h2>
          <p className="mb-0 mt-2 text-encre-douce">{introuvable}</p>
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
            className={`${bouton} bg-encre text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          {charger}
        </p>
      )}
    </div>
  );
}

function Onglets({ onglets, onglet, sous, sousOnglet }: { onglets: Onglet[]; onglet: string; sous?: Onglet[]; sousOnglet?: string }) {
  const vers = (liste: Onglet[], cle: string | undefined) =>
    liste.map((o) => ({ key: o.cle, label: o.libelle, url: o.url, current: o.cle === cle }));
  const nomRubrique = onglets.find((o) => o.cle === onglet)?.libelle ?? "";
  return (
    <StackedSectionTabs
      primary={{ label: "Sections de l'Academy", items: vers(onglets, onglet) }}
      secondary={sous && sous.length > 0 ? { label: nomRubrique, items: vers(sous, sousOnglet) } : undefined}
    />
  );
}
