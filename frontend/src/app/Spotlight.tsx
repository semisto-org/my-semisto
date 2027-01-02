import { useEffect, useId, useLayoutEffect, useRef, useState, type KeyboardEvent as ReactKey, type ReactNode } from "react";
import { Link, useLocation, useSearchParams } from "react-router";
import { useMe } from "../api/me";
import { sectionOf, recentVisits } from "../lib/visits";
import { useSearch, type Conversation, type Criteria, type Tool, type Period, type Result, type Segment, type Sort } from "../api/mySearch";
import { TIMEZONE } from "../lib/dates";
import { openProject, openRecording } from "../lib/v1";
import { Icon } from "../ui/Icon";

// Spotlight over the current screen (team shell). Same search as the old page
// (`GET /api/v1/my/search`), without leaving the route the person was on.
// `/search` is only a deep link: the shell opens this overlay and the query
// stays in the address (`?q=` and the filters a shared link already carried).

const KEYSTROKE_WAITING = 250;
// A close restores focus on the next frame. A spotlight opened in between
// (the rail, right after Escape) must not be overwritten by that late frame.
let generationSpotlight = 0;
const TOOLS: readonly Tool[] = ["messages", "todos", "cards", "files", "events", "checkins", "chats", "comments"];

const fmt = (options: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("fr-BE", { timeZone: TIMEZONE, ...options });
const monthDay = fmt({ day: "numeric", month: "short" });
const hours = fmt({ hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
const longDay = fmt({ day: "numeric", month: "long", year: "numeric" });

function hourDate(iso: string): string {
  const parts = hours.formatToParts(new Date(iso));
  const h = parts.find((p) => p.type === "hour")?.value ?? "";
  const m = parts.find((p) => p.type === "minute")?.value ?? "";
  return `${monthDay.format(new Date(iso))} ${h}h${m}`;
}

// An event says its full date, year included (« 19 mai 2026 · 09h30 », Michael 2026-12-16):
// a search spans years, « 19 mai » alone does not say which one.
function when(e: NonNullable<Result["event"]>): string | null {
  if (!e.start) return null;
  const day = longDay.format(new Date(e.start));
  if (e.all_day) return `${day} · Toute la journée`;
  const parts = hours.formatToParts(new Date(e.start));
  const h = parts.find((p) => p.type === "hour")?.value ?? "";
  const m = parts.find((p) => p.type === "minute")?.value ?? "";
  return `${day} · ${h}h${m}`;
}

const ids = (value: string | null) => (value ?? "").split(",").filter((v) => /^\d{1,12}$/.test(v)).slice(0, 20);

function isTool(v: string | null): v is Tool {
  return !!v && (TOOLS as readonly string[]).includes(v);
}

function useDeferredValue(value: string, delay: number) {
  const [deferred, setDeferred] = useState(value);
  useEffect(() => {
    const t = window.setTimeout(() => setDeferred(value), delay);
    return () => window.clearTimeout(t);
  }, [value, delay]);
  return deferred;
}

// The address wins for a deep link. A spotlight opened from the rail keeps
// its own query and never rewrites the page the person is reading.
function criteriaOf(q: string, params: URLSearchParams | null, localPeriod: Period | null): Criteria {
  if (!params) {
    return { q, tool: null, sort_order: "best_match", period: localPeriod ?? "last_12_months", person: "", sansChats: false, archives: false, projects: [], hub: "" };
  }
  const tool = params.get("tool");
  const sort: Sort = params.get("sort") === "most_recent" ? "most_recent" : "best_match";
  const period: Period = params.get("period") === "all_time" ? "all_time" : "last_12_months";
  const person = /^\d{1,12}$/.test(params.get("person") ?? "") ? (params.get("person") ?? "") : "";
  const hub = /^\d{1,12}$/.test(params.get("hub") ?? "") ? (params.get("hub") ?? "") : "";
  return {
    q,
    tool: isTool(tool) ? tool : null,
    sort_order: sort,
    period: period,
    person: person,
    sansChats: params.get("without_chats") === "1",
    archives: params.get("archived") === "1",
    projects: ids(params.get("projects")),
    hub,
  };
}

function activeFilters(c: Criteria) {
  return !!c.tool || !!c.person || c.sansChats || c.archives || c.projects.length > 0 || !!c.hub || c.sort_order !== "best_match" || c.period !== "last_12_months";
}

type AppLink = {
  key: string;
  id: string;
  href: string;
  internal: string | null;
  title: string;
  node: ReactNode;
};

type Group = { title: string; links: AppLink[] };

function conversationPath(url: string) {
  const withoutBase = url.replace(/^\/app(?=\/)/, "");
  return withoutBase.startsWith("/") ? withoutBase : `/${withoutBase}`;
}

export function SpotlightSearch({
  linkAddress,
  onClose,
  onRelacher,
}: {
  linkAddress: boolean;
  onClose: () => void;
  // A result that navigates inside the app: drop the overlay, let the link move.
  onRelacher: () => void;
}) {
  const [params, setParams] = useSearchParams();
  const base = useId();
  const dialog = useRef<HTMLDialogElement>(null);
  const field = useRef<HTMLInputElement>(null);
  const [input, setInput] = useState(() => (linkAddress ? (params.get("q") ?? "") : ""));
  const [localPeriod, setLocalPeriod] = useState<Period | null>(null);
  const [chosenType, setChosenType] = useState<string | null>(null);
  const deferred = useDeferredValue(input, KEYSTROKE_WAITING);
  const q = deferred.trim();
  const criteria = criteriaOf(q, linkAddress ? params : null, localPeriod);
  const query = useSearch(criteria);
  const data = q ? query.data : undefined;
  const me = useMe().data?.id;
  const { pathname, search } = useLocation();
  const here = `${pathname}${search}`;
  const close = useRef(onClose);
  close.current = onClose;

  useEffect(() => {
    if (!linkAddress) return;
    const current = params.get("q") ?? "";
    if (q === current) return;
    setParams(
      (prev) => {
        const next = new URLSearchParams(prev);
        if (q) next.set("q", q);
        else next.delete("q");
        return next;
      },
      { replace: true },
    );
  }, [q, linkAddress, params, setParams]);

  useLayoutEffect(() => {
    const d = dialog.current;
    const me = ++generationSpotlight;
    const before = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    if (d) {
      try {
        if (typeof d.showModal === "function") {
          if (!d.open) d.showModal();
        } else d.setAttribute("open", "");
      } catch {
        d.setAttribute("open", "");
      }
    }
    field.current?.focus();
    const guard = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.body.style.overflow = guard;
      if (d?.open && typeof d.close === "function") d.close();
      requestAnimationFrame(() => {
        if (generationSpotlight !== me) return;
        const here = document.activeElement;
        if (here && here !== document.body && here !== document.documentElement) return;
        if (before?.isConnected && before !== document.body) before.focus();
      });
    };
  }, []);

  useEffect(() => {
    const d = dialog.current;
    if (!d) return;
    const cancel = (e: Event) => {
      e.preventDefault();
      close.current();
    };
    d.addEventListener("cancel", cancel);
    return () => d.removeEventListener("cancel", cancel);
  }, []);

  const severalHubs = (data?.hubs.length ?? 0) > 1;
  const hubName = (id: number) => (severalHubs && !data?.hub_id ? (data?.hubs.find((h) => h.id === id)?.name ?? null) : null);
  const results = data?.results ?? [];
  const projects = data?.found_projects ?? [];
  const conversations = data?.conversations ?? [];
  const contacts = data?.contacts ?? [];
  const total = results.length + projects.length + conversations.length + contacts.length;
  const cite = `«\u00a0${q}\u00a0»`;
  const filters = activeFilters(criteria);
  const announcement =
    !q || (!data && !query.isError)
      ? ""
      : query.isError && !data
        ? "Impossible de lancer la recherche."
        : data?.truncated
          ? `${results.length} premiers résultats pour ${cite}, précise ta recherche.`
          : total === 0
            ? `Aucun résultat pour ${cite}.`
            : `${total} résultat${total > 1 ? "s" : ""} pour ${cite}.`;

  const idOf = (key: string) => `${base}-${key}`;
  // Champ vide : les dernières pages ouvertes, pour y revenir sans chercher.
  const recent = q ? [] : recentVisits(me, here);
  const groups: Group[] = [
    {
      title: "Récemment visités",
      links: recent.map((v) => ({
        key: `visite-${v.path}`,
        id: idOf(`visite-${v.path}`),
        href: v.path,
        internal: v.path,
        title: v.title,
        node: <Body title={v.title} badges={[sectionOf(v.path) === v.title ? null : sectionOf(v.path)]} />,
      })),
    },
    {
      title: "Équipes et activités",
      links: projects.map((p) => ({
        key: `projet-${p.id}`,
        id: idOf(`projet-${p.id}`),
        href: openProject(p.id),
        internal: null,
        title: p.name,
        node: <Body title={p.name} badges={[hubName(p.hub_id)]} />,
      })),
    },
    {
      title: "Contenus",
      links: results.map((r) => ({
        key: `contenu-${r.id}`,
        id: idOf(`contenu-${r.id}`),
        href: openRecording(r.id),
        internal: null,
        title: r.title || "Sans titre",
        node: <ResultBody r={r} hub={hubName(r.hub_id)} />,
      })),
    },
    {
      title: "Conversations",
      links: conversations.map((c) => ({
        key: `conversation-${c.url}`,
        id: idOf(`conversation-${c.url}`),
        href: conversationPath(c.url),
        internal: conversationPath(c.url),
        title: c.location,
        node: <ConversationBody c={c} hub={hubName(c.hub_id)} />,
      })),
    },
    {
      title: "Contacts",
      links: contacts.map((c) => ({
        key: `contact-${c.hub_id}-${c.id}`,
        id: idOf(`contact-${c.hub_id}-${c.id}`),
        href: "",
        internal: null,
        title: c.name,
        node: (
          <span className="flex flex-wrap items-baseline gap-x-2">
            <span className="font-bold text-encre [overflow-wrap:anywhere]">{c.name}</span>
            {c.email && <span className="text-sm text-encre-douce [overflow-wrap:anywhere]">{c.email}</span>}
            {hubName(c.hub_id) && <Badge>{hubName(c.hub_id)}</Badge>}
          </span>
        ),
      })),
    },
  ].filter((g) => g.links.length > 0);
  // Show only one kind of result (Michael 2026-12-16): « Tout » by default, then one chip per kind present
  // (Projets, each content type, Conversations, Contacts). Filtered here, on what the search returned.
  const types: { key: string; label: string; n: number }[] = [];
  const count = (key: string, label: string) => {
    const t = types.find((x) => x.key === key);
    if (t) t.n += 1;
    else types.push({ key: key, label: label, n: 1 });
  };
  if (q) {
    projects.forEach(() => count("équipes et activités", "Équipes et activités"));
    results.forEach((r) => count(`contenu:${r.type}`, r.type_label));
    conversations.forEach(() => count("conversations", "Conversations"));
    contacts.forEach(() => count("contacts", "Contacts"));
  }
  const retainedType = chosenType && types.some((t) => t.key === chosenType) ? chosenType : null;
  const seenGroups = !retainedType
    ? groups
    : retainedType.startsWith("contenu:")
      ? groups
          .filter((g) => g.title === "Contenus")
          .map((g) => {
            const guard = new Set(results.filter((r) => `contenu:${r.type}` === retainedType).map((r) => `contenu-${r.id}`));
            return { ...g, links: g.links.filter((l) => guard.has(l.key)) };
          })
      : groups.filter((g) => g.title.toLowerCase() === retainedType);
  const links = seenGroups.flatMap((g) => g.links);
  const signature = links.map((l) => l.key).join("\n");
  const [followed, setFollowed] = useState({ signature, index: 0 });
  if (signature !== followed.signature) setFollowed({ signature, index: 0 });
  const index = links.length === 0 ? -1 : Math.min(signature === followed.signature ? followed.index : 0, links.length - 1);
  const activeId = index >= 0 ? links[index]?.id : undefined;

  useEffect(() => {
    if (!activeId) return;
    const el = document.getElementById(activeId);
    if (typeof el?.scrollIntoView === "function") el.scrollIntoView({ block: "nearest" });
  }, [activeId]);

  const choose = (i: number) => setFollowed({ signature, index: i });

  const extendPeriod = () => {
    if (linkAddress) {
      setParams(
        (prev) => {
          const next = new URLSearchParams(prev);
          next.set("period", "all_time");
          return next;
        },
        { replace: true },
      );
    } else setLocalPeriod("all_time");
    field.current?.focus();
  };

  const clearFilters = () => {
    setLocalPeriod(null);
    setParams(
      (prev) => {
        const guard = prev.get("q");
        const next = new URLSearchParams();
        if (guard) next.set("q", guard);
        return next;
      },
      { replace: true },
    );
    field.current?.focus();
  };

  const followModifier = (e: { metaKey: boolean; ctrlKey: boolean; shiftKey: boolean; altKey: boolean; button: number }) =>
    e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button !== 0;

  const pressedKey = (e: ReactKey<HTMLDialogElement>) => {
    if (e.key === "ArrowDown" || e.key === "ArrowUp" || e.key === "Home" || e.key === "End") {
      if (links.length === 0) return;
      e.preventDefault();
      const cur = index < 0 ? 0 : index;
      if (e.key === "ArrowDown") choose(Math.min(cur + 1, links.length - 1));
      else if (e.key === "ArrowUp") choose(Math.max(cur - 1, 0));
      else if (e.key === "Home") choose(0);
      else choose(links.length - 1);
      return;
    }
    if (e.key === "Enter" && (e.target as HTMLElement).tagName !== "BUTTON") {
      e.preventDefault();
      if (activeId) document.getElementById(activeId)?.click();
      return;
    }
    if (e.key !== "Tab") return;
    const root = dialog.current;
    if (!root) return;
    const items = [...root.querySelectorAll<HTMLElement>("a[href], button, input, textarea, select")].filter((el) => !el.hasAttribute("disabled") && el.tabIndex !== -1);
    if (items.length === 0) return;
    const first = items[0]!;
    const last = items[items.length - 1]!;
    const here = document.activeElement;
    if (e.shiftKey && (here === first || !root.contains(here))) {
      e.preventDefault();
      last.focus();
    } else if (!e.shiftKey && (here === last || !root.contains(here))) {
      e.preventDefault();
      first.focus();
    }
  };

  const pending = !!q && !data && !query.isError;
  const optionCls = (active: boolean) =>
    `flex min-h-11 w-full scroll-my-2 flex-col items-start gap-0.5 rounded-xl px-3 py-2 text-left no-underline outline-none ${active ? "bg-fond-vide" : "hover:bg-fond-vide/70"}`;

  return (
    <dialog
      ref={dialog}
      id="recherche-spotlight"
      aria-label="Recherche"
      aria-modal="true"
      onKeyDown={pressedKey}
      onClick={(e) => {
        if (e.target === dialog.current) onClose();
      }}
      className="mx-auto mt-[8vh] mb-auto flex h-fit max-h-[min(36rem,calc(100dvh-4rem))] w-[min(40rem,calc(100vw-1.5rem))] flex-col overflow-hidden rounded-2xl border border-encre/10 bg-surface p-0 text-encre shadow-tiroir backdrop:bg-encre/40 focus:outline-none print:hidden"
    >
      <div className="flex items-center gap-2 border-b border-encre/10 p-3">
        <form role="search" onSubmit={(e) => e.preventDefault()} className="relative min-w-0 flex-1">
          <label htmlFor={`${base}-q`} className="sr-only">
            Chercher dans tous tes hubs
          </label>
          <span aria-hidden="true" className="pointer-events-none absolute top-1/2 left-3 -translate-y-1/2 text-texte-discret">
            <Icon name="search" size={18} />
          </span>
          <input
            ref={field}
            id={`${base}-q`}
            type="search"
            role="combobox"
            aria-expanded={links.length > 0}
            aria-controls={links.length > 0 ? `${base}-liste` : undefined}
            aria-activedescendant={activeId}
            aria-autocomplete="list"
            aria-haspopup="listbox"
            value={input}
            onChange={(e) => setInput(e.target.value)}
            placeholder="Une tâche, un message, un document…"
            autoComplete="off"
            spellCheck={false}
            className="min-h-11 w-full rounded-lg border border-filet-champ bg-white py-2 pr-3 pl-10 text-base text-encre placeholder:text-texte-discret focus-visible:outline-2 focus-visible:outline-prune sm:text-[15px]"
          />
        </form>
        <button
          type="button"
          onClick={onClose}
          className="inline-flex min-h-11 shrink-0 items-center rounded-full px-3 text-sm font-bold text-encre-douce hover:text-encre focus-visible:outline-2 focus-visible:outline-prune"
        >
          Fermer
        </button>
      </div>

      <p role="status" className="sr-only">
        {announcement}
      </p>

      {types.length > 1 && (
        <div role="group" aria-label="Type de résultat" className="flex gap-1.5 overflow-x-auto border-b border-encre/10 px-3 py-2 [scrollbar-width:none]" data-testid="recherche-types">
          {[{ key: null as string | null, label: "Tout", n: total }, ...types].map((t) => {
            const active = retainedType === t.key;
            return (
              <button
                key={t.key ?? "tout"}
                type="button"
                aria-pressed={active}
                onClick={() => {
                  setChosenType(t.key);
                  field.current?.focus();
                }}
                className={`inline-flex h-8 shrink-0 items-center gap-1 whitespace-nowrap rounded-full px-3 text-sm font-bold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune max-md:h-11 ${
                  active ? "bg-prune text-white" : "bg-white text-encre-douce ring-1 ring-inset ring-encre/14 hover:text-encre"
                }`}
              >
                {t.label}
                <span className={`tabular-nums ${active ? "text-white/80" : "text-texte-discret"}`}>{t.n}</span>
              </button>
            );
          })}
        </div>
      )}

      <div className="min-h-0 flex-1 overflow-y-auto px-2 py-2" aria-busy={query.isFetching || undefined}>
        {!q && links.length === 0 ? (
          <p className="m-0 px-3 py-6 text-sm text-encre-douce">
            Tape un mot pour chercher dans les tâches, messages, documents, fichiers et événements de tous tes hubs.
          </p>
        ) : pending ? (
          <p className="m-0 px-3 py-6 text-sm text-texte-discret">Recherche en cours…</p>
        ) : query.isError && !data ? (
          <div role="alert" className="flex flex-wrap items-center gap-3 px-3 py-6">
            <p className="m-0 text-sm">Impossible de lancer la recherche.</p>
            <button
              type="button"
              onClick={() => void query.refetch()}
              className="inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-bold text-white focus-visible:outline-2 focus-visible:outline-prune"
            >
              Réessayer
            </button>
          </div>
        ) : q && total === 0 ? (
          <div className="flex flex-wrap items-center gap-3 px-3 py-6">
            <p className="m-0 text-sm text-encre-douce [overflow-wrap:anywhere]">
              Aucun résultat pour «{"\u00a0"}
              {q}
              {"\u00a0"}»{filters || criteria.period === "last_12_months" ? " avec ces filtres." : "."}
            </p>
            {criteria.period === "last_12_months" && (
              <button
                type="button"
                onClick={extendPeriod}
                className="inline-flex min-h-11 items-center rounded-full border border-encre/14 bg-white px-3 text-sm font-bold text-prune focus-visible:outline-2 focus-visible:outline-prune"
              >
                Chercher sur toute la période
              </button>
            )}
          </div>
        ) : (
          <ul id={`${base}-liste`} role="listbox" aria-label="Résultats" className="m-0 flex list-none flex-col gap-1 p-0">
            {seenGroups.map((g) => (
              <li key={g.title} role="presentation">
                <h2 className="m-0 px-3 pt-2 pb-1 text-sm font-semibold text-encre-douce">
                  {q ? `${g.title} (${g.links.length})` : g.title}
                </h2>
                <ul role="group" aria-label={q ? `${g.title} (${g.links.length})` : g.title} className="m-0 flex list-none flex-col p-0">
                  {g.links.map((link) => {
                    const i = links.findIndex((l) => l.key === link.key);
                    const active = i === index;
                    const shared = {
                      id: link.id,
                      role: "option" as const,
                      "aria-selected": active,
                      tabIndex: -1 as const,
                      className: optionCls(active),
                      onMouseEnter: () => choose(i),
                    };
                    return (
                      <li key={link.key} role="presentation">
                        {link.internal ? (
                          <Link
                            to={link.internal}
                            {...shared}
                            onClick={(e) => {
                              if (followModifier(e)) return;
                              onRelacher();
                            }}
                          >
                            {link.node}
                          </Link>
                        ) : link.href ? (
                          <a href={link.href} {...shared}>
                            {link.node}
                          </a>
                        ) : (
                          <div {...shared}>{link.node}</div>
                        )}
                      </li>
                    );
                  })}
                </ul>
              </li>
            ))}
          </ul>
        )}
        {data?.truncated && <p className="m-0 px-3 pt-2 text-sm text-encre-douce">{results.length} premiers résultats, précise ta recherche.</p>}
        {data?.ignored_person && (
          <p className="m-0 px-3 pt-2 text-sm text-encre-douce">Cette personne n'est pas dans les hubs de la recherche : le filtre par auteur est ignoré.</p>
        )}
        {linkAddress && filters && (
          <p className="m-0 flex flex-wrap items-center gap-2 px-3 pt-2 text-sm text-encre-douce">
            Filtres de l'adresse appliqués.
            <button type="button" onClick={clearFilters} className="font-bold text-prune underline underline-offset-2 focus-visible:outline-2 focus-visible:outline-prune">
              Effacer les filtres
            </button>
          </p>
        )}
      </div>

      <p className="m-0 flex flex-wrap items-center justify-between gap-2 border-t border-encre/10 px-4 py-2 text-xs text-texte-discret">
        <span>Flèches pour parcourir, Entrée pour ouvrir, Échap pour fermer</span>
        <span>
          <kbd className="font-bold text-encre-douce">⌘J</kbd>
          {" · "}
          <kbd className="font-bold text-encre-douce">Ctrl+J</kbd>
        </span>
      </p>
    </dialog>
  );
}

function Badge({ children }: { children: ReactNode }) {
  return <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune">{children}</span>;
}

function Body({ title: title, badges }: { title: string; badges: (string | null)[] }) {
  return (
    <span className="flex flex-wrap items-center gap-2">
      <span className="text-[15px] font-bold text-encre [overflow-wrap:anywhere]">{title}</span>
      {badges.filter(Boolean).map((b) => (
        <Badge key={b}>{b}</Badge>
      ))}
    </span>
  );
}

function Excerpt({ segments }: { segments: Segment[] }) {
  return (
    <span className="line-clamp-2 text-sm text-encre-douce [overflow-wrap:anywhere]">
      {segments.map((m, i) =>
        m.found ? (
          <mark key={i} className="rounded bg-tuile-ble px-0.5 font-bold text-encre">
            {m.text}
          </mark>
        ) : (
          <span key={i}>{m.text}</span>
        ),
      )}
    </span>
  );
}

function ResultBody({ r, hub }: { r: Result; hub: string | null }) {
  return (
    <span className="flex w-full flex-col gap-0.5">
      <span className="flex flex-wrap items-center gap-2">
        <span className="rounded-full bg-encre/7 px-2 py-0.5 text-xs font-bold text-encre-douce">{r.type_label}</span>
        {hub && <Badge>{hub}</Badge>}
        {r.canceled && <span className="rounded-full bg-encre/7 px-2 py-0.5 text-xs font-bold tracking-wide text-encre-douce uppercase">Annulé</span>}
      </span>
      <span className={`text-[15px] font-bold [overflow-wrap:anywhere] ${r.canceled ? "text-texte-discret line-through" : "text-encre"}`}>
        {r.title || "Sans titre"}
        {r.canceled && <span className="sr-only"> (annulé)</span>}
      </span>
      {r.excerpt && <Excerpt segments={r.excerpt} />}
      {r.event && when(r.event) && <span className="text-sm text-encre-douce">{when(r.event)}</span>}
      {r.task && (
        <span className="text-sm text-encre-douce [overflow-wrap:anywhere]">
          {r.task.done ? "Faite" : "À faire"}
          {r.task.assigned.length > 0 && ` · ${r.task.assigned.join(", ")}`}
        </span>
      )}
      <span className="text-xs text-texte-discret [overflow-wrap:anywhere]">
        {r.project.name}
        {r.contenant && ` · ${r.contenant}`}
        {r.author && ` · ${r.author}`}
        {" · "}
        <time dateTime={r.date}>{hourDate(r.date)}</time>
      </span>
    </span>
  );
}

function ConversationBody({ c, hub }: { c: Conversation; hub: string | null }) {
  return (
    <span className="flex w-full flex-col gap-0.5">
      <span className="flex flex-wrap items-center gap-2">
        <span className="rounded-full bg-encre/7 px-2 py-0.5 text-xs font-bold text-encre-douce">{c.label}</span>
        {hub && <Badge>{hub}</Badge>}
      </span>
      <span className="text-[15px] font-bold text-encre [overflow-wrap:anywhere]">{c.location}</span>
      <Excerpt segments={c.excerpt} />
      <span className="text-xs text-texte-discret">
        {c.author && `${c.author} · `}
        <time dateTime={c.date}>{hourDate(c.date)}</time>
      </span>
    </span>
  );
}
