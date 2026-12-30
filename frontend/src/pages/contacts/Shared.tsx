import type { ReactNode } from "react";
import { useMe } from "../../api/me";
import { Breadcrumb } from "../../ui/Navigation";
import { card as cardClass } from "../academy/directory/Layout";

// Ce que partagent la fiche d'un contact et son formulaire dans la lentille
// Contacts : la garde (le grant `contacto` dans le hub courant), le fil
// d'Ariane (« Contacts › … ») et les messages d'accès.

// null tant que l'on ne sait pas encore qui est connecté.
export function useContactLens(): boolean | null {
  const me = useMe();
  return me.data ? me.data.grants.includes("contacto") : null;
}

export function ArianeContacts({ etapes: steps = [], courant: current }: { etapes?: { libelle: string; url: string }[]; courant: string }) {
  const toRoute = (url: string) => (url.startsWith("/app/") ? url.slice(4) || "/" : url);
  return (
    <Breadcrumb
      items={[
        { libelle: "Contacts", to: "/contacts" },
        ...steps.map((e) => ({ libelle: e.libelle, to: toRoute(e.url) })),
        { libelle: current },
      ]}
    />
  );
}

export function MessageContacts({ titre: title, children }: { titre: string; children: ReactNode }) {
  return (
    <div role="alert" className={`${cardClass} p-6`}>
      <h2 className="m-0 text-xl font-black text-encre">{title}</h2>
      <p className="mb-0 mt-2 text-encre-douce">{children}</p>
    </div>
  );
}

export const ContactBookedAccess = () => (
  <MessageContacts titre="Accès réservé">
    Les Contacts sont réservés aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.
  </MessageContacts>
);
