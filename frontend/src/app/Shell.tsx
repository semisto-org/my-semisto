import { Fragment, useEffect, useId, useRef, useState } from "react";
import { NavLink, Outlet, useLocation, useNavigate } from "react-router";
import { estSessionMembreSeule, useMe } from "../api/me";
import { ShellMembre } from "./ShellMembre";
import { Avatar } from "../ui/Avatar";
import { Icon, type IconName } from "../ui/Icon";
import { BandeauPriseIdentite } from "./BandeauPriseIdentite";
import { InfobulleDeBarre } from "./InfobulleDeBarre";
import { MyBar } from "./MyBar";
import { AnnonceEcritEntree, EntreeMessagerie, PanneauMessagerie, useBarreMessagerie } from "../pages/messagerie/PanneauMessagerie";

// Les écrans pas encore refaits en React ouvrent la v1 (rechargement complet) :
// on remplace l'interface écran par écran, sans jamais perdre une fonction.
type Entry = { label: string; icon: IconName; initial?: string } & ({ to: string } | { href: string });

const ENTRIES: Entry[] = [
  { label: "Accueil", icon: "accueil", to: "/" },
  { label: "Recherche", icon: "recherche", to: "/recherche" },
  { label: "Messagerie", icon: "messagerie", to: "/messagerie" },
  { label: "Agenda", icon: "agenda", to: "/agenda" },
  { label: "Mes tâches", icon: "taches", to: "/taches" },
  { label: "Mes notes", icon: "notes", to: "/notes" },
  { label: "Projets", icon: "projets", to: "/projets" },
  { label: "Bibliothèque", icon: "bibliotheque", to: "/bibliotheque" },
  // Le Playbook du hub : le manuel de l'équipe (v1 : « Playbook » dans la barre).
  { label: "Playbook", icon: "playbook", to: "/playbook" },
  // « Outils d'équipe », ouverts à tout membre, comme l'entrée de la barre v1 :
  // elle reste allumée sur leurs sous-pages (les Sondages).
  { label: "Outils d'équipe", icon: "sondages", to: "/outils" },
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
// « Prendre l'identité » : aux seuls superadmins (v1 : le menu de saut).
const PRISE_IDENTITE: Entry = { label: "Prendre l'identité", icon: "espaceMembre", to: "/network/impersonations" };

// « Changer de hub » : le sélecteur de la v1 (`/hubs`, lien du menu de saut pour qui a plusieurs hubs).
const CHANGER_DE_HUB: Entry = { label: "Changer de hub", icon: "tout", to: "/hubs" };

// « Mes hubs » (#376): one entry per hub of the person, to its page; the badge carries the hub's initial
// (« Semisto Wallonie »: W), the name is read in full.
export function hubInitial(name: string) {
  return (name.replace(/^semisto\s+/i, "").trim().charAt(0) || name.charAt(0)).toUpperCase();
}
const hubEntry = (h: { id: number; name: string }): Entry => ({ label: h.name, icon: "tout", to: `/hubs/${h.id}`, initial: hubInitial(h.name) });

function HubBadge({ initial, size }: { initial: string; size: number }) {
  return (
    <span
      aria-hidden="true"
      className="inline-flex flex-none items-center justify-center rounded-[7px] font-black leading-none ring-[1.5px] ring-inset ring-current"
      style={{ width: size + 5, height: size + 5, fontSize: Math.round(size * 0.8) }}
    >
      {initial}
    </span>
  );
}

// « Espace membre » : comme l'interrupteur « Membre / Hub » du bas de la barre
// v1, seulement pour qui a une porte sur le portail membre (`me.espace_membre`).
const ESPACE_MEMBRE: Entry = { label: "Espace membre", icon: "espaceMembre", to: "/member" };
// « Espace formateur » : l'entrée permanente du menu membre de la v1, pour qui
// anime une activité Academy (`me.espace_formateur`).
const ESPACE_FORMATEUR: Entry = { label: "Espace formateur", icon: "espaceFormateur", to: "/member/trainer" };
// « Semisto Experience » : de même, pour un·e formateur·rice Experience invité·e (`me.espace_experience`).
const ESPACE_EXPERIENCE: Entry = { label: "Semisto Experience", icon: "espaceExperience", to: "/member/experience" };

// « Mon compte » : l'écran v2 « Compte et réglages ».
const COMPTE: Entry = { label: "Mon compte", icon: "compte", to: "/account" };
// « Tout », mes signets, mon activité et mes boosts du hub : en v1, deux tiroirs de la barre du bas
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
  // « Mes boosts » : ceux qu'on m'a donnés (en v1, le menu « Mon compte »).
  { label: "Mes boosts", icon: "boosts", to: "/boosts" },
];

// La barre mobile garde quatre entrées et « Plus » : cinq cibles de 44 px
// tiennent à 320 px sans défiler. Le reste (lentilles comprises), les signets,
// mon activité et « Mon compte » vivent dans la feuille « Plus ».
const PRIMAIRES_MOBILE = ["/", "/agenda", "/taches", "/messagerie"];
const estPrimaire = (e: Entry) => "to" in e && PRIMAIRES_MOBILE.includes(e.to);
// Short captions for the mobile tab bar.
const MOBILE_LABELS: Record<string, string> = { "/taches": "Tâches" };

// Desktop rail (DESIGN.md, « Layout ») : 36 px items on the floating ink pill,
// the current page on a white square.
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

// Le bouton rond flottant de la Messagerie : 56 px, l'encre de la barre.
const bulleMessagerie =
  "flex size-14 items-center justify-center rounded-full bg-encre text-white shadow-my-bar hover:bg-encre/90 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";

// Le choix de la barre : une session du portail (membre seulement) n'a que celle
// de l'espace membre. Le serveur le dit dans le HTML (`session-kind`), donc avant
// même que /me ne réponde : les menus d'équipe ne s'affichent pas une seconde.
export function Shell() {
  const me = useMe();
  return estSessionMembreSeule(me.data) ? <ShellMembre /> : <ShellEquipe />;
}

function ShellEquipe() {
  const me = useMe();
  // La teinte de fond personnelle (#894, choisie par la goutte de l'écran Projets) : le fond de la page
  // et rien d'autre, comme en v1 ; sans teinte, le fond par défaut de la feuille de style.
  const teinte = me.data?.teinte_couleur ?? null;
  useEffect(() => {
    if (!teinte) return;
    document.body.style.backgroundColor = teinte;
    return () => {
      document.body.style.backgroundColor = "";
    };
  }, [teinte]);
  // L'entrée Messagerie ouvre son panneau sur place, sur tous les écrans v2.
  const barre = useBarreMessagerie();
  const lentilles = [
    ...(me.data?.grants.includes("academio") ? [ACADEMY] : []),
    ...(me.data?.grants.includes("administratio") ? [ADMINISTRATIF] : []),
    ...(me.data?.grants.includes("financio") ? [FINANCES] : []),
    ...(me.data?.grants.includes("contacto") ? [CONTACTS] : []),
    ...(me.data?.apercu_rapports ? [RAPPORTS] : []),
    ...(me.data?.superadmin ? [PRISE_IDENTITE] : []),
    ...(me.data && me.data.hubs.length > 1 ? [CHANGER_DE_HUB] : []),
  ];
  const myHubs = (me.data?.hubs ?? []).slice().sort((a, b) => a.name.localeCompare(b.name, "fr")).map(hubEntry);
  // Les lentilles se rangent juste avant « Pour toi ».
  const coupe = ENTRIES.findIndex((e) => e.label === "Pour toi");
  const entrees = [...ENTRIES.slice(0, coupe), ...lentilles, ...ENTRIES.slice(coupe)];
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
        <span aria-hidden="true" className="mb-2 flex h-9 w-9 flex-none items-center justify-center rounded-full bg-canevas font-editorial text-[22px] font-semibold leading-none text-prune">S</span>
        {entrees.map((entry, i) => (
          <Fragment key={entry.label}>
            {/* « Mes hubs » (#376): their group, right before « Pour toi », after the lenses. */}
            {"to" in entry && entry.to === "/notifications" && myHubs.length > 0 && (
              <>
                <span aria-hidden="true" className="my-1.5 block w-5 flex-none border-t border-white/[.18]" />
                <div {...(myHubs.length > 1 ? { role: "group", "aria-label": "Mes hubs" } : {})} className="contents" data-testid="rail-my-hubs">
                  {myHubs.map((h) => (
                    <NavLink
                      key={h.label}
                      to={"to" in h ? h.to : "/"}
                      end
                      className={({ isActive }) => `${railItem} ${isActive ? railActive : ""}`}
                      aria-label={h.label}
                      data-tip={h.label}
                    >
                      <HubBadge initial={h.initial ?? "?"} size={13} />
                    </NavLink>
                  ))}
                </div>
                <span aria-hidden="true" className="my-1.5 block w-5 flex-none border-t border-white/[.18]" />
              </>
            )}
            {/* A short rule between groups: before the team's tools, then before the lenses. */}
            {(("to" in entry && entry.to === TEAM_START) || (lentilles.length > 0 && entry === lentilles[0])) && i > 0 && (
              <span aria-hidden="true" className="my-1.5 block w-5 flex-none border-t border-white/[.18]" />
            )}
            {/* La Messagerie a quitté le rail : c'est le bouton rond flottant, en bas à droite. */}
            {"to" in entry && entry.to === "/messagerie" ? null : "to" in entry ? (
              <NavLink
                to={entry.to}
                end
                className={({ isActive }) => `${railItem} ${isActive ? railActive : ""}`}
                aria-label={entry.label}
                data-tip={entry.label}
              >
                <Icon name={entry.icon} size={15} />
              </NavLink>
            ) : (
              <a href={entry.href} className={railItem} aria-label={entry.label} data-tip={entry.label}>
                <Icon name={entry.icon} size={15} />
              </a>
            )}
          </Fragment>
        ))}
        {/* L'Espace membre, en bas comme l'interrupteur de la v1, juste au-dessus de l'avatar. */}
        {me.data?.espace_membre && (
          <NavLink
            to="/member"
            className={({ isActive }) => `${railItem} mt-auto ${isActive ? railActive : ""}`}
            aria-label={ESPACE_MEMBRE.label}
            data-tip={ESPACE_MEMBRE.label}
          >
            <Icon name={ESPACE_MEMBRE.icon} size={15} />
          </NavLink>
        )}
        {me.data?.espace_membre && me.data.espace_formateur && (
          <NavLink
            to="/member/trainer"
            className={({ isActive }) => `${railItem} ${isActive ? railActive : ""}`}
            aria-label={ESPACE_FORMATEUR.label}
            data-tip={ESPACE_FORMATEUR.label}
          >
            <Icon name={ESPACE_FORMATEUR.icon} size={15} />
          </NavLink>
        )}
        {me.data?.espace_membre && me.data.espace_experience && (
          <NavLink
            to="/member/experience"
            className={({ isActive }) => `${railItem} ${isActive ? railActive : ""}`}
            aria-label={ESPACE_EXPERIENCE.label}
            data-tip={ESPACE_EXPERIENCE.label}
          >
            <Icon name={ESPACE_EXPERIENCE.icon} size={15} />
          </NavLink>
        )}
        {/* L'avatar mène à « Compte et réglages », comme le menu perso de la v1. */}
        {me.data && (
          <NavLink
            to="/account"
            className={`relative flex h-9 w-9 flex-none items-center justify-center rounded-full shadow-rail-actif focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon ${me.data.espace_membre ? "mt-2" : "mt-auto"}`}
            aria-label="Compte et réglages"
            data-tip="Compte et réglages"
          >
            {({ isActive }) => (
              <>
                <Avatar name={me.data.name} size={36} outline={false} />
                {/* The mockup draws a 2 px white border inside the 36 px disc; bourgeon on the account pages. */}
                <span
                  aria-hidden="true"
                  data-testid="rail-avatar-ring"
                  className={`pointer-events-none absolute inset-0 rounded-full border-2 ${isActive ? "border-bourgeon" : "border-white"}`}
                />
              </>
            )}
          </NavLink>
        )}
      </nav>

      <main
        data-shell-fond=""
        id="contenu"
        tabIndex={-1}
        className={`w-full px-3 pb-[calc(6rem+env(safe-area-inset-bottom))] pt-6 md:pb-reserve-bas md:pl-[calc(72px+var(--spacing-page-x))] md:pr-page-x md:pt-page-haut print:p-0 ${barre.ouvert ? "lg:pr-[28.5rem]" : ""}`}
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
          hubs={myHubs}
          entrees={[...entrees.filter((e) => !estPrimaire(e)), ...PERSONNELLES, ...(me.data?.espace_membre ? [ESPACE_MEMBRE] : []),
            ...(me.data?.espace_membre && me.data.espace_formateur ? [ESPACE_FORMATEUR] : []),
            ...(me.data?.espace_membre && me.data.espace_experience ? [ESPACE_EXPERIENCE] : []),
            COMPTE,
          ]}
          actif={mobileActive}
        />
      </nav>

      {/* The personal bar at the bottom, from md up; it stops at the left of the docked Messagerie,
          and otherwise at the left of the Messagerie's round button. */}
      <MyBar docked={barre.ouvert && barre.large} bouton={!barre.surLaMessagerie} />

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
        inert={barre.ouvert || undefined}
        className={`fixed right-6 bottom-[14px] z-20 hidden print:hidden ${barre.surLaMessagerie ? "" : "md:block"} ${barre.ouvert ? "invisible" : ""}`}
      >
        <EntreeMessagerie barre={barre} className={bulleMessagerie} actif="" taille={22} />
      </div>

      <AnnonceEcritEntree barre={barre} />
      <PanneauMessagerie barre={barre} />
    </div>
  );
}

// « Plus » : la feuille des entrées qui ne tiennent pas dans la barre mobile.
// Le focus y entre à l'ouverture ; Échap ou « Fermer » le rend à « Plus » ;
// suivre une entrée, toucher à côté ou sortir au clavier la referme. La page
// en cours y porte `aria-current`, et « Plus » se marque quand elle y est.
function MenuPlus({ entrees, hubs = [], actif }: { entrees: Entry[]; hubs?: Entry[]; actif: string }) {
  const [ouvert, setOuvert] = useState(false);
  const bouton = useRef<HTMLButtonElement>(null);
  const feuille = useRef<HTMLDivElement>(null);
  const id = useId();
  const location = useLocation();
  const courante = [...entrees, ...hubs].find((e) => "to" in e && (e.to === location.pathname || (e.to !== "/" && location.pathname.startsWith(`${e.to}/`))));
  const dedans = !!courante;

  const fermer = (rendre: boolean) => {
    setOuvert(false);
    if (rendre) bouton.current?.focus();
  };

  // Une navigation (une entrée suivie) referme la feuille. Le lien qui avait le
  // focus disparaît avec elle : le focus va à la page (son titre dès qu'il est
  // là, `main` en attendant), jamais à BODY, sauf si la page l'a déjà pris.
  useEffect(() => setOuvert(false), [location.pathname]);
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
                {"to" in entry ? (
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
          {/* « Mes hubs »: a group title only when there are several. */}
          {hubs.length > 0 && (
            <div className="mt-1 border-t border-white/15 pt-1" data-testid="more-my-hubs">
              {hubs.length > 1 && (
                <p id={`${id}-hubs`} className="m-0 px-3 pb-1 pt-2 text-sur-titre font-black uppercase tracking-[.12em] text-texte-sur-encre">
                  Mes hubs
                </p>
              )}
              <ul className="m-0 flex list-none flex-col gap-0.5 p-0" {...(hubs.length > 1 ? { "aria-labelledby": `${id}-hubs` } : {})}>
                {hubs.map((h) => (
                  <li key={h.label}>
                    <NavLink
                      to={"to" in h ? h.to : "/"}
                      end
                      onClick={() => {
                        donnerLeFocusALaPage();
                        setOuvert(false);
                      }}
                      className={({ isActive }) => `${ligne} ${isActive ? "bg-white/15 text-white" : ""}`}
                    >
                      <HubBadge initial={h.initial ?? "?"} size={15} />
                      {h.label}
                    </NavLink>
                  </li>
                ))}
              </ul>
            </div>
          )}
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
