import { useRef, type ReactNode, type RefObject } from "react";
import { Link } from "react-router";
import type { Tab } from "../../../api/academy";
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
export const card = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
export const button = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;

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

type State<T> = { data: T | undefined; isError: boolean; error: unknown; refetch: () => Promise<unknown> };
type Thread = { libelle: string; to?: string };

export function ChromeLens<T extends { onglets: Tab[]; sous_onglets?: Tab[] }>({
  onglet: tab,
  subtab,
  fil: thread,
  query,
  load,
  echec: failure,
  actions,
  titre: externalTitle,
  notFound,
  children,
}: {
  onglet: string;
  subtab?: string;
  /** Crumbs after « Academy ». A single current crumb is the section root and is omitted. */
  fil: Thread[];
  query: (active: boolean) => State<T>;
  load: string;
  echec: string;
  actions?: (data: T) => ReactNode;
  titre?: RefObject<HTMLHeadingElement | null>;
  // Une page d'un seul objet : ce qu'elle dit quand l'API répond 404.
  notFound?: string;
  children: (data: T) => ReactNode;
}) {
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const state = query(lens === true);
  const internalTitle = useRef<HTMLHeadingElement>(null);
  const title = externalTitle ?? internalTitle;
  const refuse = lens === false || (state.error instanceof ApiError && state.error.status === 403);
  const absent = notFound !== undefined && state.error instanceof ApiError && state.error.status === 404;
  // « Academy › Tâches » only repeats the tab. A longer trail (a fiche, Réglages › Lieux) stays.
  const sectionRoot = thread.length <= 1;

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6 pb-10">
      {sectionRoot ? null : <Breadcrumb items={[{ libelle: "Academy", to: "/academy" }, ...thread]} />}

      <header className="flex flex-wrap items-end justify-between gap-4">
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight focus:outline-none">
          Academy
        </h1>
        {state.data && actions && <div data-page-actions="" className="flex flex-wrap items-center gap-2">{actions(state.data)}</div>}
      </header>

      {refuse ? (
        <div role="alert" className={`${card} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
        </div>
      ) : absent ? (
        <div role="alert" className={`${card} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Introuvable</h2>
          <p className="mb-0 mt-2 text-encre-douce">{notFound}</p>
        </div>
      ) : state.data ? (
        <>
          <Tabs onglets={state.data.onglets} onglet={tab} under={state.data.sous_onglets} subtab={subtab} />
          {children(state.data)}
        </>
      ) : state.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">{failure}</p>
          <button
            type="button"
            onClick={() => {
              void state.refetch().then(() => title.current?.focus());
            }}
            className={`${button} bg-encre text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          {load}
        </p>
      )}
    </div>
  );
}

function Tabs({ onglets: tabs, onglet: tab, under, subtab }: { onglets: Tab[]; onglet: string; under?: Tab[]; subtab?: string }) {
  const to = (list: Tab[], key: string | undefined) =>
    list.map((o) => ({ key: o.cle, label: o.libelle, url: o.url, current: o.cle === key }));
  const sectionName = tabs.find((o) => o.cle === tab)?.libelle ?? "";
  return (
    <StackedSectionTabs
      primary={{ label: "Sections de l'Academy", items: to(tabs, tab) }}
      secondary={under && under.length > 0 ? { label: sectionName, items: to(under, subtab) } : undefined}
    />
  );
}
