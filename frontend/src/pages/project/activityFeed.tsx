import { type ReactNode, useEffect, useRef, useState } from "react";
import { Link } from "react-router";
import type { ActivityDay, ActivityLink, ActivityRow, DayClocking } from "../../api/projectActivity";
import type { HubDay } from "../../api/hubActivity";
import { Avatar } from "../../ui/Avatar";

// Day-by-day activity feed shared by the hub activity view
// et au fil du hub : une section par journée, du plus récent au plus ancien,
// le silence entre deux journées, les personnes actives, l'encart de pointage,
// puis une ligne par objet touché (rangées par projet pour le hub). « Voir
// plus » ramène la tranche suivante par curseur.

export type ThreadDay = ActivityDay | HubDay;
type SharedDay = { date: string; suite: boolean };

export const button =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton focus-visible:outline-2 focus-visible:outline-prune";
const rowLinkClass =
  "flex min-h-11 min-w-0 flex-col justify-center rounded-lg px-2 py-1.5 no-underline hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune";

// Deux tranches d'une même journée : les lignes se recollent, un objet touché
// des deux côtés de la frontière gardant sa première occurrence ; pour le hub,
// les projets se recollent par id.
function merge<J extends SharedDay>(previous: J, day: J): J {
  if ("projets" in previous && "projets" in day) {
    const p = previous as unknown as HubDay;
    const j = day as unknown as HubDay;
    const projects = p.projets.map((x) => ({ ...x }));
    for (const project of j.projets) {
      const existing = projects.find((x) => x.id === project.id);
      if (!existing) {
        projects.push(project);
        continue;
      }
      const seen = new Set(existing.lignes.map((l) => l.id));
      existing.lignes = [...existing.lignes, ...project.lignes.filter((l) => !seen.has(l.id))];
    }
    return { ...previous, projets: projects } as J;
  }
  const p = previous as unknown as ActivityDay;
  const j = day as unknown as ActivityDay;
  const seen = new Set(p.lignes.map((l) => l.id));
  return { ...previous, lignes: [...p.lignes, ...j.lignes.filter((l) => !seen.has(l.id))] } as J;
}

// Une journée coupée par la frontière de tranche revient en « suite » : ses
// lignes rejoignent la journée déjà affichée, qui ne s'annonce qu'une fois. Un
// objet touché des deux côtés de la frontière revient avec le même id : on
// garde sa première occurrence.
export function reattach<J extends SharedDay>(days: J[]): J[] {
  const result: J[] = [];
  for (const day of days) {
    const previous = result[result.length - 1];
    if (day.suite && previous && previous.date === day.date) {
      result[result.length - 1] = merge(previous, day);
    } else {
      result.push(day);
    }
  }
  return result;
}

export function DayThread({
  jours: days,
  etiquette: label,
  vide: empty,
  suite: continuation,
  inProgress,
  echec: failure,
  seeMore,
}: {
  jours: ThreadDay[];
  etiquette: string;
  vide: { titre: string; texte: string };
  suite: boolean;
  inProgress: boolean;
  echec: boolean;
  seeMore: () => Promise<number | null>; // le nombre de journées une fois la tranche arrivée, null en cas d'échec
}) {
  const list = useRef<HTMLDivElement>(null);
  // Après « Voir plus », le focus va à la première journée arrivée (ou reste
  // sur la dernière si la tranche n'a fait que la prolonger), une fois la
  // liste rendue avec la tranche.
  const [toFocus, setToFocus] = useState<{ rang: number; expected: number } | null>(null);
  useEffect(() => {
    if (toFocus === null || days.length !== toFocus.expected) return;
    const titles = list.current?.querySelectorAll<HTMLElement>("h2[data-day]");
    titles?.[Math.min(toFocus.rang, titles.length - 1)]?.focus();
    setToFocus(null);
  }, [toFocus, days.length]);

  if (days.length === 0) {
    return (
      <section aria-label={label} className="rounded-2xl border border-encre/10 bg-white px-5 py-6">
        <h2 className="m-0 text-base font-bold text-encre">{empty.titre}</h2>
        <p className="m-0 mt-1 text-sm text-texte-discret">{empty.texte}</p>
      </section>
    );
  }

  return (
    <section aria-label={label} className="flex flex-col gap-8">
      <div ref={list} className="flex flex-col gap-8">
        {days.map((j) => (
          <Day key={j.date} jour={j} />
        ))}
      </div>
      {failure && (
        <p role="alert" className="m-0 text-encre-douce">
          Impossible de charger la suite du fil.
        </p>
      )}
      {continuation && (
        <p className="m-0">
          <button
            type="button"
            aria-disabled={inProgress}
            onClick={() => {
              if (inProgress) return;
              const before = days.length;
              // En cas d'échec, le focus reste sur « Voir plus ».
              void seeMore().then((expected) => expected !== null && setToFocus({ rang: before, expected }));
            }}
            className={`${button} border border-encre/14 bg-white text-prune aria-disabled:cursor-wait`}
          >
            Voir plus
          </button>
        </p>
      )}
      <p role="status" className="sr-only">
        {inProgress ? "Chargement de la suite du fil…" : ""}
      </p>
    </section>
  );
}

const longDate = (iso: string) =>
  new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", { weekday: "long", day: "numeric", month: "long", year: "numeric" });

function Day({ jour: day }: { jour: ThreadDay }) {
  return (
    <div className="flex flex-col gap-3" data-testid="jour">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <h2 data-day tabIndex={-1} className="m-0 text-lg font-bold text-encre first-letter:uppercase focus-visible:outline-2 focus-visible:outline-prune">
          {longDate(day.date)}
        </h2>
        {day.silence > 0 && (
          <span className="text-sm text-texte-discret">
            Aucune activité pendant {day.silence} jour{day.silence > 1 ? "s" : ""}
          </span>
        )}
        {day.actifs > 0 && (
          <span className="ml-auto flex items-center gap-2">
            <span className="text-sm text-texte-discret">
              {day.actifs} personne{day.actifs > 1 ? "s" : ""} active{day.actifs > 1 ? "s" : ""}
            </span>
            <span aria-hidden="true" className="flex -space-x-1.5">
              {day.personnes.map((p) => (
                <Avatar key={p.id} name={p.name} size={24} />
              ))}
            </span>
          </span>
        )}
      </div>

      {day.pointage && <Clocking pointage={day.pointage} />}

      {"projets" in day ? (
        day.projets.length === 0 ? (
          <p className="m-0 text-sm text-texte-discret">Rien d'autre n'a bougé dans My Semisto ce jour-là.</p>
        ) : (
          day.projets.map((p) => (
            <section key={p.id} aria-label={p.name} className="flex flex-col gap-1">
              <h3 className="m-0 text-sm font-bold text-encre [overflow-wrap:anywhere]">
                <Link to={`/projects/${p.id}`} className="inline-flex min-h-11 items-center gap-2 text-encre no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune">
                  <span aria-hidden="true" className="h-2.5 w-2.5 flex-none rounded-full" style={{ background: p.pole?.color ?? "#5b5781" }} />
                  {p.starred && (
                    <>
                      <span aria-hidden="true" className="flex-none text-ton-attention">★</span>
                      <span className="sr-only">Projet étoilé</span>
                    </>
                  )}
                  {p.name}
                </Link>
              </h3>
              <Rows lignes={p.lignes} />
            </section>
          ))
        )
      ) : day.lignes.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Rien d'autre n'a bougé dans My Semisto ce jour-là.</p>
      ) : (
        <Rows lignes={day.lignes} />
      )}
    </div>
  );
}

function Rows({ lignes: rows }: { lignes: ActivityRow[] }) {
  return (
    <ul className="m-0 flex list-none flex-col gap-1 rounded-xl border border-encre/10 bg-white p-2">
      {rows.map((l) => (
        <li key={l.id}>
          <Row ligne={l} />
        </li>
      ))}
    </ul>
  );
}

function Clocking({ pointage: clocking }: { pointage: DayClocking }) {
  return (
    <div className="flex flex-wrap items-center gap-x-4 gap-y-2 rounded-2xl border border-ton-attention/20 bg-tuile-ble/60 px-4 py-3">
      <span className="text-xs font-bold uppercase tracking-[0.12em] text-ton-attention">Pointage</span>
      <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
        {clocking.lignes.map((l) => (
          <li key={l.id} title={l.name} className="inline-flex items-center gap-1.5 rounded-full bg-white/80 py-1 pl-1 pr-2.5 text-sm ring-1 ring-inset ring-ton-attention/20">
            <span aria-hidden="true">
              <Avatar name={l.name} size={24} />
            </span>
            <span className="font-medium text-encre-douce [overflow-wrap:anywhere]">{l.first_name}</span>
            <span className="font-bold text-ton-attention">{l.heures_label}</span>
          </li>
        ))}
      </ul>
      <p className="m-0 flex items-baseline gap-1.5 sm:ml-auto">
        <span className="text-2xl font-bold leading-none text-ton-attention">{clocking.total_label}</span>
        <span className="text-xs font-semibold uppercase tracking-[0.1em] text-texte-discret">au total</span>
      </p>
    </div>
  );
}

function AppLink({ lien: link, children }: { lien: ActivityLink; children: ReactNode }) {
  return "app" in link ? (
    <Link to={link.app} className={rowLinkClass}>
      {children}
    </Link>
  ) : (
    <a href={link.v1} className={rowLinkClass}>
      {children}
    </a>
  );
}

function Row({ ligne: row }: { ligne: ActivityRow }) {
  if (row.genre === "geste") {
    return (
      <p className="m-0 flex min-h-11 items-center px-2 py-1.5 text-sm text-encre [overflow-wrap:anywhere]">
        <span>
          {row.acteur && <strong className="font-semibold">{row.acteur} </strong>}
          {row.texte}
        </span>
      </p>
    );
  }
  if (row.genre === "repli") {
    return (
      <AppLink lien={row.lien}>
        <span className="text-sm font-bold text-encre [overflow-wrap:anywhere]">{row.texte}</span>
        <span className="text-xs text-texte-discret [overflow-wrap:anywhere]">{row.acteurs}</span>
      </AppLink>
    );
  }
  const detail = [row.resume, row.acteurs && `par ${row.acteurs}`].filter(Boolean).join(", ");
  return (
    <AppLink lien={row.lien}>
      <span className="text-sm [overflow-wrap:anywhere]">
        <span className="font-bold text-encre">{row.titre ?? row.type}</span>
        {row.titre && (
          <>
            {" "}
            <span className="text-xs text-texte-discret">· {row.type}</span>
          </>
        )}
      </span>
      {detail && <span className="text-xs text-texte-discret [overflow-wrap:anywhere]">{detail}</span>}
    </AppLink>
  );
}

