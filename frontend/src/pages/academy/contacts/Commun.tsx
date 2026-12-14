import type { ReactNode } from "react";
import { Link } from "react-router";
import type { Onglet } from "../../../api/academy";
import { carte, focus, Lien } from "../annuaire/Cadre";

// Ce que partagent la fiche d'un contact et sa création : le fil d'Ariane
// (« Academy › Annuaire › … »), le titre de la lentille, ses onglets (Annuaire
// actif) et les messages d'accès.

export const ACCENT = "var(--color-pole-academy)";

export function Ariane({ etapes, courant }: { etapes: { libelle: string; url: string }[]; courant: string }) {
  return (
    <nav aria-label="Fil d'Ariane" className="text-sm text-texte-discret">
      <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
        <li>
          <Link to="/academy" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            Academy
          </Link>
        </li>
        {etapes.map((e) => (
          <li key={e.url} className="contents">
            <span aria-hidden="true">›</span>
            <Lien url={e.url} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
              {e.libelle}
            </Lien>
          </li>
        ))}
        <li aria-hidden="true">›</li>
        <li className="min-w-0 [overflow-wrap:anywhere]">
          <span aria-current="page">{courant}</span>
        </li>
      </ol>
    </nav>
  );
}

export function OngletsAcademy({ onglets }: { onglets: Onglet[] }) {
  return (
    <nav aria-label="Sections de l'Academy" className="-mx-1 overflow-x-auto px-1">
      <ul className="m-0 flex list-none gap-1 p-0">
        {onglets.map((o) => {
          const actif = o.cle === "contacts";
          return (
            <li key={o.cle} className="flex-none">
              <Lien
                url={o.url}
                aria-current={actif ? "true" : undefined}
                className={`inline-flex min-h-11 items-center whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                  actif ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
              >
                {o.libelle}
              </Lien>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

export function Message({ titre, children }: { titre: string; children: ReactNode }) {
  return (
    <div role="alert" className={`${carte} p-6`}>
      <h2 className="m-0 text-xl font-black text-encre">{titre}</h2>
      <p className="mb-0 mt-2 text-encre-douce">{children}</p>
    </div>
  );
}

export const AccesReserve = () => (
  <Message titre="Accès réservé">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</Message>
);
