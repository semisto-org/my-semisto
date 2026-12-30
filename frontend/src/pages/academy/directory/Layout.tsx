import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router";
import type { UseQueryResult } from "@tanstack/react-query";
import { ApiError } from "../../../api/client";
import type { Tab } from "../../../api/academy";
import type { Identity } from "../../../api/academyDirectory";
import { useMe } from "../../../api/me";
import { shortRange } from "../../../lib/dates";
import { StackedSectionTabs } from "../../../ui/Navigation";

// Le cadre commun des quatre listes de l'Annuaire (v1 `academio/_header` +
// `_nav`) : le titre « Academy », les onglets de la lentille et les
// sous-onglets de l'Annuaire. Pas de fil d'Ariane (racine de section). Pas de
// texte d'intro (v1, 2026-10-28). Plus les cellules partagées des listes :
// l'identité d'un contact (`_identity`), ses indicateurs (`_indicators`), la pagination.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const button = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
export const card = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";

// Un lien de l'API : l'écran v2 par le routeur, l'écran v1 par un rechargement.
export function AppLink({ url, className, children, ...remainder }: { url: string; className?: string; children: ReactNode } & Record<string, unknown>) {
  if (url.startsWith("/app/")) {
    return (
      <Link to={url.slice(4) || "/"} className={className} {...remainder}>
        {children}
      </Link>
    );
  }
  return (
    <a href={url} className={className} {...remainder}>
      {children}
    </a>
  );
}

// Sans la lentille, ni requête ni écran (le serveur refuserait de toute façon).
export function useLens() {
  const me = useMe();
  return me.data ? me.data.grants.includes("academio") : null;
}

type Data = { onglets: Tab[]; sous_onglets: Tab[] };

export function Frame<T extends Data>({
  subtab,
  lentille: lens,
  query,
  actions,
  phoneHeader,
  children,
}: {
  subtab: "participants" | "facilitators" | "venues" | "directory";
  lentille: boolean | null;
  query: UseQueryResult<T>;
  actions?: (data: T) => ReactNode;
  // A screen with its own header on a phone (the venues): it takes the place of the title and the tabs there.
  phoneHeader?: ReactNode;
  children: (data: T) => ReactNode;
}) {
  const wide = phoneHeader ? "max-md:hidden" : "";
  const title = useRef<HTMLHeadingElement>(null);
  const refuse = lens === false || (query.error instanceof ApiError && query.error.status === 403);
  const data = query.data;

  return (
    <div className={`flex min-w-0 max-w-page flex-col ${phoneHeader ? "gap-3.5 md:gap-6" : "gap-6"}`}>
      {phoneHeader}
      <header className={`flex flex-wrap items-end justify-between gap-4 ${wide}`}>
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight focus:outline-none">
          Academy
        </h1>
        {data && !refuse && actions && <div data-page-actions="" className="flex flex-wrap items-center gap-2">{actions(data)}</div>}
      </header>

      {refuse ? (
        <div role="alert" className={`${card} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
        </div>
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de l'Annuaire…
        </p>
      ) : query.isError && !data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger l'Annuaire.</p>
          <button
            type="button"
            onClick={() => {
              void query.refetch().then(() => title.current?.focus());
            }}
            className={`${button} bg-encre text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : data ? (
        <>
          <div className={wide}>
            <Tabs onglets={data.onglets} under={data.sous_onglets} subtab={subtab} />
          </div>
          {children(data)}
        </>
      ) : null}
    </div>
  );
}

function Tabs({ onglets: tabs, under, subtab }: { onglets: Tab[]; under: Tab[]; subtab: string }) {
  const to = (list: Tab[], key: string) =>
    list.map((o) => ({ key: o.cle, label: o.libelle, url: o.url, current: o.cle === key }));
  return (
    <StackedSectionTabs
      primary={{ label: "Sections de l'Academy", items: to(tabs, "contacts") }}
      secondary={{ label: "Annuaire", items: to(under, subtab) }}
    />
  );
}

// ── Cellules partagées ─────────────────────────────────────────────────────

export const plural = (n: number, a: string, several: string, zero?: string) => (n === 0 && zero ? zero : `${n} ${n > 1 ? several : a}`);

// « 60,00 € », comme `eur_cents` en v1.
export const euros = (cents: number) =>
  new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR", minimumFractionDigits: 2 }).format(cents / 100);

// La cellule « Contact » : nom qui mène à la fiche (v2), e-mail ou téléphone en
// dessous. Pas de pastille d'initiales (Michael, 2026-12-16).
// `action`: an optional control shown right after the name (the contact list
// puts its « Aperçu » button there on phones).
// `avant`: what comes before the name (an organisation's logo).
export function ContactCell({ contact, action, avant: before }: { contact: Identity; action?: ReactNode; avant?: ReactNode }) {
  return (
    <td className="px-3 py-2 align-top">
      <div className="flex items-center gap-3">
        {before}
        <span className="min-w-0">
          <AppLink url={contact.url} data-testid="contact-nom" className={`flex min-h-11 ${contact.ligne ? "items-end" : "items-center"} break-words font-bold text-encre no-underline hover:underline ${focus}`}>
            {contact.nom}
          </AppLink>
          {contact.ligne && <span className="block break-all text-xs text-texte-discret">{contact.ligne}</span>}
        </span>
        {action}
      </div>
    </td>
  );
}

// Membre de l'ASBL, et le jour de la dernière visite sur My Semisto.
export function IndicatorCells({ membre: member, visit }: { membre: boolean; visit: string | null }) {
  return (
    <>
      <td className="px-3 py-2 align-top" data-testid="contact-asbl">
        {member ? (
          <span className="inline-flex items-center gap-1.5 rounded-full border border-ton-succes/20 bg-tuile-pousse px-2.5 py-0.5 text-xs font-semibold text-ton-succes">
            <span aria-hidden="true" className="h-1.5 w-1.5 rounded-full bg-ton-succes" />
            Membre
          </span>
        ) : (
          <span className="text-xs text-texte-discret">Non</span>
        )}
      </td>
      <td className="whitespace-nowrap px-3 py-2 align-top text-xs" data-testid="contact-my-semisto">
        {visit ? <span className="text-encre-douce">{shortRange(visit, null)}</span> : <span className="text-texte-discret">Jamais connecté·e</span>}
      </td>
    </>
  );
}

// La prochaine session (nom et dates), ou « Aucune à venir ».
export function NextCell({ prochaine: next, testId }: { prochaine: { nom: string; url: string; du: string | null; au: string | null } | null; testId: string }) {
  return (
    <td className="px-3 py-2 align-top" data-testid={testId}>
      {next ? (
        <>
          <AppLink url={next.url} className={`flex min-h-11 items-end font-medium text-encre no-underline hover:underline ${focus}`}>
            {next.nom}
          </AppLink>
          <span className="block text-xs text-texte-discret">{shortRange(next.du, next.au) ?? "date à fixer"}</span>
        </>
      ) : (
        <span className="text-xs text-texte-discret">Aucune à venir</span>
      )}
    </td>
  );
}

export const countdown = (upcoming: number, past: number) =>
  `${plural(upcoming, "à venir", "à venir", "rien à venir")} · ${plural(past, "passée", "passées", "aucune passée")}`;

// Le tableau d'une liste : il défile DANS son cadre quand l'écran est étroit
// (jamais la page), et ce cadre se fait défiler au clavier.
// `tri` pose `aria-sort` sur un en-tête qui trie la liste.
export function Table({
  nom: name,
  testId,
  headers,
  children,
}: {
  nom: string;
  testId: string;
  headers: { libelle: ReactNode; right?: boolean; tri?: "ascending" | "descending" | "none" }[];
  children: ReactNode;
}) {
  return (
    <div role="region" aria-label={name} tabIndex={0} data-pagination-target className={`${card} relative min-w-0 overflow-x-auto ${focus}`}>
      <table className="w-full min-w-[40rem] border-collapse text-sm" data-testid={testId}>
        <caption className="sr-only">{name}</caption>
        <thead>
          <tr className="border-b border-encre/10 text-left text-xs font-semibold uppercase tracking-wide text-texte-discret">
            {headers.map((e, i) => (
              <th key={i} scope="col" aria-sort={e.tri} className={`px-3 py-2 ${e.right ? "text-right" : ""}`}>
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

export const tableRow = "border-b border-encre/5 last:border-0";

export function EmptyState({ titre: title, texte: text }: { titre: string; texte: string }) {
  return (
    <div className={`${card} p-6`}>
      <h2 className="m-0 text-lg font-black text-encre">{title}</h2>
      <p className="mb-0 mt-2 text-encre-douce">{text}</p>
    </div>
  );
}

// Précédent · Page 2 / 5 · Suivant, en gardant les filtres. Les deux gestes
// restent en place aux extrémités (inertes, `aria-disabled`) ; après un
// changement de page, une fois la page lue, le focus va au tableau et
// « Page N sur M » s'annonce : il ne tombe jamais sur la page.
export function Pagination({ page, pages }: { page: number; pages: number }) {
  const [params] = useSearchParams();
  const [requested, setRequested] = useState<number | null>(null);
  const [announcement, setAnnouncement] = useState("");
  const nav = useRef<HTMLElement>(null);
  useEffect(() => {
    if (requested === null || page !== requested) return;
    setRequested(null);
    setAnnouncement(`Page ${page} sur ${pages}`);
    const target = nav.current?.parentElement?.querySelector<HTMLElement>("[data-pagination-target]");
    target?.focus();
  }, [requested, page, pages]);
  if (pages <= 1) return null;
  const to = (n: number) => {
    const p = new URLSearchParams(params);
    if (n > 1) p.set("page", String(n));
    else p.delete("page");
    const s = p.toString();
    return s ? `?${s}` : "?";
  };
  const link = `${button} border border-encre/20 text-encre`;
  const action = (n: number, label: string, rel: string, possible: boolean) =>
    possible ? (
      <Link to={to(n)} rel={rel} className={link} onClick={() => setRequested(n)}>
        {label}
      </Link>
    ) : (
      <span aria-disabled="true" className={`${link} cursor-default opacity-50`}>
        {label}
      </span>
    );
  return (
    <nav ref={nav} aria-label="Pagination" className="flex flex-wrap items-center justify-center gap-2 text-sm">
      {action(page - 1, "Précédent", "prev", page > 1)}
      <span className="text-encre-douce">
        Page {page} / {pages}
      </span>
      {action(page + 1, "Suivant", "next", page < pages)}
      <span role="status" className="sr-only" data-testid="pagination-annonce">
        {announcement}
      </span>
    </nav>
  );
}
