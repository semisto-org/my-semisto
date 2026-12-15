import type { ReactNode } from "react";
import { Link } from "react-router";
import type { Onglet } from "../../api/academy";
import { Breadcrumb, StackedSectionTabs } from "../../ui/Navigation";

// Les pièces communes aux écrans « Types d'activité » de l'Academy : le fil
// d'Ariane « Academy › rubrique », les onglets de la lentille, et le lien qui
// mène à l'écran v2 par le routeur ou à l'écran v1 par un rechargement.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
export const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
export const ACCENT = "var(--color-pole-academy)";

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

export type Miette = { libelle: string; vers?: string };

export function Ariane({ miettes }: { miettes: Miette[] }) {
  return <Breadcrumb items={miettes.map((m) => ({ libelle: m.libelle, to: m.vers }))} />;
}

// Les onglets de la lentille, « Activités › Types d'activité » actifs.
export function OngletsAcademy({ onglets, sous }: { onglets: Onglet[]; sous: Onglet[] }) {
  const vers = (liste: Onglet[], cle: string) =>
    liste.map((o) => ({ key: o.cle, label: o.libelle, url: o.url, current: o.cle === cle }));
  return (
    <StackedSectionTabs
      primary={{ label: "Sections de l'Academy", items: vers(onglets, "activities") }}
      secondary={{ label: "Activités", items: vers(sous, "types") }}
    />
  );
}

export function AccesReserve() {
  return (
    <div role="alert" className={`${carte} p-6`}>
      <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
      <p className="mb-0 mt-2 text-encre-douce">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
    </div>
  );
}

export function Introuvable({ retour }: { retour: string }) {
  return (
    <div role="alert" className={`${carte} p-6`}>
      <h2 className="m-0 text-xl font-black text-encre">Type d'activité introuvable</h2>
      <p className="mb-0 mt-2 text-encre-douce">
        Il a peut-être été supprimé, ou il appartient à un autre hub.{" "}
        <Link to={retour} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
          Revenir aux types d'activité
        </Link>
      </p>
    </div>
  );
}

export function ErreurChargement({ quoi, reessayer }: { quoi: string; reessayer: () => void }) {
  return (
    <div role="alert" className="flex flex-wrap items-center gap-3">
      <p className="m-0">Impossible de charger {quoi}.</p>
      <button type="button" onClick={reessayer} className={`${bouton} bg-encre text-white`}>
        Réessayer
      </button>
    </div>
  );
}
