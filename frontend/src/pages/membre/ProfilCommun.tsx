import { useRef, useState, type ReactNode, type RefObject } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { seDeconnecter } from "../../api/memberProfile";
import { Breadcrumb } from "../../ui/Navigation";
import oxalis from "../../../../app/assets/images/my_semisto/oxalis.webp";
import "../../styles/profil-membre.css";

// Ce que « Mon profil » et « Ma carte de membre » partagent, d'après la v1
// (`my_semisto/profile/_entete` et `shared/_page_hero`) : l'en-tête de la page
// et ses onglets (Profil, Mon adhésion, Ma carte), l'interrupteur, et les refus.

export const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
export const boutonPlein = `inline-flex min-h-11 items-center justify-center gap-2 rounded-xl bg-encre px-5 font-semibold text-white hover:bg-encre-douce aria-disabled:opacity-60 ${focus}`;
export const boutonClair = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-xl px-3 font-semibold text-prune ring-1 ring-inset ring-encre/15 hover:bg-survol-liste aria-disabled:opacity-60 ${focus}`;
export const champ = `min-h-11 w-full rounded-xl border bg-white px-3 py-2 text-base text-encre ${focus}`;

type Onglet = "profile" | "membership" | "card";

export function EnteteProfil({ h1, courant, carte }: { h1: RefObject<HTMLHeadingElement | null>; courant: Onglet; carte: boolean }) {
  const onglet = (actif: boolean) =>
    `inline-flex min-h-11 items-center border-b-[3px] px-1 text-[15px] font-semibold no-underline ${focus} ${
      actif ? "border-[var(--mh-prune)] text-[var(--mh-prune-ink)]" : "border-transparent text-texte-discret hover:text-[var(--mh-prune-ink)]"
    }`;
  const courantLibelle = courant === "membership" ? "Mon adhésion" : courant === "card" ? "Ma carte" : "Mon profil";
  return (
    <>
      <Breadcrumb
        items={
          courant === "profile"
            ? [{ libelle: "Accueil", to: "/" }, { libelle: "Mon profil" }]
            : [{ libelle: "Accueil", to: "/" }, { libelle: "Mon profil", to: "/member/profile" }, { libelle: courantLibelle }]
        }
      />
      <section className="mp-hero" data-testid="profile-entete">
        <div className="mp-hero__text">
          <p className="mh-eyebrow">Mon espace</p>
          <h1 ref={h1} tabIndex={-1} className="mp-hero__title focus:outline-none">
            Mon Profil
          </h1>
          <p className="mp-hero__lead">Gère tes informations et ta visibilité dans l'annuaire</p>
          <Deconnexion />
        </div>
        <img src={oxalis} alt="" className="mp-hero__pic" width={210} height={262} />
      </section>
      <nav aria-label="Mon profil" className="mt-5 min-w-0 overflow-x-auto" data-testid="profile-tabs">
        <ul className="m-0 flex list-none gap-5 border-b border-encre/10 p-0">
          <li>
            <Link to="/member/profile" aria-current={courant === "profile" ? "page" : undefined} className={onglet(courant === "profile")} data-testid="profile-tab-profile">
              Profil
            </Link>
          </li>
          <li>
            <Link
              to="/member/membership"
              aria-current={courant === "membership" ? "page" : undefined}
              className={onglet(courant === "membership")}
              data-testid="profile-tab-membership"
            >
              Mon adhésion
            </Link>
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

// « Me déconnecter » (v1 `profile/_entete`) : la seule déconnexion du côté
// membre. Le portail et la session de l'app se ferment, puis la page de
// connexion du portail s'ouvre.
function Deconnexion() {
  const [envoi, setEnvoi] = useState(false);
  const [refus, setRefus] = useState<{ texte: string; n: number } | null>(null);
  const partir = async () => {
    if (envoi) return;
    setEnvoi(true);
    setRefus(null);
    try {
      const { redirect } = await seDeconnecter();
      window.location.assign(redirect);
    } catch (x) {
      setEnvoi(false);
      setRefus((r) => ({ texte: messageDe(x, "La déconnexion n'a pas abouti. Réessaie dans un instant."), n: (r?.n ?? 0) + 1 }));
    }
  };
  return (
    <div className="mt-4">
      <button type="button" onClick={() => void partir()} aria-disabled={envoi || undefined} className={`${boutonClair} bg-white/70`} data-testid="profile-logout">
        <svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
          <path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4" />
          <path d="m16 17 5-5-5-5" />
          <path d="M21 12H9" />
        </svg>
        {envoi ? "Déconnexion…" : "Me déconnecter"}
      </button>
      {refus && (
        <p key={refus.n} role="alert" className="m-0 mt-2 text-sm font-semibold text-alerte" data-testid="profile-logout-error">
          {refus.texte}
        </p>
      )}
    </div>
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
    <section className="rounded-2xl border border-encre/10 bg-white p-5 shadow-sm" data-testid={`${testId}-card`}>
      <div className="flex items-start justify-between gap-4">
        <div className="flex min-w-0 items-start gap-3">
          <span aria-hidden="true" className="flex h-10 w-10 flex-none items-center justify-center rounded-xl bg-tuile-lavande text-prune">
            {icone}
          </span>
          <div className="min-w-0">
            <h2 id={`${testId}-titre`} className="m-0 text-base font-semibold text-encre">
              {titre}
            </h2>
            <p id={`${testId}-etat`} className="m-0 mt-0.5 text-sm text-texte-discret" data-testid={`${testId}-status`}>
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
          <span aria-hidden="true" className={`absolute inset-x-1 inset-y-2.5 rounded-full transition-colors ${actif ? "bg-vert-action" : "bg-piste-switch ring-1 ring-inset ring-filet-champ"}`} />
          <span
            aria-hidden="true"
            className={`absolute top-3.5 h-5 w-5 rounded-full bg-white shadow transition-[left] motion-reduce:transition-none ${actif ? "left-9" : "left-2.5 ring-1 ring-filet-champ"}`}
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
      <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="profile-reserve">
        {reserve}{" "}
        <a href="/my/designs" className="font-semibold text-prune underline">
          Voir mes designs
        </a>
      </p>
    );
  if (code === "no_member")
    return (
      <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="profile-sans-fiche">
        Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.
      </p>
    );
  return null;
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

// Un avis visible (le flash de la v1), qui se dit aussi : une région `status`
// toujours présente, en bandeau dès qu'elle porte un texte.
export function Avis({ texte, visible = true, testId }: { texte: string; visible?: boolean; testId?: string }) {
  return (
    <p
      role="status"
      className={texte && visible ? "m-0 mt-3 rounded-xl bg-tuile-lavande px-3 py-2 text-sm font-semibold text-prune [overflow-wrap:anywhere]" : "sr-only"}
      data-testid={testId}
    >
      {texte}
    </p>
  );
}
