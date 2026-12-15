import { useState } from "react";
import { Navigate, NavLink, Outlet, useLocation } from "react-router";
import { useMe } from "../api/me";
import { seDeconnecter } from "../api/memberProfile";
import { useMesSemos } from "../api/mySemos";
import { montant } from "../lib/semos";
import { Avatar } from "../ui/Avatar";
import { Icon, type IconName } from "../ui/Icon";
import { MessageDeNavigation } from "./Shell";
import { VisionneuseImages } from "./VisionneuseImages";

// LA BARRE D'UNE SESSION DU PORTAIL (« membre seulement »). La personne est
// entrée par le lien magique de My Semisto : elle n'a pas de compte d'équipe,
// ou ne s'en est pas servie ici. Elle ne voit QUE l'espace membre, les Semos, la
// marketplace et les nouvelles du mois : ni projets, ni messagerie, ni Academy,
// ni Administratif, ni réglages. Ce n'est qu'un confort : le serveur refuse
// toute autre API (403 `member_session_only`), quoi qu'affiche cette barre.
// #377: Accueil (the single home `/`), Missions, Mes activités, Carnets,
// Annuaire, then the avatar, which names the Semos balance. The Semos and the
// marketplace open from the home's « Mes Semos » card.
export const ECRANS_MEMBRE = ["member", "semos", "marketplace", "news"] as const;

type Entree = { label: string; icon: IconName; to: string };

const ENTREES: Entree[] = [
  { label: "Accueil", icon: "accueil", to: "/" },
  { label: "Missions", icon: "missions", to: "/member/missions" },
  { label: "Mes activités", icon: "academy", to: "/member/activities" },
  { label: "Carnets", icon: "playbook", to: "/member/notebooks" },
  { label: "Annuaire", icon: "contacts", to: "/member/directory" },
];

const ITEM =
  "group relative flex h-11 w-11 flex-none items-center justify-center rounded-xl text-white/70 hover:bg-white/10 hover:text-white focus-visible:outline-2 focus-visible:outline-white";
const ACTIF = "bg-white/15 text-white";
// The profile with its balance: taller than an icon, never under 44 px.
const PROFILE_ITEM =
  "group relative flex min-h-11 w-12 flex-none flex-col items-center justify-center gap-0.5 rounded-xl py-1 text-white/70 hover:bg-white/10 hover:text-white focus-visible:outline-2 focus-visible:outline-white";

export function estEcranMembre(chemin: string) {
  const premier = chemin.split("/").filter(Boolean)[0];
  // `/` is the single home; depth stays under member / semos / marketplace / news.
  return !premier || (ECRANS_MEMBRE as readonly string[]).includes(premier);
}

export function ShellMembre() {
  const me = useMe();
  const semos = useMesSemos();
  const { pathname } = useLocation();
  const [envoi, setEnvoi] = useState(false);
  const [refus, setRefus] = useState(false);

  // A team URL typed by hand: back to the single home.
  if (!estEcranMembre(pathname)) return <Navigate to="/" replace />;

  const partir = async () => {
    if (envoi) return;
    setEnvoi(true);
    setRefus(false);
    try {
      const { redirect } = await seDeconnecter();
      window.location.assign(redirect);
    } catch {
      setEnvoi(false);
      setRefus(true);
    }
  };

  const liens = ENTREES.map((e) => (
    // « Accueil » lights up on `/` only, not under every /member/… screen.
    <NavLink key={e.to} to={e.to} end={e.to === "/"} className={({ isActive }) => `${ITEM} ${isActive ? ACTIF : ""}`} aria-label={e.label} title={e.label}>
      <Icon name={e.icon} />
    </NavLink>
  ));
  // The avatar says the Semos balance, written under it as the mockup does.
  const balance = semos.data?.portefeuille ? montant(semos.data.portefeuille.balance_cents) : null;
  const profileName = balance ? `Mon profil · ${balance} Semos` : "Mon profil";
  const profil = (
    <NavLink
      to="/member/profile"
      className={({ isActive }) => `${balance ? PROFILE_ITEM : ITEM} ${isActive ? ACTIF : ""}`}
      aria-label={profileName}
      title={profileName}
      data-testid="shell-membre-profile"
    >
      {me.data ? <Avatar name={me.data.name} src={me.data.avatar_url} size={balance ? 26 : 36} /> : <Icon name="compte" />}
      {balance && (
        <span aria-hidden="true" className="flex flex-col items-center text-compteur font-bold leading-tight text-texte-sur-encre" data-testid="shell-membre-semos">
          <span className="tabular-nums text-white">{balance}</span>
          <span>Semos</span>
        </span>
      )}
    </NavLink>
  );
  const sortir = (
    <button type="button" onClick={() => void partir()} aria-disabled={envoi || undefined} className={ITEM} aria-label="Me déconnecter" title="Me déconnecter" data-testid="shell-membre-logout">
      <svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round">
        <path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4" />
        <path d="m16 17 5-5-5-5" />
        <path d="M21 12H9" />
      </svg>
    </button>
  );

  return (
    <div className="flex min-h-full" data-testid="shell-membre">
      <VisionneuseImages />
      <a
        data-shell-fond=""
        href="#contenu"
        className="sr-only focus:not-sr-only focus:fixed focus:left-4 focus:top-4 focus:z-40 focus:rounded-lg focus:bg-white focus:px-3 focus:py-2 print:hidden"
      >
        Aller au contenu
      </a>
      <nav
        data-shell-fond=""
        aria-label="Navigation principale"
        className="fixed inset-y-4 left-4 z-10 hidden w-14 flex-col items-center gap-2 rounded-[28px] bg-encre py-3 md:flex print:hidden"
      >
        <span aria-hidden="true" className="mb-2 flex h-9 w-9 items-center justify-center rounded-full bg-white text-lg font-bold text-encre">S</span>
        {liens}
        <div className="mt-auto flex flex-col items-center gap-2">
          {profil}
          {sortir}
        </div>
      </nav>

      <main data-shell-fond="" id="contenu" tabIndex={-1} className="w-full px-4 pb-[calc(6rem+env(safe-area-inset-bottom))] pt-6 md:pl-28 md:pr-10 print:p-0">
        {me.data?.portal_impersonation && (
          <p role="status" data-testid="bandeau-lecture-seule" className="mx-auto mb-4 max-w-page rounded-xl bg-tuile-ble px-4 py-3 text-sm font-semibold text-ton-attention">
            Tu consultes l'espace de {me.data.name}, en lecture seule. Aucun geste ne se fait à sa place. Pour quitter, déconnecte-toi.
          </p>
        )}
        {refus && (
          <p role="alert" className="mx-auto mb-4 max-w-page rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur">
            La déconnexion n'a pas abouti. Réessaie dans un instant.
          </p>
        )}
        <MessageDeNavigation />
        <Outlet />
      </main>

      <nav
        data-shell-fond=""
        aria-label="Navigation principale"
        className="fixed inset-x-1.5 bottom-[calc(0.75rem+env(safe-area-inset-bottom))] z-10 flex justify-around rounded-2xl bg-encre px-1 py-1.5 sm:inset-x-3 sm:px-2 md:hidden print:hidden"
      >
        {liens}
        {profil}
        {sortir}
      </nav>
    </div>
  );
}
