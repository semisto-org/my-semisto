import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router";
import type { UseQueryResult } from "@tanstack/react-query";
import { ApiError } from "../../../api/client";
import type { Onglet } from "../../../api/academy";
import type { Identite } from "../../../api/academyAnnuaire";
import { useMe } from "../../../api/me";
import { plageCourte } from "../../../lib/dates";

// Le cadre commun des quatre listes de l'Annuaire (v1 `academio/_header` +
// `_nav`) : fil d'Ariane « Academy › Annuaire », le titre « Academy », les
// onglets de la lentille et les sous-onglets de l'Annuaire. Pas de texte
// d'intro (v1, 2026-10-28). Plus les cellules partagées des listes : l'identité
// d'un contact (`_identity`), ses indicateurs (`_indicators`), la pagination.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold no-underline ${focus}`;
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

type Donnees = { onglets: Onglet[]; sous_onglets: Onglet[] };

export function Cadre<T extends Donnees>({
  sousOnglet,
  lentille,
  requete,
  actions,
  children,
}: {
  sousOnglet: "participants" | "facilitators" | "venues" | "directory";
  lentille: boolean | null;
  requete: UseQueryResult<T>;
  actions?: (donnees: T) => ReactNode;
  children: (donnees: T) => ReactNode;
}) {
  const titre = useRef<HTMLHeadingElement>(null);
  const refuse = lentille === false || (requete.error instanceof ApiError && requete.error.status === 403);
  const donnees = requete.data;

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
            <span aria-current="page">Annuaire</span>
          </li>
        </ol>
      </nav>

      <header className="flex flex-wrap items-end justify-between gap-4">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight focus:outline-none" style={{ color: ACCENT }}>
          Academy
        </h1>
        {donnees && !refuse && actions && <div className="flex flex-wrap items-center gap-2">{actions(donnees)}</div>}
      </header>

      {refuse ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
        </div>
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de l'Annuaire…
        </p>
      ) : requete.isError && !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger l'Annuaire.</p>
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
          <Onglets onglets={donnees.onglets} sous={donnees.sous_onglets} sousOnglet={sousOnglet} />
          {children(donnees)}
        </>
      ) : null}
    </div>
  );
}

function Onglets({ onglets, sous, sousOnglet }: { onglets: Onglet[]; sous: Onglet[]; sousOnglet: string }) {
  const ligne = (liste: Onglet[], actifCle: string, petit: boolean) =>
    liste.map((o) => {
      const actif = o.cle === actifCle;
      return (
        <li key={o.cle} className="flex-none">
          <Lien
            url={o.url}
            aria-current={actif ? "page" : undefined}
            className={`inline-flex min-h-11 items-center whitespace-nowrap rounded-full px-3 no-underline ${focus} ${
              petit ? "text-sm" : "text-[15px]"
            } ${actif ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-loam-900/5"}`}
          >
            {o.libelle}
          </Lien>
        </li>
      );
    });
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <nav aria-label="Sections de l'Academy" className="-mx-1 overflow-x-auto px-1">
        <ul className="m-0 flex list-none gap-1 p-0">{ligne(onglets, "contacts", false)}</ul>
      </nav>
      <nav aria-label="Annuaire" className="-mx-1 overflow-x-auto px-1">
        <ul className="m-0 flex list-none gap-1 border-t border-encre/10 p-0 pt-1">{ligne(sous, sousOnglet, true)}</ul>
      </nav>
    </div>
  );
}

// ── Cellules partagées ─────────────────────────────────────────────────────

export const pluriel = (n: number, un: string, plusieurs: string, zero?: string) => (n === 0 && zero ? zero : `${n} ${n > 1 ? plusieurs : un}`);

// « 60,00 € », comme `eur_cents` en v1.
export const euros = (cents: number) =>
  new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR", minimumFractionDigits: 2 }).format(cents / 100);

// La cellule « Contact » : pastille (personne ou organisation), nom qui mène à
// la fiche (v2), e-mail ou téléphone en dessous.
// `action`: an optional control shown right after the name (the contact list
// puts its « Aperçu » button there on phones).
export function CelluleContact({ contact, action }: { contact: Identite; action?: ReactNode }) {
  return (
    <td className="px-3 py-2 align-top">
      <div className="flex items-center gap-3">
        <span
          aria-hidden="true"
          className={`flex h-9 w-9 flex-none items-center justify-center rounded-xl text-xs font-bold text-white ${contact.organisation ? "bg-humus-600" : "bg-encre"}`}
        >
          {contact.initiales}
        </span>
        <span className="min-w-0">
          <Lien url={contact.url} data-testid="contact-nom" className={`flex min-h-11 items-end break-words font-bold text-encre no-underline hover:underline ${focus}`}>
            {contact.nom}
          </Lien>
          {contact.ligne && <span className="block break-all text-xs text-texte-discret">{contact.ligne}</span>}
        </span>
        {action}
      </div>
    </td>
  );
}

// Membre de l'ASBL, et le jour de la dernière visite sur My Semisto.
export function CellulesIndicateurs({ membre, visite }: { membre: boolean; visite: string | null }) {
  return (
    <>
      <td className="px-3 py-2 align-top" data-testid="contact-asbl">
        {membre ? (
          <span className="inline-flex items-center gap-1.5 rounded-full border border-lichen-200 bg-lichen-100 px-2.5 py-0.5 text-xs font-semibold text-lichen-700">
            <span aria-hidden="true" className="h-1.5 w-1.5 rounded-full bg-lichen-700" />
            Membre
          </span>
        ) : (
          <span className="text-xs text-texte-discret">Non</span>
        )}
      </td>
      <td className="whitespace-nowrap px-3 py-2 align-top text-xs" data-testid="contact-my-semisto">
        {visite ? <span className="text-encre-douce">{plageCourte(visite, null)}</span> : <span className="text-texte-discret">Jamais connecté·e</span>}
      </td>
    </>
  );
}

// La prochaine session (nom et dates), ou « Aucune à venir ».
export function CelluleProchaine({ prochaine, testId }: { prochaine: { nom: string; url: string; du: string | null; au: string | null } | null; testId: string }) {
  return (
    <td className="px-3 py-2 align-top" data-testid={testId}>
      {prochaine ? (
        <>
          <Lien url={prochaine.url} className={`flex min-h-11 items-end font-medium text-encre no-underline hover:underline ${focus}`}>
            {prochaine.nom}
          </Lien>
          <span className="block text-xs text-texte-discret">{plageCourte(prochaine.du, prochaine.au) ?? "date à fixer"}</span>
        </>
      ) : (
        <span className="text-xs text-texte-discret">Aucune à venir</span>
      )}
    </td>
  );
}

export const decompte = (aVenir: number, passees: number) =>
  `${pluriel(aVenir, "à venir", "à venir", "rien à venir")} · ${pluriel(passees, "passée", "passées", "aucune passée")}`;

// Le tableau d'une liste : il défile DANS son cadre quand l'écran est étroit
// (jamais la page), et ce cadre se fait défiler au clavier.
// `tri` pose `aria-sort` sur un en-tête qui trie la liste.
export function Tableau({
  nom,
  testId,
  entetes,
  children,
}: {
  nom: string;
  testId: string;
  entetes: { libelle: ReactNode; droite?: boolean; tri?: "ascending" | "descending" | "none" }[];
  children: ReactNode;
}) {
  return (
    <div role="region" aria-label={nom} tabIndex={0} data-pagination-cible className={`${carte} relative min-w-0 overflow-x-auto ${focus}`}>
      <table className="w-full min-w-[40rem] border-collapse text-sm" data-testid={testId}>
        <caption className="sr-only">{nom}</caption>
        <thead>
          <tr className="border-b border-encre/10 text-left text-xs font-semibold uppercase tracking-wide text-texte-discret">
            {entetes.map((e, i) => (
              <th key={i} scope="col" aria-sort={e.tri} className={`px-3 py-2 ${e.droite ? "text-right" : ""}`}>
                {e.libelle}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>{children}</tbody>
      </table>
    </div>
  );
}

export const ligneTableau = "border-b border-loam-900/5 last:border-0";

export function Vide({ titre, texte }: { titre: string; texte: string }) {
  return (
    <div className={`${carte} p-6`}>
      <h2 className="m-0 text-lg font-black text-encre">{titre}</h2>
      <p className="mb-0 mt-2 text-encre-douce">{texte}</p>
    </div>
  );
}

// Précédent · Page 2 / 5 · Suivant, en gardant les filtres. Les deux gestes
// restent en place aux extrémités (inertes, `aria-disabled`) ; après un
// changement de page, une fois la page lue, le focus va au tableau et
// « Page N sur M » s'annonce : il ne tombe jamais sur la page.
export function Pagination({ page, pages }: { page: number; pages: number }) {
  const [params] = useSearchParams();
  const [demandee, setDemandee] = useState<number | null>(null);
  const [annonce, setAnnonce] = useState("");
  const nav = useRef<HTMLElement>(null);
  useEffect(() => {
    if (demandee === null || page !== demandee) return;
    setDemandee(null);
    setAnnonce(`Page ${page} sur ${pages}`);
    const cible = nav.current?.parentElement?.querySelector<HTMLElement>("[data-pagination-cible]");
    cible?.focus();
  }, [demandee, page, pages]);
  if (pages <= 1) return null;
  const vers = (n: number) => {
    const p = new URLSearchParams(params);
    if (n > 1) p.set("page", String(n));
    else p.delete("page");
    const s = p.toString();
    return s ? `?${s}` : "?";
  };
  const lien = `${bouton} border border-encre/20 text-encre`;
  const geste = (n: number, libelle: string, rel: string, possible: boolean) =>
    possible ? (
      <Link to={vers(n)} rel={rel} className={lien} onClick={() => setDemandee(n)}>
        {libelle}
      </Link>
    ) : (
      <span aria-disabled="true" className={`${lien} cursor-default opacity-50`}>
        {libelle}
      </span>
    );
  return (
    <nav ref={nav} aria-label="Pagination" className="flex flex-wrap items-center justify-center gap-2 text-sm">
      {geste(page - 1, "Précédent", "prev", page > 1)}
      <span className="text-encre-douce">
        Page {page} / {pages}
      </span>
      {geste(page + 1, "Suivant", "next", page < pages)}
      <span role="status" className="sr-only" data-testid="pagination-annonce">
        {annonce}
      </span>
    </nav>
  );
}
