import { useCallback, useEffect, useLayoutEffect, useRef, useState, type KeyboardEvent, type MouseEvent } from "react";
import { useSonDesNouveaux } from "./Son";
import { Link, NavLink, useLocation } from "react-router";
import { useMe } from "../../api/me";
import { useMapRooms, type MapRef } from "../../api/mapRooms";
import { useSommaire, type Lieu, type Ligne, type Sommaire } from "../../api/messagerie";
import { Icon } from "../../ui/Icon";
import { correspond, Fil, lienMessagerie, mapLink } from "./Fil";
import { MapDiscussion } from "./maps/MapDiscussion";
import { placeOf, sideOf, unreadSides } from "./maps/MapRoomList";
import { Colonne, type Conversation } from "./Messagerie";
import { phraseEcrit, useAnnonceEcritPartout, useEcriventPartout, useTempsReel } from "./TempsReel";

// Le panneau Messagerie de la barre de navigation, d'après celui de la My Bar
// v1 (`_my_bar.html.erb`, `messagerie_panneau_controller.js`) : l'entrée
// Messagerie l'ouvre depuis n'importe quel écran, sans quitter la page, et la
// même entrée le referme. Il contient la colonne et une conversation compacte
// avec son champ d'envoi, et « Ouvrir en grand » mène à /messagerie.
//
// Au bureau, il se pose sur le côté et la page reste vivante (le mode « sur le
// côté » de la v1) : pas de focus piégé, Échap le referme quand le focus est
// dedans. Au téléphone, il prend tout l'écran : c'est un dialogue modal, le
// focus y reste, et le reste de la page est inerte.
//
// L'entrée garde le compte des messages non lus (la boule de la v1, sans les
// conversations en sourdine) et le point « … écrit » quand quelqu'un écrit dans
// une conversation où l'on est. Sur /messagerie, elle reste un simple lien :
// le panneau ferait doublon avec la pleine page.

export const ID_PANNEAU = "panneau-messagerie";
const LARGE = "(min-width: 1024px)";

type Ouverte = Conversation;
const isOurs = (o: Ouverte): o is { lieu: Lieu; id: number } => o.lieu !== "map" && o.lieu !== "client";
const mapOf = (o: Ouverte): MapRef | null => (o.lieu === "map" || o.lieu === "client" ? { id: o.id, side: sideOf(o.lieu) } : null);

// Le compte de la boule : la somme des non-lus de chaque conversation, une
// seule fois chacune (une conversation non lue est aussi dans sa section), sans
// celles en sourdine (v1 : `ReadingQueue`, #1447).
export function compterNonLus(s: Sommaire | undefined): { total: number; lignes: Ligne[] } {
  if (!s) return { total: 0, lignes: [] };
  const vues = new Map<string, Ligne>();
  const toutes: Ligne[] = [
    ...(s.non_lus ?? []),
    ...(s.favoris ?? []),
    ...(s.qg?.canaux ?? []),
    ...(s.sections ?? []).flatMap((x) => x.canaux),
    ...(s.directs ?? []),
  ];
  for (const l of toutes) if (!l.sourdine && l.non_lus > 0) vues.set(`${l.lieu}-${l.id}`, l);
  const lignes = [...vues.values()];
  return { total: lignes.reduce((n, l) => n + l.non_lus, 0), lignes };
}

export const etiquetteEntree = (n: number) => (n > 0 ? `Messagerie, ${n} non lu${n > 1 ? "s" : ""}` : "Messagerie");

function useLarge() {
  const [large, setLarge] = useState(() => (typeof window.matchMedia === "function" ? correspond(LARGE) : true));
  useEffect(() => {
    if (typeof window.matchMedia !== "function") return;
    const mq = window.matchMedia(LARGE);
    const suivre = () => setLarge(mq.matches);
    suivre();
    mq.addEventListener?.("change", suivre);
    return () => mq.removeEventListener?.("change", suivre);
  }, []);
  return large;
}

// L'état partagé entre les deux entrées (rail du bureau, barre du téléphone)
// et le panneau. Tenu par le Shell, il survit à la fermeture : on rouvre là où
// on l'avait laissé, la colonne à sa position de défilement (#1864).
// `actif` false: a member session, which has no messaging (nothing is fetched).
export function useBarreMessagerie(actif = true) {
  const location = useLocation();
  const surLaMessagerie = location.pathname === "/messagerie" || location.pathname.startsWith("/messagerie/");
  const me = useMe();
  const sommaire = useSommaire(null, actif && Boolean(me.data));
  const { total: ours, lignes } = compterNonLus(sommaire.data);
  // The discussions of the hub's maps in Terranova count like the others.
  const unreadMaps = unreadSides(useMapRooms(null, actif && Boolean(me.data)).data?.rooms ?? []);
  const total = ours + unreadMaps.reduce((n, r) => n + r.unread, 0);
  // The new-message chime, once for the whole shell (the bubble, the rail
  // and the full page all read this same count).
  useSonDesNouveaux(sommaire.data ? total : null);
  const large = useLarge();
  const [ouvert, setOuvert] = useState(false);
  const [ouverte, setOuverte] = useState<Ouverte | null>(null);
  const defilementColonne = useRef(0);
  const visible = ouvert && !surLaMessagerie;

  // Le temps réel suit la colonne partout (la boule, le point « écrit ») et la
  // conversation du panneau quand elle est sous les yeux. Sur /messagerie,
  // c'est la page qui s'abonne.
  useTempsReel(surLaMessagerie ? null : sommaire.data?.hub.id, null, visible && ouverte && isOurs(ouverte) ? ouverte : null);

  const rendreLeFocus = useCallback(() => {
    // L'entrée visible (le rail au bureau, la barre au téléphone).
    const entree = [...document.querySelectorAll<HTMLElement>("[data-entree-messagerie]")].find((e) => e.offsetParent !== null || e.getClientRects().length > 0);
    (entree ?? document.querySelector<HTMLElement>("[data-entree-messagerie]"))?.focus();
  }, []);

  const fermer = useCallback(
    (focus = true) => {
      setOuvert(false);
      if (focus) window.setTimeout(rendreLeFocus, 0);
    },
    [rendreLeFocus],
  );

  const ouvrir = () => {
    // Du nouveau à un seul endroit : on y mène tout droit (v1, `nouveau=1`) ;
    // à plusieurs, la colonne, qui les met en tête. Rien de neuf : là où on
    // l'avait laissé.
    const nouvelles: Ouverte[] = [...lignes.map((l) => ({ lieu: l.lieu, id: l.id })), ...unreadMaps.map((r) => ({ lieu: placeOf(r.side), id: r.room.id }))];
    if (nouvelles.length === 1) setOuverte(nouvelles[0]!);
    else if (nouvelles.length > 1) setOuverte(null);
    setOuvert(true);
  };

  // Une visite ailleurs : au téléphone (plein écran), on rend la page ; au
  // bureau, le panneau reste sur le côté. La pleine page de la Messagerie le
  // remplace toujours.
  const chemin = location.pathname;
  const precedent = useRef(chemin);
  useEffect(() => {
    if (precedent.current === chemin) return;
    precedent.current = chemin;
    if (surLaMessagerie || !large) setOuvert(false);
  }, [chemin, surLaMessagerie, large]);

  return { surLaMessagerie, ouvert: visible, ouvrir, fermer, ouverte, setOuverte, total, sommaire, large, defilementColonne, userId: me.data?.id ?? null };
}

export type Barre = ReturnType<typeof useBarreMessagerie>;

// L'entrée Messagerie de la barre de navigation. Un lien vers /messagerie dont
// le clic simple ouvre le panneau : ⌘-clic et clic molette gardent l'onglet.
// `label`: the visible caption under the icon (white mobile tab bar); `onLight`: badge ring for a light background;
// `dense`: the small badge of the mockups (14 px); on the rail (dark) it sits in the corner of the entry, on the mobile bar (light) next to the icon.
export function EntreeMessagerie({ barre, className, actif, taille, label, onLight = false, dense = false, bulle = false }: { barre: Barre; className: string; actif: string; taille?: number; label?: string; onLight?: boolean; dense?: boolean; bulle?: boolean }) {
  const ecrivent = useEcriventPartout();
  const etiquette = etiquetteEntree(barre.total);
  const ecrit = ecrivent.length > 0 ? phraseEcrit(ecrivent) : "";
  const pinnedToEntry = dense && !onLight;
  const badgePlace = pinnedToEntry ? "right-px top-px" : dense ? "-right-2.5 -top-1" : "-right-2.5 -top-2";
  const surClic = (e: MouseEvent<HTMLAnchorElement>) => {
    if (barre.surLaMessagerie || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
    e.preventDefault();
    if (barre.ouvert) barre.fermer();
    else barre.ouvrir();
  };
  return (
    <NavLink
      to="/messagerie"
      onClick={surClic}
      data-entree-messagerie=""
      aria-label={etiquette}
      data-tip={ecrit ? `${etiquette} (${ecrit})` : etiquette}
      aria-expanded={barre.surLaMessagerie ? undefined : barre.ouvert}
      aria-controls={barre.surLaMessagerie || !barre.ouvert ? undefined : ID_PANNEAU}
      className={({ isActive }) => `${className} ${isActive || barre.ouvert ? actif : ""}`}
    >
      {bulle && barre.total > 0 && <span aria-hidden="true" className="bulle-halo" />}
      <span className={`${pinnedToEntry ? "" : "relative "}inline-flex`} data-bulle-icone={bulle ? "" : undefined}>
        <Icon name="messagerie" size={taille} />
        {barre.total > 0 && (
          <span
            aria-hidden="true"
            data-testid="entree-non-lus"
            className={`unread-badge absolute rounded-full bg-alerte text-center font-bold text-white ${badgePlace} ${dense ? "min-w-3.5 px-[3px] text-[9px] leading-3.5" : "min-w-[1.125rem] px-1 text-[11px] leading-[1.125rem]"} ring-2 ${onLight || bulle ? "ring-white" : "ring-encre"}`}
          >
            {barre.total > 99 ? "99+" : barre.total}
          </span>
        )}
        {ecrit && bulle && (
          <span
            aria-hidden="true"
            data-testid="entree-ecrit"
            className="bulle-ecrit absolute -left-5 -top-4 inline-flex h-5 items-center gap-[3px] rounded-full rounded-br-[4px] bg-white px-1.5 shadow-menu"
          >
            <span className="size-1 rounded-full bg-prune" />
            <span className="size-1 rounded-full bg-prune" />
            <span className="size-1 rounded-full bg-prune" />
          </span>
        )}
        {ecrit && !bulle && (
          <span
            aria-hidden="true"
            data-testid="entree-ecrit"
            className={`absolute -bottom-1 -right-1.5 h-2.5 w-2.5 animate-pulse rounded-full bg-point-miel ring-2 ${onLight ? "ring-encre" : "ring-white"} motion-reduce:animate-none`}
          />
        )}
      </span>
      {label && <span aria-hidden="true">{label}</span>}
    </NavLink>
  );
}

// « Julie Exemple écrit un message. », dit une fois par personne et par 30 s,
// tant que ni le panneau ni la pleine page ne le disent déjà.
// La zone n'existe que tant que quelqu'un écrit : elle naît vide, la phrase y
// arrive 50 ms plus tard (`useAnnonceDe`), et elle est donc lue.
export function AnnonceEcritEntree({ barre }: { barre: Barre }) {
  const annonce = useAnnonceEcritPartout();
  const ecrivent = useEcriventPartout();
  if (!annonce && ecrivent.length === 0) return null;
  return (
    <p role="status" className="sr-only" data-testid="annonce-ecrit-entree">
      {barre.ouvert || barre.surLaMessagerie ? "" : annonce}
    </p>
  );
}

const focus = "focus-visible:outline-2 focus-visible:outline-prune";

export function PanneauMessagerie({ barre }: { barre: Barre }) {
  if (!barre.ouvert) return null;
  return <Panneau barre={barre} />;
}

function Panneau({ barre }: { barre: Barre }) {
  const boite = useRef<HTMLDivElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const colonne = useRef<HTMLDivElement>(null);
  const modal = !barre.large;
  const { ouverte, setOuverte, sommaire, userId, fermer } = barre;

  // À l'ouverture, le focus va au titre du panneau (pas au champ de
  // recherche : au doigt, le clavier s'ouvrirait). Une conversation ouverte
  // d'emblée prend le focus elle-même, sur son titre.
  useEffect(() => {
    if (!ouverte) titre.current?.focus({ preventScroll: true });
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // Au téléphone, le reste de la page devient inerte derrière le panneau.
  useEffect(() => {
    if (!modal) return;
    const autour = [...document.querySelectorAll<HTMLElement>("[data-shell-fond]")];
    for (const e of autour) e.toggleAttribute("inert", true);
    return () => {
      for (const e of autour) e.toggleAttribute("inert", false);
    };
  }, [modal]);

  // La colonne retrouve sa position de défilement, d'une conversation à
  // l'autre et d'une ouverture à l'autre (#1864).
  useLayoutEffect(() => {
    if (!ouverte && colonne.current) colonne.current.scrollTop = barre.defilementColonne.current;
  }, [ouverte]); // eslint-disable-line react-hooks/exhaustive-deps

  const openMap = ouverte && mapOf(ouverte);
  const choisir = (o: Ouverte) => setOuverte(o);
  const retour = () => {
    const quittee = ouverte;
    setOuverte(null);
    window.setTimeout(() => {
      const ligne = quittee && boite.current?.querySelector<HTMLElement>(`[data-conversation="${quittee.lieu}-${quittee.id}"]`);
      // Sans défiler : la colonne vient de retrouver sa position, où était la ligne.
      (ligne ?? titre.current)?.focus({ preventScroll: true });
    }, 0);
  };
  const [annonce, setAnnonce] = useState("");
  const partir = (phrase: string) => {
    setOuverte(null);
    setAnnonce("");
    window.setTimeout(() => {
      setAnnonce(phrase);
      titre.current?.focus({ preventScroll: true });
    }, 50);
  };

  const clavier = (e: KeyboardEvent<HTMLDivElement>) => {
    // Ce qui vit dans un portail (menus, dialogues) remonte ici par React sans
    // être dans le panneau : il gère ses touches lui-même.
    if (e.defaultPrevented || !boite.current?.contains(e.target as Node)) return;
    if (e.key === "Escape") {
      e.preventDefault();
      fermer();
    } else if (e.key === "Tab" && modal) {
      const pris = [...boite.current.querySelectorAll<HTMLElement>('a[href], button, input, select, textarea, [tabindex="0"], [contenteditable="true"]')].filter(
        (x) => !x.hasAttribute("disabled") && x.getClientRects().length > 0,
      );
      const premier = pris[0];
      const dernier = pris[pris.length - 1];
      const actif = document.activeElement;
      if (e.shiftKey && (actif === premier || actif === titre.current)) {
        e.preventDefault();
        dernier?.focus();
      } else if (!e.shiftKey && actif === dernier) {
        e.preventDefault();
        premier?.focus();
      }
    }
  };

  return (
    <div
      ref={boite}
      id={ID_PANNEAU}
      role="dialog"
      aria-modal={modal ? true : undefined}
      aria-labelledby="panneau-messagerie-titre"
      onKeyDown={clavier}
      data-mode={modal ? "plein-ecran" : "cote"}
      className={
        modal
          ? "fixed inset-0 z-30 flex flex-col bg-fond-vide pb-[env(safe-area-inset-bottom)] print:hidden"
          : "fixed inset-y-4 right-4 z-30 flex w-[26rem] max-w-[calc(100vw-8rem)] flex-col overflow-hidden rounded-[28px] border border-encre/10 bg-fond-vide shadow-2xl print:hidden"
      }
    >
      <div className="flex flex-none items-center gap-1 border-b border-encre/10 py-1 pl-4 pr-1">
        <h2 id="panneau-messagerie-titre" ref={titre} tabIndex={-1} className="m-0 min-w-0 flex-1 truncate text-lg font-black text-encre focus:outline-none">
          Messagerie
        </h2>
        <Link
          to={openMap ? mapLink(openMap, null) : ouverte && isOurs(ouverte) ? lienMessagerie(ouverte.lieu, ouverte.id, null) : lienMessagerie(null, null, null)}
          className={`inline-flex min-h-11 flex-none items-center rounded-lg px-2 text-sm font-bold text-prune underline ${focus}`}
        >
          Ouvrir en grand
        </Link>
        <button
          type="button"
          onClick={() => fermer()}
          aria-label="Fermer la Messagerie"
          title="Fermer la Messagerie"
          className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste ${focus}`}
        >
          <span aria-hidden="true">✕</span>
        </button>
      </div>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <div className="flex min-h-0 flex-1 flex-col px-3 pb-3 pt-2">
        {openMap ? (
          <MapDiscussion
            key={`${openMap.side}-${openMap.id}`}
            hubId={null}
            mapId={openMap.id}
            side={openMap.side}
            panel={{ back: retour, choose: (side) => setOuverte({ lieu: placeOf(side), id: openMap.id }) }}
          />
        ) : ouverte && isOurs(ouverte) ? (
          userId !== null ? (
            <Fil key={`${ouverte.lieu}-${ouverte.id}`} hubId={null} userId={userId} lieu={ouverte.lieu} id={ouverte.id} panneau={{ retour, partir }} />
          ) : (
            <p role="status" className="m-0 text-texte-discret">
              Chargement de la conversation…
            </p>
          )
        ) : (
          <div
            ref={colonne}
            onScroll={(e) => {
              barre.defilementColonne.current = e.currentTarget.scrollTop;
            }}
            className="-mx-1 min-h-0 flex-1 overflow-y-auto px-1"
          >
            {sommaire.isPending ? (
              <p role="status" className="m-0 text-texte-discret">
                Chargement des conversations…
              </p>
            ) : sommaire.isError && !sommaire.data ? (
              <div role="alert" className="flex flex-wrap items-center gap-3">
                <p className="m-0">Impossible de charger tes conversations.</p>
                <button
                  type="button"
                  onClick={() => void sommaire.refetch()}
                  className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-[15px] font-bold text-white ${focus}`}
                >
                  Réessayer
                </button>
              </div>
            ) : sommaire.data ? (
              <Colonne s={sommaire.data} ouverte={null} vue={null} hubId={null} choisir={choisir} />
            ) : null}
          </div>
        )}
      </div>
    </div>
  );
}
