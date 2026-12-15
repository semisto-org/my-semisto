import { Fragment, useEffect, useId, useRef, useState } from "react";
import { Link, NavLink, Outlet, useLocation, useNavigate } from "react-router";
import { estSessionMembreSeule, useMe } from "../api/me";
import { VisagesProvider } from "./Visages";
import { ShellMembre } from "./ShellMembre";
import { Icon, type IconName } from "../ui/Icon";
import { BandeauPriseIdentite } from "./BandeauPriseIdentite";
import { InfobulleDeBarre } from "./InfobulleDeBarre";
import { MyBar } from "./MyBar";
import { AnnonceEcritEntree, EntreeMessagerie, PanneauMessagerie, useBarreMessagerie } from "../pages/messagerie/PanneauMessagerie";
import { PanneauPourToi, useBarrePourToi } from "../pages/PanneauPourToi";
import { SpotlightRecherche } from "./Spotlight";

// Les écrans pas encore refaits en React ouvrent la v1 (rechargement complet) :
// on remplace l'interface écran par écran, sans jamais perdre une fonction.
type Entry = { label: string; icon: IconName } & ({ to: string } | { href: string } | { action: "recherche" });

const ENTRIES: Entry[] = [
  { label: "Accueil", icon: "accueil", to: "/" },
  // Search is a spotlight, not a page. ⌘J / Ctrl+J opens the same overlay.
  { label: "Recherche", icon: "recherche", action: "recherche" },
  { label: "Messagerie", icon: "messagerie", to: "/messagerie" },
  { label: "Agenda", icon: "agenda", to: "/agenda" },
  // Still listed so the mobile tab (tasks) can find it. The desktop rail skips it:
  // My Bar is enough. See RAIL_HIDDEN. Mes notes : My Bar only (desktop).
  { label: "Mes tâches", icon: "taches", to: "/taches" },
  { label: "Projets", icon: "projets", to: "/projets" },
  // Les tâches du collectif, hors projet (≠ « Mes tâches », ce qui m'est assigné partout).
  { label: "Tâches", icon: "listes", to: "/tasks" },
  // Les messages du collectif, hors projet (≠ Messagerie, la conversation instantanée).
  { label: "Messages", icon: "annonces", to: "/messages" },
  { label: "Bibliothèque", icon: "bibliotheque", to: "/bibliotheque" },
  // « Annuaire » and « Marketplace » (`me.asbl_member`), then « Missions » (`me.espace_membre`),
  // are injected just above Playbook (see ShellEquipe).
  // Le Playbook du hub : le manuel de l'équipe (v1 : « Playbook » dans la barre).
  { label: "Playbook", icon: "playbook", to: "/playbook" },
  // « Outils d'équipe », ouverts à tout membre, comme l'entrée de la barre v1 :
  // elle reste allumée sur leurs sous-pages (les Sondages).
  { label: "Outils d'équipe", icon: "outils", to: "/outils" },
  { label: "Pour toi", icon: "cloche", to: "/notifications" },
];

// L'Academy n'apparaît qu'à qui a la lentille `academio` dans ce hub (la même
// règle que l'écran v1 et que l'API, qui refuse sans elle).
const ACADEMY: Entry = { label: "Academy", icon: "academy", to: "/academy" };
// Administratif, de même, à qui a la lentille `administratio` dans ce hub.
const ADMINISTRATIF: Entry = { label: "Administratif", icon: "administratif", to: "/administratif" };
// Finances, de même, à qui a le droit `financio` dans ce hub.
const FINANCES: Entry = { label: "Finances", icon: "finances", to: "/finances" };

// Contacts, de même, à qui a la lentille `contacto` dans ce hub.
const CONTACTS: Entry = { label: "Contacts", icon: "contacts", to: "/contacts" };
// « Rapports » : l'aperçu du menu v1, réservé aux mêmes comptes (`me.apercu_rapports`).
const RAPPORTS: Entry = { label: "Rapports", icon: "sondages", to: "/rapports" };

// « Changer de hub » : le sélecteur de la v1 (`/hubs`, lien du menu de saut pour qui a plusieurs hubs).
const CHANGER_DE_HUB: Entry = { label: "Changer de hub", icon: "tout", to: "/hubs" };

// Member depth entries (no separate « Espace membre » home: everyone lands on `/`).
// « Missions » : Food Forest Heroes; in the main rail / « Plus », just above Playbook,
// when the home foot shows « Découvre les missions bénévoles » (`me.espace_membre`).
const MISSIONS: Entry = { label: "Missions", icon: "missions", to: "/member/missions" };
// « Annuaire » and « Marketplace »: association members only, like their APIs (`me.asbl_member`),
// just above « Missions ».
const DIRECTORY: Entry = { label: "Annuaire", icon: "annuaire", to: "/member/directory" };
const MARKETPLACE: Entry = { label: "Marketplace", icon: "marketplace", to: "/marketplace" };
// « Espace formateur » : bottom of the équipe rail / « Plus », for who runs Academy
// activities (`me.espace_formateur`).
const ESPACE_FORMATEUR: Entry = { label: "Espace formateur", icon: "espaceFormateur", to: "/member/trainer" };
// « Semisto Experience » : same bottom block, for an invited Experience trainer
// (`me.espace_experience`).
const ESPACE_EXPERIENCE: Entry = { label: "Semisto Experience", icon: "espaceExperience", to: "/member/experience" };

// « Mon compte » : l'écran v2 « Compte et réglages ».
const COMPTE: Entry = { label: "Mon compte", icon: "compte", to: "/account" };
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
  { label: "Mes brouillons", icon: "brouillons", to: "/brouillons" },
  { label: "Mon activité", icon: "activite", to: "/my/activity" },
  // Le fil du hub (v1 : « Activité » de la barre) : tout ce qui bouge dans les projets lisibles.
  { label: "Activité du hub", icon: "activite", to: "/activity" },
];

// La barre mobile garde quatre entrées et « Plus » : cinq cibles de 44 px
// tiennent à 320 px sans défiler. Le reste (lentilles comprises), les signets,
// mon activité et « Mon compte » vivent dans la feuille « Plus ».
const PRIMAIRES_MOBILE = ["/", "/agenda", "/taches", "/messagerie"];
// Off the desktop rail only. Messagerie is the floating button; tasks, notes
// and « Pour toi » open from My Bar (desktop). The mobile bar still has Tâches;
// « Pour toi » stays in « Plus » (opens the side panel via /notifications).
const RAIL_HIDDEN = new Set(["/messagerie", "/taches", "/notes", "/notifications"]);
const estPrimaire = (e: Entry) => "to" in e && PRIMAIRES_MOBILE.includes(e.to);
// Short captions for the mobile tab bar.
const MOBILE_LABELS: Record<string, string> = { "/taches": "Tâches" };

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

// The rail groups: personal tools, then the team's, then the lenses.
const TEAM_START = "/projets";
// Who the entries of each group are for, read from the dot on its rule.
const GROUP_HINTS = {
  team: "Réservé aux membres actifs du hub",
  hub: "Accessible à tous les membres du hub",
  lenses: "Réservé à certains membres, selon leur fonction dans le hub",
};
const isLibrary = (e: Entry | undefined) => e !== undefined && "to" in e && e.to === "/bibliotheque";

// Le bouton rond flottant de la Messagerie : 56 px, l'encre de la barre.
const bulleMessagerie =
  "flex size-14 items-center justify-center rounded-full bg-encre text-white shadow-my-bar hover:bg-encre/90 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";

// Le choix de la barre : une session du portail (membre seulement) n'a que celle
// de l'espace membre. Le serveur le dit dans le HTML (`session-kind`), donc avant
// même que /me ne réponde : les menus d'équipe ne s'affichent pas une seconde.
export function Shell() {
  const me = useMe();
  return estSessionMembreSeule(me.data) ? (
    <ShellMembre />
  ) : (
    <VisagesProvider>
      <ShellEquipe />
    </VisagesProvider>
  );
}

function ShellEquipe() {
  const me = useMe();
  // Messagerie and « Pour toi » open as side panels without leaving the page.
  const barre = useBarreMessagerie();
  const pourToi = useBarrePourToi();
  // One docked panel at a time on the right.
  useEffect(() => {
    if (pourToi.ouvert && barre.ouvert) barre.fermer(false);
  }, [pourToi.ouvert]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    if (barre.ouvert && pourToi.ouvert) pourToi.fermer(false);
  }, [barre.ouvert]); // eslint-disable-line react-hooks/exhaustive-deps
  const panneauCote = (barre.ouvert && barre.large) || (pourToi.ouvert && pourToi.large);
  const location = useLocation();
  const navigate = useNavigate();
  // `/recherche` is a deep link: the overlay opens on that address. From the
  // rail, the shortcut or « Plus », it opens over the page without navigating.
  const parAdresse = location.pathname === "/recherche";
  const [demande, setDemande] = useState(false);
  const rechercheOuverte = demande || parAdresse;
  const fermerRecherche = () => {
    setDemande(false);
    if (location.pathname === "/recherche") navigate("/", { replace: true });
  };
  const relacherRecherche = () => setDemande(false);
  const basculerRecherche = () => (rechercheOuverte ? fermerRecherche() : setDemande(true));

  useEffect(() => {
    const fermer = () => {
      setDemande(false);
      if (location.pathname === "/recherche") navigate("/", { replace: true });
    };
    const raccourci = (e: KeyboardEvent) => {
      if (e.isComposing || e.repeat || e.altKey || e.shiftKey) return;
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
  }, [rechercheOuverte, location.pathname, navigate]);
  const lentilles = [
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
  // Les lentilles se rangent juste avant « Pour toi ».
  // The member entries sit in the main nav, above Playbook; « Missions » immediately above it.
  const coupe = ENTRIES.findIndex((e) => e.label === "Pour toi");
  const base = [...ENTRIES.slice(0, coupe), ...lentilles, ...ENTRIES.slice(coupe)];
  const avantPlaybook = base.findIndex((e) => e.label === "Playbook");
  const memberEntries = [
    ...(me.data?.asbl_member ? [DIRECTORY, MARKETPLACE] : []),
    ...(me.data?.espace_membre ? [MISSIONS] : []),
  ];
  const entrees = [...base.slice(0, avantPlaybook), ...memberEntries, ...base.slice(avantPlaybook)];
  // The rail group an entry opens, if any. « Changer de hub » is no lens: alone
  // after the rule, it gets no hint.
  const groupStart = (entry: Entry, previous: Entry | undefined): { hint: string | null } | null => {
    if (!previous) return null;
    if ("to" in entry && entry.to === TEAM_START) return { hint: GROUP_HINTS.team };
    if (isLibrary(previous)) return { hint: GROUP_HINTS.hub };
    if (entry === lentilles[0]) return { hint: entry === CHANGER_DE_HUB ? null : GROUP_HINTS.lenses };
    return null;
  };
  const rail = useRef<HTMLElement>(null);
  const bulle = useRef<HTMLDivElement>(null);

  return (
    <div className="flex min-h-full">
      <InfobulleDeBarre barre={rail} />
      <InfobulleDeBarre barre={bulle} cote="gauche" />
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
        className="fixed left-4 top-4 z-10 hidden max-h-[calc(100vh-2rem)] w-14 flex-col items-center gap-0.5 scroll-py-2 overflow-y-auto rounded-[28px] bg-encre py-2.5 shadow-rail [scrollbar-color:rgb(255_255_255/.25)_transparent] [scrollbar-width:thin] md:flex print:hidden"
      >
        <Link
          to="/"
          aria-label="Semisto, retour à l'accueil"
          data-tip="Accueil"
          className="mb-2 flex h-9 w-9 flex-none items-center justify-center rounded-full bg-canevas font-editorial text-[22px] font-semibold leading-none text-prune no-underline hover:bg-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon"
        >
          <span aria-hidden="true">S</span>
        </Link>
        {entrees.map((entry, i) => (
          <Fragment key={entry.label}>
            {/* A short rule between groups: before the team's tools, after the library, then before the lenses. */}
            <RailGroupStart group={groupStart(entry, entrees[i - 1])} />
            {/* Messagerie, Mes tâches and Mes notes left the rail (floating button, My Bar). */}
            {"action" in entry ? (
              <button
                type="button"
                onClick={basculerRecherche}
                className={`${railItem} ${rechercheOuverte ? railActive : ""}`}
                aria-label={entry.label}
                aria-expanded={rechercheOuverte}
                aria-haspopup="dialog"
                aria-controls="recherche-spotlight"
                aria-keyshortcuts="Meta+J Control+J"
                data-tip="Recherche · ⌘J"
              >
                <Icon name={entry.icon} size={RAIL_ICON_SIZE} />
              </button>
            ) : "to" in entry && RAIL_HIDDEN.has(entry.to) ? null : "to" in entry ? (
              <NavLink
                to={entry.to}
                end
                className={({ isActive }) => `${railItem} ${isActive ? railActive : ""}`}
                aria-label={entry.label}
                data-tip={entry.label}
              >
                <Icon name={entry.icon} size={RAIL_ICON_SIZE} />
              </NavLink>
            ) : (
              <a href={entry.href} className={railItem} aria-label={entry.label} data-tip={entry.label}>
                <Icon name={entry.icon} size={RAIL_ICON_SIZE} />
              </a>
            )}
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
        id="contenu"
        tabIndex={-1}
        className={`w-full px-3 pb-[calc(6rem+env(safe-area-inset-bottom))] pt-6 md:pb-reserve-bas md:pl-[calc(72px+var(--spacing-page-x))] md:pr-page-x md:pt-page-haut print:p-0 ${panneauCote ? "lg:pr-[28.5rem]" : ""}`}
      >
        {me.data?.impersonation && <BandeauPriseIdentite prise={me.data.impersonation} />}
        <MessageDeNavigation />
        <Outlet />
      </main>

      <nav
        data-shell-fond=""
        aria-label="Navigation principale"
        className="fixed inset-x-0 bottom-0 z-10 flex justify-around border-t border-encre/8 bg-white px-1.5 pb-[calc(0.5rem+env(safe-area-inset-bottom))] pt-2 md:hidden print:hidden"
      >
        {PRIMAIRES_MOBILE.map((to) => entrees.find((e) => "to" in e && e.to === to))
          .filter((e): e is Entry => e !== undefined)
          .map((entry) =>
            "to" in entry && entry.to === "/messagerie" ? (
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
          entrees={[...entrees.filter((e) => !estPrimaire(e)), ...PERSONNELLES,
            ...(me.data?.espace_membre && me.data.espace_formateur ? [ESPACE_FORMATEUR] : []),
            ...(me.data?.espace_membre && me.data.espace_experience ? [ESPACE_EXPERIENCE] : []),
            COMPTE,
            ...(adminDuHub ? [ADMINLAND] : []),
          ]}
          actif={mobileActive}
        />
      </nav>

      {/* The personal bar at the bottom, from md up; it stops at the left of a docked
          side panel (Messagerie or Pour toi), otherwise at the Messagerie bubble. */}
      <MyBar docked={panneauCote} bouton={!barre.surLaMessagerie} pourToi={pourToi} />

      {/* La Messagerie, en bouton rond flottant en bas à droite, au bout de My Bar
          (à partir de md ; la barre mobile du bas la garde). Le panneau, quand il
          s'ouvre, le recouvre ; sur la pleine page Messagerie, il n'a pas lieu d'être. */}
      {/* Panneau ouvert, le bouton est dessous : inerte et invisible, jamais
          un focus caché (WCAG 2.4.11) ; derrière la modale, inerte comme le fond. */}
      {/* Toujours rendu (caché sur la pleine page Messagerie) : l'infobulle
          s'attache une fois pour toutes à ce nœud. */}
      <div
        ref={bulle}
        data-shell-fond=""
        inert={barre.ouvert || pourToi.ouvert || undefined}
        className={`fixed right-6 bottom-[14px] z-20 hidden print:hidden ${barre.surLaMessagerie ? "" : "md:block"} ${barre.ouvert || pourToi.ouvert ? "invisible" : ""}`}
      >
        <EntreeMessagerie barre={barre} className={bulleMessagerie} actif="" taille={22} />
      </div>

      <AnnonceEcritEntree barre={barre} />
      <PanneauMessagerie barre={barre} />
      <PanneauPourToi barre={pourToi} />
      {rechercheOuverte && <SpotlightRecherche lierAdresse={parAdresse} onFermer={fermerRecherche} onRelacher={relacherRecherche} />}
    </div>
  );
}

// The rule between two rail groups. A dot on it says who the group is for, in the
// rail's tooltip (hover or keyboard focus): the rule then widens and the dot lights
// up. Same 13 px as a plain rule.
function RailGroupStart({ group }: { group: { hint: string | null } | null }) {
  if (!group) return null;
  const rule = "block h-px w-5 bg-white/[.18]";
  if (!group.hint) return <span aria-hidden="true" className={`my-1.5 flex-none ${rule}`} />;
  return (
    <span
      role="img"
      tabIndex={0}
      aria-label={group.hint}
      data-tip={group.hint}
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
}: {
  entrees: Entry[];
  actif: string;
  onRecherche: () => void;
  rechercheOuverte: boolean;
  pourToi: ReturnType<typeof useBarrePourToi>;
}) {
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
    if (rechercheOuverte || pourToi.ouvert) setOuvert(false);
  }, [rechercheOuverte, pourToi.ouvert]);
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
                {"action" in entry ? (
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
                      donnerLeFocusALaPage();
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
function donnerLeFocusALaPage() {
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
    if (Date.now() < fin) window.setTimeout(veiller, 100);
  };
  window.setTimeout(veiller, 0);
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
            ? "mx-auto mb-4 max-w-[1280px] rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur"
            : "mx-auto mb-4 max-w-[1280px] rounded-xl bg-tuile-pousse px-4 py-3 text-sm font-semibold text-ton-succes"
          : "sr-only"
      }
    >
      {visible}
    </p>
  );
}
