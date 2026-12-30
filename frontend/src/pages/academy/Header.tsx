import type { ReactNode } from "react";
import { Link } from "react-router";
import type { Tab } from "../../api/academy";
import { Breadcrumb, StackedSectionTabs } from "../../ui/Navigation";

// Les pièces communes aux écrans « Types d'activité » de l'Academy : le fil
// d'Ariane « Academy › rubrique », les onglets de la lentille, et le lien qui
// mène à l'écran v2 par le routeur ou à l'écran v1 par un rechargement.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const button = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
export const card = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
export const ACCENT = "var(--color-pole-academy)";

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

export type Crumb = { libelle: string; to?: string };

export function Ariane({ breadcrumbs }: { breadcrumbs: Crumb[] }) {
  return <Breadcrumb items={breadcrumbs.map((m) => ({ libelle: m.libelle, to: m.to }))} />;
}

// Les onglets de la lentille, « Activités › Types d'activité » actifs.
export function AcademyTabs({ onglets: tabs, under }: { onglets: Tab[]; under: Tab[] }) {
  const to = (list: Tab[], key: string) =>
    list.map((o) => ({ key: o.cle, label: o.libelle, url: o.url, current: o.cle === key }));
  return (
    <StackedSectionTabs
      primary={{ label: "Sections de l'Academy", items: to(tabs, "activities") }}
      secondary={{ label: "Activités", items: to(under, "types") }}
    />
  );
}

export function BookedAccess() {
  return (
    <div role="alert" className={`${card} p-6`}>
      <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
      <p className="mb-0 mt-2 text-encre-douce">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
    </div>
  );
}

export function NotFound({ retour: back }: { retour: string }) {
  return (
    <div role="alert" className={`${card} p-6`}>
      <h2 className="m-0 text-xl font-black text-encre">Type d'activité introuvable</h2>
      <p className="mb-0 mt-2 text-encre-douce">
        Il a peut-être été supprimé, ou il appartient à un autre hub.{" "}
        <Link to={back} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
          Revenir aux types d'activité
        </Link>
      </p>
    </div>
  );
}

export function LoadingError({ quoi: what, retry }: { quoi: string; retry: () => void }) {
  return (
    <div role="alert" className="flex flex-wrap items-center gap-3">
      <p className="m-0">Impossible de charger {what}.</p>
      <button type="button" onClick={retry} className={`${button} bg-encre text-white`}>
        Réessayer
      </button>
    </div>
  );
}
