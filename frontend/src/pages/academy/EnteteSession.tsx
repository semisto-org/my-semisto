import { useLayoutEffect, useRef, type ReactNode, type RefObject } from "react";
import { Link } from "react-router";
import type { OngletSession, PageSession } from "../../api/academySession";
import { plage } from "../../lib/dates";
import { Chip } from "../../ui/Chip";
import { Icon } from "../../ui/Icon";

// The header of an Academy session, shared by all its pages (mockup of 2026-12-30): name, dates, place, trainers,
// the day-of button when a séance takes place today, the five steps of its path, then five tabs. A tab that holds
// several pages shows them below as a segmented control. Every page keeps the address it always had.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;

const MILLIERS = "\u202f";
// « 1 450 € », « 12,50 € » : les montants comme la v1 (`eur_cents`), sans décimales inutiles.
export function euros(cents: number): string {
  const absolu = Math.abs(Math.round(cents));
  const entier = Math.floor(absolu / 100)
    .toString()
    .replace(/\B(?=(\d{3})+(?!\d))/g, MILLIERS);
  const reste = absolu % 100;
  return `${cents < 0 ? "−" : ""}${entier}${reste ? `,${String(reste).padStart(2, "0")}` : ""}\u00a0€`;
}

const jourLong = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T00:00:00Z`));

export function dates(du: string | null, au: string | null): string | null {
  if (!du) return null;
  return !au || au === du ? jourLong(du) : plage(du, au);
}

// Un lien de l'API : l'écran v2 par le routeur, l'écran v1 par un rechargement.
export function Lien({ url, className, children, ...reste }: { url: string; className?: string; children: ReactNode } & Record<string, unknown>) {
  if (url.startsWith("/app/")) {
    return (
      <Link to={url.slice(4) || "/"} className={className} {...reste}>
        {children}
      </Link>
    );
  }
  return (
    <a href={url} className={className} {...reste}>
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

export type EnteteDeSession = { session: PageSession["session"]; onglets: OngletSession[]; reglages: string | null };

export function EnteteSession({
  entete,
  actif,
  titre,
  jourJ = true,
  register,
}: {
  entete: EnteteDeSession;
  actif: string;
  titre?: RefObject<HTMLHeadingElement | null>;
  // Le bouton du Jour J n'a pas lieu d'être sur la page du Jour J elle-même.
  jourJ?: boolean;
  // The registrations page puts its own button here: it opens the form below. Elsewhere it is a link to it.
  register?: ReactNode;
}) {
  const s = entete.session;
  const salons = s.salons ?? [];
  const meta = [dates(s.du, s.au), s.lieu, s.animateurs.length ? `avec ${and.format(s.animateurs)}` : null].filter(Boolean).join(", ");
  const registrations = entete.onglets.find((o) => o.cle === "inscrits")?.url;
  return (
    <div className="flex flex-col gap-5 md:gap-6">
      <header className="-mt-5 flex flex-wrap items-end justify-between gap-x-8 gap-y-4" data-testid="session-entete">
        <div className="min-w-0">
          <h1 ref={titre} tabIndex={-1} className="m-0 break-words text-[clamp(1.75rem,5vw,2.75rem)] font-black leading-[1.1] tracking-tight text-encre outline-none">
            {s.nom}
          </h1>
          {meta && <p className="m-0 mt-1.5 text-texte-discret">{meta}</p>}
        </div>
        <div className={`flex flex-wrap items-center gap-2 max-md:w-full ${(jourJ && s.jour_j) || register ? "" : "max-md:hidden"}`}>
          {jourJ && s.jour_j && (
            <Lien url={s.jour_j} className={`${bouton} bg-encre text-white max-md:w-full`}>
              C'est aujourd'hui : ouvrir le Jour J
            </Lien>
          )}
          {/* Le salon de la session, dans la Messagerie (demande de la coordination Academy). */}
          {salons.map((salon) => (
            <Lien key={salon.url} url={salon.url} data-testid="session-salon" className={`${bouton} border border-encre/14 bg-white text-encre hover:bg-canevas max-md:hidden`}>
              {salons.length === 1 ? "Salon de la session" : `Salon « ${salon.nom} »`}
            </Lien>
          ))}
          {register ??
            (entete.reglages && registrations && !s.annulee && (
              <Lien url={`${registrations}?register=1`} className={`${registerLook} hidden md:inline-flex`}>
                <Icon name="ajouter" size={15} />
                Inscrire quelqu'un
              </Lien>
            ))}
        </div>
      </header>

      <Steps stage={s.parcours} />
      <SessionTabs entete={entete} actif={actif} />
    </div>
  );
}

export const registerLook = `min-h-11 items-center justify-center gap-2 rounded-full bg-vert-action px-4 text-[15px] font-bold text-white no-underline hover:bg-vert-action-fort md:min-h-[38px] md:text-bouton ${focus}`;

// Where the session is on its path. On a phone, one chip says it.
function Steps({ stage }: { stage: PageSession["session"]["parcours"] }) {
  const current = STEP_OF[stage.cle];
  if (current === undefined) {
    return (
      <p className="m-0" data-testid="parcours">
        <Chip tone={stage.cle === "cancelled" ? "danger" : "neutral"}>{stage.libelle}</Chip>
      </p>
    );
  }
  return (
    <div data-testid="parcours">
      <p className="m-0 md:sr-only">
        <span className="inline-flex rounded-full bg-tuile-lavande px-3 py-1 text-xs font-bold text-prune">
          Étape {current + 1} sur 5 : {stage.cle === "closed" ? "clôturée" : STEPS[current]!.toLowerCase()}
        </span>
      </p>
      <ol aria-hidden="true" className="m-0 hidden list-none grid-cols-5 gap-1.5 p-0 md:grid">
        {STEPS.map((label, i) => (
          <li key={label} className={`border-t-[5px] pt-2 text-secondaire ${i <= current ? "border-prune" : "border-prune/18"} ${i === current ? "font-black text-encre" : "text-texte-discret"}`}>
            {i === 4 && stage.cle === "closed" ? "Clôturée" : label}
          </li>
        ))}
      </ol>
    </div>
  );
}

function SessionTabs({ entete, actif }: { entete: EnteteDeSession; actif: string }) {
  const tabs = useRef<HTMLDivElement>(null);
  const pages = useRef<HTMLDivElement>(null);
  // On a phone the rows scroll: the page we are on must be visible in them. Horizontal only, never the page.
  useLayoutEffect(() => {
    for (const row of [tabs.current, pages.current]) {
      const current = row?.querySelector<HTMLElement>("[aria-current]");
      if (row && current) row.scrollLeft = Math.max(0, current.offsetLeft - (row.clientWidth - current.offsetWidth) / 2);
    }
  }, [actif]);
  const groups = GROUPS.map((g) => ({ ...g, tabs: g.pages.flatMap((key) => entete.onglets.find((o) => o.cle === key) ?? []) })).filter((g) => g.tabs.length > 0);
  const open = groups.find((g) => g.pages.includes(actif));
  const settings = actif === "reglages" || actif.startsWith("reglages/");
  const look = (current: boolean) =>
    `-mb-px inline-flex min-h-11 flex-none items-center border-b-[3px] text-courant no-underline md:text-base ${focus} ${current ? "border-prune font-black text-encre" : "border-transparent font-bold text-texte-discret hover:text-encre"}`;
  return (
    <>
      <nav aria-label="Pages de la session" data-help="session-tabs" className="relative border-b border-encre/14">
        <span aria-hidden="true" className="pointer-events-none absolute inset-y-0 right-0 z-[1] w-8 bg-gradient-to-l from-[var(--color-canevas)] to-transparent md:hidden" />
        <div ref={tabs} className="relative flex items-end gap-x-6 overflow-x-auto pr-8 [scrollbar-width:none] md:gap-x-5 lg:gap-x-[30px] md:overflow-visible md:pr-0">
          {groups.map((g) => (
            // « page » when the tab is the page itself, « true » when it holds the page.
            <Lien key={g.key} url={g.tabs[0]!.url} aria-current={g !== open ? undefined : g.tabs.length === 1 ? "page" : "true"} className={look(g === open)}>
              {g.label}
            </Lien>
          ))}
          {entete.reglages && (
            <Lien url={entete.reglages} aria-current={actif === "reglages" ? "page" : settings ? "true" : undefined} className={`${look(settings)} md:ml-auto`}>
              Réglages
            </Lien>
          )}
        </div>
      </nav>
      {open && open.tabs.length > 1 && (
        <nav aria-label={open.label} className="max-w-full self-start">
          <div ref={pages} className="relative flex gap-0.5 overflow-x-auto rounded-full bg-tuile-lavande p-1 [scrollbar-width:none]">
            {open.tabs.map((o) => (
              <Lien
                key={o.cle}
                url={o.url}
                aria-current={o.cle === actif ? "page" : undefined}
                className={`inline-flex min-h-11 flex-none items-center rounded-full px-[17px] text-courant font-bold no-underline md:min-h-[34px] ${focus} ${o.cle === actif ? "bg-white text-encre" : "text-encre-douce hover:text-encre"}`}
              >
                {PAGE_LABEL[o.cle] ?? o.libelle}
              </Lien>
            ))}
          </div>
        </nav>
      )}
    </>
  );
}
