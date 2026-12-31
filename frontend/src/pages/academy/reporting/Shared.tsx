import { useRef, type ReactNode } from "react";
import { Link } from "react-router";
import type { Tab } from "../../../api/academy";
import { ApiError } from "../../../api/client";
import { useMe } from "../../../api/me";
import { Empty } from "../../../ui/Empty";
import { StackedSectionTabs } from "../../../ui/Navigation";

// Le chrome commun des sous-onglets du Reporting de l'Academy (Finances,
// Remplissage, Canaux), d'après l'en-tête v1 `academio/_header` : le titre « Academy »,
// les onglets de la lentille puis les sous-onglets du Reporting. Pas de fil
// d'Ariane (racine de section). Pas de texte d'intro (v1, 2026-10-28).

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const card = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;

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

// « 1 234,56 € », « −40,00 € » : l'écriture de la v1 (`eur_cents`), avec le vrai
// signe moins (U+2212), que les lecteurs d'écran lisent « moins ».
export function euros(cents: number): string {
  const sign = cents < 0 ? "\u2212" : "";
  const abs = Math.abs(Math.round(cents));
  const integers = Math.floor(abs / 100)
    .toString()
    .replace(/\B(?=(\d{3})+(?!\d))/g, " ");
  return `${sign}${integers},${String(abs % 100).padStart(2, "0")} €`;
}

// « 46 % », avec l'espace fine insécable de la typographie française.
export const rate = (value: number) => `${Math.round(value * 100)}\u202f%`;

// Un taux qui n'existe pas (aucune place déclarée, aucune séance évaluable) : un
// tiret à l'œil, « non calculable » à l'oreille.
export function WithoutRate() {
  return (
    <Empty label="non calculable" />
  );
}

export const plural = (n: number, a: string, several: string) => (n > 1 ? several : a);

// Zéro est NEUTRE (v1 `finance_amount_class`, `finance_net_class`) : un montant
// nul peint en vert ou en rouge affirmerait une information qui n'existe pas.
export const amountTint = (cents: number, tint: string) => (cents === 0 ? "text-texte-discret" : tint);
export const balanceTint = (cents: number) => (cents === 0 ? "text-texte-discret" : cents < 0 ? "text-ton-erreur" : "text-encre");

type State<T> = { data: T | undefined; isPending: boolean; isError: boolean; error: unknown; refetch: () => Promise<unknown> };

export function ChromeReporting<T extends { onglets: Tab[]; sous_onglets: Tab[] }>({
  subtab,
  query,
  load,
  children,
}: {
  subtab: "finances" | "filling" | "channels";
  query: (active: boolean) => State<T>;
  load: string;
  children: (data: T) => ReactNode;
}) {
  const me = useMe();
  // Sans la lentille, ni requête ni écran (le serveur refuserait de toute façon).
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const state = query(lens === true);
  const title = useRef<HTMLHeadingElement>(null);
  const refuse = lens === false || (state.error instanceof ApiError && state.error.status === 403);

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight focus:outline-none">
        Academy
      </h1>

      {refuse ? (
        <div role="alert" className={`${card} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
        </div>
      ) : state.data ? (
        <>
          <Tabs onglets={state.data.onglets} under={state.data.sous_onglets} subtab={subtab} />
          {children(state.data)}
        </>
      ) : state.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le reporting.</p>
          <button
            type="button"
            onClick={() => {
              void state.refetch().then(() => title.current?.focus());
            }}
            className={`${buttonClass} bg-encre text-white`}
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

function Tabs({ onglets: tabs, under, subtab }: { onglets: Tab[]; under: Tab[]; subtab: string }) {
  const to = (list: Tab[], key: string) =>
    list.map((o) => ({ key: o.cle, label: o.libelle, url: o.url, current: o.cle === key }));
  return (
    <StackedSectionTabs
      primary={{ label: "Sections de l'Academy", items: to(tabs, "reporting") }}
      secondary={{ label: "Reporting", items: to(under, subtab) }}
    />
  );
}

// Un chiffre de tête : libellé, montant, et une ligne d'aide facultative.
export function Tile({ libelle: label, valeur: value, tint, help: help, alerte: alert = false, testid }: { libelle: string; valeur: ReactNode; tint: string; help?: string; alerte?: boolean; testid?: string }) {
  return (
    <div className={`${card} p-5 ${alert ? "ring-1 ring-alerte/40" : ""}`} data-testid={testid}>
      <dt className={`text-xs font-bold uppercase tracking-[0.12em] ${alert ? "text-ton-erreur" : "text-texte-discret"}`}>{label}</dt>
      <dd className={`m-0 mt-1 text-[1.7rem] font-black tabular-nums leading-tight ${tint}`}>{value}</dd>
      {help && <dd className="m-0 mt-1 text-sm text-texte-discret">{help}</dd>}
    </div>
  );
}

// La pastille d'un type d'activité (sa couleur), décorative : le nom suit.
export function Badge({ couleur: color }: { couleur: string | null }) {
  return <span aria-hidden="true" className="inline-block size-2.5 flex-none rounded-full bg-piste-switch" style={color ? { background: color } : undefined} />;
}
