import { useEffect, useState } from "react";
import { NavLink, Outlet, useLocation, useNavigate } from "react-router";
import { useMe } from "../api/me";
import { Avatar } from "../ui/Avatar";
import { Icon, type IconName } from "../ui/Icon";
import { AnnonceEcritEntree, EntreeMessagerie, PanneauMessagerie, useBarreMessagerie } from "../pages/messagerie/PanneauMessagerie";

// Les écrans pas encore refaits en React ouvrent la v1 (rechargement complet) :
// on remplace l'interface écran par écran, sans jamais perdre une fonction.
type Entry = { label: string; icon: IconName } & ({ to: string } | { href: string });

const ENTRIES: Entry[] = [
  { label: "Accueil", icon: "accueil", to: "/" },
  { label: "Recherche", icon: "recherche", to: "/recherche" },
  { label: "Messagerie", icon: "messagerie", to: "/messagerie" },
  { label: "Agenda", icon: "agenda", to: "/agenda" },
  { label: "Mes tâches", icon: "taches", to: "/taches" },
  { label: "Mes notes", icon: "notes", to: "/notes" },
  { label: "Projets", icon: "projets", to: "/projets" },
  // Les Sondages des Outils d'équipe, ouverts à tout membre (v1 : « Outils d'équipe »).
  { label: "Sondages", icon: "sondages", to: "/outils/sondages" },
  { label: "Pour toi", icon: "cloche", to: "/notifications" },
];

// L'Academy n'apparaît qu'à qui a la lentille `academio` dans ce hub (la même
// règle que l'écran v1 et que l'API, qui refuse sans elle).
const ACADEMY: Entry = { label: "Academy", icon: "academy", to: "/academy" };
// Administratif, de même, à qui a la lentille `administratio` dans ce hub.
const ADMINISTRATIF: Entry = { label: "Administratif", icon: "administratif", to: "/administratif" };

// Contacts, de même, à qui a la lentille `contacto` dans ce hub.
const CONTACTS: Entry = { label: "Contacts", icon: "contacts", to: "/contacts" };

// Des cibles de 44 px (7 entrées tiennent à 320 px : 7 × 44 = 308).
const itemClass =
  "group relative flex h-11 w-11 flex-none items-center justify-center rounded-xl text-white/70 hover:bg-white/10 hover:text-white focus-visible:outline-2 focus-visible:outline-white";

export function Shell() {
  const me = useMe();
  // L'entrée Messagerie ouvre son panneau sur place, sur tous les écrans v2.
  const barre = useBarreMessagerie();
  const actif = "bg-white/15 text-white";
  const lentilles = [
    ...(me.data?.grants.includes("academio") ? [ACADEMY] : []),
    ...(me.data?.grants.includes("administratio") ? [ADMINISTRATIF] : []),
    ...(me.data?.grants.includes("contacto") ? [CONTACTS] : []),
  ];
  const entrees = [...ENTRIES.slice(0, 8), ...lentilles, ...ENTRIES.slice(8)];

  return (
    <div className="flex min-h-full">
      <a
        data-shell-fond=""
        href="#contenu"
        className="sr-only focus:not-sr-only focus:fixed focus:left-4 focus:top-4 focus:z-20 focus:rounded-lg focus:bg-white focus:px-3 focus:py-2"
      >
        Aller au contenu
      </a>
      <nav
        data-shell-fond=""
        aria-label="Navigation principale"
        className="fixed inset-y-4 left-4 z-10 hidden w-14 flex-col items-center gap-2 rounded-[28px] bg-encre py-3 md:flex"
      >
        <span aria-hidden="true" className="mb-2 flex h-9 w-9 items-center justify-center rounded-full bg-white text-lg font-bold text-encre">S</span>
        {entrees.map((entry) =>
          "to" in entry && entry.to === "/messagerie" ? (
            <EntreeMessagerie key={entry.label} barre={barre} className={itemClass} actif={actif} />
          ) : "to" in entry ? (
            <NavLink
              key={entry.label}
              to={entry.to}
              end
              className={({ isActive }) => `${itemClass} ${isActive ? actif : ""}`}
              aria-label={entry.label}
              title={entry.label}
            >
              <Icon name={entry.icon} />
            </NavLink>
          ) : (
            <a key={entry.label} href={entry.href} className={itemClass} aria-label={entry.label} title={entry.label}>
              <Icon name={entry.icon} />
            </a>
          ),
        )}
        {/* L'avatar mène à « Compte et réglages », comme le menu perso de la v1. */}
        {me.data && (
          <NavLink to="/account" className={({ isActive }) => `${itemClass} mt-auto ${isActive ? actif : ""}`} aria-label="Compte et réglages" title="Compte et réglages">
            <Avatar name={me.data.name} />
          </NavLink>
        )}
      </nav>

      <main data-shell-fond="" id="contenu" tabIndex={-1} className={`w-full px-4 pb-[calc(6rem+env(safe-area-inset-bottom))] pt-6 md:pl-28 md:pr-10 ${barre.ouvert ? "lg:pr-[28.5rem]" : ""}`}>
        <MessageDeNavigation />
        <Outlet />
      </main>

      {/* Huit entrées ou plus (avec les lentilles) ne tiennent pas sous 364 px : la barre défile alors en elle-même. */}
      <nav
        data-shell-fond=""
        aria-label="Navigation principale"
        className="fixed inset-x-1.5 bottom-[calc(0.75rem+env(safe-area-inset-bottom))] z-10 flex justify-between overflow-x-auto rounded-2xl bg-encre px-0 py-1.5 sm:inset-x-3 sm:justify-around sm:px-2 md:hidden"
      >
        {entrees.map((entry) =>
          "to" in entry && entry.to === "/messagerie" ? (
            <EntreeMessagerie key={entry.label} barre={barre} className={itemClass} actif={actif} taille={20} />
          ) : "to" in entry ? (
            <NavLink
              key={entry.label}
              to={entry.to}
              end
              className={({ isActive }) => `${itemClass} ${isActive ? actif : ""}`}
              aria-label={entry.label}
            >
              <Icon name={entry.icon} size={20} />
            </NavLink>
          ) : (
            <a key={entry.label} href={entry.href} className={itemClass} aria-label={entry.label}>
              <Icon name={entry.icon} size={20} />
            </a>
          ),
        )}
      </nav>

      <AnnonceEcritEntree barre={barre} />
      <PanneauMessagerie barre={barre} />
    </div>
  );
}

// Le message qu'un geste laisse à la page où il mène (`navigate(url, { state:
// { message } })`), comme le flash de la v1 : affiché et annoncé à l'arrivée,
// retiré de l'historique (un rechargement ne le redit pas), et effacé à la
// navigation suivante.
export function MessageDeNavigation() {
  const location = useLocation();
  const naviguer = useNavigate();
  const recu = (location.state as { message?: unknown } | null)?.message;
  const [message, setMessage] = useState<{ texte: string; chemin: string } | null>(null);
  useEffect(() => {
    if (typeof recu === "string" && recu) {
      // La région existe déjà (vide) : la remplir suffit à l'annoncer.
      setMessage({ texte: recu, chemin: location.pathname });
      naviguer({ pathname: location.pathname, search: location.search, hash: location.hash }, { replace: true, state: null });
    }
  }, [recu, location.key]); // eslint-disable-line react-hooks/exhaustive-deps
  // Quitter la page efface le message : y revenir ne le remontre ni ne le redit.
  useEffect(() => {
    setMessage((m) => (m && m.chemin !== location.pathname ? null : m));
  }, [location.pathname]);
  const visible = message && message.chemin === location.pathname ? message.texte : "";
  return (
    // `aria-live` et non `role="status"` : la région vit sur toutes les pages,
    // où elle ne doit pas se confondre avec les annonces propres à chaque écran.
    <p aria-live="polite" aria-atomic="true" data-testid="message-navigation" className={visible ? "mx-auto mb-4 max-w-[1280px] rounded-xl bg-success-50 px-4 py-3 text-sm font-semibold text-success-700" : "sr-only"}>
      {visible}
    </p>
  );
}
