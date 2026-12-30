import { Fragment, useEffect, useId, useRef, useState } from "react";
import { Link, Navigate, NavLink, Outlet, useLocation, useNavigate } from "react-router";
import { estSessionMembreSeule, useMe } from "../api/me";
import { VisagesProvider } from "./Visages";
import { VisionneuseImages } from "./VisionneuseImages";
import { useSeDeconnecterDuPortail } from "./deconnexion";
import { Icon, type IconName } from "../ui/Icon";
import { BandeauPriseIdentite } from "./BandeauPriseIdentite";
import { InfobulleDeBarre } from "./InfobulleDeBarre";
import { currentPathFor, currentSearchFor } from "./legacyPaths";
import { MyBar } from "./MyBar";
import { AnnonceEcritEntree, EntreeMessagerie, PanneauMessagerie, useBarreMessagerie } from "../pages/messagerie/PanneauMessagerie";
import { PanneauPourToi, useBarrePourToi } from "../pages/PanneauPourToi";
import { FeteInscriptions } from "./FeteInscriptions";
import { SpotlightRecherche } from "./Spotlight";
import { useMemoriserLesVisites } from "../lib/visites";
import { useClavierOuvert } from "../lib/clavier";
import { HelpEntry, HelpPanel, useHelpPanel, useHelpShortcut, type HelpPanelState } from "../help/HelpPanel";
import { GuidedTour } from "../help/GuidedTour";

// Les écrans pas encore refaits en React ouvrent la v1 (rechargement complet) :
// on remplace l'interface écran par écran, sans jamais perdre une fonction.
type Entry = { label: string; icon: IconName } & ({ to: string } | { href: string } | { action: "recherche" | "deconnexion" });

// The menu, group by group. First what is personal, for everyone.
const PERSONAL_ENTRIES: Entry[] = [
  { label: "Accueil", icon: "accueil", to: "/" },
  { label: "Messagerie", icon: "messagerie", to: "/messaging" },
  // Still listed so the mobile tab (tasks) can find it. The desktop rail skips it:
  // My Bar is enough. See RAIL_HIDDEN. Mes notes : My Bar only (desktop).
  { label: "Mes tâches", icon: "taches", to: "/my/tasks" },
];
// Active members of the hub only (`me.active_member`).
const ACTIVE_MEMBER_ENTRIES: Entry[] = [
  // Search is a spotlight, not a page. ⌘J / Ctrl+J opens the same overlay.
  { label: "Recherche", icon: "recherche", action: "recherche" },
  { label: "Agenda", icon: "agenda", to: "/agenda" },
  { label: "Projets", icon: "projets", to: "/projects" },
  { label: "Bibliothèque", icon: "bibliotheque", to: "/library" },
  // Les tâches du collectif, hors projet (≠ « Mes tâches », ce qui m'est assigné partout).
  { label: "Tâches", icon: "listes", to: "/tasks" },
  // Les messages du collectif, hors projet (≠ Messagerie, la conversation instantanée).
  { label: "Discussions", icon: "annonces", to: "/messages" },
  // Le Playbook du hub : le manuel de l'équipe (v1 : « Playbook » dans la barre).
  { label: "Playbook", icon: "playbook", to: "/playbook" },
  // « Outils d'équipe » : l'entrée reste allumée sur ses sous-pages (les Sondages).
  { label: "Outils d'équipe", icon: "outils", to: "/tools" },
];
const POUR_TOI: Entry = { label: "Pour toi", icon: "cloche", to: "/notifications" };

// L'Academy n'apparaît qu'à qui a la lentille `academio` dans ce hub (la même
// règle que l'écran v1 et que l'API, qui refuse sans elle).
const ACADEMY: Entry = { label: "Academy", icon: "academy", to: "/academy" };
// Administratif, de même, à qui a la lentille `administratio` dans ce hub.
const ADMINISTRATIF: Entry = { label: "Administratif", icon: "administratif", to: "/administration" };
// Finances, de même, à qui a le droit `financio` dans ce hub.
const FINANCES: Entry = { label: "Finances", icon: "finances", to: "/finances" };

// The shared mailboxes, for who has the `mail` lens in this hub.
const MAIL: Entry = { label: "Mail", icon: "mail", to: "/mail" };
// Contacts, de même, à qui a la lentille `contacto` dans ce hub.
const CONTACTS: Entry = { label: "Contacts", icon: "contacts", to: "/contacts" };
// « Rapports » : l'aperçu du menu v1, réservé aux mêmes comptes (`me.apercu_rapports`).
const RAPPORTS: Entry = { label: "Rapports", icon: "sondages", to: "/reports" };

// « Changer de hub » : le sélecteur de la v1 (`/hubs`, lien du menu de saut pour qui a plusieurs hubs).
const CHANGER_DE_HUB: Entry = { label: "Changer de hub", icon: "tout", to: "/hubs" };

// Member depth entries (no separate « Espace membre » home: everyone lands on `/`).
// « Mes activités » and « Carnets »: every person with a door on the member space (`me.espace_membre`).
const MES_ACTIVITES: Entry = { label: "Mes activités", icon: "activites", to: "/member/activities" };
const CARNETS: Entry = { label: "Carnets", icon: "carnets", to: "/member/notebooks" };
// « Missions » : Food Forest Heroes; in the main rail / « Plus », when the home foot shows « Découvre les missions bénévoles » (`me.espace_membre`).
const MISSIONS: Entry = { label: "Missions", icon: "missions", to: "/member/missions" };
// « Annuaire » and « Marketplace »: association members only, like their APIs (`me.asbl_member`).
const DIRECTORY: Entry = { label: "Annuaire", icon: "annuaire", to: "/member/directory" };
const MARKETPLACE: Entry = { label: "Marketplace", icon: "marketplace", to: "/marketplace" };
// « Pépinière »: members whose membership is paid (`me.membership_in_order`), like its API.
const NURSERY: Entry = { label: "Pépinière", icon: "nursery", to: "/member/nursery" };
// « Espace formateur » : bottom of the équipe rail / « Plus », for who runs Academy
// activities (`me.espace_formateur`).
const ESPACE_FORMATEUR: Entry = { label: "Espace formateur", icon: "espaceFormateur", to: "/member/trainer" };
// « Semisto Experience » : same bottom block, for an invited Experience trainer
// (`me.espace_experience`).
const ESPACE_EXPERIENCE: Entry = { label: "Semisto Experience", icon: "espaceExperience", to: "/member/experience" };

// « Mon compte » : l'écran v2 « Compte et réglages ».
const COMPTE: Entry = { label: "Mon compte", icon: "compte", to: "/account" };
// A member session (no team account) has its profile in place of « Mon compte », and leaves by its own door.
const MON_PROFIL: Entry = { label: "Mon profil", icon: "compte", to: "/member/profile" };
const DECONNEXION: Entry = { label: "Me déconnecter", icon: "fermer", action: "deconnexion" };
// « Adminland » : le tableau de bord admin du hub (v1 `/adminland`), réservé
// aux admins du hub courant, dernier élément de la rail et de « Plus ».
const ADMINLAND: Entry = { label: "Adminland", icon: "adminland", to: "/hub/settings/adminland" };
// « Tout », mes signets et mon activité du hub : en v1, deux tiroirs de la barre du bas
// et le menu « Mon compte » ; ici, la feuille « Plus », à côté du compte.
const PERSONNELLES: Entry[] = [
  // « Tout » : le lanceur de la v1 « La totale » (messages, fichiers, tâches,
  // commentaires du hub).
  { label: "Tout", icon: "tout", to: "/everything" },
  { label: "Signets", icon: "signets", to: "/bookmarks" },
  { label: "Mes brouillons", icon: "brouillons", to: "/drafts" },
  { label: "Mon activité", icon: "activite", to: "/my/activity" },
  // Le fil du hub (v1 : « Activité » de la barre) : tout ce qui bouge dans les projets lisibles.
  { label: "Activité du hub", icon: "activite", to: "/activity" },
];

// La barre mobile garde quatre entrées et « Plus » : cinq cibles de 44 px
// tiennent à 320 px sans défiler. Le reste (lentilles comprises), les signets,
// mon activité et « Mon compte » vivent dans la feuille « Plus ».
const PRIMAIRES_MOBILE = ["/", "/agenda", "/my/tasks", "/messaging"];
// A member session has neither agenda, tasks nor messaging: its own four.
const PRIMAIRES_MOBILE_MEMBRE = ["/", "/member/activities", "/member/missions", "/member/notebooks"];
// Off the desktop rail only. Messagerie is the floating button; tasks, notes
// and « Pour toi » open from My Bar (desktop). The mobile bar still has Tâches;
// « Pour toi » stays in « Plus » (opens the side panel via /notifications).
const RAIL_HIDDEN = new Set(["/messaging", "/my/tasks", "/notes", "/notifications"]);
const estPrimaire = (primaires: string[]) => (e: Entry) => "to" in e && primaires.includes(e.to);
// Short captions for the mobile tab bar.
const MOBILE_LABELS: Record<string, string> = { "/my/tasks": "Tâches" };

// Desktop rail (DESIGN.md, « Layout ») : 36 px items on the floating ink pill,
// the current page on a white square.
const RAIL_ICON_SIZE = 18.75;
const railItem =
  "group relative flex h-9 w-9 flex-none items-center justify-center rounded-[11px] text-texte-rail hover:bg-white/10 hover:text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon";
// `!` wins over the idle colours of railItem, which share the same specificity.
const railActive = "bg-white! text-encre! shadow-rail-actif";

// Mobile tab bar (DESIGN.md, « Téléphone ») : white, 44 px targets, a caption
// under each icon; the current page has its icon on an ink square.
const itemClass =
  "group relative flex min-h-11 min-w-11 flex-1 flex-col items-center justify-center gap-0.5 rounded-xl text-[10px] font-extrabold text-texte-discret focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune [&_svg]:box-content [&_svg]:rounded-[9px] [&_svg]:p-[3px]";
const mobileActive = "text-encre! [&_svg]:bg-encre [&_svg]:text-white";

// The menu groups, separated by a rule on the rail. `hint`: who the group is for,
// read from the dot on its rule.
type EntryGroup = { hint: string | null; entries: Entry[] };

// The screens a member session (portal, no team account) may open: the single
// home `/`, then the member depth. A team URL typed by hand goes back home. The
// server refuses every other API anyway (403 `member_session_only`).
export const ECRANS_MEMBRE = ["member", "semos", "marketplace", "news"] as const;

export function estEcranMembre(chemin: string) {
  const premier = chemin.split("/").filter(Boolean)[0];
  return !premier || (ECRANS_MEMBRE as readonly string[]).includes(premier);
}

// ONE shell for everybody (2026-12-15): a member session gets the same rail,
// My Bar and home as the team, with the entries its roles open. The server says
// in the HTML (`session-kind`) that the session is a member one, so the team
// menus never show for a second before /me answers.

// Le bouton rond flottant de la Messagerie : 56 px, prune vers encre (`.bulle-messagerie`).
const bulleMessagerie =
  "bulle-messagerie relative flex size-14 items-center justify-center rounded-full text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";

export function Shell() {
  const { pathname, search, hash } = useLocation();
  const moved = currentPathFor(pathname);
  const query = currentSearchFor(search);
  if (moved || query !== search) return <Navigate to={{ pathname: moved ?? pathname, search: query, hash }} replace />;
  return (
    <VisagesProvider>
      <Cadre />
    </VisagesProvider>
  );
}

function Cadre() {
  const me = useMe();
  // A member session: no team API is ever called (messaging, Pour toi, My Bar trays).
  const portail = estSessionMembreSeule(me.data);
  useMemoriserLesVisites(me.data?.id);
  const deconnexion = useSeDeconnecterDuPortail();
  // Messagerie and « Pour toi » open as side panels without leaving the page.
  const barre = useBarreMessagerie(!portail);
  const pourToi = useBarrePourToi(!portail);
  // The help of the screen in view (« ? »), and its guided tour.
  const aide = useHelpPanel();
  useHelpShortcut(aide, true);
  // One docked panel at a time on the right.
  useEffect(() => {
    if (pourToi.ouvert && barre.ouvert) barre.fermer(false);
    if (pourToi.ouvert && aide.open) aide.close(false);
  }, [pourToi.ouvert]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    if (barre.ouvert && pourToi.ouvert) pourToi.fermer(false);
    if (barre.ouvert && aide.open) aide.close(false);
  }, [barre.ouvert]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    if (!aide.open) return;
    if (barre.ouvert) barre.fermer(false);
    if (pourToi.ouvert) pourToi.fermer(false);
  }, [aide.open]); // eslint-disable-line react-hooks/exhaustive-deps
  const panneauCote = (barre.ouvert && barre.large) || (pourToi.ouvert && pourToi.large) || (aide.open && aide.wide);
  const location = useLocation();
  const navigate = useNavigate();
  // `/search` is a deep link: the overlay opens on that address. From the
  // rail, the shortcut or « Plus », it opens over the page without navigating.
  const parAdresse = location.pathname === "/search";
  const [demande, setDemande] = useState(false);
  // The tab bar steps aside while the phone keyboard is up (it floated above it on iOS).
  const clavierOuvert = useClavierOuvert();
  const rechercheOuverte = demande || parAdresse;
  // The shortcut follows the menu entry: active members only (open until /me answers).
  const searchShortcut = !portail && me.data?.active_member !== false;
  const fermerRecherche = () => {
    setDemande(false);
    if (location.pathname === "/search") navigate("/", { replace: true });
  };
  const relacherRecherche = () => setDemande(false);
  const basculerRecherche = () => (rechercheOuverte ? fermerRecherche() : setDemande(true));

  useEffect(() => {
    const fermer = () => {
      setDemande(false);
      if (location.pathname === "/search") navigate("/", { replace: true });
    };
    const raccourci = (e: KeyboardEvent) => {
      if (!searchShortcut || e.isComposing || e.repeat || e.altKey || e.shiftKey) return;
      if (!(e.metaKey || e.ctrlKey) || e.key.toLowerCase() !== "j") return;
      // Ctrl+J opens downloads in Chrome: cancel it, this shortcut owns the key.
      e.preventDefault();
      e.stopPropagation();
      if (rechercheOuverte) fermer();
      else setDemande(true);
    };
    const echap = (e: KeyboardEvent) => {
      if (e.key !== "Escape" || !rechercheOuverte || e.defaultPrevented) return;
      e.preventDefault();
      fermer();
    };
    document.addEventListener("keydown", raccourci, true);
    document.addEventListener("keydown", echap, true);
    return () => {
      document.removeEventListener("keydown", raccourci, true);
      document.removeEventListener("keydown", echap, true);
    };
  }, [rechercheOuverte, searchShortcut, location.pathname, navigate]);
  const lentilles = [
    ...(me.data?.grants.includes("mail") ? [MAIL] : []),
    ...(me.data?.grants.includes("academio") ? [ACADEMY] : []),
    ...(me.data?.grants.includes("administratio") ? [ADMINISTRATIF] : []),
    ...(me.data?.grants.includes("financio") ? [FINANCES] : []),
    ...(me.data?.grants.includes("contacto") ? [CONTACTS] : []),
    ...(me.data?.apercu_rapports ? [RAPPORTS] : []),
    ...(me.data && me.data.hubs.length > 1 ? [CHANGER_DE_HUB] : []),
  ];
  // Admin du hub courant : même règle que CadreReglages / Adminland (rôle
  // `admin` sur le hub de la session). Pas de lien tant que /me n'a pas répondu.
  const adminDuHub = me.data ? me.data.hubs.find((h) => h.id === me.data!.current_hub?.id)?.role === "admin" : false;
  const groups: EntryGroup[] = [
    // A member session: the home only (no messaging, no tasks of the team).
    { hint: null, entries: portail ? PERSONAL_ENTRIES.slice(0, 1) : PERSONAL_ENTRIES },
    { hint: "Réservé aux membres actifs du hub", entries: me.data?.active_member ? ACTIVE_MEMBER_ENTRIES : [] },
    {
      // The member space lives in the same rail for everybody (no « Membre / Hub » switch).
      hint: portail ? null : "Ton espace de membre de Semisto",
      entries: [
        ...(me.data?.espace_membre ? [MES_ACTIVITES, MISSIONS, CARNETS] : []),
        ...(me.data?.asbl_member ? [DIRECTORY, MARKETPLACE] : []),
        ...(me.data?.membership_in_order ? [NURSERY] : []),
      ],
    },
    // « Changer de hub » is no lens: alone in this group, it gets no hint.
    { hint: lentilles.every((e) => e === CHANGER_DE_HUB) ? null : "Réservé à certains membres, selon leur fonction dans le hub", entries: lentilles },
  ].filter((g) => g.entries.length > 0);
  const entrees = [...groups.flatMap((g) => g.entries), ...(portail ? [] : [POUR_TOI])];
  const primaires = portail ? PRIMAIRES_MOBILE_MEMBRE : PRIMAIRES_MOBILE;
  const rail = useRef<HTMLElement>(null);
  const bulle = useRef<HTMLDivElement>(null);

  // A team URL typed by hand in a member session: back to the single home.
  if (portail && !estEcranMembre(location.pathname)) return <Navigate to="/" replace />;

  return (
    <div className="flex min-h-full">
      <InfobulleDeBarre barre={rail} />
      <InfobulleDeBarre barre={bulle} cote="gauche" />
      <VisionneuseImages />
      <FeteInscriptions userId={me.data?.id} actif={!portail && !!me.data?.grants.includes("academio")} />
      <a
        data-shell-fond=""
        href="#contenu"
        className="sr-only focus:not-sr-only focus:fixed focus:left-4 focus:top-4 focus:z-40 focus:rounded-lg focus:bg-white focus:px-3 focus:py-2 print:hidden"
      >
        Aller au contenu
      </a>
      <nav
        ref={rail}
        data-shell-fond=""
        data-rail=""
        aria-label="Navigation principale"
        className="fixed bottom-4 left-4 top-4 z-10 hidden w-14 flex-col items-center gap-0.5 scroll-py-2 overflow-y-auto rounded-[28px] bg-encre py-2.5 shadow-rail [scrollbar-color:rgb(255_255_255/.25)_transparent] [scrollbar-width:thin] md:flex print:hidden"
      >
        <Link
          to="/"
          aria-label="Semisto, retour à l'accueil"
          data-tip="Accueil"
          className="mb-2 flex h-9 w-9 flex-none items-center justify-center rounded-full bg-canevas font-editorial text-[22px] font-semibold leading-none text-prune no-underline hover:bg-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon"
        >
          <span aria-hidden="true">S</span>
        </Link>
        {groups.map((group, i) => (
          <Fragment key={group.entries[0]!.label}>
            {i > 0 && <RailGroupStart hint={group.hint} />}
            {group.entries.map((entry) => (
              <RailEntry key={entry.label} entry={entry} rechercheOuverte={rechercheOuverte} onRecherche={basculerRecherche} />
            ))}
          </Fragment>
        ))}
        {/* Trainer / Experience / Adminland stay at the bottom of the rail. */}
        {me.data?.espace_membre && me.data.espace_formateur && (
          <NavLink
            to="/member/trainer"
            className={({ isActive }) => `${railItem} mt-auto ${isActive ? railActive : ""}`}
            aria-label={ESPACE_FORMATEUR.label}
            data-tip={ESPACE_FORMATEUR.label}
          >
            <Icon name={ESPACE_FORMATEUR.icon} size={RAIL_ICON_SIZE} />
          </NavLink>
        )}
        {me.data?.espace_membre && me.data.espace_experience && (
          <NavLink
            to="/member/experience"
            className={({ isActive }) =>
              `${railItem} ${me.data?.espace_formateur ? "" : "mt-auto "}${isActive ? railActive : ""}`
            }
            aria-label={ESPACE_EXPERIENCE.label}
            data-tip={ESPACE_EXPERIENCE.label}
          >
            <Icon name={ESPACE_EXPERIENCE.icon} size={RAIL_ICON_SIZE} />
          </NavLink>
        )}
        {/* Adminland : dernier élément de la rail, admins du hub uniquement. */}
        {adminDuHub && (
          <NavLink
            to="/hub/settings/adminland"
            end
            className={({ isActive }) =>
              `${railItem} ${
                me.data?.espace_membre && (me.data.espace_formateur || me.data.espace_experience) ? "" : "mt-auto "
              }${isActive ? railActive : ""}`
            }
            aria-label={ADMINLAND.label}
            data-tip={ADMINLAND.label}
          >
            <Icon name={ADMINLAND.icon} size={RAIL_ICON_SIZE} />
          </NavLink>
        )}
      </nav>

      <main
        data-shell-fond=""
        data-docked={panneauCote ? "" : undefined}
        id="contenu"
        tabIndex={-1}
        className={`w-full px-3 pb-[calc(6rem+env(safe-area-inset-bottom))] pt-6 md:pb-reserve-bas md:pl-[calc(72px+var(--spacing-page-x))] md:pr-page-x md:pt-page-haut print:p-0 ${panneauCote ? "lg:pr-[28.5rem]" : ""}`}
      >
        {me.data?.impersonation && <BandeauPriseIdentite prise={me.data.impersonation} />}
        {me.data?.portal_impersonation && (
          <div
            role="status"
            data-testid="bandeau-lecture-seule"
            className="mb-4 flex max-w-page flex-wrap items-center justify-between gap-3 rounded-xl bg-tuile-ble px-4 py-3 text-sm font-semibold text-ton-attention"
          >
            <p className="m-0">Tu consultes l'espace de {me.data.name}, en lecture seule. Aucun geste ne se fait à sa place.</p>
            <button
              type="button"
              onClick={deconnexion.partir}
              disabled={deconnexion.envoi}
              className="min-h-11 rounded-full bg-encre px-4 text-sm font-bold text-white hover:bg-encre/90 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune disabled:opacity-60"
            >
              Quitter son espace
            </button>
          </div>
        )}
        {deconnexion.refus && (
          <p role="alert" className="mb-4 max-w-page rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur">
            La déconnexion n'a pas abouti. Réessaie dans un instant.
          </p>
        )}
        <MessageDeNavigation />
        <Outlet />
      </main>

      <nav
        data-shell-fond=""
        data-help="mobile-nav"
        aria-label="Navigation principale"
        className={`fixed inset-x-0 bottom-0 z-10 ${clavierOuvert ? "hidden" : "flex"} justify-around border-t border-encre/8 bg-white px-1.5 pb-[calc(0.5rem+env(safe-area-inset-bottom))] pt-2 md:hidden print:hidden`}
      >
        {primaires.map((to) => entrees.find((e) => "to" in e && e.to === to))
          .filter((e): e is Entry => e !== undefined)
          .map((entry) =>
            "to" in entry && entry.to === "/messaging" ? (
              <EntreeMessagerie key={entry.label} barre={barre} className={itemClass} actif={mobileActive} taille={20} label={MOBILE_LABELS[entry.to] ?? entry.label} dense onLight />
            ) : "to" in entry ? (
              <NavLink
                key={entry.label}
                to={entry.to}
                end
                className={({ isActive }) => `${itemClass} ${isActive ? mobileActive : ""}`}
                aria-label={entry.label}
              >
                <Icon name={entry.icon} size={20} />
                <span aria-hidden="true">{MOBILE_LABELS[entry.to] ?? entry.label}</span>
              </NavLink>
            ) : null,
          )}
        <MenuPlus
          rechercheOuverte={rechercheOuverte}
          onRecherche={() => setDemande(true)}
          pourToi={pourToi}
          aide={aide}
          onDeconnexion={deconnexion.partir}
          entrees={[...entrees.filter((e) => !estPrimaire(primaires)(e)), ...(portail ? [] : PERSONNELLES),
            ...(me.data?.espace_membre && me.data.espace_formateur ? [ESPACE_FORMATEUR] : []),
            ...(me.data?.espace_membre && me.data.espace_experience ? [ESPACE_EXPERIENCE] : []),
            ...(portail ? [MON_PROFIL, DECONNEXION] : [COMPTE]),
            ...(adminDuHub ? [ADMINLAND] : []),
          ]}
          actif={mobileActive}
        />
      </nav>

      {/* The personal bar at the bottom, from md up; it stops at the left of a docked
          side panel (Messagerie or Pour toi), otherwise at the Messagerie bubble.
          A member session has no Messagerie: its bar runs to the right edge. */}
      {portail ? (
        <MyBar portail onDeconnexion={deconnexion.partir} aide={aide} />
      ) : (
        <>
          <MyBar docked={panneauCote} bouton={!barre.surLaMessagerie} pourToi={pourToi} aide={aide} />

      {/* La Messagerie, en bouton rond flottant en bas à droite, au bout de My Bar
          (à partir de md ; la barre mobile du bas la garde). Le panneau, quand il
          s'ouvre, le recouvre ; sur la pleine page Messagerie, il n'a pas lieu d'être. */}
      {/* Panneau ouvert, le bouton est dessous : inerte et invisible, jamais
          un focus caché (WCAG 2.4.11) ; derrière la modale, inerte comme le fond. */}
      {/* Toujours rendu (caché sur la pleine page Messagerie) : l'infobulle
          s'attache une fois pour toutes à ce nœud. */}
      <div
        ref={bulle}
        data-my-bar-neighbor=""
        data-shell-fond=""
        data-help="messaging-bubble"
        inert={barre.ouvert || pourToi.ouvert || aide.open || undefined}
        className={`fixed right-6 bottom-[14px] z-20 hidden print:hidden ${barre.surLaMessagerie ? "" : "md:block"} ${barre.ouvert || pourToi.ouvert || aide.open ? "invisible" : ""}`}
      >
        <EntreeMessagerie barre={barre} className={bulleMessagerie} actif="" taille={24} bulle />
      </div>

      <AnnonceEcritEntree barre={barre} />
      <PanneauMessagerie barre={barre} />
      <PanneauPourToi barre={pourToi} />
        </>
      )}
      <HelpPanel help={aide} />
      {aide.tour && <GuidedTour steps={aide.tour} onClose={aide.endTour} />}
      {rechercheOuverte && <SpotlightRecherche lierAdresse={parAdresse} onFermer={fermerRecherche} onRelacher={relacherRecherche} />}
    </div>
  );
}

// One entry of the desktop rail. Messagerie, Mes tâches and « Pour toi » are not
// there (floating button, My Bar).
function RailEntry({ entry, rechercheOuverte, onRecherche }: { entry: Entry; rechercheOuverte: boolean; onRecherche: () => void }) {
  const icon = <Icon name={entry.icon} size={RAIL_ICON_SIZE} />;
  if ("action" in entry) {
    return (
      <button
        type="button"
        onClick={onRecherche}
        className={`${railItem} ${rechercheOuverte ? railActive : ""}`}
        aria-label={entry.label}
        aria-expanded={rechercheOuverte}
        aria-haspopup="dialog"
        aria-controls="recherche-spotlight"
        aria-keyshortcuts="Meta+J Control+J"
        data-tip="Recherche · ⌘J"
      >
        {icon}
      </button>
    );
  }
  if ("href" in entry) {
    return (
      <a href={entry.href} className={railItem} aria-label={entry.label} data-tip={entry.label}>
        {icon}
      </a>
    );
  }
  if (RAIL_HIDDEN.has(entry.to)) return null;
  return (
    <NavLink to={entry.to} end={entry.to === "/"} className={({ isActive }) => `${railItem} ${isActive ? railActive : ""}`} aria-label={entry.label} data-tip={entry.label}>
      {icon}
    </NavLink>
  );
}

// The rule between two rail groups. A dot on it says who the group is for, in the
// rail's tooltip (hover or keyboard focus): the rule then widens and the dot lights
// up. Same 13 px as a plain rule.
function RailGroupStart({ hint }: { hint: string | null }) {
  const rule = "block h-px w-5 bg-white/[.18]";
  if (!hint) return <span aria-hidden="true" className={`my-1.5 flex-none ${rule}`} />;
  return (
    <span
      role="img"
      tabIndex={0}
      aria-label={hint}
      data-tip={hint}
      className="group relative flex h-[13px] w-9 flex-none cursor-help items-center justify-center rounded-full focus-visible:outline-2 focus-visible:outline-bourgeon"
    >
      <span className={`${rule} transition-[width,background-color] duration-200 ease-out group-hover:w-8 group-hover:bg-white/45 group-focus-visible:w-8 group-focus-visible:bg-white/45 motion-reduce:transition-none`} />
      {/* The ink ring cuts the rule around the dot. */}
      <span className="absolute size-1 rounded-full bg-texte-rail/70 ring-2 ring-encre transition-[scale,background-color] duration-200 ease-out group-hover:scale-175 group-hover:bg-bourgeon group-focus-visible:scale-175 group-focus-visible:bg-bourgeon motion-reduce:transition-none" />
    </span>
  );
}

// « Plus » : la feuille des entrées qui ne tiennent pas dans la barre mobile.
// Le focus y entre à l'ouverture ; Échap ou « Fermer » le rend à « Plus » ;
// suivre une entrée, toucher à côté ou sortir au clavier la referme. La page
// en cours y porte `aria-current`, et « Plus » se marque quand elle y est.
function MenuPlus({
  entrees,
  actif,
  onRecherche,
  rechercheOuverte,
  pourToi,
  aide,
  onDeconnexion,
}: {
  entrees: Entry[];
  actif: string;
  onDeconnexion: () => void;
  onRecherche: () => void;
  rechercheOuverte: boolean;
  pourToi: ReturnType<typeof useBarrePourToi>;
  aide: HelpPanelState;
}) {
  const arreterLeFocus = useRef<(() => void) | null>(null);
  useEffect(() => () => arreterLeFocus.current?.(), []);
  const [ouvert, setOuvert] = useState(false);
  const bouton = useRef<HTMLButtonElement>(null);
  const feuille = useRef<HTMLDivElement>(null);
  const id = useId();
  const location = useLocation();
  const courante = entrees.find((e) => "to" in e && (e.to === location.pathname || (e.to !== "/" && location.pathname.startsWith(`${e.to}/`))));
  const dedans = !!courante;

  const fermer = (rendre: boolean) => {
    setOuvert(false);
    if (rendre) bouton.current?.focus();
  };

  // Une navigation (une entrée suivie) referme la feuille. Le lien qui avait le
  // focus disparaît avec elle : le focus va à la page (son titre dès qu'il est
  // là, `main` en attendant), jamais à BODY, sauf si la page l'a déjà pris.
  useEffect(() => setOuvert(false), [location.pathname]);
  // The spotlight or Pour toi panel covers the sheet: close it so dialogs do not stack.
  useEffect(() => {
    if (rechercheOuverte || pourToi.ouvert || aide.open) setOuvert(false);
  }, [rechercheOuverte, pourToi.ouvert, aide.open]);
  useEffect(() => {
    if (!ouvert) return;
    feuille.current?.querySelector<HTMLElement>("a, button")?.focus();
    const touche = (e: KeyboardEvent) => {
      if (e.key !== "Escape") return;
      e.preventDefault();
      fermer(true);
    };
    const pointe = (e: PointerEvent) => {
      const t = e.target as Node;
      if (!feuille.current?.contains(t) && !bouton.current?.contains(t)) fermer(false);
    };
    // Le focus qui sort au clavier (Tab après « Fermer », Maj+Tab depuis
    // « Plus ») referme la feuille.
    const entre = (e: FocusEvent) => {
      const t = e.target as Node | null;
      if (t && !feuille.current?.contains(t) && !bouton.current?.contains(t)) setOuvert(false);
    };
    document.addEventListener("keydown", touche);
    document.addEventListener("pointerdown", pointe);
    document.addEventListener("focusin", entre);
    return () => {
      document.removeEventListener("keydown", touche);
      document.removeEventListener("pointerdown", pointe);
      document.removeEventListener("focusin", entre);
    };
  }, [ouvert]);

  const ligne = "flex min-h-11 w-full items-center gap-3 rounded-xl px-3 text-[15px] font-semibold text-white/90 hover:bg-white/10 focus-visible:outline-2 focus-visible:outline-white";
  return (
    <>
      <button
        ref={bouton}
        type="button"
        aria-expanded={ouvert}
        aria-controls={id}
        aria-label={courante ? `Plus (page en cours : ${courante.label})` : "Plus"}
        onClick={() => setOuvert((o) => !o)}
        className={`${itemClass} ${ouvert || dedans ? actif : ""}`}
      >
        <Icon name="plus" size={20} />
        <span aria-hidden="true">Plus</span>
      </button>
      {ouvert && (
        <div
          ref={feuille}
          id={id}
          role="dialog"
          aria-label="Plus de destinations"
          tabIndex={-1}
          onBlur={(e) => {
            // Sans destination (Tab hors de la page, fenêtre quittée), elle se referme aussi.
            const vers = e.relatedTarget as Node | null;
            if (!vers || (!feuille.current?.contains(vers) && vers !== bouton.current)) setOuvert(false);
          }}
          className="absolute inset-x-0 bottom-[calc(100%+0.5rem)] max-h-[70vh] overflow-y-auto rounded-2xl bg-encre p-2 shadow-xl"
        >
          <ul className="m-0 flex list-none flex-col gap-0.5 p-0">
            {entrees.map((entry) => (
              <li key={entry.label}>
                {"action" in entry && entry.action === "deconnexion" ? (
                  <button type="button" onClick={onDeconnexion} className={ligne}>
                    <Icon name={entry.icon} size={20} />
                    {entry.label}
                  </button>
                ) : "action" in entry ? (
                  <button
                    type="button"
                    onClick={() => {
                      onRecherche();
                      setOuvert(false);
                    }}
                    className={ligne}
                    aria-haspopup="dialog"
                    aria-keyshortcuts="Meta+J Control+J"
                  >
                    <Icon name={entry.icon} size={20} />
                    {entry.label}
                  </button>
                ) : "to" in entry && entry.to === "/notifications" ? (
                  <button
                    type="button"
                    onClick={() => {
                      pourToi.ouvrir();
                      setOuvert(false);
                    }}
                    className={`${ligne} ${pourToi.ouvert ? "bg-white/15 text-white" : ""}`}
                    aria-expanded={pourToi.ouvert}
                    aria-haspopup="dialog"
                    data-entree-pour-toi=""
                  >
                    <Icon name={entry.icon} size={20} />
                    {entry.label}
                    {pourToi.total > 0 && (
                      <span aria-hidden="true" className="ml-auto rounded-full bg-alerte px-1.5 text-[11px] font-bold leading-5 text-white">
                        {pourToi.total > 99 ? "99+" : pourToi.total}
                      </span>
                    )}
                  </button>
                ) : "to" in entry ? (
                  <NavLink
                    to={entry.to}
                    end
                    onClick={() => {
                      arreterLeFocus.current?.();
                      arreterLeFocus.current = donnerLeFocusALaPage();
                      setOuvert(false);
                    }}
                    className={({ isActive }) => `${ligne} ${isActive ? "bg-white/15 text-white" : ""}`}>
                    <Icon name={entry.icon} size={20} />
                    {entry.label}
                  </NavLink>
                ) : (
                  <a href={entry.href} className={ligne}>
                    <Icon name={entry.icon} size={20} />
                    {entry.label}
                  </a>
                )}
              </li>
            ))}
            {/* The help of the screen in view, last, just above « Fermer ». */}
            <li className="mt-1 border-t border-white/12 pt-1">
              <HelpEntry help={aide} menu className={ligne} size={20} label="Aide sur cet écran" onOpen={() => setOuvert(false)} />
            </li>
          </ul>
          <button type="button" onClick={() => fermer(true)} className={`${ligne} mt-1 justify-center border border-white/20`}>
            Fermer
          </button>
        </div>
      )}
    </>
  );
}

// Après une navigation depuis la feuille « Plus » : `main` tout de suite, puis
// le titre de la page dès qu'il s'affiche (une page qui charge le pose plus
// tard). Une page qui prend elle-même le focus garde la main.
// Rend de quoi l'arrêter : la veille ne survit pas à la navigation qui l'a lancée.
function donnerLeFocusALaPage(): () => void {
  let minuterie = 0;
  const lien = document.activeElement;
  const fin = Date.now() + 3000;
  let cible: HTMLElement | null = null;
  // Pendant trois secondes au plus : la page peut remplacer son titre (chargement
  // puis contenu), le focus le suit ; dès qu'un autre élément le prend, on s'arrête.
  const veiller = () => {
    const ici = document.activeElement;
    const main = document.getElementById("contenu");
    const surCible = !!cible && ici === cible && cible.isConnected;
    if (ici && ici !== document.body && ici !== lien && ici !== main && !surCible) return;
    if (!(ici === lien && lien?.isConnected) && !surCible) {
      const h1 = main?.querySelector<HTMLElement>("h1") ?? null;
      if (h1) {
        if (!h1.hasAttribute("tabindex")) h1.setAttribute("tabindex", "-1");
        h1.focus({ preventScroll: true });
        cible = h1;
      } else main?.focus({ preventScroll: true });
    }
    if (Date.now() < fin) minuterie = window.setTimeout(veiller, 100);
  };
  minuterie = window.setTimeout(veiller, 0);
  return () => window.clearTimeout(minuterie);
}

// Le message qu'un geste laisse à la page où il mène (`navigate(url, { state:
// { message } })`), comme le flash de la v1 : affiché et annoncé à l'arrivée,
// retiré de l'historique (un rechargement ne le redit pas), et effacé à la
// navigation suivante.
export function MessageDeNavigation() {
  const location = useLocation();
  const naviguer = useNavigate();
  const recu = (location.state as { message?: unknown } | null)?.message;
  const [message, setMessage] = useState<{ texte: string; chemin: string; alerte?: boolean } | null>(null);
  useEffect(() => {
    if (typeof recu === "string" && recu) {
      // La région existe déjà (vide) : la remplir suffit à l'annoncer.
      setMessage({ texte: recu, chemin: location.pathname });
      naviguer({ pathname: location.pathname, search: location.search, hash: location.hash }, { replace: true, state: null });
    }
  }, [recu, location.key]); // eslint-disable-line react-hooks/exhaustive-deps
  // Le message laissé par le serveur à cette page (flash de la v1, après un
  // geste qui recharge l'écran : prendre ou rendre une identité) : lu une fois
  // au démarrage, puis retiré du document.
  useEffect(() => {
    const alerte = document.querySelector('meta[name="flash-alert"]');
    const notice = document.querySelector('meta[name="flash-notice"]');
    const texteAlerte = alerte?.getAttribute("content");
    const texteNotice = notice?.getAttribute("content");
    alerte?.remove();
    notice?.remove();
    // Un refus l'emporte sur une notice : c'est lui que la personne doit lire.
    if (texteAlerte) setMessage({ texte: texteAlerte, chemin: location.pathname, alerte: true });
    else if (texteNotice) setMessage({ texte: texteNotice, chemin: location.pathname });
  }, []); // eslint-disable-line react-hooks/exhaustive-deps
  // Quitter la page efface le message : y revenir ne le remontre ni ne le redit.
  useEffect(() => {
    setMessage((m) => (m && m.chemin !== location.pathname ? null : m));
  }, [location.pathname]);
  const courant = message && message.chemin === location.pathname ? message : null;
  const visible = courant ? courant.texte : "";
  return (
    // `aria-live` et non `role="status"` : la région vit sur toutes les pages,
    // où elle ne doit pas se confondre avec les annonces propres à chaque écran.
    <p
      aria-live={courant?.alerte ? undefined : "polite"}
      role={courant?.alerte ? "alert" : undefined}
      aria-atomic="true"
      data-testid="message-navigation"
      className={
        visible
          ? courant?.alerte
            ? "mb-4 max-w-page rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur"
            : "mb-4 max-w-page rounded-xl bg-tuile-pousse px-4 py-3 text-sm font-semibold text-ton-succes"
          : "sr-only"
      }
    >
      {visible}
    </p>
  );
}
