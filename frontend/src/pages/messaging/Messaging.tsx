import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Link, useLocation, useNavigate, useParams, useSearchParams } from "react-router";
import { useMe } from "../../api/me";
import { useMapRooms, type MapRoom, type MapSide } from "../../api/mapRooms";
import { usePresence, useTableOfContents, type Venue, type Row, type TableOfContents } from "../../api/messaging";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { NewChannel, NewDirect } from "./Management";
import { toggleSon, playSon, useSonActive } from "./Sound";
import { toPhone, center, Thread, messagingLink, viewLink, placeFromSegment } from "./Thread";
import { MapDiscussion } from "./maps/MapDiscussion";
import { MapRoomRow, MapRoomSection, placeOf, sideOf, sortRooms, unreadSides } from "./maps/MapRoomList";
import { ThreadPanel } from "./ThreadPanel";
import { writtenSentence, useTyping, useActualTime } from "./RealTime";
import { ThreadView, GuardView } from "./Views";

// La Messagerie v2, d'après l'écran v1 `/messaging` (« façon Slack ») : à gauche
// la colonne (non lus en tête, favoris, QG, canaux rangés par dossier, messages
// directs), à droite la conversation ouverte. Sur téléphone, l'une ou l'autre.
// La colonne reste montée quand on change de conversation : sa position de
// défilement est gardée, comme en v1.
//
// Le hub est celui de la session (comme en v1) ; avec plusieurs hubs, un
// sélecteur pose `?hub=` et chaque lien le garde.
//
// Un fil de discussion ouvert (`/messaging/:place/:id/thread/:root`) se pose à
// droite de la conversation sur un grand écran, à sa place sur un petit. Les
// vues « Fils » et « Gardés de côté » prennent la place de la conversation.

const flat = (s: string) => s.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

type View = "fils" | "gardes";
// A conversation of ours, or one side of a map of Semisto Terranova: its team's, or its client's.
export type Conversation = { location: Venue | "map" | "client"; id: number };

export function Messaging({ view = null, mapSide = "team" }: { view?: View | null; mapSide?: MapSide }) {
  const { place: placeParam, id: rawId, mapId: mapParam, root: rootParam } = useParams();
  const [params, setParams] = useSearchParams();
  const me = useMe();
  const hubs = me.data?.hubs ?? [];
  // `?hub=` ne vaut que s'il nomme un de mes hubs ; sinon, celui de la session.
  const hubParam = params.get("hub");
  const hubId = hubParam && hubs.some((h) => String(h.id) === hubParam) ? Number(hubParam) : null;
  // Avec `?hub=`, on attend de savoir s'il est des miens avant de demander la colonne.
  const tableOfContents = useTableOfContents(hubId, !hubParam || Boolean(me.data));
  const title = useRef<HTMLHeadingElement>(null);
  const [refocus, setRefocus] = useState(false);
  // Après « Quitter la conversation » : la Messagerie le dit, et le focus va
  // au titre, et y reste (l'effet « au téléphone » ci-dessous s'efface).
  // L'annonce est gardée ici, puis retirée de l'historique pour qu'un retour
  // arrière ne la rejoue pas (`?hub=` est conservé).
  const location = useLocation();
  const navigate = useNavigate();
  const receivedAnnouncement = (location.state as { announcement?: string } | null)?.announcement ?? "";
  const [announcement, setAnnouncement] = useState("");
  useEffect(() => {
    if (!receivedAnnouncement) return;
    // Vider puis remplir : la même phrase deux fois de suite se redit.
    setAnnouncement("");
    window.setTimeout(() => setAnnouncement(receivedAnnouncement), 50);
    title.current?.focus({ preventScroll: true });
    navigate({ pathname: location.pathname, search: location.search, hash: location.hash }, { replace: true, state: null });
  }, [receivedAnnouncement, location.key]); // eslint-disable-line react-hooks/exhaustive-deps

  const venue: Venue | null = placeFromSegment(placeParam);
  const id = Number(rawId);
  const open = venue && Number.isInteger(id) && id > 0 ? { location: venue, id } : null;
  const openKey = open ? `${open.location}-${open.id}` : null;
  const readRoot = Number(rootParam);
  const root = open && Number.isInteger(readRoot) && readRoot > 0 ? readRoot : null;
  // « Voir le message » : `?message=` désigne le message à montrer en arrivant.
  const readTarget = Number(params.get("message"));
  const target = Number.isInteger(readTarget) && readTarget > 0 ? readTarget : null;
  const mapId = Number(mapParam) > 0 ? Number(mapParam) : null;
  const mapRoot = mapId && Number(rootParam) > 0 ? Number(rootParam) : null;
  const shown: Conversation | null = mapId ? { location: placeOf(mapSide), id: mapId } : open;
  const shownKey = shown ? `${shown.location}-${shown.id}` : null;
  const hasRight = Boolean(shown || view);
  // Le temps réel : la colonne du hub montré, et la conversation ouverte.
  useActualTime(hubId ?? tableOfContents.data?.hub.id, hubId, open);

  // Fermer le fil rend le focus à sa racine dans la conversation (au résumé
  // « N réponses » s'il est là), ramenée au milieu de la zone qui défile.
  const previousThread = useRef<number | null>(root);
  useEffect(() => {
    const closed = previousThread.current;
    previousThread.current = root;
    if (!closed || root) return;
    const li = document.querySelector<HTMLElement>(`[data-message="${closed}"]`);
    const zone = li?.closest<HTMLElement>('[role="region"]');
    if (li && zone) center(zone, li);
    const summary = li?.querySelector<HTMLElement>(`[data-thread-summary="${closed}"]`);
    (summary ?? li ?? document.getElementById("fil-titre"))?.focus({ preventScroll: true });
  }, [root]);

  // Au téléphone, revenir à la liste rend le focus à la conversation qu'on quitte.
  const previous = useRef<string | null>(shownKey);
  useEffect(() => {
    const left = previous.current;
    previous.current = shownKey;
    // Une annonce reçue ne survit pas à la navigation suivante.
    if (!receivedAnnouncement) setAnnouncement("");
    if (left && !shownKey && toPhone() && !receivedAnnouncement) document.querySelector<HTMLElement>(`[data-conversation="${left}"]`)?.focus();
  }, [shownKey]); // eslint-disable-line react-hooks/exhaustive-deps

  // « Réessayer » rend le focus au titre une fois la colonne rendue.
  useEffect(() => {
    if (!refocus || tableOfContents.isFetching) return;
    title.current?.focus();
    setRefocus(false);
  }, [refocus, tableOfContents.isFetching, tableOfContents.status]);

  const header = (
    <h1 ref={title} tabIndex={-1} data-free-title="" className="m-0 min-w-0 flex-1 truncate text-h2 font-black leading-tight text-encre focus:outline-none">
      Messagerie
    </h1>
  );

  return (
    // The whole screen is the content area: the conversation card runs down to
    // the bottom edge (like the mock-up), only the list keeps the My Bar reserve
    // so the floating My Bar sits under it; messages scroll inside the card.
    // `relative` holds every `sr-only` label (« (en ligne) », unread counts) of the
    // scrolling lists: without a positioned ancestor, such a label sat at its
    // place far down the list and made the whole document scrollable, and the
    // page jumped up when a thread opened.
    <div data-messaging-page="" className="relative flex h-[calc(100dvh-1.5rem-6rem-env(safe-area-inset-bottom))] flex-col overflow-hidden md:-mb-[calc(var(--spacing-reserve-bas)-1.25rem)] md:h-[calc(100dvh-var(--spacing-page-haut)-1.25rem)] md:flex-row md:gap-5">
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <div className={`flex min-h-0 min-w-0 flex-col md:w-[264px] md:flex-none md:pb-[calc(var(--spacing-reserve-bas)-1.25rem)] ${hasRight ? "hidden md:flex" : ""}`}>
        {hubs.length > 1 && (
          <label className="mb-2 flex flex-col gap-1 px-2 text-pastille font-bold text-texte-discret">
            Hub
            <select
              value={String(hubId ?? tableOfContents.data?.hub.id ?? me.data?.current_hub?.id ?? "")}
              onChange={(e) => setParams({ hub: e.target.value })}
              className="h-9 rounded-ligne border border-filet-champ bg-white px-2.5 text-courant font-normal text-encre focus-visible:outline-2 focus-visible:outline-prune"
            >
              {hubs.map((h) => (
                <option key={h.id} value={h.id}>
                  {h.name}
                </option>
              ))}
            </select>
          </label>
        )}
        {tableOfContents.isPending ? (
          <>
            <div className="flex min-h-[29px] items-center px-2">{header}</div>
            <p role="status" className="m-0 mt-3 px-2 text-courant text-texte-discret">
              Chargement des conversations…
            </p>
          </>
        ) : tableOfContents.isError && !tableOfContents.data ? (
          <>
            <div className="flex min-h-[29px] items-center px-2">{header}</div>
            <div role="alert" className="mt-3 flex flex-col items-start gap-2 px-2">
              <p className="m-0 text-courant">Impossible de charger tes conversations.</p>
              <button
                type="button"
                onClick={() => {
                  setRefocus(true);
                  void tableOfContents.refetch();
                }}
                className="inline-flex min-h-9 items-center rounded-full bg-encre px-4 text-courant font-bold text-white focus-visible:outline-2 focus-visible:outline-prune"
              >
                Réessayer
              </button>
            </div>
          </>
        ) : (
          <Column s={tableOfContents.data} open={shown} view={view} hubId={hubId} header={header} />
        )}
      </div>

      <div className={`relative flex min-h-0 min-w-0 flex-1 flex-col md:overflow-hidden md:rounded-carte md:bg-white md:shadow-carte-douce ${hasRight ? "" : "hidden md:flex"}`}>
        {view ? (
          // Fils and Gardés de côté scroll inside the pane: the screen has a
          // fixed height, so a long list was cut off (on a phone above all).
          <div className="relative min-h-0 flex-1 overflow-y-auto pb-4 md:px-6 md:py-5" data-scrolling-view="">
            {view === "fils" ? <ThreadView hubId={hubId} /> : <GuardView hubId={hubId} status={params.get("status") === "completed" ? "completed" : "open"} />}
          </div>
        ) : mapId ? (
          <MapDiscussion key={`${hubId}-${mapId}-${mapSide}`} hubId={hubId} mapId={mapId} side={mapSide} root={mapRoot} target={target} />
        ) : open ? (
          me.data ? (
            <>
              <div className={`flex min-h-0 min-w-0 flex-1 flex-col ${root ? "hidden lg:flex" : ""}`}>
                <Thread key={`${hubId}-${openKey}`} hubId={hubId} userId={me.data.id} location={open.location} id={open.id} target={root ? null : target} />
              </div>
              {root && (
                // The open thread: a 420 px drawer laid over the conversation
                // on a large screen, the whole card on a smaller one.
                <div className="flex h-full min-h-0 w-full min-w-0 flex-col bg-white lg:absolute lg:inset-y-0 lg:right-0 lg:z-20 lg:w-[420px] lg:border-l lg:border-encre/10 lg:shadow-menu">
                  <ThreadPanel key={`${hubId}-${openKey}-${root}`} hubId={hubId} userId={me.data.id} location={open.location} id={open.id} root={root} target={target} />
                </div>
              )}
            </>
          ) : (
            <p role="status" className="m-0 p-6 text-texte-discret">
              Chargement de la conversation…
            </p>
          )
        ) : (
          <div className="flex flex-1 flex-col items-center justify-center gap-2 p-8 text-center">
            <span aria-hidden="true" className="mb-2 inline-flex h-12 w-12 items-center justify-center rounded-full bg-tuile-lavande text-prune">
              <Icon name="messaging" size={22} />
            </span>
            <h2 className="m-0 text-h2 font-black text-encre">Choisis un canal ou une conversation</h2>
            <p className="m-0 max-w-sm text-courant text-texte-discret">
              Les canaux sont les salons de tes équipes et activités, rangés par dossier. Les messages directs sont tes conversations privées.
            </p>
          </div>
        )}
      </div>
    </div>
  );
}

const unreadCount = (n: number) => `${n} message${n > 1 ? "s" : ""} non lu${n > 1 ? "s" : ""}`;

// `choisir` : dans le panneau de la barre de navigation, un clic simple sur une
// conversation l'ouvre dans le panneau ; le lien garde son adresse (⌘-clic,
// clic molette ouvrent la pleine page dans un onglet).
// `entete` : the page's title, set on the left of the « new » buttons; the
// side panel has its own header, so the buttons sit beside the search there.
export function Column({
  s,
  open,
  view,
  hubId,
  choose,
  header,
}: {
  s: TableOfContents;
  open: Conversation | null;
  view: View | null;
  hubId: number | null;
  choose?: (l: Conversation) => void;
  header?: ReactNode;
}) {
  const [search, setSearch] = useState("");
  const reason = flat(search.trim());
  const guard = <T extends Row>(rows: T[]) => (reason ? rows.filter((l) => flat(l.name).includes(reason)) : rows);
  // Folded sections (kept per browser) still show what is unread or open, like
  // Slack; a search unfolds everything.
  const { folded: isFolded, toggle } = useFoldedSections();
  const folded = (key: string) => !reason && isFolded(key);
  const visibleRemainder = <T extends Row>(key: string, rows: T[]) =>
    folded(key) ? rows.filter((l) => l.unread > 0 || (open?.location === l.location && open.id === l.id)) : rows;

  const groupList = useMemo(() => {
    const g: { key: string; title: string; color?: string | null; star?: boolean; rows: Row[] }[] = [];
    g.push({ key: "non-lus", title: "Non lus", rows: s.unread });
    g.push({ key: "favoris", title: "Favoris", star: true, rows: s.favorites });
    if (s.qg) g.push({ key: "qg", title: s.qg.title, color: "var(--color-prune)", rows: s.qg.channels });
    for (const section of s.sections) g.push({ key: section.key, title: section.title ?? "Autres canaux", color: section.color, rows: section.channels });
    return g;
  }, [s]);

  const visible = groupList.map((g) => ({ ...g, rows: guard(g.rows) })).filter((g) => g.rows.length > 0);
  const direct = guard(s.directs);
  // Les canaux des projets archivés : tous pendant une recherche ; sinon,
  // seulement celui qui est ouvert (v1, `_sommaire`, « Archivés »).
  const archives = s.archives ?? [];
  const archivesVisible = reason ? guard(archives) : archives.filter((a) => open?.location === "canal" && a.id === open.id);
  // La pastille « En ligne », pour un message direct à deux seulement (v1 :
  // un groupe n'a pas « une » personne en ligne) ; le battement la tient à jour.
  const single = (l: Row) => (l.location === "direct" && !l.group && l.participants.length === 1 ? l.participants[0]! : null);
  const presence = usePresence(
    hubId,
    [...s.unread, ...s.directs].map(single).filter((p) => p !== null).map((p) => p.id),
  );
  const online = (l: Row) => {
    const p = single(l);
    return p ? (presence.data ? presence.data.has(p.id) : Boolean(p.online)) : false;
  };
  // « Projets de design »: the discussions of the team's maps in Terranova. The
  // unread ones are on top with the others.
  const maps = useMapRooms(hubId).data ?? null;
  const rooms = useMemo(() => sortRooms(maps?.rooms ?? []), [maps]);
  const foundRooms = reason ? rooms.filter((r) => flat(r.name).includes(reason)) : rooms;
  const unreadLines = unreadSides(foundRooms);
  const openSide = open?.location === "map" || open?.location === "client" ? sideOf(open.location) : null;
  const openMap = openSide ? open!.id : null;
  // A project has one row in its section, whichever side is open, and one for
  // each side where something waits among the unread.
  const mapRow = (room: MapRoom, side: MapSide = "team", unread = room.unread, current = room.id === openMap) => {
    return (
      <MapRoomRow
        key={`${side}-${room.id}`}
        room={room}
        side={side}
        hubId={hubId}
        current={current}
        className={`${classeRowClass} ${current ? activeClass : unread > 0 ? "font-bold text-encre" : "text-encre-douce"}`}
        onChoose={choose && ((map) => choose({ location: placeOf(map.side), id: map.id }))}
      />
    );
  };
  const titled = visible.some((g) => g.key === "non-lus");
  const groups = unreadLines.length > 0 && !titled ? [{ key: "non-lus", title: "Non lus", rows: [] as Row[] } as (typeof visible)[number], ...visible] : visible;
  // Between « Favoris » and the channels.
  const lead = groups.filter((g) => g.key === "non-lus" || g.key === "favoris");
  const channels = groups.filter((g) => !lead.includes(g));
  const nothing = reason && foundRooms.length === 0 && visible.length === 0 && direct.length === 0 && archivesVisible.length === 0;

  const section = (g: (typeof visible)[number]) => (
    <section key={g.key} aria-labelledby={`messagerie-${g.key}`}>
      <FoldableTitle id={`messagerie-${g.key}`} folded={folded(g.key)} toggle={() => toggle(g.key)}>
        {g.star && (
          <span aria-hidden="true" className="inline-flex text-point-miel [&_path]:fill-current">
            <Icon name="star" size={11} />
          </span>
        )}
        {g.color && <span aria-hidden="true" className="inline-block h-2 w-2 flex-none rounded-full" style={{ background: g.color }} />}
        <span className="truncate">{g.title}</span>
      </FoldableTitle>
      <ul className="m-0 list-none p-0">
        {visibleRemainder(g.key, g.rows).map((l) => (
          <ConversationLink key={`${l.location}-${l.id}`} l={l} open={open} hubId={hubId} online={online(l)} choose={choose} />
        ))}
        {g.key === "non-lus" && unreadLines.map((l) => mapRow(l.room, l.side, l.unread, l.room.id === openMap && l.side === openSide))}
      </ul>
    </section>
  );

  const fresh = (
    <span className="flex flex-none items-center gap-0.5">
      <SonButton />
      <NewChannel compact hubId={hubId} link={(id) => messagingLink("canal", id, hubId)} />
      <NewDirect compact hubId={hubId} link={(id) => messagingLink("direct", id, hubId)} />
    </span>
  );
  const field = (
    <label className="relative flex min-w-0 flex-1 items-center">
      <span className="sr-only">Rechercher un canal ou une personne</span>
      <span aria-hidden="true" className="pointer-events-none absolute left-2.5 text-texte-discret">
        <Icon name="search" size={15} />
      </span>
      <input
        type="search"
        value={search}
        onChange={(e) => setSearch(e.target.value)}
        placeholder="Chercher une conversation"
        className="h-[34px] w-full rounded-ligne border border-encre/12 bg-white pl-8 pr-2.5 text-courant text-encre placeholder:text-texte-discret focus-visible:outline-2 focus-visible:outline-prune"
      />
    </label>
  );

  return (
    <nav aria-label="Conversations" className="flex min-h-0 flex-1 flex-col">
      <div className="flex-none">
        {header ? (
          <>
            <div className="flex min-h-[29px] items-center gap-2 pl-2">
              {header}
              {fresh}
            </div>
            <div className="mt-3 flex">{field}</div>
          </>
        ) : (
          <div className="flex items-center gap-1">
            {field}
            {fresh}
          </div>
        )}
      </div>
      <p role="status" className="sr-only">
        {nothing ? `Aucune conversation ne correspond à « ${search.trim()} ».` : ""}
      </p>

      <div data-conversation-list="" className="relative -mx-1 mt-3 min-h-0 flex-1 overflow-y-auto px-1 pb-4">
        <ul className="m-0 list-none p-0">
          {s.unread_threads !== null && (
            <li>
              <Link
                to={viewLink("fils", hubId)}
                aria-current={view === "fils" ? "page" : undefined}
                className={`${classeRowClass} ${view === "fils" ? activeClass : s.unread_threads > 0 ? "font-bold text-encre" : "text-encre-douce"}`}
              >
                <span aria-hidden="true" className={glyphClass}>
                  <Icon name="thread" size={15} />
                </span>
                <span className="min-w-0 flex-1 truncate">Fils</span>
                {s.unread_threads > 0 && <Badge n={s.unread_threads} />}
              </Link>
            </li>
          )}
          <li>
            <Link
              to={viewLink("gardes", hubId)}
              aria-current={view === "gardes" ? "page" : undefined}
              className={`${classeRowClass} ${view === "gardes" ? activeClass : "text-encre-douce"}`}
            >
              <span aria-hidden="true" className={glyphClass}>
                <Icon name="bookmarks" size={15} />
              </span>
              <span className="min-w-0 flex-1 truncate">Gardés de côté</span>
              {s.guards_to_process > 0 && <span className="flex-none text-pastille text-texte-discret">{s.guards_to_process} à traiter</span>}
            </Link>
          </li>
        </ul>

        {nothing && <p className="m-0 mt-3 px-2 text-courant text-texte-discret">Aucune conversation ne correspond à « {search.trim()} ».</p>}

        {lead.map(section)}

        {maps && maps.state !== "off" && !(reason && foundRooms.length === 0) && (
          <section aria-labelledby="messagerie-maps" data-testid="map-rooms">
            <FoldableTitle id="messagerie-maps" folded={folded("maps")} toggle={() => toggle("maps")}>
              <span aria-hidden="true" className="inline-block h-2 w-2 flex-none rounded-full bg-pole-heroes-fort" />
              <span className="truncate">Projets de design</span>
              <span className="ml-auto flex-none text-[10px] font-bold normal-case tracking-normal text-pole-heroes-texte">Terranova</span>
            </FoldableTitle>
            <MapRoomSection
              maps={maps}
              rooms={folded("maps") ? foundRooms.filter((r) => r.unread > 0 || r.id === openMap) : foundRooms}
              searching={Boolean(reason)}
              folded={folded("maps")}
              row={(room) => mapRow(room)}
            />
          </section>
        )}

        {channels.map(section)}

        {archivesVisible.length > 0 && (
          <section aria-labelledby="messagerie-archives">
            <h2 id="messagerie-archives" className={sectionTitleClass}>
              Archivés
            </h2>
            <ul className="m-0 list-none p-0">
              {archivesVisible.map((l) => (
                <ConversationLink key={`archive-${l.id}`} l={l} open={open} hubId={hubId} online={false} archive choose={choose} />
              ))}
            </ul>
          </section>
        )}

        {!reason && s.no_channel && (
          <p className="m-0 mt-4 px-2 text-courant text-texte-discret">Aucun canal pour l'instant. Les salons des équipes et activités dont tu es membre apparaîtront ici.</p>
        )}

        <section aria-labelledby="messagerie-directs">
          <FoldableTitle id="messagerie-directs" folded={folded("directs")} toggle={() => toggle("directs")}>
            <span className="truncate">Messages directs</span>
          </FoldableTitle>
          <ul className="m-0 list-none p-0">
            {visibleRemainder("directs", direct).map((l) => (
              <ConversationLink key={`direct-${l.id}`} l={l} open={open} hubId={hubId} online={online(l)} choose={choose} />
            ))}
          </ul>
          {!reason && s.no_direct_message && !folded("directs") && <p className="m-0 px-2 text-courant text-texte-discret">Aucun message direct pour l'instant.</p>}
        </section>
      </div>
    </nav>
  );
}

// Rows: 44 px on a phone (touch), 32 px from md up, like the mock-up.
const classeRowClass =
  "flex min-h-11 items-center gap-2 rounded-ligne px-2 text-courant no-underline hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune md:min-h-8";
const activeClass = "bg-tuile-lavande font-bold text-encre hover:bg-tuile-lavande";
const glyphClass = "flex w-5 flex-none items-center justify-center text-texte-discret";
const twoRowsClass = "line-clamp-2 py-1 leading-[1.3] [overflow-wrap:anywhere]";
const sectionTitleClass = "mb-1 mt-5 flex items-center gap-1.5 px-2 text-[11px] font-black uppercase tracking-[0.06em] text-texte-discret";

// The new-message sound, on or off for this browser. Switching it on plays
// it once, so you know what to listen for.
function SonButton() {
  const active = useSonActive();
  const label = active ? "Couper le son des nouveaux messages" : "Activer le son des nouveaux messages";
  return (
    <button
      type="button"
      aria-pressed={active}
      aria-label="Son des nouveaux messages"
      title={label}
      onClick={() => {
        toggleSon();
        if (!active) playSon();
      }}
      className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-icone transition-colors hover:bg-survol-liste hover:text-encre focus-visible:outline-2 focus-visible:outline-prune md:h-[29px] md:w-[29px] ${active ? "text-encre-douce" : "text-texte-discret"}`}
    >
      <Icon name={active ? "son" : "soundOff"} size={16} />
    </button>
  );
}

const FOLDED_KEY = "messagerie-sections-repliees";
function readFolded(): string[] {
  try {
    const v: unknown = JSON.parse(localStorage.getItem(FOLDED_KEY) ?? "[]");
    return Array.isArray(v) ? v.filter((x): x is string => typeof x === "string") : [];
  } catch {
    return [];
  }
}

function useFoldedSections() {
  const [folded, setFolded] = useState<string[]>(readFolded);
  const toggle = (key: string) =>
    setFolded((before) => {
      const after = before.includes(key) ? before.filter((c) => c !== key) : [...before, key];
      try {
        localStorage.setItem(FOLDED_KEY, JSON.stringify(after));
      } catch {
        // Private browsing: the fold lasts for the visit.
      }
      return after;
    });
  return { folded: (key: string) => folded.includes(key), toggle };
}

// A section title is a button that folds its list (the chevron turns).
function FoldableTitle({ id, folded, toggle, children }: { id: string; folded: boolean; toggle: () => void; children: ReactNode }) {
  return (
    <h2 id={id} className={sectionTitleClass}>
      <button
        type="button"
        aria-expanded={!folded}
        onClick={toggle}
        className="group -mx-1 flex min-h-8 min-w-0 flex-1 items-center gap-1.5 rounded-icone px-1 text-left uppercase tracking-[0.06em] hover:text-encre focus-visible:outline-2 focus-visible:outline-prune md:min-h-6"
      >
        <span aria-hidden="true" className={`inline-flex flex-none transition-transform duration-150 motion-reduce:transition-none ${folded ? "-rotate-90" : ""}`}>
          <Icon name="chevronDown" size={11} />
        </span>
        {children}
      </button>
    </h2>
  );
}

function Badge({ n, mention = false }: { n: number; mention?: boolean }) {
  return (
    <span className={`flex-none rounded-full px-1.5 text-[11px] font-black leading-[18px] text-white ${mention ? "bg-alerte" : "bg-encre"}`}>
      <span aria-hidden="true">{n}</span>
      <span className="sr-only">{unreadCount(n)}</span>
    </span>
  );
}

// « Projet · salon » (a project with several rooms): the room leads, the
// project follows in a muted tone, so the list reads by room name.
// A long name wraps on a second line instead of being cut.
function ChannelName({ name }: { name: string }) {
  const cut = name.indexOf(" · ");
  if (cut < 0) return <span className={twoRowsClass}>{name}</span>;
  return (
    <span className={twoRowsClass}>
      {name.slice(cut + 3)}
      <span className="font-normal text-texte-discret">
        {" · "}
        {name.slice(0, cut)}
      </span>
    </span>
  );
}

function ConversationLink({
  l,
  open,
  hubId,
  online,
  archive = false,
  choose,
}: {
  l: Row;
  open: Conversation | null;
  hubId: number | null;
  online: boolean;
  archive?: boolean;
  choose?: (l: Conversation) => void;
}) {
  const current = open?.location === l.location && open.id === l.id;
  // « … écrit » sur la ligne, comme le signal de la My Bar en v1.
  const typing = useTyping(l.location, l.id);
  const bold = l.unread > 0 && !l.mute && !current;
  const tint = current ? activeClass : l.mute ? "text-texte-discret" : bold ? "font-bold text-encre" : "text-encre-douce";
  const person = l.location === "direct" && !l.group && l.participants.length === 1 ? l.participants[0]! : null;
  return (
    <li>
      <Link
        to={messagingLink(l.location, l.id, hubId)}
        onClick={(e) => {
          if (!choose || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
          e.preventDefault();
          choose({ location: l.location, id: l.id });
        }}
        title={l.name}
        data-conversation={`${l.location}-${l.id}`}
        aria-current={current ? "page" : undefined}
        className={`${classeRowClass} ${tint}`}
      >
        {l.location === "direct" ? (
          <span aria-hidden="true" className="relative flex w-5 flex-none items-center justify-center">
            {l.cover ? (
              <img src={l.cover} alt="" className="h-5 w-5 rounded-full object-cover" />
            ) : person ? (
              <Avatar name={person.name} size={20} outline={false} />
            ) : (
              <span className="inline-flex h-5 w-5 items-center justify-center rounded-md bg-encre/8 text-[10px] font-black text-encre-douce">{l.participants.length + 1}</span>
            )}
            {online && <span className="absolute -bottom-0.5 -right-0.5 h-2 w-2 rounded-full bg-ton-succes ring-2 ring-canevas" />}
          </span>
        ) : (
          <span aria-hidden="true" className={glyphClass}>
            <Icon name="channel" size={14} />
          </span>
        )}
        <span className="flex min-w-0 flex-1 items-center gap-1.5">
          {l.location === "canal" ? <ChannelName name={l.name} /> : <span className="truncate">{l.name}</span>}
          {online && <span className="sr-only"> (en ligne)</span>}
        </span>
        {typing.length > 0 && (
          <span title={writtenSentence(typing)} data-testid="ecrit-colonne" className="flex flex-none items-center">
            <span aria-hidden="true" className="h-2 w-2 animate-pulse rounded-full bg-point-miel ring-[1.5px] ring-encre motion-reduce:animate-none" />
            <span className="sr-only"> ({writtenSentence(typing)})</span>
          </span>
        )}
        {archive && <span className="flex-none rounded-full bg-encre/7 px-1.5 text-[11px] font-bold leading-[18px] text-encre-douce">archivé</span>}
        {l.mute && (
          <span title="En sourdine" className="flex flex-none items-center text-texte-discret">
            <Icon name="mute" size={13} />
            <span className="sr-only"> (en sourdine)</span>
          </span>
        )}
        {bold && <Badge n={l.unread} />}
      </Link>
    </li>
  );
}
