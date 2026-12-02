import { NavLink, Outlet } from "react-router";
import { useMe } from "../api/me";
import { Avatar } from "../ui/Avatar";
import { Icon, type IconName } from "../ui/Icon";

// Les écrans pas encore refaits en React ouvrent la v1 (rechargement complet) :
// on remplace l'interface écran par écran, sans jamais perdre une fonction.
type Entry = { label: string; icon: IconName } & ({ to: string } | { href: string });

const ENTRIES: Entry[] = [
  { label: "Accueil", icon: "accueil", to: "/" },
  { label: "Recherche", icon: "recherche", to: "/recherche" },
  { label: "Messagerie", icon: "messagerie", to: "/messagerie" },
  { label: "Agenda", icon: "agenda", to: "/agenda" },
  { label: "Mes tâches", icon: "taches", to: "/taches" },
  { label: "Projets", icon: "projets", to: "/projets" },
  { label: "Pour toi", icon: "cloche", to: "/notifications" },
];

const itemClass =
  "group relative flex h-10 w-10 items-center justify-center rounded-xl text-white/70 hover:bg-white/10 hover:text-white focus-visible:outline-2 focus-visible:outline-white";

export function Shell() {
  const me = useMe();

  return (
    <div className="flex min-h-full">
      <a
        href="#contenu"
        className="sr-only focus:not-sr-only focus:fixed focus:left-4 focus:top-4 focus:z-20 focus:rounded-lg focus:bg-white focus:px-3 focus:py-2"
      >
        Aller au contenu
      </a>
      <nav
        aria-label="Navigation principale"
        className="fixed inset-y-4 left-4 z-10 hidden w-14 flex-col items-center gap-2 rounded-[28px] bg-encre py-3 md:flex"
      >
        <span aria-hidden="true" className="mb-2 flex h-9 w-9 items-center justify-center rounded-full bg-white text-lg font-bold text-encre">S</span>
        {ENTRIES.map((entry) =>
          "to" in entry ? (
            <NavLink
              key={entry.label}
              to={entry.to}
              end={entry.to !== "/messagerie"}
              className={({ isActive }) => `${itemClass} ${isActive ? "bg-white/15 text-white" : ""}`}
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
        <div className="mt-auto">{me.data && <Avatar name={me.data.name} />}</div>
      </nav>

      <main id="contenu" tabIndex={-1} className="w-full px-4 pb-[calc(6rem+env(safe-area-inset-bottom))] pt-6 md:pl-28 md:pr-10">
        <Outlet />
      </main>

      <nav
        aria-label="Navigation principale"
        className="fixed inset-x-3 bottom-[calc(0.75rem+env(safe-area-inset-bottom))] z-10 flex justify-around rounded-2xl bg-encre px-2 py-1.5 md:hidden"
      >
        {ENTRIES.map((entry) =>
          "to" in entry ? (
            <NavLink
              key={entry.label}
              to={entry.to}
              end={entry.to !== "/messagerie"}
              className={({ isActive }) => `${itemClass} ${isActive ? "bg-white/15 text-white" : ""}`}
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
    </div>
  );
}
