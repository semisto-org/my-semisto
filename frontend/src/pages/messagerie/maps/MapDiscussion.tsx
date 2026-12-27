import { useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { Link, useLocation, useNavigate } from "react-router";
import { ApiError } from "../../../api/client";
import {
  applaudMapMessage,
  deleteMapMessage,
  editMapMessage,
  readOlderMapMessages,
  useMapDiscussion,
  useMapRooms,
  useReadMap,
  useRereadMap,
  type MapMessage,
  type MapSide,
} from "../../../api/mapRooms";
import { useMe } from "../../../api/me";
import { jourDe } from "../../../lib/dates";
import { Icon } from "../../../ui/Icon";
import { auTelephone, centrer, jourDuFil, lienMessagerie, mapLink } from "../Fil";
import { useStayAtBottom } from "../useStayAtBottom";
import { ClientBanner, OtherSide, Sides } from "./ClientSide";
import { joinPages, spokenPlaces, threads, withMessage, withoutMessage } from "./discussion";
import { LevelMenu } from "./LevelMenu";
import { MapMessageRow, type Gestures } from "./MapMessageRow";
import { MapTile, NumberPin, PlacesSketch } from "./MapOutline";
import { whyNothing } from "./MapRoomList";
import { MapWriting } from "./MapWriting";
import { whyRefused } from "./refusals";

// The discussion of a map of Semisto Terranova, in the Messagerie, on one of its two
// sides (its team's, or « Avec le client », ClientSide.tsx): read
// and written live over there, read marks shared, its threads in the drawer of the other
// conversations, and the places it speaks of beside it on a wide screen.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const pill = `inline-flex min-h-11 items-center justify-center gap-2 rounded-full px-4 text-courant font-bold no-underline ${focus}`;
const JOINED_WITHIN = 5 * 60_000;

export type MapDiscussionProps = {
  hubId: number | null;
  mapId: number;
  // Always the team's, unless asked for the client's.
  side?: MapSide;
  // The open thread: the message its answers hang on.
  root?: number | null;
  // « Voir le message »: brought into view on arrival.
  target?: number | null;
  // In the side panel of the My Bar: compact, « Conversations » goes back to its list.
  panel?: { back: () => void; choose: (side: MapSide) => void };
};

export function MapDiscussion({ hubId, mapId, side = "team", root = null, target = null, panel }: MapDiscussionProps) {
  const place = useMemo(() => ({ id: mapId, side }), [mapId, side]);
  const withClient = side === "client";
  const query = useMapDiscussion(hubId, place);
  const userId = useMe().data?.id;
  const navigate = useNavigate();
  const room = useMapRooms(hubId).data?.rooms.find((r) => r.id === mapId);
  const data = query.data;

  const known = useRef<MapMessage[]>([]);
  const [messages, setMessages] = useState<MapMessage[]>([]);
  const [older, setOlder] = useState(false);
  // Where the unread part starts, on the first fresh answer: afterwards it is read.
  const [arrival, setArrival] = useState<{ firstUnread: number | null } | null>(null);
  const show = (next: MapMessage[]) => {
    known.current = next;
    setMessages(next);
  };
  useEffect(() => {
    if (!data || !query.isFetchedAfterMount) return;
    const before = known.current[0]?.id;
    const next = joinPages(known.current, data.messages, data.older);
    show(next);
    if (before === undefined || next[0]?.id !== before) setOlder(data.older);
    setArrival((a) => a ?? { firstUnread: firstUnreadId(data.messages, data.last_read_at) });
  }, [data, query.dataUpdatedAt, query.isFetchedAfterMount]);

  // Read, here and over there, once it is in front of someone.
  const { mutate: markRead } = useReadMap(hubId);
  const last = messages.reduce((max, m) => Math.max(max, m.id), 0);
  const marked = useRef<number | null>(null);
  useEffect(() => {
    const mark = () => {
      if (!arrival || marked.current === last || document.visibilityState === "hidden") return;
      marked.current = last;
      markRead(place);
    };
    mark();
    document.addEventListener("visibilitychange", mark);
    return () => document.removeEventListener("visibilitychange", mark);
  }, [arrival, last, place, markRead]);

  const { roots, answers } = useMemo(() => threads(messages), [messages]);
  const places = useMemo(() => spokenPlaces(messages), [messages]);
  const spots = useMemo(() => new Map(places.map((p) => [p.messageId, p.number])), [places]);

  const area = useRef<HTMLDivElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const atBottom = useRef(true);
  const anchor = useRef<{ id: number; top: number } | null>(null);
  const [history, setHistory] = useState<"idle" | "loading" | "failed">("idle");
  const [said, setSaid] = useState("");

  useLayoutEffect(() => {
    const zone = area.current;
    if (!zone) return;
    if (anchor.current) {
      const row = rowOf(zone, anchor.current.id);
      if (row) zone.scrollTop = row.offsetTop - anchor.current.top;
      anchor.current = null;
    } else if (atBottom.current) zone.scrollTop = zone.scrollHeight;
  }, [messages]);
  useStayAtBottom(area, atBottom, arrival !== null);
  // A photo that comes in makes the list taller: whoever was at the bottom stays there.
  const list = useRef<HTMLOListElement>(null);
  const filled = roots.length > 0;
  useEffect(() => {
    if (!list.current || typeof ResizeObserver === "undefined") return;
    const observer = new ResizeObserver(() => {
      if (area.current && atBottom.current) area.current.scrollTop = area.current.scrollHeight;
    });
    observer.observe(list.current);
    return () => observer.disconnect();
  }, [filled, arrival]);

  const loadOlder = () => {
    const first = roots[0];
    if (!first || !older || history === "loading") return;
    setHistory("loading");
    readOlderMapMessages(hubId, place, first.id)
      .then((page) => {
        const zone = area.current;
        const row = zone && rowOf(zone, first.id);
        if (zone && row) anchor.current = { id: first.id, top: row.offsetTop - zone.scrollTop };
        const ids = new Set(known.current.map((m) => m.id));
        show([...page.messages.filter((m) => !ids.has(m.id)), ...known.current]);
        setOlder(page.older);
        setHistory("idle");
        setSaid("Messages plus anciens chargés.");
      })
      .catch(() => setHistory("failed"));
  };

  const goTo = (id: number) => {
    const zone = area.current;
    const row = zone && rowOf(zone, messages.find((m) => m.id === id)?.parent_id ?? id);
    if (!zone || !row) return false;
    atBottom.current = false;
    centrer(zone, row);
    row.focus({ preventScroll: true });
    return true;
  };
  const targeted = useRef<number | null>(null);
  useEffect(() => {
    if (!target || targeted.current === target || !arrival || history !== "idle") return;
    if (!goTo(target) && older) return loadOlder();
    targeted.current = target;
  }, [target, arrival, messages, history]); // eslint-disable-line react-hooks/exhaustive-deps

  // What was just written shows at once, then the discussion is read again.
  const reread = useRereadMap(hubId, place);
  const say = (phrase: string) => setSaid((s) => (s === phrase ? `${phrase} ` : phrase));
  const written = (message: MapMessage) => {
    if (message.parent_id === null) atBottom.current = true;
    show(withMessage(known.current, message));
    void reread();
  };
  const changed = (message: MapMessage) => {
    show(withMessage(known.current, message));
    void reread();
  };
  // Sent to the client, then taken back at once.
  const takenBack = (ids: number[]) => {
    show(ids.reduce(withoutMessage, known.current));
    void reread();
  };
  const gestures: Gestures = {
    people: data?.people ?? [],
    applaud: (m) => {
      applaudMapMessage(hubId, place, m.id, !m.applause.mine)
        .then((message) => {
          changed(message);
          say(message.applause.mine ? "Tu applaudis ce message." : "Applaudissement retiré.");
        })
        .catch((error) => setFailure(whyRefused(error, "Rien n'a changé.")));
    },
    edit: (m, body) =>
      editMapMessage(hubId, place, m.id, body)
        .then((message) => {
          changed(message);
          say("Message modifié.");
          return null;
        })
        .catch((error) => whyRefused(error, "Ta modification n'est pas enregistrée.")),
    remove: (m) => {
      if (!window.confirm(m.mine ? "Supprimer ce message pour tout le monde ?" + (withClient ? " S'il est déjà parti par e-mail, le client l'a encore." : "") : `Supprimer le message de ${m.author.name ?? "quelqu'un"} ? Il disparaîtra pour tout le monde.`)) return;
      deleteMapMessage(hubId, place, m.id)
        .then(() => {
          const answered = known.current.some((x) => x.parent_id === m.id);
          show(withoutMessage(known.current, m.id));
          say("Message supprimé.");
          if (root === m.id && !answered) void navigate(mapLink(place, hubId));
          else (document.getElementById(root ? "map-thread-title" : "map-title") ?? title.current)?.focus({ preventScroll: true });
          void reread();
        })
        .catch((error) => setFailure(whyRefused(error, "Le message n'est pas supprimé.")));
    },
  };
  const [failure, setFailure] = useState<string | null>(null);
  useEffect(() => {
    if (!failure) return;
    const t = window.setTimeout(() => setFailure(null), 8000);
    return () => window.clearTimeout(t);
  }, [failure]);

  // The list goes away on a phone and in the panel: the title takes the focus.
  useEffect(() => {
    if (arrival && !root && !target && (panel || auTelephone())) title.current?.focus();
  }, [arrival]); // eslint-disable-line react-hooks/exhaustive-deps

  // Closing the thread gives the focus back to its summary.
  const openThread = useRef(root);
  useEffect(() => {
    const closed = openThread.current;
    openThread.current = root;
    if (closed && !root) document.querySelector<HTMLElement>(`[data-map-thread="${closed}"]`)?.focus();
  }, [root]);

  const back = panel ? (
    <button
      type="button"
      onClick={panel.back}
      className={`inline-flex min-h-11 items-center gap-1 self-start rounded-lg bg-transparent px-1 font-bold text-prune hover:underline ${focus}`}
    >
      <span aria-hidden="true">‹</span> Conversations
    </button>
  ) : (
    <Link
      to={lienMessagerie(null, null, hubId)}
      className={`inline-flex min-h-11 items-center gap-1 self-start font-bold text-prune no-underline hover:underline md:hidden ${focus}`}
    >
      <span aria-hidden="true">‹</span> Conversations
    </Link>
  );

  if (!arrival || userId === undefined) {
    const missing = query.error instanceof ApiError && query.error.status === 404;
    return (
      <div className={`flex min-h-0 flex-1 flex-col gap-3 ${panel ? "" : "p-4 md:p-6"}`}>
        {back}
        {query.isError ? (
          <>
            <h2 className="m-0 text-xl font-black text-encre">{missing ? "Discussion introuvable" : "Discussion indisponible"}</h2>
            <div role="alert" className="flex flex-wrap items-center gap-3">
              <p className="m-0 max-w-xl">
                {missing
                  ? "Ce projet n'existe plus dans Terranova, ou tu n'y as pas accès."
                  : whyNothing(query.error instanceof ApiError ? query.error.code : undefined)}
              </p>
              {!missing && (
                <button
                  type="button"
                  onClick={() => void query.refetch()}
                  aria-disabled={query.isFetching}
                  className={`${pill} bg-encre text-white aria-disabled:cursor-wait`}
                >
                  Réessayer
                </button>
              )}
            </div>
          </>
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement de la discussion…
          </p>
        )}
      </div>
    );
  }

  const map = data!.map;
  const outline = room?.outline ?? null;
  const guests = withClient ? (data!.guests ?? []) : null;
  const beside = !panel && !root && (withClient || places.length > 0 || Boolean(outline));
  const mapPage = map.url.replace(/\/messages\/maps\/(\d+).*/, "/maps/$1");
  const thread = root ? messages.find((m) => m.id === root) : undefined;
  const acting = map.open ? gestures : undefined;
  const writing = { hubId, userId, map, people: data!.people ?? [], guests, side, onWritten: written, onTakenBack: takenBack };

  return (
    <section aria-labelledby="map-title" className="relative flex h-full min-h-0 min-w-0 flex-1 flex-col">
      <div className={`flex min-h-0 flex-1 flex-col ${panel ? "gap-2" : ""} ${root ? "hidden lg:flex" : ""}`}>
        <div className={panel ? "" : "px-4 pt-2 md:hidden"}>{back}</div>
        <header className={`flex shrink-0 flex-wrap items-center gap-2.5 md:gap-3 ${panel ? "" : "md:flex-nowrap"} ${panel ? "" : "border-b border-encre/8 px-4 py-2.5 md:min-h-[60px] md:px-6"}`}>
          <MapTile outline={outline} size={32} />
          <div className="min-w-0 flex-1">
            <h2
              id="map-title"
              ref={title}
              tabIndex={-1}
              title={map.name}
              className="m-0 line-clamp-2 text-[17px] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none md:truncate"
            >
              {map.name}
            </h2>
            <p className="m-0 mt-0.5 truncate text-pastille text-texte-discret">Projet de design, dans Terranova</p>
          </div>
          {(withClient || room?.client) && <Sides room={room} map={place} hubId={hubId} choose={panel?.choose} wide={Boolean(panel)} />}
          <LevelMenu hubId={hubId} map={place} name={withClient ? `${map.name}, avec le client` : map.name} level={data!.level ?? "all"} onSaid={say} onFailed={setFailure} />
          <a
            href={mapPage}
            target="_blank"
            rel="noopener noreferrer"
            aria-label={`Ouvrir la carte de ${map.name} dans Terranova`}
            title="Ouvrir la carte"
            className={`inline-flex h-11 min-w-11 flex-none items-center justify-center gap-2 rounded-ligne bg-pole-heroes-teinte/60 text-courant font-bold text-pole-heroes-texte no-underline hover:bg-pole-heroes-teinte md:h-9 md:px-3 ${focus} ${beside ? "xl:hidden" : ""}`}
          >
            <Icon name="map" size={18} />
            {!panel && <span className={`hidden ${withClient || room?.client ? "xl:inline" : "md:inline"}`}>Ouvrir la carte</span>}
          </a>
        </header>

        <div className="flex min-h-0 flex-1">
          <MapWriting {...writing} compact={panel ? "panel" : undefined}>
            {guests && <ClientBanner guests={guests} open={map.open} url={map.url} compact={Boolean(panel)} />}
            <div
              ref={area}
              onScroll={(e) => {
                const zone = e.currentTarget;
                atBottom.current = zone.scrollHeight - zone.scrollTop - zone.clientHeight < 48;
              }}
              tabIndex={0}
              role="region"
              aria-label={withClient ? `Messages avec le client de ${map.name}` : `Messages de ${map.name}`}
              className={`relative flex min-h-0 flex-1 flex-col overflow-y-auto [overflow-anchor:none] focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune ${
                panel ? "rounded-2xl border border-encre/10 bg-white px-1 py-2" : "px-2 py-3 md:px-3"
              }`}
            >
              <div aria-hidden="true" className="flex-1" />
              {older ? (
                <p className="m-0 flex justify-center py-2">
                  <button
                    type="button"
                    onClick={loadOlder}
                    aria-disabled={history === "loading"}
                    className={`${pill} text-prune underline aria-disabled:cursor-wait`}
                  >
                    {history === "loading" ? "Chargement des messages plus anciens…" : "Afficher les messages plus anciens"}
                  </button>
                </p>
              ) : (
                roots.length > 0 && <p className="m-0 py-2 text-center text-sm text-texte-discret">Début de la discussion.</p>
              )}
              {history === "failed" && (
                <p role="alert" className="m-0 text-center text-sm text-encre-douce">
                  Impossible de charger les messages plus anciens.
                </p>
              )}
              {roots.length === 0 ? (
                <p className="m-0 py-6 text-center text-texte-discret">Aucun message pour l'instant.{map.open && !withClient && " Lance la discussion."}</p>
              ) : (
                <ol ref={list} className="m-0 list-none p-0">
                  {roots.map((m, i) => {
                    const previous = roots[i - 1];
                    const day = jourDe(m.created_at);
                    const newDay = !previous || jourDe(previous.created_at) !== day;
                    return (
                      <li key={m.id} data-map-message={m.id} tabIndex={-1} className={focus}>
                        {newDay && (
                          <p className="m-0 mb-1 mt-4 flex items-center gap-3 px-3 first:mt-1">
                            <span aria-hidden="true" className="h-px flex-1 bg-encre/8" />
                            <span className="rounded-full border border-encre/10 bg-white px-3 py-0.5 text-pastille font-bold text-texte-discret">
                              {jourDuFil(day)}
                            </span>
                            <span aria-hidden="true" className="h-px flex-1 bg-encre/8" />
                          </p>
                        )}
                        {arrival.firstUnread === m.id && (
                          <p className="m-0 my-2 flex items-center gap-2 px-3 text-[11px] font-black uppercase tracking-[0.06em] text-alerte">
                            <span aria-hidden="true" className="h-px flex-1 bg-alerte/35" />
                            Nouveaux messages
                          </p>
                        )}
                        <MapMessageRow
                          m={m}
                          hubId={hubId}
                          map={place}
                          mapUrl={map.url}
                          joined={!newDay && arrival.firstUnread !== m.id && follows(previous, m)}
                          spot={spots.get(m.id)}
                          answers={answers.get(m.id)}
                          threadLink={mapLink(place, hubId, m.id)}
                          gestures={acting}
                        />
                      </li>
                    );
                  })}
                </ol>
              )}
            </div>
            <p role="status" className="sr-only">
              {said}
            </p>
          </MapWriting>

          {beside && (
            <aside aria-labelledby="map-places" className="hidden w-[248px] flex-none flex-col gap-3 overflow-y-auto border-l border-encre/8 p-4 xl:flex">
              <h3 id="map-places" className="m-0 text-courant font-black text-encre">
                {places.length > 0 ? "On parle de ces endroits" : "Le terrain"}
              </h3>
              <PlacesSketch name={map.name} outline={outline} places={places} onOpen={goTo} />
              {places.length > 0 && (
                <ul className="m-0 flex list-none flex-col gap-0.5 p-0">
                  {places.map((p) => (
                    <li key={p.messageId}>
                      <button
                        type="button"
                        onClick={() => goTo(p.messageId)}
                        className={`flex min-h-9 w-full items-center gap-2 rounded-ligne bg-transparent px-1 text-left text-courant text-encre hover:bg-survol-liste ${focus}`}
                      >
                        <NumberPin n={p.number} />
                        <span className="min-w-0 truncate">{p.label}</span>
                      </button>
                    </li>
                  ))}
                </ul>
              )}
              <a
                href={mapPage}
                target="_blank"
                rel="noopener noreferrer"
                className={`${pill} bg-pole-heroes-fort text-white hover:opacity-90`}
              >
                <Icon name="map" size={16} />
                Ouvrir la carte
              </a>
              {guests && <OtherSide guests={guests} open={map.open} url={map.url} />}
            </aside>
          )}
        </div>
      </div>

      {root && (
        <Thread
          key={root}
          root={thread}
          answers={answers.get(root) ?? []}
          mapName={map.name}
          close={mapLink(place, hubId)}
          row={(m) => <MapMessageRow m={m} hubId={hubId} map={place} mapUrl={map.url} spot={spots.get(m.id)} gestures={acting} />}
          writing={(ready, body) =>
            thread && !thread.deleted ? (
              <MapWriting {...writing} root={root} ready={ready} compact="thread">
                {body}
              </MapWriting>
            ) : (
              body
            )
          }
        />
      )}
      {failure && (
        <p
          role="alert"
          className="absolute inset-x-4 top-20 z-30 m-0 mx-auto max-w-md rounded-xl border border-alerte/30 bg-white px-4 py-3 text-courant font-bold text-alerte shadow-menu"
        >
          {failure}
        </p>
      )}
    </section>
  );
}

const rowOf = (zone: HTMLElement, id: number) => zone.querySelector<HTMLElement>(`[data-map-message="${id}"]`);

const follows = (previous: MapMessage | undefined, m: MapMessage) =>
  previous !== undefined &&
  previous.author.id !== null &&
  previous.author.id === m.author.id &&
  new Date(m.created_at).getTime() - new Date(previous.created_at).getTime() < JOINED_WITHIN;

// The first message outside the threads that someone else wrote since the last visit.
function firstUnreadId(messages: MapMessage[], lastRead: string | null): number | null {
  if (!lastRead) return null;
  const since = new Date(lastRead).getTime();
  return messages.find((m) => m.parent_id === null && !m.mine && new Date(m.created_at).getTime() > since)?.id ?? null;
}

// The open thread: a drawer over the discussion on a large screen, the whole
// card on a smaller one, like the threads of the other conversations.
function Thread({
  root,
  answers,
  mapName,
  close,
  row,
  writing,
}: {
  root: MapMessage | undefined;
  answers: MapMessage[];
  mapName: string;
  close: string;
  row: (m: MapMessage) => React.ReactNode;
  // The messages with the field to answer them; `ready`: it takes the focus.
  writing: (ready: boolean, body: React.ReactNode) => React.ReactNode;
}) {
  const title = useRef<HTMLHeadingElement>(null);
  const zone = useRef<HTMLDivElement>(null);
  const navigate = useNavigate();
  const { state } = useLocation();
  const toAnswer = Boolean((state as { composer?: boolean } | null)?.composer) && Boolean(root) && !root!.deleted;
  useEffect(() => {
    if (!toAnswer) title.current?.focus({ preventScroll: true });
  }, []); // eslint-disable-line react-hooks/exhaustive-deps
  useLayoutEffect(() => {
    if (zone.current) zone.current.scrollTop = zone.current.scrollHeight;
  }, [answers.length]);
  return (
    <aside
      aria-labelledby="map-thread-title"
      onKeyDown={(e) => {
        if (e.key !== "Escape" || e.defaultPrevented) return;
        e.preventDefault();
        void navigate(close);
      }}
      className="flex h-full min-h-0 w-full min-w-0 flex-col bg-white lg:absolute lg:inset-y-0 lg:right-0 lg:z-20 lg:w-[420px] lg:border-l lg:border-encre/10 lg:shadow-menu"
    >
      <div className="flex shrink-0 items-center gap-2 border-b border-encre/8 px-4 py-2 lg:min-h-[62px] lg:pl-5">
        <Link to={close} className={`inline-flex min-h-11 flex-none items-center gap-1 font-bold text-prune no-underline hover:underline lg:hidden ${focus}`}>
          <span aria-hidden="true">‹</span> Retour
        </Link>
        <div className="min-w-0 flex-1">
          <h2 id="map-thread-title" ref={title} tabIndex={-1} className="m-0 text-[17px] font-black leading-tight text-encre focus:outline-none">
            Fil
          </h2>
          <p className="m-0 mt-0.5 truncate text-pastille text-texte-discret">{mapName}</p>
        </div>
        <Link
          to={close}
          aria-label="Fermer le fil"
          title="Fermer le fil"
          className={`hidden h-[29px] w-[29px] flex-none items-center justify-center rounded-icone border border-encre/20 bg-white text-prune no-underline hover:bg-canevas lg:inline-flex ${focus}`}
        >
          <Icon name="fermer" size={14} />
        </Link>
      </div>
      {writing(
        toAnswer,
        <div ref={zone} tabIndex={0} role="region" aria-label="Messages du fil" className={`relative min-h-0 flex-1 overflow-y-auto px-2 py-3 ${focus}`}>
          {root ? (
            <>
              {row(root)}
              <p className="m-0 my-2 flex items-center gap-3 px-3 text-pastille font-bold text-texte-discret">
                {answers.length > 0 ? `${answers.length} réponse${answers.length > 1 ? "s" : ""}` : "Aucune réponse pour l'instant"}
                <span aria-hidden="true" className="h-px flex-1 bg-encre/8" />
              </p>
              <ol className="m-0 list-none p-0">
                {answers.map((m) => (
                  <li key={m.id}>{row(m)}</li>
                ))}
              </ol>
            </>
          ) : (
            <p className="m-0 p-3 text-texte-discret">Ce fil n'est pas dans les messages chargés. Remonte la discussion pour le retrouver.</p>
          )}
        </div>,
      )}
    </aside>
  );
}
