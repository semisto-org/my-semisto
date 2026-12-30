import { useCallback, useEffect, useLayoutEffect, useRef, useState, type CSSProperties } from "react";
import { Link, useLocation } from "react-router";
import { useMe } from "../api/me";
import { useMyBar, type MyBarSummary, type NextEvent } from "../api/myBar";
import { useMesSemos } from "../api/mySemos";
import { montant } from "../lib/semos";
import { ouvrirRecording } from "../lib/v1";
import { Avatar } from "../ui/Avatar";
import { Icon, type IconName } from "../ui/Icon";
import { EntreePourToi, type BarrePourToi } from "../pages/PanneauPourToi";
import { HelpEntry, type HelpPanelState } from "../help/HelpPanel";
import { AgendaPanel } from "./myBar/AgendaPanel";
import { BookmarksPanel } from "./myBar/BookmarksPanel";
import { playFold, playLanding, playUnfold } from "./myBar/foldMotion";
import { HoursPanel } from "./myBar/HoursPanel";
import { NotesPanel } from "./myBar/NotesPanel";
import { Panel } from "./myBar/Panel";
import { Sprouts } from "./myBar/Sprouts";
import { TasksPanel } from "./myBar/TasksPanel";
import { clock, isOngoing, liveNext, startsSoon } from "./myBar/time";

// « My Bar », the personal bar floating at the bottom of every team screen, from
// `md` up (mockups MyBarTaches, MyBarAgenda, and `.mybar/.mbf/.mbt` in Projet).
// Rules of the canvas, issue #380:
//   · collapsed by default (decision 2026-12-14), the choice kept per device:
//     the avatar, the Pour toi notification count (same tally as the bell) and a
//     dot when an event starts within the hour; a right arrow unfolds it, the
//     left arrow at its end folds it;
//   · unfolded: the name (it opens account settings), Tâches, Agenda, Signets,
//     Notes, Heures; then, on the right, the pill of the next event (« Bientôt »,
//     then « En cours », with the video button), the Semos wallet and its balance,
//     and Pour toi (notifications side panel);
//   · each tray button opens its panel above the bar without leaving the page,
//     one at a time; Escape, a click elsewhere or a second click closes it, and
//     focus goes back to the button;
//   · « Pour toi » docks on the right like Messagerie (not a tray above the bar);
//   · the Messagerie stays on its floating bubble; when a side panel is docked
//     on the right, the bar stops at its left;
//   · folding and unfolding are played (myBar/foldMotion.ts), only when asked by
//     a click: a page that loads unfolded shows the bar at rest;
//   · on a phone the tab bar of the Shell is the only bottom bar: this one is
//     not rendered at all below `md` (and asks nothing of the server there).

export const EXPANDED_KEY = "my-bar-expanded";
const DESKTOP = "(min-width: 768px)";
// The bar is 44 px high, folded or not. Its buttons show a 36 px pill, and this
// invisible layer keeps them clickable over the whole height.
const fullTarget = "before:absolute before:inset-x-0 before:top-1/2 before:h-11 before:-translate-y-1/2 before:content-['']";
// The panel's left edge never goes under the rail (16 px + 56 px + a gap).
const LEFT = 88;

type PanelKey = "tasks" | "agenda" | "bookmarks" | "notes" | "hours";
const BUTTONS: { key: PanelKey; label: string; icon: IconName }[] = [
  { key: "tasks", label: "Tâches", icon: "taches" },
  { key: "agenda", label: "Agenda", icon: "agenda" },
  { key: "bookmarks", label: "Signets", icon: "signets" },
  { key: "notes", label: "Notes", icon: "notes" },
  { key: "hours", label: "Heures", icon: "heures" },
];
const PANELS: Record<PanelKey, { title: string; more?: { to: string; label: string; button?: boolean }; wide?: boolean; fullBar?: boolean }> = {
  tasks: { title: "Mes tâches", more: { to: "/my/tasks", label: "Toutes mes tâches", button: true }, fullBar: true },
  agenda: { title: "Mon agenda", more: { to: "/agenda", label: "Ouvrir l'agenda" } },
  bookmarks: { title: "Mes signets", more: { to: "/bookmarks", label: "Tous mes signets" } },
  notes: { title: "Mes notes", fullBar: true },
  hours: { title: "Mes heures", more: { to: "/my/timesheets", label: "Mes heures" } },
};

function useMediaQuery(query: string) {
  const [matches, setMatches] = useState(() => typeof window.matchMedia === "function" && window.matchMedia(query).matches);
  useEffect(() => {
    if (typeof window.matchMedia !== "function") return;
    const mq = window.matchMedia(query);
    const follow = () => setMatches(mq.matches);
    follow();
    mq.addEventListener?.("change", follow);
    return () => mq.removeEventListener?.("change", follow);
  }, [query]);
  return matches;
}

// The clock the pill follows: « Bientôt » turns into « En cours » without a refetch.
export function useNow(every = 30_000) {
  const [now, setNow] = useState(() => new Date());
  useEffect(() => {
    const t = window.setInterval(() => setNow(new Date()), every);
    return () => window.clearInterval(t);
  }, [every]);
  return now;
}

const readExpanded = () => {
  try {
    return window.localStorage.getItem(EXPANDED_KEY) === "1";
  } catch {
    return false;
  }
};
const writeExpanded = (v: boolean) => {
  try {
    window.localStorage.setItem(EXPANDED_KEY, v ? "1" : "0");
  } catch {
    // A private window: the bar simply starts collapsed next time.
  }
};

// `portail`: a member session (no team account). Same bar, but only what its
// roles open: the avatar leads to « Mon profil », the Semos wallet, and a way
// out; no trays (they read team APIs) and no « Pour toi ».
export function MyBar({
  docked = false,
  bouton = false,
  pourToi,
  portail = false,
  onDeconnexion,
  aide,
}: {
  docked?: boolean;
  bouton?: boolean;
  pourToi?: BarrePourToi;
  portail?: boolean;
  onDeconnexion?: () => void;
  aide?: HelpPanelState;
}) {
  const desktop = useMediaQuery(DESKTOP);
  if (!desktop) return null;
  return <DesktopBar docked={docked} bouton={bouton} pourToi={portail ? undefined : pourToi} portail={portail} onDeconnexion={onDeconnexion} aide={aide} />;
}

// The Semos wallet, drawn as one: a stitched leather pouch, its strap and
// button on the right, a note sticking out that rises under the pointer.
function WalletLink({ cents, labelClass }: { cents: number; labelClass: string }) {
  const balance = montant(cents);
  return (
    <Link
      to="/semos"
      data-testid="my-bar-semos"
      aria-label={`Mon portefeuille, ${balance} Semos`}
      title="Mon portefeuille en Semos"
      className="group relative mx-1.5 inline-flex h-11 min-w-11 flex-none items-center rounded-[10px] no-underline focus-visible:outline-2 focus-visible:outline-bourgeon"
    >
      <span
        aria-hidden="true"
        className="absolute inset-x-2.5 top-[5px] h-5 rounded-t-[4px] bg-bourgeon transition-transform duration-200 ease-out group-hover:-translate-y-[3px] group-focus-visible:-translate-y-[3px] motion-reduce:transition-none"
      />
      <span className="relative inline-flex h-[30px] translate-y-[2px] items-center gap-1 whitespace-nowrap rounded-[9px] bg-terre pl-3 pr-7 text-secondaire font-bold text-encre">
        <span aria-hidden="true" className="absolute inset-[3px] rounded-[6px] border border-dashed border-encre/30" />
        <span className="relative tabular-nums">{balance}</span>
        <span className={`relative ${labelClass}`}>Semos</span>
        <span aria-hidden="true" className="absolute right-0 top-1/2 flex h-[14px] w-5 -translate-y-1/2 items-center rounded-l-full bg-prune pl-1">
          <span className="size-1.5 rounded-full bg-point-miel" />
        </span>
      </span>
    </Link>
  );
}

function DesktopBar({
  docked,
  bouton,
  pourToi,
  portail,
  onDeconnexion,
  aide,
}: {
  docked: boolean;
  bouton: boolean;
  pourToi?: BarrePourToi;
  portail: boolean;
  onDeconnexion?: () => void;
  aide?: HelpPanelState;
}) {
  const me = useMe();
  const summary = useMyBar(!portail);
  const trays = portail ? [] : BUTTONS;
  // Association members only, like the API; nothing to show before the wallet is open.
  const wallet = useMesSemos(me.data?.asbl_member === true).data?.portefeuille;
  const now = useNow();
  const location = useLocation();
  const [expanded, setExpandedState] = useState(readExpanded);
  const [open, setOpen] = useState<PanelKey | null>(null);
  const [panelStyle, setPanelStyle] = useState<CSSProperties>({});
  const buttons = useRef<Partial<Record<PanelKey, HTMLButtonElement | null>>>({});
  const unfold = useRef<HTMLButtonElement>(null);
  const firstButton = useRef<HTMLButtonElement | null>(null);
  const panel = useRef<HTMLDivElement>(null);
  const focusAfter = useRef<"unfold" | "first" | null>(null);

  const nav = useRef<HTMLElement>(null);
  const sprouts = useRef<HTMLDivElement>(null);
  const motion = useRef<Animation[]>([]);
  const folding = useRef(false);
  // The folded bar's width, read when it unfolds (a count or a dot widens it).
  const foldedWidth = useRef(78);
  const stopMotion = () => {
    motion.current.forEach((a) => a.cancel());
    motion.current = [];
  };
  useEffect(() => stopMotion, []);

  const setExpanded = (v: boolean) => {
    if (folding.current) return;
    writeExpanded(v);
    setOpen(null);
    const commit = () => {
      folding.current = false;
      focusAfter.current = v ? "first" : "unfold";
      setExpandedState(v);
    };
    stopMotion();
    if (v) {
      foldedWidth.current = nav.current?.offsetWidth || foldedWidth.current;
      commit();
    } else {
      folding.current = true;
      motion.current = playFold({ nav: nav.current, sprouts: sprouts.current, closed: foldedWidth.current }, commit);
    }
  };
  // Before paint: the unfolded bar never shows at full width first.
  useLayoutEffect(() => {
    if (focusAfter.current === "first") motion.current = playUnfold({ nav: nav.current, sprouts: sprouts.current, closed: foldedWidth.current });
    // The leaves are still falling: they go on, the landing joins them.
    if (focusAfter.current === "unfold") motion.current = [...motion.current, ...playLanding(nav.current)];
  }, [expanded]);
  useEffect(() => {
    if (focusAfter.current === "unfold") unfold.current?.focus();
    if (focusAfter.current === "first") (firstButton.current ?? nav.current?.querySelector<HTMLElement>("a"))?.focus();
    focusAfter.current = null;
  }, [expanded]);

  const close = useCallback((giveBack: boolean) => {
    setOpen((current) => {
      if (giveBack && current) window.setTimeout(() => buttons.current[current]?.focus(), 0);
      return null;
    });
  }, []);

  // Another page: the panel closes (its links lead there).
  useEffect(() => setOpen(null), [location.pathname]);

  // Placed over its button, never under the rail nor past the right edge.
  // Notes spans the bar instead: its left and right are the bar's.
  useLayoutEffect(() => {
    if (!open || PANELS[open].fullBar) return;
    const rect = buttons.current[open]?.getBoundingClientRect();
    const width = PANELS[open].wide ? 540 : 440;
    const left = Math.max(LEFT, Math.min((rect?.left ?? LEFT) - 20, window.innerWidth - width - 16));
    setPanelStyle({ left });
  }, [open]);

  useEffect(() => {
    if (!open) return;
    panel.current?.querySelector<HTMLElement>("h2")?.focus({ preventScroll: true });
    const key = (e: KeyboardEvent) => {
      if (e.key !== "Escape" || e.defaultPrevented) return;
      e.preventDefault();
      close(true);
    };
    const toggle = () => buttons.current[open];
    const pointer = (e: PointerEvent) => {
      const t = e.target as Node;
      if (panel.current?.contains(t)) return;
      // Another button of the bar switches panels itself (its click).
      if (Object.values(buttons.current).some((b) => b?.contains(t))) return;
      close(false);
      // Nothing took the focus (a click on the page's background): it goes back to the button.
      window.setTimeout(() => {
        if (!document.activeElement || document.activeElement === document.body) toggle()?.focus();
      }, 0);
    };
    // Focus that leaves by the keyboard (Tab past the panel) closes it.
    const focus = (e: FocusEvent) => {
      const t = e.target as Node | null;
      if (!t || panel.current?.contains(t) || toggle()?.contains(t)) return;
      setOpen(null);
    };
    document.addEventListener("keydown", key);
    document.addEventListener("pointerdown", pointer);
    document.addEventListener("focusin", focus);
    return () => {
      document.removeEventListener("keydown", key);
      document.removeEventListener("pointerdown", pointer);
      document.removeEventListener("focusin", focus);
    };
  }, [open, close]);

  const data = summary.data;
  // Same number as the « Pour toi » bell: unread lines, not today's tasks.
  const notifCount = pourToi?.total ?? 0;
  // One source: the server's next event; the clock only retires it once over,
  // and the summary is read again for the following one.
  const next = liveNext(data?.next_event, now);
  const retired = !!data?.next_event && !next;
  const { refetch } = summary;
  useEffect(() => {
    if (retired) void refetch();
  }, [retired, data?.next_event?.id, refetch]);
  const soon = !!next && startsSoon(next, now);
  const name = me.data?.name ?? "";
  const shell = `sur-encre fixed bottom-[14px] z-20 hidden items-center rounded-full text-white md:flex print:hidden`;
  const barEdge = docked ? "right-[calc(26rem+2.5rem)]" : bouton ? "right-[92px]" : "right-6";

  // The painted bar, apart from its content so that its width can move alone.
  const surface = (
    <span aria-hidden="true" data-fold-surface="" className="absolute inset-y-0 left-0 -z-10 w-full overflow-hidden rounded-full bg-encre shadow-my-bar">
      <span data-fold-sap="" className="absolute inset-y-0 right-0 w-44 bg-linear-to-r from-transparent to-bourgeon opacity-0" />
    </span>
  );

  if (!expanded) {
    const parts = [notifCount > 0 ? `${notifCount} notification${notifCount > 1 ? "s" : ""}` : null, soon && next ? `${next.title} à ${clock(next.starts_at)}` : null].filter(Boolean);
    return (
      <>
        <Sprouts key="sprouts" ref={sprouts} edge={barEdge} />
        <nav key="folded" ref={nav} aria-label="My Bar" data-testid="my-bar" data-state="collapsed" className={`${shell} left-[88px] p-0`}>
          {surface}
          <button
            ref={unfold}
            type="button"
            aria-expanded={false}
            aria-label={`Dérouler My Bar${parts.length ? `, ${parts.join(", ")}` : ""}`}
            title={`Dérouler My Bar${notifCount > 0 ? ` · ${notifCount} notification${notifCount > 1 ? "s" : ""} Pour toi` : ""}`}
            onClick={() => setExpanded(true)}
            className="relative inline-flex h-11 items-center gap-2 rounded-full pl-[7px] pr-3 hover:bg-white/8"
          >
            <span className="relative z-0 inline-flex rounded-full shadow-[0_0_0_2px_var(--color-bourgeon)]">
              <Avatar name={name || "?"} src={me.data?.avatar_url} size={30} outline={false} />
            </span>
            {notifCount > 0 && (
              // The count says what it counts: the « Pour toi » bell beside it, not a bare red dot on the avatar.
              <span aria-hidden="true" data-testid="my-bar-notifications" className="inline-flex items-center gap-1 rounded-full bg-white/12 py-0.5 pl-1.5 pr-2 text-compteur font-black text-white">
                <Icon name="cloche" size={13} />
                {notifCount > 99 ? "99+" : notifCount}
              </span>
            )}
            {soon && <span aria-hidden="true" data-testid="my-bar-dot" className="h-[7px] w-[7px] rounded-full bg-bourgeon ring-[3px] ring-bourgeon/25" />}
            <span aria-hidden="true" className="inline-flex text-texte-sur-encre">
              <Icon name="chevronDroite" size={16} />
            </span>
          </button>
          {/* Folded, the bar still offers the help of the screen. */}
          {aide && (
            <HelpEntry
              help={aide}
              className={`relative mr-1 inline-flex h-9 w-9 flex-none items-center justify-center rounded-full ${aide.open ? "bg-white text-encre" : "text-texte-rail hover:bg-white/8"}`}
              size={17}
            />
          )}
        </nav>
      </>
    );
  }

  const label = docked ? "sr-only" : "sr-only lg:not-sr-only";
  return (
    <>
      <Sprouts key="sprouts" ref={sprouts} edge={barEdge} />
      <nav
        key="unfolded"
        ref={nav}
        aria-label="My Bar"
        data-testid="my-bar"
        data-state="expanded"
        data-docked={docked ? "" : undefined}
        className={`${shell} left-[88px] h-11 gap-1 px-1 ${barEdge}`}
      >
        {surface}
        <Link
          to={portail ? "/member/profile" : "/account"}
          data-fold-anchor=""
          aria-label={
            portail
              ? `${me.data?.first_name || name ? `${me.data?.first_name || name}, ` : ""}mon profil`
              : me.data?.first_name || name
                ? `${me.data?.first_name || name}, compte et réglages`
                : "Compte et réglages"
          }
          className={`relative flex h-9 min-w-0 flex-none items-center gap-2.5 rounded-full pl-[3px] pr-3 ${fullTarget} hover:bg-white/8 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon ${docked ? "" : "lg:mr-1.5 lg:border-r lg:border-white/14 lg:pr-3.5"}`}
        >
          <span data-fold-avatar="" className="inline-flex rounded-full shadow-[0_0_0_2px_var(--color-bourgeon)]">
            <Avatar name={name || "?"} src={me.data?.avatar_url} size={30} outline={false} />
          </span>
          <b data-fold-name="" className={`${docked ? "sr-only" : "hidden max-w-40 truncate text-bouton lg:block"}`}>{me.data?.first_name || name}</b>
        </Link>
        {trays.map((b, i) => (
          <button
            key={b.key}
            ref={(el) => {
              buttons.current[b.key] = el;
              if (i === 0) firstButton.current = el;
            }}
            type="button"
            aria-expanded={open === b.key}
            aria-controls={open === b.key ? `my-bar-${b.key}` : undefined}
            title={b.label}
            onClick={() => {
              // Closing the docked Pour toi panel when opening a tray.
              if (pourToi?.ouvert) pourToi.fermer(false);
              setOpen((o) => (o === b.key ? null : b.key));
            }}
            className={`relative inline-flex h-9 min-w-11 flex-none items-center justify-center gap-[7px] whitespace-nowrap rounded-full px-2.5 text-secondaire font-bold ${fullTarget} ${
              open === b.key ? "bg-white text-encre" : "text-texte-rail hover:bg-white/8"
            }`}
          >
            <Icon name={b.icon} size={17} />
            <span className={label}>{b.label}</span>
          </button>
        ))}
        <span aria-hidden="true" className="flex-1" />
        {next && <EventPill next={next} now={now} compact={docked} />}
        {wallet && <WalletLink cents={wallet.balance_cents} labelClass={label} />}
        {aide && (
          // « ? » : the help of the screen in view, docked like « Pour toi ».
          <HelpEntry
            help={{
              ...aide,
              openPanel: () => {
                setOpen(null);
                aide.openPanel();
              },
            }}
            className={`relative inline-flex h-9 min-w-11 flex-none items-center justify-center rounded-full px-2.5 ${fullTarget} ${
              aide.open ? "bg-white text-encre" : "text-texte-rail hover:bg-white/8"
            }`}
            size={17}
          />
        )}
        {pourToi && (
          <EntreePourToi
            barre={{
              ...pourToi,
              ouvrir: () => {
                setOpen(null);
                pourToi.ouvrir();
              },
            }}
            className={`relative inline-flex h-9 min-w-11 flex-none items-center justify-center gap-[7px] whitespace-nowrap rounded-full px-2.5 text-secondaire font-bold ${fullTarget} ${
              pourToi.ouvert ? "bg-white text-encre" : "text-texte-rail hover:bg-white/8"
            }`}
            actif="bg-white text-encre"
            taille={17}
            // Bell and count only (Michael 2026-12-16): the name stays in its aria-label and tooltip.
          />
        )}
        {portail && onDeconnexion && (
          <button
            type="button"
            onClick={onDeconnexion}
            title="Me déconnecter"
            className={`relative inline-flex h-9 min-w-11 flex-none items-center justify-center gap-[7px] whitespace-nowrap rounded-full px-2.5 text-secondaire font-bold text-texte-rail hover:bg-white/8 ${fullTarget}`}
          >
            <svg aria-hidden="true" width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round">
              <path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4" />
              <path d="m16 17 5-5-5-5" />
              <path d="M21 12H9" />
            </svg>
            <span className={label}>Me déconnecter</span>
          </button>
        )}
        <button
          type="button"
          aria-label="Replier My Bar"
          title="Replier My Bar"
          onClick={() => setExpanded(false)}
          className={`relative ml-1 inline-flex h-9 w-11 flex-none items-center justify-center rounded-full text-texte-sur-encre hover:bg-white/10 hover:text-white ${fullTarget}`}
        >
          <Icon name="chevronGauche" size={18} />
        </button>
      </nav>
      {open && (
        <Panel ref={panel} id={`my-bar-${open}`} title={PANELS[open].title} icon={BUTTONS.find((b) => b.key === open)!.icon} more={PANELS[open].more} wide={PANELS[open].wide} fullBar={PANELS[open].fullBar} barEdge={barEdge} style={panelStyle}>
          <PanelBody which={open} summary={data} now={now} onNavigate={() => setOpen(null)} giveFocusBack={() => panel.current?.querySelector<HTMLElement>("h2")?.focus()} />
        </Panel>
      )}
    </>
  );
}

function PanelBody({ which, summary, now, onNavigate, giveFocusBack }: { which: PanelKey; summary: MyBarSummary | undefined; now: Date; onNavigate: () => void; giveFocusBack: () => void }) {
  switch (which) {
    case "tasks":
      // A ticked or promoted line leaves its place: focus stays on the title
      // now, before the row unmounts. A later move onto the page would close the panel.
      return <TasksPanel onDone={giveFocusBack} />;
    case "agenda":
      return <AgendaPanel summary={summary} now={now} />;
    case "bookmarks":
      return <BookmarksPanel />;
    case "notes":
      return <NotesPanel />;
    case "hours":
      return <HoursPanel total={summary?.hours_today} onNavigate={onNavigate} />;
  }
}

// The pill of the next event (`.evp`): « 14:00 · <title> », its state, and the
// video button. Absent without an event still to come today.
function EventPill({ next, now, compact }: { next: NextEvent; now: Date; compact: boolean }) {
  const me = useMe();
  const memeHub = me.data?.current_hub?.id === next.hub_id;
  const ongoing = isOngoing({ ...next, all_day: false, cancelled: false }, now);
  const state = ongoing ? "En cours" : "Bientôt";
  const text = (
    <>
      <span className="text-sur-titre font-black uppercase tracking-[0.05em]">{state}</span>
      <span className={compact ? "sr-only" : "min-w-0 truncate"}>
        {clock(next.starts_at)} · {next.title}
      </span>
    </>
  );
  const pill = `relative inline-flex h-[33px] min-w-0 items-center gap-2 rounded-full pl-3 pr-3 text-secondaire font-bold text-bourgeon no-underline ${fullTarget}`;
  return (
    <span
      data-testid="my-bar-event-pill"
      data-state={ongoing ? "ongoing" : "soon"}
      className={`inline-flex min-w-0 max-w-[320px] items-center rounded-full border-[1.5px] border-dashed border-bourgeon/70 ${compact ? "max-w-[140px]" : ""}`}
    >
      {next.openable && memeHub ? (
        <Link to={`/events/${next.id}`} className={`${pill} hover:bg-white/8`} title={`${clock(next.starts_at)} · ${next.title}`}>
          {text}
        </Link>
      ) : next.openable ? (
        <a href={ouvrirRecording(next.id)} className={`${pill} hover:bg-white/8`} title={`${clock(next.starts_at)} · ${next.title}`}>
          {text}
        </a>
      ) : (
        <span className={pill}>{text}</span>
      )}
      {next.video_url && (
        <a
          href={next.video_url}
          target="_blank"
          rel="noreferrer noopener"
          title="Rejoindre la visio"
          className={`relative -my-[1.5px] -mr-px inline-flex h-9 flex-none items-center gap-1.5 rounded-full bg-vert-action px-3 text-xs font-bold text-white no-underline hover:bg-vert-action-fort ${fullTarget}`}
        >
          <Icon name="visio" size={15} />
          <span className="sr-only">Rejoindre la visio « {next.title} »</span>
        </a>
      )}
    </span>
  );
}
