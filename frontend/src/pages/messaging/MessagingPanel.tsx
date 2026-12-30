import { useCallback, useEffect, useLayoutEffect, useRef, useState, type KeyboardEvent, type MouseEvent } from "react";
import { useNewSon } from "./Sound";
import { Link, NavLink, useLocation } from "react-router";
import { useMe } from "../../api/me";
import { useMapRooms, type MapRef } from "../../api/mapRooms";
import { useTableOfContents, type Venue, type Row, type TableOfContents } from "../../api/messaging";
import { Icon } from "../../ui/Icon";
import { correspond, Thread, messagingLink, mapLink } from "./Thread";
import { MapDiscussion } from "./maps/MapDiscussion";
import { placeOf, sideOf, unreadSides } from "./maps/MapRoomList";
import { Column, type Conversation } from "./Messaging";
import { writtenSentence, useEverywhereWrittenAnnouncement, useWriteEverywhere, useActualTime } from "./RealTime";

// Le panneau Messagerie de la barre de navigation, d'après celui de la My Bar
// v1 (`_my_bar.html.erb`, `messagerie_panneau_controller.js`) : l'entrée
// Messagerie l'ouvre depuis n'importe quel écran, sans quitter la page, et la
// même entrée le referme. Il contient la colonne et une conversation compacte
// avec son champ d'envoi, et « Ouvrir en grand » mène à /messaging.
//
// Au bureau, il se pose sur le côté et la page reste vivante (le mode « sur le
// côté » de la v1) : pas de focus piégé, Échap le referme quand le focus est
// dedans. Au téléphone, il prend tout l'écran : c'est un dialogue modal, le
// focus y reste, et le reste de la page est inerte.
//
// L'entrée garde le compte des messages non lus (la boule de la v1, sans les
// conversations en sourdine) et le point « … écrit » quand quelqu'un écrit dans
// une conversation où l'on est. Sur /messaging, elle reste un simple lien :
// le panneau ferait doublon avec la pleine page.

export const PANEL_ID = "panneau-messagerie";
const WIDE = "(min-width: 1024px)";

type Open = Conversation;
const isOurs = (o: Open): o is { lieu: Venue; id: number } => o.lieu !== "map" && o.lieu !== "client";
const mapOf = (o: Open): MapRef | null => (o.lieu === "map" || o.lieu === "client" ? { id: o.id, side: sideOf(o.lieu) } : null);

// Le compte de la boule : la somme des non-lus de chaque conversation, une
// seule fois chacune (une conversation non lue est aussi dans sa section), sans
// celles en sourdine (v1 : `ReadingQueue`, #1447).
export function countUnread(s: TableOfContents | undefined): { total: number; lignes: Row[] } {
  if (!s) return { total: 0, lignes: [] };
  const views = new Map<string, Row>();
  const all: Row[] = [
    ...(s.non_lus ?? []),
    ...(s.favoris ?? []),
    ...(s.qg?.canaux ?? []),
    ...(s.sections ?? []).flatMap((x) => x.canaux),
    ...(s.directs ?? []),
  ];
  for (const l of all) if (!l.sourdine && l.non_lus > 0) views.set(`${l.lieu}-${l.id}`, l);
  const rows = [...views.values()];
  return { total: rows.reduce((n, l) => n + l.non_lus, 0), lignes: rows };
}

export const entryLabel = (n: number) => (n > 0 ? `Messagerie, ${n} non lu${n > 1 ? "s" : ""}` : "Messagerie");

function useWide() {
  const [wide, setWide] = useState(() => (typeof window.matchMedia === "function" ? correspond(WIDE) : true));
  useEffect(() => {
    if (typeof window.matchMedia !== "function") return;
    const mq = window.matchMedia(WIDE);
    const follow = () => setWide(mq.matches);
    follow();
    mq.addEventListener?.("change", follow);
    return () => mq.removeEventListener?.("change", follow);
  }, []);
  return wide;
}

// L'état partagé entre les deux entrées (rail du bureau, barre du téléphone)
// et le panneau. Tenu par le Shell, il survit à la fermeture : on rouvre là où
// on l'avait laissé, la colonne à sa position de défilement (#1864).
// `actif` false: a member session, which has no messaging (nothing is fetched).
export function useMessagingBar(active = true) {
  const location = useLocation();
  const onMessaging = location.pathname === "/messaging" || location.pathname.startsWith("/messaging/");
  const me = useMe();
  const tableOfContents = useTableOfContents(null, active && Boolean(me.data));
  const { total: ours, lignes: rows } = countUnread(tableOfContents.data);
  // The discussions of the hub's maps in Terranova count like the others.
  const unreadMaps = unreadSides(useMapRooms(null, active && Boolean(me.data)).data?.rooms ?? []);
  const total = ours + unreadMaps.reduce((n, r) => n + r.unread, 0);
  // The new-message chime, once for the whole shell (the bubble, the rail
  // and the full page all read this same count).
  useNewSon(tableOfContents.data ? total : null);
  const wide = useWide();
  const [isOpen, setOpen] = useState(false);
  const [opened, setIsOpen] = useState<Open | null>(null);
  const columnScroll = useRef(0);
  const visible = isOpen && !onMessaging;

  // Le temps réel suit la colonne partout (la boule, le point « écrit ») et la
  // conversation du panneau quand elle est sous les yeux. Sur /messaging,
  // c'est la page qui s'abonne.
  useActualTime(onMessaging ? null : tableOfContents.data?.hub.id, null, visible && opened && isOurs(opened) ? opened : null);

  const renderFocus = useCallback(() => {
    // L'entrée visible (le rail au bureau, la barre au téléphone).
    const entry = [...document.querySelectorAll<HTMLElement>("[data-messaging-entry]")].find((e) => e.offsetParent !== null || e.getClientRects().length > 0);
    (entry ?? document.querySelector<HTMLElement>("[data-messaging-entry]"))?.focus();
  }, []);

  const close = useCallback(
    (focus = true) => {
      setOpen(false);
      if (focus) window.setTimeout(renderFocus, 0);
    },
    [renderFocus],
  );

  const open = () => {
    // Du nouveau à un seul endroit : on y mène tout droit (v1, `nouveau=1`) ;
    // à plusieurs, la colonne, qui les met en tête. Rien de neuf : là où on
    // l'avait laissé.
    const news: Open[] = [...rows.map((l) => ({ lieu: l.lieu, id: l.id })), ...unreadMaps.map((r) => ({ lieu: placeOf(r.side), id: r.room.id }))];
    if (news.length === 1) setIsOpen(news[0]!);
    else if (news.length > 1) setIsOpen(null);
    setOpen(true);
  };

  // Une visite ailleurs : au téléphone (plein écran), on rend la page ; au
  // bureau, le panneau reste sur le côté. La pleine page de la Messagerie le
  // remplace toujours.
  const path = location.pathname;
  const previous = useRef(path);
  useEffect(() => {
    if (previous.current === path) return;
    previous.current = path;
    if (onMessaging || !wide) setOpen(false);
  }, [path, onMessaging, wide]);

  return { onMessaging, ouvert: visible, ouvrir: open, fermer: close, open: opened, setOpen: setIsOpen, total, sommaire: tableOfContents, wide, columnScroll, userId: me.data?.id ?? null };
}

export type Bar = ReturnType<typeof useMessagingBar>;

// L'entrée Messagerie de la barre de navigation. Un lien vers /messaging dont
// le clic simple ouvre le panneau : ⌘-clic et clic molette gardent l'onglet.
// `label`: the visible caption under the icon (white mobile tab bar); `onLight`: badge ring for a light background;
// `dense`: the small badge of the mockups (14 px); on the rail (dark) it sits in the corner of the entry, on the mobile bar (light) next to the icon.
export function MessagingEntry({ barre: bar, className, actif: active, taille: size, label, onLight = false, dense = false, bubble = false }: { barre: Bar; className: string; actif: string; taille?: number; label?: string; onLight?: boolean; dense?: boolean; bubble?: boolean }) {
  const typing = useWriteEverywhere();
  const caption = entryLabel(bar.total);
  const written = typing.length > 0 ? writtenSentence(typing) : "";
  const pinnedToEntry = dense && !onLight;
  const badgePlace = pinnedToEntry ? "right-px top-px" : dense ? "-right-2.5 -top-1" : "-right-2.5 -top-2";
  const onClick = (e: MouseEvent<HTMLAnchorElement>) => {
    if (bar.onMessaging || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
    e.preventDefault();
    if (bar.ouvert) bar.fermer();
    else bar.ouvrir();
  };
  return (
    <NavLink
      to="/messaging"
      onClick={onClick}
      data-messaging-entry=""
      aria-label={caption}
      data-tip={written ? `${caption} (${written})` : caption}
      aria-expanded={bar.onMessaging ? undefined : bar.ouvert}
      aria-controls={bar.onMessaging || !bar.ouvert ? undefined : PANEL_ID}
      className={({ isActive }) => `${className} ${isActive || bar.ouvert ? active : ""}`}
    >
      {bubble && bar.total > 0 && <span aria-hidden="true" className="bulle-halo" />}
      <span className={`${pinnedToEntry ? "" : "relative "}inline-flex`} data-bubble-icon={bubble ? "" : undefined}>
        <Icon name="messaging" size={size} />
        {bar.total > 0 && (
          <span
            aria-hidden="true"
            data-testid="entree-non-lus"
            className={`unread-badge absolute rounded-full bg-alerte text-center font-bold text-white ${badgePlace} ${dense ? "min-w-3.5 px-[3px] text-[9px] leading-3.5" : "min-w-[1.125rem] px-1 text-[11px] leading-[1.125rem]"} ring-2 ${onLight || bubble ? "ring-white" : "ring-encre"}`}
          >
            {bar.total > 99 ? "99+" : bar.total}
          </span>
        )}
        {written && bubble && (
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
        {written && !bubble && (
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
// arrive 50 ms plus tard (`useAnnouncementOf`), et elle est donc lue.
export function EntryWrittenAnnouncement({ barre: bar }: { barre: Bar }) {
  const announcement = useEverywhereWrittenAnnouncement();
  const typing = useWriteEverywhere();
  if (!announcement && typing.length === 0) return null;
  return (
    <p role="status" className="sr-only" data-testid="annonce-ecrit-entree">
      {bar.ouvert || bar.onMessaging ? "" : announcement}
    </p>
  );
}

const focus = "focus-visible:outline-2 focus-visible:outline-prune";

export function MessagingPanel({ barre: bar }: { barre: Bar }) {
  if (!bar.ouvert) return null;
  return <Panel barre={bar} />;
}

function Panel({ barre: bar }: { barre: Bar }) {
  const box = useRef<HTMLDivElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const column = useRef<HTMLDivElement>(null);
  const modal = !bar.wide;
  const { open: opened, setOpen: setIsOpen, sommaire: tableOfContents, userId, fermer: close } = bar;

  // À l'ouverture, le focus va au titre du panneau (pas au champ de
  // recherche : au doigt, le clavier s'ouvrirait). Une conversation ouverte
  // d'emblée prend le focus elle-même, sur son titre.
  useEffect(() => {
    if (!opened) title.current?.focus({ preventScroll: true });
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // Au téléphone, le reste de la page devient inerte derrière le panneau.
  useEffect(() => {
    if (!modal) return;
    const around = [...document.querySelectorAll<HTMLElement>("[data-shell-background]")];
    for (const e of around) e.toggleAttribute("inert", true);
    return () => {
      for (const e of around) e.toggleAttribute("inert", false);
    };
  }, [modal]);

  // La colonne retrouve sa position de défilement, d'une conversation à
  // l'autre et d'une ouverture à l'autre (#1864).
  useLayoutEffect(() => {
    if (!opened && column.current) column.current.scrollTop = bar.columnScroll.current;
  }, [opened]); // eslint-disable-line react-hooks/exhaustive-deps

  const openMap = opened && mapOf(opened);
  const choose = (o: Open) => setIsOpen(o);
  const back = () => {
    const left = opened;
    setIsOpen(null);
    window.setTimeout(() => {
      const row = left && box.current?.querySelector<HTMLElement>(`[data-conversation="${left.lieu}-${left.id}"]`);
      // Sans défiler : la colonne vient de retrouver sa position, où était la ligne.
      (row ?? title.current)?.focus({ preventScroll: true });
    }, 0);
  };
  const [announcement, setAnnouncement] = useState("");
  const leave = (sentence: string) => {
    setIsOpen(null);
    setAnnouncement("");
    window.setTimeout(() => {
      setAnnouncement(sentence);
      title.current?.focus({ preventScroll: true });
    }, 50);
  };

  const keyboard = (e: KeyboardEvent<HTMLDivElement>) => {
    // Ce qui vit dans un portail (menus, dialogues) remonte ici par React sans
    // être dans le panneau : il gère ses touches lui-même.
    if (e.defaultPrevented || !box.current?.contains(e.target as Node)) return;
    if (e.key === "Escape") {
      e.preventDefault();
      close();
    } else if (e.key === "Tab" && modal) {
      const taken = [...box.current.querySelectorAll<HTMLElement>('a[href], button, input, select, textarea, [tabindex="0"], [contenteditable="true"]')].filter(
        (x) => !x.hasAttribute("disabled") && x.getClientRects().length > 0,
      );
      const first = taken[0];
      const last = taken[taken.length - 1];
      const active = document.activeElement;
      if (e.shiftKey && (active === first || active === title.current)) {
        e.preventDefault();
        last?.focus();
      } else if (!e.shiftKey && active === last) {
        e.preventDefault();
        first?.focus();
      }
    }
  };

  return (
    <div
      ref={box}
      id={PANEL_ID}
      role="dialog"
      aria-modal={modal ? true : undefined}
      aria-labelledby="panneau-messagerie-titre"
      onKeyDown={keyboard}
      data-mode={modal ? "plein-ecran" : "cote"}
      className={
        modal
          ? "fixed inset-0 z-30 flex flex-col bg-fond-vide pb-[env(safe-area-inset-bottom)] print:hidden"
          : "fixed inset-y-4 right-4 z-30 flex w-[26rem] max-w-[calc(100vw-8rem)] flex-col overflow-hidden rounded-[28px] border border-encre/10 bg-fond-vide shadow-2xl print:hidden"
      }
    >
      <div className="flex flex-none items-center gap-1 border-b border-encre/10 py-1 pl-4 pr-1">
        <h2 id="panneau-messagerie-titre" ref={title} tabIndex={-1} className="m-0 min-w-0 flex-1 truncate text-lg font-black text-encre focus:outline-none">
          Messagerie
        </h2>
        <Link
          to={openMap ? mapLink(openMap, null) : opened && isOurs(opened) ? messagingLink(opened.lieu, opened.id, null) : messagingLink(null, null, null)}
          className={`inline-flex min-h-11 flex-none items-center rounded-lg px-2 text-sm font-bold text-prune underline ${focus}`}
        >
          Ouvrir en grand
        </Link>
        <button
          type="button"
          onClick={() => close()}
          aria-label="Fermer la Messagerie"
          title="Fermer la Messagerie"
          className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste ${focus}`}
        >
          <span aria-hidden="true">✕</span>
        </button>
      </div>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <div className="flex min-h-0 flex-1 flex-col px-3 pb-3 pt-2">
        {openMap ? (
          <MapDiscussion
            key={`${openMap.side}-${openMap.id}`}
            hubId={null}
            mapId={openMap.id}
            side={openMap.side}
            panel={{ back: back, choose: (side) => setIsOpen({ lieu: placeOf(side), id: openMap.id }) }}
          />
        ) : opened && isOurs(opened) ? (
          userId !== null ? (
            <Thread key={`${opened.lieu}-${opened.id}`} hubId={null} userId={userId} lieu={opened.lieu} id={opened.id} panel={{ retour: back, leave }} />
          ) : (
            <p role="status" className="m-0 text-texte-discret">
              Chargement de la conversation…
            </p>
          )
        ) : (
          <div
            ref={column}
            onScroll={(e) => {
              bar.columnScroll.current = e.currentTarget.scrollTop;
            }}
            className="-mx-1 min-h-0 flex-1 overflow-y-auto px-1"
          >
            {tableOfContents.isPending ? (
              <p role="status" className="m-0 text-texte-discret">
                Chargement des conversations…
              </p>
            ) : tableOfContents.isError && !tableOfContents.data ? (
              <div role="alert" className="flex flex-wrap items-center gap-3">
                <p className="m-0">Impossible de charger tes conversations.</p>
                <button
                  type="button"
                  onClick={() => void tableOfContents.refetch()}
                  className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-[15px] font-bold text-white ${focus}`}
                >
                  Réessayer
                </button>
              </div>
            ) : tableOfContents.data ? (
              <Column s={tableOfContents.data} open={null} vue={null} hubId={null} choose={choose} />
            ) : null}
          </div>
        )}
      </div>
    </div>
  );
}
