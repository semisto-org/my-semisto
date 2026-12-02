import type { ReactNode } from "react";
import { Link } from "react-router";
import type { Onglet } from "../../api/academy";

// Les pièces communes aux écrans « Types d'activité » de l'Academy : le fil
// d'Ariane « Academy › rubrique », les onglets de la lentille, et le lien qui
// mène à l'écran v2 par le routeur ou à l'écran v1 par un rechargement.

export const focus = "focus-visible:outline-2 focus-visible:outline-brand-600";
export const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold no-underline ${focus}`;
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
  return (
    <nav aria-label="Fil d'Ariane" className="text-sm text-loam-600">
      <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
        {miettes.map((m, i) => (
          <li key={i} className="flex min-w-0 items-center gap-x-2">
            {i > 0 && <span aria-hidden="true">›</span>}
            {m.vers ? (
              <Link to={m.vers} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
                {m.libelle}
              </Link>
            ) : (
              <span aria-current="page" className="break-words">
                {m.libelle}
              </span>
            )}
          </li>
        ))}
      </ol>
    </nav>
  );
}

// Les onglets de la lentille, « Activités › Types d'activité » actifs.
export function OngletsAcademy({ onglets, sous }: { onglets: Onglet[]; sous: Onglet[] }) {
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
            } ${actif ? "bg-encre font-bold text-white" : "text-loam-700 hover:bg-loam-900/5"}`}
          >
            {o.libelle}
          </Lien>
        </li>
      );
    });
  return (
    <div className="flex flex-col gap-1">
      <nav aria-label="Sections de l'Academy" className="-mx-1 overflow-x-auto px-1">
        <ul className="m-0 flex list-none gap-1 p-0">{ligne(onglets, "activities", false)}</ul>
      </nav>
      <nav aria-label="Activités" className="-mx-1 overflow-x-auto px-1">
        <ul className="m-0 flex list-none gap-1 border-t border-loam-900/10 p-0 pt-1">{ligne(sous, "types", true)}</ul>
      </nav>
    </div>
  );
}

export function AccesReserve() {
  return (
    <div role="alert" className={`${carte} p-6`}>
      <h2 className="m-0 text-xl font-black text-brand-800">Accès réservé</h2>
      <p className="mb-0 mt-2 text-loam-700">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
    </div>
  );
}

export function Introuvable({ retour }: { retour: string }) {
  return (
    <div role="alert" className={`${carte} p-6`}>
      <h2 className="m-0 text-xl font-black text-brand-800">Type d'activité introuvable</h2>
      <p className="mb-0 mt-2 text-loam-700">
        Il a peut-être été supprimé, ou il appartient à un autre hub.{" "}
        <Link to={retour} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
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
      <button type="button" onClick={reessayer} className={`${bouton} bg-brand-600 text-white`}>
        Réessayer
      </button>
    </div>
  );
}
