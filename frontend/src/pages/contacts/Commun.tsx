import type { ReactNode } from "react";
import { Link } from "react-router";
import { useMe } from "../../api/me";
import { carte, focus, Lien } from "../academy/annuaire/Cadre";

// Ce que partagent la fiche d'un contact et son formulaire dans la lentille
// Contacts : la garde (le grant `contacto` dans le hub courant), le fil
// d'Ariane (« Contacts › … ») et les messages d'accès.

// null tant que l'on ne sait pas encore qui est connecté.
export function useLentilleContacts(): boolean | null {
  const me = useMe();
  return me.data ? me.data.grants.includes("contacto") : null;
}

export function ArianeContacts({ etapes = [], courant }: { etapes?: { libelle: string; url: string }[]; courant: string }) {
  const lien = `inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`;
  return (
    <nav aria-label="Fil d'Ariane" className="text-sm text-loam-600">
      <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
        <li>
          <Link to="/contacts" className={lien}>
            Contacts
          </Link>
        </li>
        {etapes.map((e) => (
          <li key={e.url} className="contents">
            <span aria-hidden="true">›</span>
            <Lien url={e.url} className={lien}>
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

export function MessageContacts({ titre, children }: { titre: string; children: ReactNode }) {
  return (
    <div role="alert" className={`${carte} p-6`}>
      <h2 className="m-0 text-xl font-black text-brand-800">{titre}</h2>
      <p className="mb-0 mt-2 text-loam-700">{children}</p>
    </div>
  );
}

export const AccesReserveContacts = () => (
  <MessageContacts titre="Accès réservé">
    Les Contacts sont réservés aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.
  </MessageContacts>
);
