import type { ReactNode } from "react";
import type { Onglet } from "../../../api/academy";
import { Breadcrumb, SectionTabs } from "../../../ui/Navigation";
import { carte } from "../annuaire/Cadre";

// Ce que partagent la fiche d'un contact et sa création : le fil d'Ariane
// (« Academy › Annuaire › … »), le titre de la lentille, ses onglets (Annuaire
// actif) et les messages d'accès.

export const ACCENT = "var(--color-pole-academy)";

export function Ariane({ etapes, courant }: { etapes: { libelle: string; url: string }[]; courant: string }) {
  const versRoute = (url: string) => (url.startsWith("/app/") ? url.slice(4) || "/" : url);
  return (
    <Breadcrumb
      items={[
        { libelle: "Academy", to: "/academy" },
        ...etapes.map((e) => ({ libelle: e.libelle, to: versRoute(e.url) })),
        { libelle: courant },
      ]}
    />
  );
}

export function OngletsAcademy({ onglets }: { onglets: Onglet[] }) {
  return (
    <SectionTabs
      label="Sections de l'Academy"
      scrollCurrentIntoView
      items={onglets.map((o) => ({ key: o.cle, label: o.libelle, url: o.url, current: o.cle === "contacts" }))}
    />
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
