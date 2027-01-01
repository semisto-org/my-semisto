import { useLayoutEffect, useRef, type ReactNode, type RefObject } from "react";
import { Link } from "react-router";
import type { SessionTab, PageSession } from "../../api/academySession";
import { range } from "../../lib/dates";
import { Chip } from "../../ui/Chip";
import { Icon } from "../../ui/Icon";

// The header of an Academy session, shared by all its pages (mockup of 2026-12-30): name, dates, place, trainers,
// the day-of button when a séance takes place today, the five steps of its path, then five tabs. A tab that holds
// several pages shows them below as a segmented control. Every page keeps the address it always had.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;

const THOUSANDS = "\u202f";
// « 1 450 € », « 12,50 € » : les montants comme la v1 (`eur_cents`), sans décimales inutiles.
export function euros(cents: number): string {
  const absolute = Math.abs(Math.round(cents));
  const integer = Math.floor(absolute / 100)
    .toString()
    .replace(/\B(?=(\d{3})+(?!\d))/g, THOUSANDS);
  const remainder = absolute % 100;
  return `${cents < 0 ? "−" : ""}${integer}${remainder ? `,${String(remainder).padStart(2, "0")}` : ""}\u00a0€`;
}

const longDay = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T00:00:00Z`));

export function dates(from: string | null, to: string | null): string | null {
  if (!from) return null;
  return !to || to === from ? longDay(from) : range(from, to);
}

// Un lien de l'API : l'écran v2 par le routeur, l'écran v1 par un rechargement.
export function AppLink({ url, className, children, ...remainder }: { url: string; className?: string; children: ReactNode } & Record<string, unknown>) {
  if (url.startsWith("/app/")) {
    return (
      <Link to={url.slice(4) || "/"} className={className} {...remainder}>
        {children}
      </Link>
    );
  }
  return (
    <a href={url} className={className} {...remainder}>
      {children}
    </a>
  );
}

// The five steps on screen, from the seven stages of `Project#academy_stage`.
const STEPS = ["Préparation", "Inscriptions", "Confirmée", "En cours", "Clôture"];
const STEP_OF: Record<string, number> = { preparing: 0, open: 1, confirmed: 2, running: 3, done: 4, closed: 4 };

// The pages of the session by tab, in order. The server says which ones exist (« Réponses » only with answers).
const GROUPS: { key: string; label: string; pages: string[] }[] = [
  { key: "overview", label: "Vue d'ensemble", pages: ["overview"] },
  { key: "people", label: "Participant·es", pages: ["inscrits", "attendance", "emails", "feedbacks", "answers"] },
  { key: "program", label: "Programme", pages: ["program", "documents"] },
  { key: "organisation", label: "Organisation", pages: ["tasks", "workflow"] },
  { key: "money", label: "Argent", pages: ["budget", "finances"] },
];
// Next to « Présences » and « Emails », the list is named after what it holds.
const PAGE_LABEL: Record<string, string> = { inscrits: "Inscriptions" };

const and = new Intl.ListFormat("fr", { type: "conjunction" });

export type SessionHeaderBar = { session: PageSession["session"]; tabs: SessionTab[]; settings: string | null };

export function SessionHeader({
  header,
  active,
  title,
  dayOf = true,
  register,
  pageAction,
}: {
  header: SessionHeaderBar;
  active: string;
  title?: RefObject<HTMLHeadingElement | null>;
  // Le bouton du Jour J n'a pas lieu d'être sur la page du Jour J elle-même.
  dayOf?: boolean;
  // The registrations page puts its own button here: it opens the form below. Elsewhere it is a link to it.
  register?: ReactNode;
  // What the open page offers, on the line of its switch. Its green button is then the only one.
  pageAction?: ReactNode;
}) {
  const s = header.session;
  const channels = s.rooms ?? [];
  const meta = [dates(s.from, s.until), s.location, s.facilitators.length ? `avec ${and.format(s.facilitators)}` : null].filter(Boolean).join(", ");
  const registrations = header.tabs.find((o) => o.key === "inscrits")?.url;
  return (
    <div className="flex flex-col gap-5 md:gap-6">
      <header className="-mt-5 flex flex-wrap items-end justify-between gap-x-8 gap-y-4" data-testid="session-entete">
        <div className="min-w-0">
          <h1 ref={title} tabIndex={-1} className="m-0 break-words text-[clamp(1.75rem,5vw,2.75rem)] font-black leading-[1.1] tracking-tight text-encre outline-none">
            {s.name}
          </h1>
          {meta && <p className="m-0 mt-1.5 text-texte-discret">{meta}</p>}
        </div>
        <div className={`flex flex-wrap items-center gap-2 max-md:w-full ${(dayOf && s.day_of) || register ? "" : "max-md:hidden"}`}>
          {dayOf && s.day_of && (
            <AppLink url={s.day_of} className={`${buttonClass} bg-encre text-white max-md:w-full`}>
              C'est aujourd'hui : ouvrir le Jour J
            </AppLink>
          )}
          {/* Le salon de la session, dans la Messagerie (demande de la coordination Academy). */}
          {channels.map((channel) => (
            <AppLink key={channel.url} url={channel.url} data-testid="session-salon" className={`${buttonClass} border border-encre/14 bg-white text-encre hover:bg-canevas max-md:hidden`}>
              {channels.length === 1 ? "Salon de la session" : `Salon « ${channel.name} »`}
            </AppLink>
          ))}
          {register ??
            (header.settings && registrations && !s.canceled && (
              <AppLink url={`${registrations}?register=1`} className={`${pageAction ? registerQuiet : registerLook} hidden md:inline-flex`}>
                <Icon name="add" size={15} />
                Inscrire quelqu'un
              </AppLink>
            ))}
        </div>
      </header>

      <Steps stage={s.track} />
      <SessionTabs header={header} active={active} pageAction={pageAction} />
    </div>
  );
}

export const registerLook = `min-h-11 items-center justify-center gap-2 rounded-full bg-vert-action px-4 text-[15px] font-bold text-white no-underline hover:bg-vert-action-fort md:min-h-[38px] md:text-bouton ${focus}`;

const registerQuiet = `min-h-11 items-center justify-center gap-2 rounded-full border border-encre/14 bg-white px-4 text-[15px] font-bold text-encre no-underline hover:bg-canevas md:min-h-[38px] md:text-bouton ${focus}`;

// Where the session is on its path. On a phone, one chip says it.
function Steps({ stage }: { stage: PageSession["session"]["track"] }) {
  const current = STEP_OF[stage.key];
  if (current === undefined) {
    return (
      <p className="m-0" data-testid="parcours">
        <Chip tone={stage.key === "cancelled" ? "danger" : "neutral"}>{stage.label}</Chip>
      </p>
    );
  }
  return (
    <div data-testid="parcours">
      <p className="m-0 md:sr-only">
        <span className="inline-flex rounded-full bg-tuile-lavande px-3 py-1 text-xs font-bold text-prune">
          Étape {current + 1} sur 5 : {stage.key === "closed" ? "clôturée" : STEPS[current]!.toLowerCase()}
        </span>
      </p>
      <ol aria-hidden="true" className="m-0 hidden list-none grid-cols-5 gap-1.5 p-0 md:grid">
        {STEPS.map((label, i) => (
          <li key={label} className={`border-t-[5px] pt-2 text-secondaire ${i <= current ? "border-prune" : "border-prune/18"} ${i === current ? "font-black text-encre" : "text-texte-discret"}`}>
            {i === 4 && stage.key === "closed" ? "Clôturée" : label}
          </li>
        ))}
      </ol>
    </div>
  );
}

function SessionTabs({ header, active, pageAction }: { header: SessionHeaderBar; active: string; pageAction?: ReactNode }) {
  const tabs = useRef<HTMLDivElement>(null);
  const pages = useRef<HTMLDivElement>(null);
  // On a phone the rows scroll: the page we are on must be visible in them. Horizontal only, never the page.
  useLayoutEffect(() => {
    for (const row of [tabs.current, pages.current]) {
      const current = row?.querySelector<HTMLElement>("[aria-current]");
      if (row && current) row.scrollLeft = Math.max(0, current.offsetLeft - (row.clientWidth - current.offsetWidth) / 2);
    }
  }, [active]);
  const groups = GROUPS.map((g) => ({ ...g, tabs: g.pages.flatMap((key) => header.tabs.find((o) => o.key === key) ?? []) })).filter((g) => g.tabs.length > 0);
  const open = groups.find((g) => g.pages.includes(active));
  const settings = active === "reglages" || active.startsWith("reglages/");
  const look = (current: boolean) =>
    `-mb-px inline-flex min-h-11 flex-none items-center border-b-[3px] text-courant no-underline md:text-base ${focus} ${current ? "border-prune font-black text-encre" : "border-transparent font-bold text-texte-discret hover:text-encre"}`;
  return (
    <>
      <nav aria-label="Pages de la session" data-help="session-tabs" className="relative border-b border-encre/14">
        <span aria-hidden="true" className="pointer-events-none absolute inset-y-0 right-0 z-[1] w-8 bg-gradient-to-l from-[var(--color-canevas)] to-transparent md:hidden" />
        <div ref={tabs} className="relative flex items-end gap-x-6 overflow-x-auto pr-8 [scrollbar-width:none] md:gap-x-5 lg:gap-x-[30px] md:overflow-visible md:pr-0">
          {groups.map((g) => (
            // « page » when the tab is the page itself, « true » when it holds the page.
            <AppLink key={g.key} url={g.tabs[0]!.url} aria-current={g !== open ? undefined : g.tabs.length === 1 ? "page" : "true"} className={look(g === open)}>
              {g.label}
            </AppLink>
          ))}
          {header.settings && (
            <AppLink url={header.settings} aria-current={active === "reglages" ? "page" : settings ? "true" : undefined} className={`${look(settings)} md:ml-auto`}>
              Réglages
            </AppLink>
          )}
        </div>
      </nav>
      {((open && open.tabs.length > 1) || pageAction) && (
      <div className="flex flex-wrap items-center gap-x-4 gap-y-3">
      {open && open.tabs.length > 1 && (
        <nav aria-label={open.label} className="min-w-0 max-w-full">
          <div ref={pages} className="relative flex gap-0.5 overflow-x-auto rounded-full bg-tuile-lavande p-1 [scrollbar-width:none]">
            {open.tabs.map((o) => (
              <AppLink
                key={o.key}
                url={o.url}
                aria-current={o.key === active ? "page" : undefined}
                className={`inline-flex min-h-11 flex-none items-center rounded-full px-[17px] text-courant font-bold no-underline md:min-h-[34px] ${focus} ${o.key === active ? "bg-white text-encre" : "text-encre-douce hover:text-encre"}`}
              >
                {PAGE_LABEL[o.key] ?? o.label}
              </AppLink>
            ))}
          </div>
        </nav>
      )}
      {pageAction}
      </div>
      )}
    </>
  );
}
