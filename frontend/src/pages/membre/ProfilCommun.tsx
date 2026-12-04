import { useRef, type ReactNode, type RefObject } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import oxalis from "../../../../app/assets/images/my_semisto/oxalis.webp";
import "../../styles/profil-membre.css";

// Ce que « Mon profil » et « Ma carte de membre » partagent, d'après la v1
// (`my_semisto/profile/_entete` et `shared/_page_hero`) : l'en-tête de la page
// et ses onglets (Profil, Mon adhésion, Ma carte), l'interrupteur, et les refus.

export const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600";
export const boutonPlein = `inline-flex min-h-11 items-center justify-center gap-2 rounded-xl bg-brand-600 px-5 font-semibold text-white hover:bg-brand-700 aria-disabled:opacity-60 ${focus}`;
export const boutonClair = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-xl px-3 font-semibold text-brand-700 ring-1 ring-inset ring-loam-900/15 hover:bg-loam-900/5 aria-disabled:opacity-60 ${focus}`;
export const champ = `min-h-11 w-full rounded-xl border bg-white px-3 py-2 text-base text-loam-900 ${focus}`;

type Onglet = "profile" | "card";

export function EnteteProfil({ h1, courant, carte }: { h1: RefObject<HTMLHeadingElement | null>; courant: Onglet; carte: boolean }) {
  const onglet = (actif: boolean) =>
    `inline-flex min-h-11 items-center border-b-[3px] px-1 text-[15px] font-semibold no-underline ${focus} ${
      actif ? "border-[var(--mh-prune)] text-[var(--mh-prune-ink)]" : "border-transparent text-loam-600 hover:text-[var(--mh-prune-ink)]"
    }`;
  return (
    <>
      <section className="mp-hero" data-testid="profile-entete">
        <div className="mp-hero__text">
          <p className="mh-eyebrow">Mon espace</p>
          <h1 ref={h1} tabIndex={-1} className="mp-hero__title focus:outline-none">
            Mon Profil
          </h1>
          <p className="mp-hero__lead">Gère tes informations et ta visibilité dans l'annuaire</p>
        </div>
        <img src={oxalis} alt="" className="mp-hero__pic" width={210} height={262} />
      </section>
      <nav aria-label="Mon profil" className="mt-5 min-w-0 overflow-x-auto" data-testid="profile-tabs">
        <ul className="m-0 flex list-none gap-5 border-b border-loam-900/10 p-0">
          <li>
            <Link to="/member/profile" aria-current={courant === "profile" ? "page" : undefined} className={onglet(courant === "profile")} data-testid="profile-tab-profile">
              Profil
            </Link>
          </li>
          <li>
            <a href="/my/membership" className={onglet(false)} data-testid="profile-tab-membership">
              Mon adhésion
            </a>
          </li>
          {(carte || courant === "card") && (
            <li>
              <Link to="/member/card" aria-current={courant === "card" ? "page" : undefined} className={onglet(courant === "card")} data-testid="profile-tab-card">
                Ma carte
              </Link>
            </li>
          )}
        </ul>
      </nav>
    </>
  );
}

// Un interrupteur (`my-switch` de la v1) : un bouton `role=switch`, sa
// question et son état écrits à côté, une cible de 44 px.
export function Interrupteur({
  titre,
  etat,
  actif,
  occupe,
  onBasculer,
  icone,
  testId,
  children,
}: {
  titre: string;
  etat: string;
  actif: boolean;
  occupe: boolean;
  onBasculer: () => void;
  icone: ReactNode;
  testId: string;
  children?: ReactNode;
}) {
  const ref = useRef<HTMLButtonElement>(null);
  return (
    <section className="rounded-2xl border border-loam-900/10 bg-white p-5 shadow-sm" data-testid={`${testId}-card`}>
      <div className="flex items-start justify-between gap-4">
        <div className="flex min-w-0 items-start gap-3">
          <span aria-hidden="true" className="flex h-10 w-10 flex-none items-center justify-center rounded-xl bg-brand-50 text-brand-700">
            {icone}
          </span>
          <div className="min-w-0">
            <h2 id={`${testId}-titre`} className="m-0 text-base font-semibold text-loam-900">
              {titre}
            </h2>
            <p id={`${testId}-etat`} className="m-0 mt-0.5 text-sm text-loam-600" data-testid={`${testId}-status`}>
              {etat}
            </p>
          </div>
        </div>
        <button
          ref={ref}
          type="button"
          role="switch"
          aria-checked={actif}
          aria-labelledby={`${testId}-titre`}
          aria-describedby={`${testId}-etat`}
          aria-disabled={occupe || undefined}
          onClick={() => {
            if (!occupe) onBasculer();
          }}
          className={`relative inline-flex h-11 w-16 flex-none items-center rounded-full ${focus}`}
          data-testid={`${testId}-switch`}
        >
          <span aria-hidden="true" className={`absolute inset-x-1 inset-y-2.5 rounded-full transition-colors ${actif ? "bg-brand-600" : "bg-loam-300"}`} />
          <span
            aria-hidden="true"
            className={`absolute top-3.5 h-5 w-5 rounded-full bg-white shadow transition-[left] motion-reduce:transition-none ${actif ? "left-9" : "left-2.5"}`}
          />
        </button>
      </div>
      {children}
    </section>
  );
}

// Les refus partagés de l'Espace Membre (#198) : pas de fiche membre (404
// `no_member`), ou hors du portail (403 `not_a_member`, la v1 renvoie vers les
// designs). Tout le reste est un échec qui se réessaie.
export function refusMembre(code: string | null, reserve: string): ReactNode | null {
  if (code === "not_a_member")
    return (
      <p className="m-0 rounded-2xl border border-loam-900/10 bg-white p-5 text-loam-700" data-testid="profile-reserve">
        {reserve}{" "}
        <a href="/my/designs" className="font-semibold text-brand-700 underline">
          Voir mes designs
        </a>
      </p>
    );
  if (code === "no_member")
    return (
      <p className="m-0 rounded-2xl border border-loam-900/10 bg-white p-5 text-loam-700" data-testid="profile-sans-fiche">
        Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.
      </p>
    );
  return null;
}

// Un échec de chargement : le message seul dans l'alerte, « Réessayer » à côté
// et qui ne disparaît pas pendant le nouvel essai (comme « Tout »).
export function Echec({ quoi, relire, enCours, essai }: { quoi: string; relire: () => Promise<unknown>; enCours: boolean; essai: number }) {
  const bouton = useRef<HTMLButtonElement>(null);
  return (
    <div className="flex flex-wrap items-center gap-3" data-testid="profile-echec">
      <p key={essai} role="alert" className="m-0">
        Impossible de charger {quoi}.
      </p>
      <button
        ref={bouton}
        type="button"
        onClick={() => {
          if (!enCours) void relire().then(() => bouton.current?.focus());
        }}
        aria-disabled={enCours || undefined}
        className={`${boutonPlein} rounded-full px-4`}
      >
        {enCours ? "Nouvel essai…" : "Réessayer"}
      </button>
    </div>
  );
}

// Le message d'un refus du serveur, sinon la phrase de repli.
export function messageDe(e: unknown, defaut: string): string {
  const m = e instanceof ApiError ? (e.details as { error?: { message?: unknown } }).error?.message : null;
  return typeof m === "string" && m ? m : defaut;
}

// Les erreurs que le serveur range au champ (`error.fields`), la première de chacun.
export function erreursDe(e: unknown): Record<string, string> {
  const f = e instanceof ApiError ? (e.details as { error?: { fields?: Record<string, unknown> } }).error?.fields : null;
  if (!f) return {};
  return Object.fromEntries(Object.entries(f).flatMap(([k, v]) => (Array.isArray(v) && typeof v[0] === "string" ? [[k, v[0]]] : [])));
}
