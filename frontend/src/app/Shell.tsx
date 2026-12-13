import { useEffect, useId, useRef, useState } from "react";
import { NavLink, Outlet, useLocation, useNavigate } from "react-router";
import { estSessionMembreSeule, useMe } from "../api/me";
import { ShellMembre } from "./ShellMembre";
import { Avatar } from "../ui/Avatar";
import { Icon, type IconName } from "../ui/Icon";
import { BandeauPriseIdentite } from "./BandeauPriseIdentite";
import { InfobulleDeBarre } from "./InfobulleDeBarre";
import {
  AnnonceEcritEntree,
  EntreeMessagerie,
  PanneauMessagerie,
  useBarreMessagerie,
} from "../pages/messagerie/PanneauMessagerie";

// Les écrans pas encore refaits en React ouvrent la v1 (rechargement complet) :
// on remplace l'interface écran par écran, sans jamais perdre une fonction.
type Entry = { label: string; icon: IconName } & (
  { to: string } | { href: string }
);

const ENTRIES: Entry[] = [
  { label: "Accueil", icon: "accueil", to: "/" },
  { label: "Recherche", icon: "recherche", to: "/recherche" },
  { label: "Messagerie", icon: "messagerie", to: "/messagerie" },
  { label: "Agenda", icon: "agenda", to: "/agenda" },
  { label: "Mes tâches", icon: "taches", to: "/taches" },
  { label: "Mes notes", icon: "notes", to: "/notes" },
  { label: "Projets", icon: "projets", to: "/projets" },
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
const ADMINISTRATIF: Entry = {
  label: "Administratif",
  icon: "administratif",
  to: "/administratif",
};
// Finances, de même, à qui a le droit `financio` dans ce hub.
const FINANCES: Entry = {
  label: "Finances",
  icon: "finances",
  to: "/finances",
};

// Contacts, de même, à qui a la lentille `contacto` dans ce hub.
const CONTACTS: Entry = {
  label: "Contacts",
  icon: "contacts",
  to: "/contacts",
};
// « Rapports » : l'aperçu du menu v1, réservé aux mêmes comptes (`me.apercu_rapports`).
const RAPPORTS: Entry = {
  label: "Rapports",
  icon: "sondages",
  to: "/rapports",
};
// « Prendre l'identité » : aux seuls superadmins (v1 : le menu de saut).
const PRISE_IDENTITE: Entry = {
  label: "Prendre l'identité",
  icon: "espaceMembre",
  to: "/network/impersonations",
};

// « Changer de hub » : le sélecteur de la v1 (`/hubs`, lien du menu de saut pour qui a plusieurs hubs).
const CHANGER_DE_HUB: Entry = {
  label: "Changer de hub",
  icon: "tout",
  to: "/hubs",
};

// « Espace membre » : comme l'interrupteur « Membre / Hub » du bas de la barre
// v1, seulement pour qui a une porte sur le portail membre (`me.espace_membre`).
const ESPACE_MEMBRE: Entry = {
  label: "Espace membre",
  icon: "espaceMembre",
  to: "/member",
};
// « Espace formateur » : l'entrée permanente du menu membre de la v1, pour qui
// anime une activité Academy (`me.espace_formateur`).
const ESPACE_FORMATEUR: Entry = {
  label: "Espace formateur",
  icon: "espaceFormateur",
  to: "/member/trainer",
};
// « Semisto Experience » : de même, pour un·e formateur·rice Experience invité·e (`me.espace_experience`).
const ESPACE_EXPERIENCE: Entry = {
  label: "Semisto Experience",
  icon: "espaceExperience",
  to: "/member/experience",
};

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
const PRIMAIRES_MOBILE = ["/", "/messagerie", "/taches", "/projets"];
const estPrimaire = (e: Entry) => "to" in e && PRIMAIRES_MOBILE.includes(e.to);

// Des cibles de 44 px.
const itemClass =
  "group relative flex h-11 w-11 flex-none items-center justify-center rounded-xl text-white/70 hover:bg-white/10 hover:text-white focus-visible:outline-2 focus-visible:outline-white";

// Le bouton rond flottant de la Messagerie : 56 px, l'encre de la barre.
const bulleMessagerie =
  "flex size-14 items-center justify-center rounded-full bg-encre text-white shadow-[0_14px_36px_rgb(43_40_64/0.32)] hover:bg-brand-800 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600";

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
  const actif = "bg-white/15 text-white";
  const lentilles = [
    ...(me.data?.grants.includes("academio") ? [ACADEMY] : []),
    ...(me.data?.grants.includes("administratio") ? [ADMINISTRATIF] : []),
    ...(me.data?.grants.includes("financio") ? [FINANCES] : []),
    ...(me.data?.grants.includes("contacto") ? [CONTACTS] : []),
    ...(me.data?.apercu_rapports ? [RAPPORTS] : []),
    ...(me.data?.superadmin ? [PRISE_IDENTITE] : []),
    ...(me.data && me.data.hubs.length > 1 ? [CHANGER_DE_HUB] : []),
  ];
  // Les lentilles se rangent juste avant « Pour toi ».
  const coupe = ENTRIES.findIndex((e) => e.label === "Pour toi");
  const entrees = [
    ...ENTRIES.slice(0, coupe),
    ...lentilles,
    ...ENTRIES.slice(coupe),
  ];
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
      {/* Plus haute que l'écran (lentilles nombreuses, petit portable), la barre défile. */}
      <nav
        ref={rail}
        data-shell-fond=""
        data-rail=""
        aria-label="Navigation principale"
        className="fixed inset-y-4 left-4 z-10 hidden w-14 flex-col items-center gap-2 overflow-y-auto overscroll-contain rounded-[28px] bg-encre py-3 [scrollbar-width:none] md:flex print:hidden [&::-webkit-scrollbar]:hidden"
      >
        <span
          aria-hidden="true"
          className="mb-2 flex h-9 w-9 items-center justify-center rounded-full bg-white text-lg font-bold text-encre"
        >
          S
        </span>
        {/* La Messagerie a quitté la barre : c'est le bouton rond flottant, en bas à droite. */}
        {entrees.map((entry) =>
          "to" in entry && entry.to === "/messagerie" ? null : "to" in entry ? (
            <NavLink
              key={entry.label}
              to={entry.to}
              end
              className={({ isActive }) =>
                `${itemClass} ${isActive ? actif : ""}`
              }
              aria-label={entry.label}
              data-tip={entry.label}
            >
              <Icon name={entry.icon} />
            </NavLink>
          ) : (
            <a
              key={entry.label}
              href={entry.href}
              className={itemClass}
              aria-label={entry.label}
              data-tip={entry.label}
            >
              <Icon name={entry.icon} />
            </a>
          ),
        )}
        {/* L'Espace membre, en bas comme l'interrupteur de la v1, juste au-dessus de l'avatar. */}
        {me.data?.espace_membre && (
          <NavLink
            to="/member"
            className={({ isActive }) =>
              `${itemClass} mt-auto ${isActive ? actif : ""}`
            }
            aria-label={ESPACE_MEMBRE.label}
            data-tip={ESPACE_MEMBRE.label}
          >
            <Icon name={ESPACE_MEMBRE.icon} />
          </NavLink>
        )}
        {me.data?.espace_membre && me.data.espace_formateur && (
          <NavLink
            to="/member/trainer"
            className={({ isActive }) =>
              `${itemClass} ${isActive ? actif : ""}`
            }
            aria-label={ESPACE_FORMATEUR.label}
            data-tip={ESPACE_FORMATEUR.label}
          >
            <Icon name={ESPACE_FORMATEUR.icon} />
          </NavLink>
        )}
        {me.data?.espace_membre && me.data.espace_experience && (
          <NavLink
            to="/member/experience"
            className={({ isActive }) =>
              `${itemClass} ${isActive ? actif : ""}`
            }
            aria-label={ESPACE_EXPERIENCE.label}
            data-tip={ESPACE_EXPERIENCE.label}
          >
            <Icon name={ESPACE_EXPERIENCE.icon} />
          </NavLink>
        )}
        {/* L'avatar mène à « Compte et réglages », comme le menu perso de la v1. */}
        {me.data && (
          <NavLink
            to="/account"
            className={({ isActive }) =>
              `${itemClass} ${me.data.espace_membre ? "" : "mt-auto"} ${isActive ? actif : ""}`
            }
            aria-label="Compte et réglages"
            data-tip="Compte et réglages"
          >
            <Avatar name={me.data.name} />
          </NavLink>
        )}
      </nav>

      <main
        data-shell-fond=""
        id="contenu"
        tabIndex={-1}
        className={`w-full px-4 pb-[calc(6rem+env(safe-area-inset-bottom))] pt-6 md:pl-28 md:pr-10 print:p-0 ${barre.ouvert ? "lg:pr-[28.5rem]" : ""}`}
      >
        {me.data?.impersonation && (
          <BandeauPriseIdentite prise={me.data.impersonation} />
        )}
        <MessageDeNavigation />
        <Outlet />
      </main>

      <nav
        data-shell-fond=""
        aria-label="Navigation principale"
        className="fixed inset-x-1.5 bottom-[calc(0.75rem+env(safe-area-inset-bottom))] z-10 flex justify-around rounded-2xl bg-encre px-1 py-1.5 sm:inset-x-3 sm:px-2 md:hidden print:hidden"
      >
        {entrees.filter(estPrimaire).map((entry) =>
          "to" in entry && entry.to === "/messagerie" ? (
            <EntreeMessagerie
              key={entry.label}
              barre={barre}
              className={itemClass}
              actif={actif}
              taille={20}
            />
          ) : "to" in entry ? (
            <NavLink
              key={entry.label}
              to={entry.to}
              end
              className={({ isActive }) =>
                `${itemClass} ${isActive ? actif : ""}`
              }
              aria-label={entry.label}
            >
              <Icon name={entry.icon} size={20} />
            </NavLink>
          ) : null,
        )}
        <MenuPlus
          entrees={[
            ...entrees.filter((e) => !estPrimaire(e)),
            ...PERSONNELLES,
            ...(me.data?.espace_membre ? [ESPACE_MEMBRE] : []),
            ...(me.data?.espace_membre && me.data.espace_formateur
              ? [ESPACE_FORMATEUR]
              : []),
            ...(me.data?.espace_membre && me.data.espace_experience
              ? [ESPACE_EXPERIENCE]
              : []),
            COMPTE,
          ]}
          actif={actif}
        />
      </nav>

      {/* La Messagerie, en bouton rond flottant en bas à droite sur tous les écrans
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
        className={`fixed right-6 bottom-6 z-20 hidden print:hidden ${barre.surLaMessagerie ? "" : "md:block"} ${barre.ouvert ? "invisible" : ""}`}
      >
        <EntreeMessagerie
          barre={barre}
          className={bulleMessagerie}
          actif=""
          taille={24}
        />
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
function MenuPlus({ entrees, actif }: { entrees: Entry[]; actif: string }) {
  const [ouvert, setOuvert] = useState(false);
  const bouton = useRef<HTMLButtonElement>(null);
  const feuille = useRef<HTMLDivElement>(null);
  const id = useId();
  const location = useLocation();
  const courante = entrees.find(
    (e) =>
      "to" in e &&
      (e.to === location.pathname ||
        (e.to !== "/" && location.pathname.startsWith(`${e.to}/`))),
  );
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
      if (!feuille.current?.contains(t) && !bouton.current?.contains(t))
        fermer(false);
    };
    // Le focus qui sort au clavier (Tab après « Fermer », Maj+Tab depuis
    // « Plus ») referme la feuille.
    const entre = (e: FocusEvent) => {
      const t = e.target as Node | null;
      if (t && !feuille.current?.contains(t) && !bouton.current?.contains(t))
        setOuvert(false);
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

  const ligne =
    "flex min-h-11 w-full items-center gap-3 rounded-xl px-3 text-[15px] font-semibold text-white/90 hover:bg-white/10 focus-visible:outline-2 focus-visible:outline-white";
  return (
    <>
      <button
        ref={bouton}
        type="button"
        aria-expanded={ouvert}
        aria-controls={id}
        aria-label={
          courante ? `Plus (page en cours : ${courante.label})` : "Plus"
        }
        onClick={() => setOuvert((o) => !o)}
        className={`${itemClass} ${ouvert || dedans ? actif : ""}`}
      >
        <Icon name="plus" size={20} />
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
            if (
              !vers ||
              (!feuille.current?.contains(vers) && vers !== bouton.current)
            )
              setOuvert(false);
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
                    className={({ isActive }) =>
                      `${ligne} ${isActive ? "bg-white/15 text-white" : ""}`
                    }
                  >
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
          <button
            type="button"
            onClick={() => fermer(true)}
            className={`${ligne} mt-1 justify-center border border-white/20`}
          >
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
    if (
      ici &&
      ici !== document.body &&
      ici !== lien &&
      ici !== main &&
      !surCible
    )
      return;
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
  const [message, setMessage] = useState<{
    texte: string;
    chemin: string;
    alerte?: boolean;
  } | null>(null);
  useEffect(() => {
    if (typeof recu === "string" && recu) {
      // La région existe déjà (vide) : la remplir suffit à l'annoncer.
      setMessage({ texte: recu, chemin: location.pathname });
      naviguer(
        {
          pathname: location.pathname,
          search: location.search,
          hash: location.hash,
        },
        { replace: true, state: null },
      );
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
    if (texteAlerte)
      setMessage({
        texte: texteAlerte,
        chemin: location.pathname,
        alerte: true,
      });
    else if (texteNotice)
      setMessage({ texte: texteNotice, chemin: location.pathname });
  }, []); // eslint-disable-line react-hooks/exhaustive-deps
  // Quitter la page efface le message : y revenir ne le remontre ni ne le redit.
  useEffect(() => {
    setMessage((m) => (m && m.chemin !== location.pathname ? null : m));
  }, [location.pathname]);
  const courant =
    message && message.chemin === location.pathname ? message : null;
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
            ? "mx-auto mb-4 max-w-[1280px] rounded-xl bg-danger-50 px-4 py-3 text-sm font-semibold text-danger-700"
            : "mx-auto mb-4 max-w-[1280px] rounded-xl bg-success-50 px-4 py-3 text-sm font-semibold text-success-700"
          : "sr-only"
      }
    >
      {visible}
    </p>
  );
}
