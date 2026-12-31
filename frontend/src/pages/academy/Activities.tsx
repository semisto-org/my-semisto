import { useEffect, useRef, useState, type FocusEvent, type MouseEvent, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useAcademyHome, type WorkflowDueDate, type WorkflowStep, type Timeline, type OverdueRegistration, type Tab, type ClassSession, type SessionAcademy } from "../../api/academy";
import { useMe } from "../../api/me";
import { monthLast, dueDateDay, dayOf, yearMonth, shortMonth, shortRange } from "../../lib/dates";
import { StackedSectionTabs } from "../../ui/Navigation";
import { euros } from "./SessionHeader";
import { from, followUps } from "./scheduleDelay";

// L'accueil de l'Academy, « Activités », d'après l'écran v1 `/academio/activities`
// et la maquette v2 de la lentille : la frise de la saison sur dix mois, ce que
// les workflows attendent cette semaine, puis toutes les sessions, à venir puis
// passées (repliées), chacune avec où en est son workflow.
// Pas de texte d'intro (v1, 2026-10-28) : les onglets disent où l'on est.
// Les liens mènent à l'écran v2 quand il existe (une session, un type
// d'activité), sinon à l'écran v1.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
// The create gesture (DESIGN.md, Button variant="create"): action green, 8 px radius, not the pill.
const createButtonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-icone bg-vert-action px-4 text-[15px] font-bold text-white no-underline hover:bg-vert-action-fort md:min-h-[38px] md:text-bouton ${focus}`;
const cardClass = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const ACCENT = "var(--color-pole-academy)";

// Un lien de l'API : l'écran v2 par le routeur, l'écran v1 par un rechargement.
function AppLink({ url, className, children, ...remainder }: { url: string; className?: string; children: ReactNode } & Record<string, unknown>) {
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

const plural = (n: number, a: string, several: string) => `${n} ${n > 1 ? several : a}`;

export function Activities() {
  const [params] = useSearchParams();
  const readStart = params.get("start");
  const start = readStart && /^\d{4}-\d{2}$/.test(readStart) ? readStart : null;
  const me = useMe();
  // Sans la lentille, ni requête ni écran (le serveur refuserait de toute façon).
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const home = useAcademyHome(start, lens === true);
  const title = useRef<HTMLHeadingElement>(null);

  const refuse = lens === false || (home.error instanceof ApiError && home.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <header className="flex flex-wrap items-end justify-between gap-4">
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight focus:outline-none">
          Academy
        </h1>
        {home.data && (
          <div data-page-actions="" className="flex flex-wrap items-center gap-2">
            <AppLink url={home.data.actions.add_activity} className={createButtonClass}>
              <span aria-hidden="true">+</span>Nouvelle activité
            </AppLink>
          </div>
        )}
      </header>

      {refuse ? (
        <div role="alert" className={`${cardClass} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
        </div>
      ) : home.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de l'Academy…
        </p>
      ) : home.isError && !home.data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger l'Academy.</p>
          <button
            type="button"
            onClick={() => {
              void home.refetch().then(() => title.current?.focus());
            }}
            className={`${buttonClass} bg-encre text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : home.data ? (
        <>
          <Tabs tabs={home.data.tabs} under={home.data.subtabs} />
          <SeasonTimeline timeline={home.data.timeline} loading={home.isPlaceholderData} />
          <ThisWeek {...home.data.this_week} />
          <OverduePayments registrations={home.data.overdue_due_dates ?? []} />
          <Sessions upcoming={home.data.upcoming} past={home.data.past} add={home.data.actions.add_activity} />
        </>
      ) : null}
    </div>
  );
}

function Tabs({ tabs, under }: { tabs: Tab[]; under: Tab[] }) {
  const to = (list: Tab[], key: string) =>
    list.map((o) => ({ key: o.key, label: o.label, url: o.url, current: o.key === key }));
  return (
    <StackedSectionTabs
      primary={{ label: "Sections de l'Academy", items: to(tabs, "activities") }}
      secondary={{ label: "Activités", items: to(under, "activities") }}
    />
  );
}

// ── La frise ────────────────────────────────────────────────────────────────

// « Janvier à octobre 2027 », « Octobre 2026 à juillet 2027 ».
function period(from: string, to: string) {
  const end = yearMonth(to).toLowerCase();
  if (from.slice(0, 4) !== to.slice(0, 4)) return `${yearMonth(from)} à ${end}`;
  const month = yearMonth(from).replace(/\s\d{4}$/, "");
  return `${month} à ${end}`;
}

const daysBetweenIncluded = (from: string, to: string) => Math.round((Date.parse(to) - Date.parse(from)) / 86_400_000) + 1;

function SeasonTimeline({ timeline, loading }: { timeline: Timeline; loading: boolean }) {
  const first = `${timeline.start}-01`;
  const total = daysBetweenIncluded(first, timeline.finish);
  const place = (from: string, to: string) => {
    const a = from < first ? first : from;
    const b = to > timeline.finish ? timeline.finish : to;
    const left = ((daysBetweenIncluded(first, a) - 1) / total) * 100;
    const width = Math.max((daysBetweenIncluded(a, b) / total) * 100, 0.9);
    return { left: `${left.toFixed(2)}%`, width: `${width.toFixed(2)}%` };
  };
  const today = dayOf(new Date());
  const withToday = today >= first && today <= timeline.finish;
  const [bubble, setBubble] = useState<{ class_session: ClassSession; anchor: HTMLElement; x: number; y: number; top: number } | null>(null);
  // WCAG 1.4.13 : la bulle se survole. Quitter la séance la ferme après un
  // court délai, que l'entrée du pointeur sur la bulle annule.
  const closing = useRef<number | undefined>(undefined);
  const cancelClosing = () => window.clearTimeout(closing.current);
  const closeSoon = () => {
    cancelClosing();
    closing.current = window.setTimeout(() => setBubble(null), 150);
  };
  useEffect(() => () => window.clearTimeout(closing.current), []);
  useEffect(() => {
    if (!bubble) return;
    const escape = (e: KeyboardEvent) => e.key === "Escape" && setBubble(null);
    // La bulle est fixe : au défilement (y compris celui que le focus provoque
    // pour amener la séance à l'écran), elle suit sa séance, et ne se ferme que
    // si la séance sort de la vue.
    const anchor = bubble.anchor;
    const follow = () => {
      const r = anchor.getBoundingClientRect();
      const visible = r.bottom > 0 && r.top < window.innerHeight && r.right > 0 && r.left < window.innerWidth;
      setBubble((b) => (b && b.anchor === anchor ? (visible ? { ...b, x: r.left, y: r.bottom, top: r.top } : null) : b));
    };
    document.addEventListener("keydown", escape);
    window.addEventListener("scroll", follow, true);
    window.addEventListener("resize", follow);
    return () => {
      document.removeEventListener("keydown", escape);
      window.removeEventListener("scroll", follow, true);
      window.removeEventListener("resize", follow);
    };
  }, [bubble?.anchor]);
  const show = (classSession: ClassSession, el: HTMLElement) => {
    cancelClosing();
    const r = el.getBoundingClientRect();
    setBubble({ class_session: classSession, anchor: el, x: r.left, y: r.bottom, top: r.top });
  };
  const inConflict = timeline.rows.flatMap((l) => l.class_sessions).filter((s) => s.conflicts.length > 0);

  const grid = "grid grid-cols-[8rem_minmax(0,1fr)] items-center gap-2 sm:grid-cols-[11rem_minmax(0,1fr)]";

  return (
    <section aria-labelledby="frise-titre" className={`${cardClass} p-4 sm:p-5`} aria-busy={loading || undefined}>
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
        <h2 id="frise-titre" className="m-0 text-lg font-black text-encre">
          {period(first, timeline.finish)}
        </h2>
        <div className="-ml-3 flex flex-wrap items-center sm:ml-0">
          <Link to={`/academy?start=${timeline.previous}`} className={`${buttonClass} px-3 text-sm text-prune`}>
            <span aria-hidden="true">‹</span>&nbsp;Précédent
          </Link>
          <Link to="/academy" className={`${buttonClass} px-3 text-sm text-prune`}>
            Aujourd'hui
          </Link>
          <Link to={`/academy?start=${timeline.following}`} className={`${buttonClass} px-3 text-sm text-prune`}>
            Suivant&nbsp;<span aria-hidden="true">›</span>
          </Link>
        </div>
      </div>

      <div className="mt-3 overflow-x-auto" data-testid="frise">
        <div className="relative min-w-[44rem] space-y-1.5 text-xs">
          <div className={grid}>
            <span />
            <div className="relative h-5" aria-hidden="true">
              {timeline.month.map((m) => (
                <span key={m} className="absolute bottom-0 border-l border-encre/10 pl-1 font-bold uppercase tracking-wide text-texte-discret" style={place(m, monthLast(m))}>
                  {shortMonth(m)}
                </span>
              ))}
            </div>
          </div>

          {timeline.rows.length === 0 && (
            <div className={grid}>
              <span />
              <p className="m-0 rounded-lg bg-fond-vide px-3 py-3 text-sm text-texte-discret">Aucune séance sur ces dix mois.</p>
            </div>
          )}

          <ul className="m-0 list-none space-y-1.5 p-0">
            {timeline.rows.map((row) => (
              <li key={row.url + row.name} className={grid} data-testid="frise-ligne">
                <AppLink url={row.url} title={row.name} className={`flex min-h-11 items-center truncate font-bold text-encre no-underline hover:underline ${focus}`}>
                  <span className="truncate">{row.name}</span>
                </AppLink>
                <ul className="relative m-0 h-11 list-none rounded bg-encre/7 p-0">
                  {row.class_sessions.map((s) => {
                    const dates = shortRange(s.from, s.until);
                    const open = bubble?.class_session.id === s.id;
                    return (
                      <li key={s.id} className="absolute inset-y-1.5" style={place(s.from, s.until)}>
                        <AppLink
                          url={s.url}
                          data-testid="frise-seance"
                          data-conflict={s.conflicts.length > 0 || undefined}
                          aria-describedby={open ? "frise-bulle" : undefined}
                          onMouseEnter={(e: MouseEvent<HTMLElement>) => show(s, e.currentTarget)}
                          onMouseLeave={closeSoon}
                          onFocus={(e: FocusEvent<HTMLElement>) => show(s, e.currentTarget)}
                          onBlur={() => setBubble(null)}
                          className={`block h-full rounded-sm hover:opacity-80 ${focus} ${s.conflicts.length ? "ring-2 ring-alerte ring-offset-1" : ""}`}
                          style={{ background: s.color }}
                        >
                          <span className="sr-only">
                            {s.session}, {dates}
                            {s.conflicts.length > 0 ? ", en conflit" : ""}
                          </span>
                        </AppLink>
                      </li>
                    );
                  })}
                </ul>
              </li>
            ))}
          </ul>

          <div className={grid} data-testid="frise-conges">
            <span className="text-texte-discret">Congés scolaires</span>
            <ul className="relative m-0 h-7 list-none rounded bg-encre/5 p-0">
              {timeline.holidays.map((c) => (
                <li key={c.from} className="absolute inset-y-1 rounded-sm bg-tuile-ble" style={place(c.from, c.until)} title={[c.label, shortRange(c.from, c.until)].filter(Boolean).join(", ")}>
                  <span className="sr-only">{[c.label ?? "Congés scolaires", shortRange(c.from, c.until)].join(", ")}</span>
                </li>
              ))}
            </ul>
          </div>

          {withToday && (
            <div className={`${grid} pointer-events-none absolute inset-0`} aria-hidden="true">
              <span />
              <div className="relative h-full">
                <span className="absolute inset-y-0 w-0.5 rounded bg-point-miel ring-1 ring-encre" style={{ left: place(today, today).left }} title="Aujourd'hui" />
              </div>
            </div>
          )}
        </div>
      </div>

      <p className="mb-0 mt-4 flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-texte-discret">
        <span className="inline-flex items-center gap-1.5">
          <span aria-hidden="true" className="h-3 w-4 rounded-sm ring-2 ring-alerte ring-offset-1" />
          Séance en conflit{inConflict.length > 0 ? " (détail ci-dessous)" : ""}
        </span>
        <span className="inline-flex items-center gap-1.5">
          <span aria-hidden="true" className="h-3 w-4 rounded-sm bg-tuile-ble" />
          Congés scolaires
        </span>
        {withToday && (
          <span className="inline-flex items-center gap-1.5">
            <span aria-hidden="true" className="h-3 w-0.5 bg-point-miel ring-1 ring-encre" />
            Aujourd'hui
          </span>
        )}
      </p>

      {inConflict.length > 0 && (
        <div className="mt-3" data-testid="frise-conflits">
          <h3 className="m-0 text-sm font-bold text-encre">Conflits</h3>
          <ul className="m-0 mt-1 list-none space-y-1 p-0 text-sm text-encre-douce">
            {inConflict.map((s) => (
              <li key={s.id}>
                <AppLink url={s.url} className={`font-bold text-encre underline ${focus}`}>
                  {s.session}
                </AppLink>
                , {shortRange(s.from, s.until)} : <span className="text-ton-erreur">{s.conflicts.join(" · ")}</span>
              </li>
            ))}
          </ul>
        </div>
      )}

      {bubble && <Bubble class_session={bubble.class_session} x={bubble.x} y={bubble.y} top={bubble.top} onMouseEnter={cancelClosing} onMouseLeave={closeSoon} />}
    </section>
  );
}

// L'infobulle d'une séance (v1 `_frise_tooltip`) : quand, la session entière,
// où, avec qui, combien d'inscrit·es, le workflow, et les conflits.
function Bubble({ class_session: s, x, y, top, onMouseEnter, onMouseLeave }: { class_session: ClassSession; x: number; y: number; top: number; onMouseEnter: () => void; onMouseLeave: () => void }) {
  const width = Math.min(288, window.innerWidth - 16);
  const left = Math.max(8, Math.min(x, window.innerWidth - width - 8));
  const below = y + 260 < window.innerHeight;
  const sameDay = s.from === s.until;
  const hours = !s.all_day && s.finish && sameDay ? `, ${hourOf(s.start)} à ${hourOf(s.finish)}` : "";
  const session = s.session_from && (s.session_from !== s.from || (s.session_to ?? s.session_from) !== s.until) ? shortRange(s.session_from, s.session_to) : null;
  return (
    <div
      id="frise-bulle"
      role="tooltip"
      data-testid="frise-bulle"
      onMouseEnter={onMouseEnter}
      onMouseLeave={onMouseLeave}
      className="fixed z-[60] rounded-lg bg-white p-3 text-xs text-encre-douce shadow-lg ring-1 ring-encre/10"
      style={{ left: left, width: width, ...(below ? { top: y + 6 } : { bottom: window.innerHeight - top + 6 }) }}
    >
      <p className="m-0 flex items-start gap-2">
        <span aria-hidden="true" className="mt-1 h-2.5 w-2.5 flex-none rounded-sm" style={{ background: s.color }} />
        <span className="min-w-0">
          <span className="block font-bold leading-snug text-encre">{s.session}</span>
          {s.type && <span className="block text-texte-discret">{s.type}</span>}
        </span>
      </p>
      <dl className="m-0 mt-2 space-y-1">
        <Done term="Séance">
          {shortRange(s.from, s.until)}
          {hours}
        </Done>
        {session && <Done term="Session">{session}</Done>}
        {s.location && <Done term="Lieu">{s.location}</Done>}
        <Done term="Animateur·rices">{s.facilitators.length ? s.facilitators.join(", ") : "Aucun·e animateur·rice"}</Done>
        <Done term="Inscrit·es">{seats(s.registrants, s.capacity)}</Done>
        {s.workflow && <Done term="Workflow">{workflowSummary(s.workflow)}</Done>}
      </dl>
      {s.conflicts.length > 0 && (
        <ul className="m-0 mt-2 list-none space-y-0.5 border-t border-encre/7 p-0 pt-2 text-ton-erreur">
          {s.conflicts.map((c) => (
            <li key={c}>{c}</li>
          ))}
        </ul>
      )}
    </div>
  );
}

function Done({ term, children }: { term: string; children: ReactNode }) {
  return (
    <div className="flex gap-1.5">
      <dt className="w-24 flex-none text-texte-discret">{term}</dt>
      <dd className="m-0 min-w-0">{children}</dd>
    </div>
  );
}

const hourOf = (iso: string) => new Intl.DateTimeFormat("fr-BE", { hour: "numeric", minute: "2-digit", timeZone: "Europe/Brussels" }).format(new Date(iso));

function seats(registrants: number, capacity: number | null) {
  if (capacity) return `${registrants} / ${capacity}${registrants >= capacity ? ", complet" : ""}`;
  return `${plural(registrants, "inscrit", "inscrits")}, places illimitées`;
}

function workflowSummary(w: WorkflowStep) {
  if (w.state === "a_lancer") return "Workflow à lancer";
  if (w.state === "termine") return "Workflow terminé";
  const next = w.next_one ? `, ${w.next_one.title}${w.next_one.due_date ? ` (${dueDateDay(w.next_one.due_date)})` : ""}` : "";
  const toProcess = w.to_process > 0 ? `, ${w.to_process} à traiter` : "";
  return `${w.phase_label ?? ""}${next}${toProcess}`;
}

// ── Cette semaine ───────────────────────────────────────────────────────────

// Les couleurs des états d'un run, reprises de la v1 (`AcademioHelper::WORKFLOW_RUN_BADGES`).
const RUN_BADGES: Record<string, string> = {
  done: "bg-tuile-pousse text-ton-succes",
  review: "bg-tuile-ble text-ton-attention",
  blocked: "bg-tuile-rose text-ton-erreur",
  failed: "bg-tuile-rose text-ton-erreur",
  task_open: "bg-tuile-ble text-ton-attention",
  suspended: "bg-encre/7 text-encre-douce",
  skipped: "bg-encre/7 text-encre-douce",
  missed: "bg-encre/7 text-encre-douce",
  task_removed: "bg-encre/7 text-encre-douce",
};

function ThisWeek({ total, due_dates: dueDates }: { total: number; due_dates: WorkflowDueDate[] }) {
  if (total === 0) return null;
  return (
    <section aria-labelledby="semaine-titre">
      <h2 id="semaine-titre" className="m-0 mb-1 flex items-baseline gap-2 text-[19px] font-black text-encre">
        Cette semaine <span className="text-sm font-bold text-texte-discret">{total}</span>
      </h2>
      <p className="m-0 mb-3 text-sm text-texte-discret">Ce que les workflows des sessions attendent d'ici sept jours, retards compris.</p>
      <ul className={`${cardClass} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`}>
        {dueDates.map((e) => (
          <li key={e.id}>
            <AppLink url={e.url} className={`flex min-h-11 flex-wrap items-baseline gap-x-3 gap-y-1 px-4 py-2.5 text-encre no-underline hover:bg-survol-liste ${focus}`}>
              <span className={`w-24 flex-none text-xs font-bold tabular-nums ${e.overdue ? "text-ton-erreur" : "text-texte-discret"}`}>
                {e.overdue ? "En retard" : e.due_date ? dueDateDay(e.due_date) : ""}
              </span>
              <span className="flex-none text-xs text-texte-discret">{e.kind_label}</span>
              <span className="min-w-0 flex-[1_1_12rem] font-bold [overflow-wrap:anywhere]">
                {e.title}
                {e.status_label && (
                  <span className={`ml-2 inline-block rounded-full px-2 py-0.5 text-xs font-bold ${RUN_BADGES[e.status] ?? "bg-encre/7 text-encre-douce"}`}>
                    {e.status_label}
                  </span>
                )}
              </span>
              <span className="text-xs text-texte-discret [overflow-wrap:anywhere]">{e.session}</span>
            </AppLink>
          </li>
        ))}
      </ul>
      {total > dueDates.length && (
        <p className="m-0 mt-2 text-sm text-texte-discret">
          et {plural(total - dueDates.length, "autre échéance", "autres échéances")}
        </p>
      )}
    </section>
  );
}

// ── Les échéanciers en retard (Weekly Academy 2026-12-16) ───────────────────
// Toutes sessions confondues, le plus ancien retard d'abord. Chaque ligne ouvre
// l'inscription dans sa session, « Encaisser » déplié.

function OverduePayments({ registrations }: { registrations: OverdueRegistration[] }) {
  if (registrations.length === 0) return null;
  const total = registrations.reduce((sum, i) => sum + i.delay.overdue_cents, 0);
  return (
    <section aria-labelledby="retards-titre">
      <h2 id="retards-titre" className="m-0 mb-1 flex items-baseline gap-2 text-[19px] font-black text-encre">
        Échéanciers en retard <span className="text-sm font-bold text-ton-erreur">{registrations.length}</span>
      </h2>
      <p className="m-0 mb-3 text-sm text-texte-discret">
        {euros(total)} attendus. Une relance part 3 jours après l'échéance, puis chaque semaine tant que rien n'arrive.
      </p>
      <ul className={`${cardClass} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`} data-testid="echeanciers-en-retard">
        {registrations.map((i) => (
          <li key={i.id}>
            <AppLink
              url={i.url}
              className={`grid min-h-11 grid-cols-[4.5rem_minmax(0,1fr)] items-baseline gap-x-3 gap-y-1 px-4 py-3 text-encre no-underline hover:bg-survol-liste sm:grid-cols-[5.5rem_minmax(0,1fr)_auto] ${focus}`}
            >
              <span className="text-[15px] font-bold tabular-nums text-ton-erreur">{euros(i.delay.overdue_cents)}</span>
              <span className="flex min-w-0 flex-col [overflow-wrap:anywhere]">
                <span className="font-bold">{i.name}</span>
                <span className="inline-flex items-baseline gap-1.5 text-xs text-texte-discret">
                  <span aria-hidden="true" className="inline-block size-2 flex-none translate-y-[-1px] rounded-full" style={{ background: i.color }} />
                  {i.session}
                </span>
              </span>
              <span className="col-start-2 flex flex-col text-xs text-texte-discret sm:col-start-3 sm:text-right">
                <span className="font-semibold text-ton-erreur">{from(i.delay)}</span>
                <span>{followUps(i.delay)}</span>
              </span>
            </AppLink>
          </li>
        ))}
      </ul>
    </section>
  );
}

// ── Les sessions ────────────────────────────────────────────────────────────

const GRID_CLASS = "lg:grid-cols-[10.5rem_minmax(0,2.2fr)_8rem_minmax(0,1fr)_minmax(0,1.8fr)]";

function Sessions({ upcoming, past, add }: { upcoming: SessionAcademy[]; past: SessionAcademy[]; add: string }) {
  if (upcoming.length === 0 && past.length === 0) {
    return (
      <section aria-labelledby="sessions-titre" className={`${cardClass} p-6`}>
        <h2 id="sessions-titre" className="m-0 text-xl font-black text-encre">
          Aucune session pour l'instant
        </h2>
        <p className="mb-4 mt-2 text-encre-douce">Organise la première : elle reprendra le gabarit de l'activité (checklist, prix, formateurs).</p>
        <AppLink url={add} className={createButtonClass}>
          <span aria-hidden="true">+</span>Nouvelle activité
        </AppLink>
      </section>
    );
  }
  return (
    <section aria-labelledby="sessions-titre" className="flex flex-col gap-3">
      <h2 id="sessions-titre" className="m-0 flex items-baseline gap-2 text-[19px] font-black text-encre">
        Sessions {upcoming.length > 0 && <span className="text-sm font-bold text-texte-discret">{upcoming.length}</span>}
      </h2>
      {upcoming.length > 0 && <SessionList sessions={upcoming} />}
      {past.length > 0 && (
        <details className="group" data-testid="sessions-passees">
          <summary className={`inline-flex min-h-11 cursor-pointer list-none items-center gap-1.5 rounded-lg text-sm font-bold text-texte-discret hover:text-encre [&::-webkit-details-marker]:hidden ${focus}`}>
            <span aria-hidden="true" className="transition group-open:rotate-90">
              ›
            </span>
            {past.length > 1 ? `Voir les ${past.length} sessions passées` : "Voir la session passée"}
          </summary>
          <div className="mt-3">
            <SessionList sessions={past} />
          </div>
        </details>
      )}
    </section>
  );
}

export function SessionList({ sessions }: { sessions: SessionAcademy[] }) {
  return (
    <div className={`${cardClass} overflow-hidden`}>
      <div aria-hidden="true" className={`hidden gap-x-4 border-b border-encre/10 bg-fond-vide/80 px-4 py-2 text-xs font-bold uppercase tracking-wide text-texte-discret lg:grid ${GRID_CLASS}`}>
        <span>Dates</span>
        <span>Activité</span>
        <span>Inscrits</span>
        <span>Lieu</span>
        <span>Workflow</span>
      </div>
      <ul className="m-0 list-none divide-y divide-encre/7 p-0">
        {sessions.map((s) => (
          <li key={s.id}>
            <SessionRow s={s} />
          </li>
        ))}
      </ul>
    </div>
  );
}

// One line per place. The API joins them with « · »; a clamp would hide the second
// place when the names are long (a meeting point stands in for a missing location).
function Venues({ location: venue }: { location: string | null }) {
  const names = venue ? venue.split(" · ").filter(Boolean) : [];
  if (names.length === 0) return <span className="min-w-0" />;
  return (
    <span data-testid="session-lieu" className="flex min-w-0 flex-col text-xs text-texte-discret [overflow-wrap:anywhere]">
      {names.map((name) => (
        <span key={name}>{name}</span>
      ))}
    </span>
  );
}

function SessionRow({ s }: { s: SessionAcademy }) {
  const fill = s.capacity ? Math.min(s.registrants / s.capacity, 1) : null;
  const full = fill !== null && fill >= 1;
  return (
    <AppLink url={s.url} data-testid="session" className={`grid min-h-11 grid-cols-1 items-center gap-x-4 gap-y-1.5 px-4 py-3 text-encre no-underline hover:bg-survol-liste ${GRID_CLASS} ${focus}`}>
      <span className="text-xs font-bold tabular-nums text-texte-discret">{shortRange(s.from, s.until) ?? "date à fixer"}</span>
      <span className="flex min-w-0 items-start gap-2.5">
        <span aria-hidden="true" className="mt-1.5 size-2.5 flex-none rounded-full" style={{ background: s.color }} />
        <span className="min-w-0">
          <span className="line-clamp-2 block font-bold [overflow-wrap:anywhere]">{s.name}</span>
          <span className="flex flex-wrap items-center gap-1.5 text-xs text-texte-discret">
            {s.type && <span>{s.type.name}</span>}
            {s.canceled && <span className="rounded-full bg-tuile-rose px-2 py-0.5 font-bold text-ton-erreur">Annulée</span>}
          </span>
        </span>
      </span>
      <span className="text-xs">
        <span className="flex items-baseline gap-1.5">
          {s.capacity ? (
            <>
              <span className={`font-bold tabular-nums ${full ? "text-prune" : "text-encre"}`}>
                {s.registrants} / {s.capacity}
              </span>
              <span className="sr-only"> inscrits</span>
              {full && <span className="text-prune">complet</span>}
            </>
          ) : (
            <>
              <span className="font-bold tabular-nums text-encre">{s.registrants}</span>
              <span className="text-texte-discret">{s.registrants > 1 ? "inscrits" : "inscrit"}, illimité</span>
            </>
          )}
        </span>
        {fill !== null && (
          <span aria-hidden="true" className="mt-1 block h-1 w-full max-w-[7rem] overflow-hidden rounded-full bg-tuile-lavande">
            <span className="block h-full rounded-full" style={{ width: `${Math.round(fill * 100)}%`, background: full ? ACCENT : s.color }} />
          </span>
        )}
      </span>
      <Venues location={s.location} />
      <span className="min-w-0">{s.workflow ? <WorkflowStepView w={s.workflow} /> : <span className="text-xs text-texte-discret">Pas de workflow</span>}</span>
    </AppLink>
  );
}

// Les six phases en filets (v1 `_workflow_step`) : faites en vert, la phase en
// cours en sombre, les suivantes vides ; dessous, la phase et la prochaine
// échéance, et ce qui attend quelqu'un en rouge.
const PHASES = ["prepare", "publish", "before", "during", "after", "close"];

function WorkflowStepView({ w }: { w: WorkflowStep }) {
  const current = w.state === "termine" ? PHASES.length : w.state === "a_lancer" ? -1 : Math.max(0, PHASES.indexOf(w.phase ?? ""));
  return (
    <span className="block min-w-0 text-xs" data-testid="workflow">
      <span aria-hidden="true" className="flex gap-0.5">
        {PHASES.map((p, i) => (
          <span key={p} className={`h-1.5 w-6 rounded-full ${i < current ? "bg-vert-action" : i === current ? "bg-encre" : "bg-tuile-lavande"}`} />
        ))}
      </span>
      <span className="mt-1.5 flex min-w-0 flex-wrap items-baseline gap-x-1.5">
        {w.state === "a_lancer" ? (
          <span className="text-texte-discret">Workflow à lancer</span>
        ) : w.state === "termine" ? (
          <span className="text-ton-succes">Workflow terminé</span>
        ) : (
          <>
            <span className="flex-none font-bold text-encre">{w.phase_label}</span>
            {w.next_one && (
              <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">
                {w.next_one.title}
                {w.next_one.due_date ? `, ${dueDateDay(w.next_one.due_date)}` : ""}
              </span>
            )}
            {w.to_process > 0 && <span className="flex-none rounded-full bg-tuile-rose px-1.5 font-bold text-ton-erreur">{w.to_process} à traiter</span>}
          </>
        )}
      </span>
    </span>
  );
}
