import type { ReactNode } from "react";
import type { Tab } from "../../../api/academy";
import { Breadcrumb, SectionTabs } from "../../../ui/Navigation";
import { card as cardClass } from "../directory/Layout";

// Ce que partagent la fiche d'un contact et sa création : le fil d'Ariane
// (« Academy › Annuaire › … »), le titre de la lentille, ses onglets (Annuaire
// actif) et les messages d'accès.

export const ACCENT = "var(--color-pole-academy)";

export function Ariane({ steps, current }: { steps: { label: string; url: string }[]; current: string }) {
  const toRoute = (url: string) => (url.startsWith("/app/") ? url.slice(4) || "/" : url);
  return (
    <Breadcrumb
      items={[
        { label: "Academy", to: "/academy" },
        ...steps.map((e) => ({ label: e.label, to: toRoute(e.url) })),
        { label: current },
      ]}
    />
  );
}

export function AcademyTabs({ tabs }: { tabs: Tab[] }) {
  return (
    <SectionTabs
      label="Sections de l'Academy"
      scrollCurrentIntoView
      items={tabs.map((o) => ({ key: o.key, label: o.label, url: o.url, current: o.key === "contacts" }))}
    />
  );
}

export function Message({ title, children }: { title: string; children: ReactNode }) {
  return (
    <div role="alert" className={`${cardClass} p-6`}>
      <h2 className="m-0 text-xl font-black text-encre">{title}</h2>
      <p className="mb-0 mt-2 text-encre-douce">{children}</p>
    </div>
  );
}

export const BookedAccess = () => (
  <Message title="Accès réservé">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</Message>
);
