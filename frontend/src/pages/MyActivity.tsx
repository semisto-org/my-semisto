import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import type { ActivityLink } from "../api/projectActivity";
import { useMyActivity, type ActivityEntry, type MyActivityDay, type AimedPerson } from "../api/myActivity";
import { Failure, initialFailure } from "../ui/Failure";
import { Breadcrumb } from "../ui/Navigation";
import { useFocusToArrival } from "./project/arrivalAnnouncement";

// « Mon activité » (v2), d'après la v1 `/my/activity` (#742) : ce que J'AI fait
// dans ce hub, jour par jour, du plus récent au plus ancien. Le silence entre
// deux journées est dit ; une fournée de créations liste ses éléments ; un
// commentaire montre son extrait. Le fil se filtre en tapant (titre de
// l'élément ou nom du projet), et « Voir plus » ramène la tranche suivante.
// Lecture seulement.
//
// Le même fil sert « Ce que X a fait récemment » (`/people/:id/activity`, la v1
// `/reports/activity?person_id=`) : ouvert depuis la fiche d'une personne, il
// montre ce qu'elle a fait dans les projets que TU peux voir, dans le hub où tu
// l'as croisée (`?hub=`).

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton ${focus}`;
const entryLinkClass = `flex min-h-11 min-w-0 flex-col justify-center rounded-lg px-2 py-1 no-underline hover:bg-survol-liste ${focus}`;

const FILTER_WAITING = 300;

// Les libellés selon que le fil est le mien ou celui de quelqu'un d'autre.
function labels(name: string | null, days?: number) {
  if (name === null) {
    return {
      title: "Mon activité",
      filter: "Filtrer mon activité",
      what: "ton activité",
      none: (q: string) => `Rien dans ton activité ne correspond à « ${q} ».`,
      empty: "Rien encore : ce que tu feras dans les projets de ce hub s'inscrira ici, jour par jour.",
      section: "Mon activité, jour par jour",
      more_available: "Impossible de charger la suite de ton activité.",
    };
  }
  return {
    title: `Ce que ${name} a fait récemment`,
    filter: "Filtrer son activité",
    what: "cette activité",
    none: (q: string) => `Rien dans son activité ne correspond à « ${q} ».`,
    empty: `${name} n'a rien fait ${days ? `ces ${days} derniers jours ` : ""}dans les projets de ce hub que tu peux voir.`,
    section: `Activité de ${name}, jour par jour`,
    more_available: "Impossible de charger la suite de cette activité.",
  };
}

// La période de la v1 (hub_people#show) : 7, 30 ou 90 jours, 30 par défaut.
export const PERIODS = [7, 30, 90] as const;
const PERIOD_BY_DEFAULT = 30;

export function periodOf(value: string | null): number {
  const n = Number(value);
  return (PERIODS as readonly number[]).includes(n) ? n : PERIOD_BY_DEFAULT;
}

// `/people/:id/activity?hub=&days=` : l'activité d'une personne du hub.
export function PersonActivity() {
  const id = Number(useParams().id);
  const [params] = useSearchParams();
  const hubId = Number(params.get("hub")) || null;
  const days = periodOf(params.get("days"));
  return <MyActivity key={`${id}-${hubId}`} person={{ id, hubId, days }} />;
}

export function MyActivity({ person }: { person?: AimedPerson } = {}) {
  const [params, setParams] = useSearchParams();
  const q = params.get("q") ?? "";
  const [input, setInput] = useState(q);
  const query = useMyActivity(q, person);
  const h1 = useRef<HTMLHeadingElement>(null);
  const filterId = useId();
  useFocusToArrival(query.data && !person?.enRapport ? "mon-activite" : null, h1);

  // Le filtre part quand on cesse de taper, et vit dans l'adresse (partageable,
  // rechargeable) ; le reste de l'adresse (le hub) est gardé.
  useEffect(() => {
    const searched = input.trim();
    if (searched === q) return;
    const t = window.setTimeout(
      () =>
        setParams(
          (before) => {
            const after = new URLSearchParams(before);
            if (searched) after.set("q", searched);
            else after.delete("q");
            return after;
          },
          { replace: true },
        ),
      FILTER_WAITING,
    );
    return () => window.clearTimeout(t);
  }, [input, q, setParams]);

  const pages = query.data?.pages ?? [];
  const days = reattach(pages.flatMap((p) => p.days));
  const entries = days.reduce((n, j) => n + j.entries.length, 0);
  const who = pages[0]?.person;
  // Tant que la personne n'est pas connue, le titre reste neutre.
  const l = labels(!person || who?.me ? null : (who?.display_name ?? "cette personne"), person?.days);
  const title = person && !who ? "Activité" : l.title;

  return (
    <div className={`flex min-w-0 flex-col gap-5 ${person?.enRapport ? "" : "max-w-3xl pb-10"}`}>
      {!person?.enRapport && <Breadcrumb items={[{ label: title }]} />}
      {person?.enRapport ? (
        <h2 className="m-0 text-xl font-black text-encre [overflow-wrap:anywhere]">{title}</h2>
      ) : (
        <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none">
          {title}
        </h1>
      )}
      {person && who && !who.me && (
        <p className="m-0">
          <Link
            to={`/people/${who.id}/tasks${person.hubId ? `?hub=${person.hubId}` : ""}`}
            className={`inline-flex min-h-11 items-center text-[15px] font-bold text-prune ${focus}`}
            data-testid="activite-personne-taches"
          >
            Voir les tâches de {who.display_name}
          </Link>
        </p>
      )}
      {person?.days && <Period value={person.days} />}
      <form role="search" onSubmit={(e) => e.preventDefault()} className="flex min-w-0 flex-col gap-1">
        <label htmlFor={filterId} className="text-sm font-bold text-encre">
          {l.filter}
        </label>
        <input
          id={filterId}
          type="search"
          value={input}
          onChange={(e) => setInput(e.target.value)}
          placeholder="Un titre, un projet…"
          aria-describedby={`${filterId}-etat`}
          className={`min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`}
          data-testid="mon-activite-filtre"
        />
        <p id={`${filterId}-etat`} role="status" className="m-0 text-sm text-texte-discret empty:sr-only">
          {query.isFetching && !query.isFetchingNextPage ? "Chargement…" : q && query.data ? `${entries} ligne${entries > 1 ? "s" : ""} pour « ${q} »` : ""}
        </p>
      </form>

      {initialFailure(query) ? (
        <Failure what={l.what} query={query} testId="mon-activite-echec" />
      ) : query.isPending ? null : days.length === 0 && !query.hasNextPage ? (
        <p className="m-0 rounded-2xl bg-white p-5 text-encre-douce ring-1 ring-inset ring-encre/10" data-testid="mon-activite-vide">
          {q ? l.none(q) : l.empty}
        </p>
      ) : (
        <Thread
          // Un autre filtre, un autre fil : un focus en attente de la tranche précédente ne le suit pas.
          key={`${q}-${person?.days ?? ""}`}
          days={days}
          section={l.section}
          continuationMessage={l.more_available}
          more_available={query.hasNextPage}
          inProgress={query.isFetchingNextPage}
          failure={query.isFetchNextPageError}
          seeMore={() => query.fetchNextPage().then((r) => (r.isFetchNextPageError ? null : reattach((r.data?.pages ?? []).flatMap((p) => p.days)).length))}
        />
      )}
    </div>
  );
}

// Le choix de la période vit dans l'adresse (`?days=`), comme le filtre ;
// le serveur ne rend que les événements de la période.
function Period({ value }: { value: number }) {
  const [, setParams] = useSearchParams();
  const choose = (n: number) =>
    setParams(
      (before) => {
        const after = new URLSearchParams(before);
        if (n === PERIOD_BY_DEFAULT) after.delete("days");
        else after.set("days", String(n));
        return after;
      },
      { replace: true },
    );
  return (
    <fieldset className="m-0 flex min-w-0 flex-wrap items-center gap-2 border-0 p-0" data-testid="activite-periode">
      <legend className="mb-1 p-0 text-sm font-bold text-encre">Période</legend>
      {PERIODS.map((n) => (
        <label
          key={n}
          className={`inline-flex min-h-11 cursor-pointer items-center rounded-full px-4 text-[15px] font-bold ring-1 ring-inset has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${
            n === value ? "bg-encre text-white ring-encre" : "bg-white text-encre ring-encre/20 hover:bg-survol-liste"
          }`}
        >
          <input type="radio" name="activite-periode" value={n} checked={n === value} onChange={() => choose(n)} className="sr-only" />
          {n} jours
        </label>
      ))}
    </fieldset>
  );
}

// Une journée coupée par la frontière de tranche revient en « suite » : ses
// entrées rejoignent la journée déjà affichée, qui ne s'annonce qu'une fois.
function reattach(days: MyActivityDay[]): MyActivityDay[] {
  const result: MyActivityDay[] = [];
  for (const day of days) {
    const previous = result[result.length - 1];
    if (day.more_available && previous && previous.date === day.date) {
      const seen = new Set(previous.entries.map((e) => e.id));
      result[result.length - 1] = { ...previous, entries: [...previous.entries, ...day.entries.filter((e) => !seen.has(e.id))] };
    } else {
      result.push(day);
    }
  }
  return result;
}

function Thread({
  days,
  section,
  continuationMessage,
  more_available: continuation,
  inProgress,
  failure,
  seeMore,
}: {
  days: MyActivityDay[];
  section: string;
  continuationMessage: string;
  more_available: boolean;
  inProgress: boolean;
  failure: boolean;
  seeMore: () => Promise<number | null>; // le nombre de journées une fois la tranche arrivée, null en cas d'échec
}) {
  const list = useRef<HTMLDivElement>(null);
  const continuationButton = useRef<HTMLButtonElement>(null);
  // Chaque échec de « Voir plus » a sa clé : l'alerte est redite au deuxième.
  const [failures, setFailures] = useState(0);
  // Après « Voir plus », le focus va à la première journée arrivée (ou reste
  // sur la dernière si la tranche n'a fait que la prolonger).
  const [toFocus, setToFocus] = useState<{ rank: number; expected: number; since: Element | null } | null>(null);
  useEffect(() => {
    if (toFocus === null || days.length !== toFocus.expected) return;
    // Seulement si personne n'a déplacé le focus entre-temps (le filtre, un lien) :
    // il est encore là où il était au clic, sur le bouton, ou perdu avec lui.
    const active = document.activeElement;
    const intact = !active || active === document.body || !active.isConnected || active === continuationButton.current || active === toFocus.since;
    if (!intact) return setToFocus(null);
    const titles = list.current?.querySelectorAll<HTMLElement>("h2[data-day]");
    titles?.[Math.min(toFocus.rank, titles.length - 1)]?.focus();
    setToFocus(null);
  }, [toFocus, days.length]);

  return (
    <section aria-label={section} className="flex min-w-0 flex-col gap-6">
      <div ref={list} className="flex min-w-0 flex-col gap-6">
        {days.map((j) => (
          <Day key={j.date} day={j} />
        ))}
      </div>
      {failure && !inProgress && (
        <p key={failures} role="alert" className="m-0 text-encre-douce">
          {continuationMessage}
        </p>
      )}
      {continuation && (
        <p className="m-0">
          <button
            ref={continuationButton}
            type="button"
            aria-disabled={inProgress}
            onClick={() => {
              if (inProgress) return;
              const before = days.length;
              const from = document.activeElement;
              void seeMore().then((expected) => (expected === null ? setFailures((n) => n + 1) : setToFocus({ rank: before, expected, since: from })));
            }}
            className={`${buttonClass} bg-white text-prune ring-1 ring-inset ring-encre/15 aria-disabled:cursor-wait`}
            data-testid="mon-activite-voir-plus"
          >
            Voir plus
          </button>
        </p>
      )}
      <p role="status" className="sr-only">
        {inProgress ? "Chargement de la suite…" : ""}
      </p>
    </section>
  );
}

const longDate = (iso: string) => new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", { weekday: "long", day: "numeric", month: "long" });

function Day({ day }: { day: MyActivityDay }) {
  const date = longDate(day.date);
  return (
    <div className="flex min-w-0 flex-col gap-3" data-testid="mon-activite-jour">
      {day.silence > 0 && (
        <p className="m-0 text-sm italic text-texte-discret">
          Aucune activité pendant {day.silence} jour{day.silence > 1 ? "s" : ""}
        </p>
      )}
      <h2
        data-day
        tabIndex={-1}
        className={`m-0 w-fit rounded-full bg-encre-douce px-3 py-1 text-xs font-bold uppercase tracking-[0.1em] text-white ${focus}`}
      >
        {day.today ? `Aujourd'hui, ${date}` : date}
      </h2>
      <ul className="m-0 flex min-w-0 list-none flex-col gap-2 p-0">
        {day.entries.map((e) => (
          <li key={e.id} className="flex min-w-0 gap-2" data-testid="mon-activite-entree">
            <span aria-hidden="true" className="mt-3 flex h-5 w-5 flex-none items-center justify-center rounded-full bg-vert-action text-white">
              <Checkmark />
            </span>
            <Entry entry={e} />
          </li>
        ))}
      </ul>
    </div>
  );
}

function Checkmark() {
  return (
    <svg className="h-3 w-3" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="3.5" strokeLinecap="round" strokeLinejoin="round">
      <path d="m5 13 4 4L19 7" />
    </svg>
  );
}

function AppLink({ link, className, children }: { link: ActivityLink; className: string; children: ReactNode }) {
  return "app" in link ? (
    <Link to={link.app} className={className}>
      {children}
    </Link>
  ) : (
    <a href={link.v1} className={className}>
      {children}
    </a>
  );
}

function Entry({ entry }: { entry: ActivityEntry }) {
  const body = (
    <>
      <span className="text-[15px] text-encre [overflow-wrap:anywhere]">{entry.sentence}</span>
      <span className="text-sm text-texte-discret [overflow-wrap:anywhere]">{[entry.context, entry.hour].filter(Boolean).join(" · ")}</span>
    </>
  );
  return (
    <div className="flex min-w-0 flex-1 flex-col gap-1">
      {entry.link ? (
        <AppLink link={entry.link} className={entryLinkClass}>
          {body}
        </AppLink>
      ) : (
        <p className="m-0 flex min-h-11 min-w-0 flex-col justify-center px-2 py-1">{body}</p>
      )}
      {entry.excerpt && (
        <p className="m-0 ml-2 border-l-2 border-encre/14 pl-2 text-sm leading-snug text-texte-discret [overflow-wrap:anywhere]" data-testid="mon-activite-extrait">
          {entry.excerpt}
        </p>
      )}
      {entry.elements.length > 0 && (
        <ul className="m-0 ml-2 flex list-none flex-col p-0" data-testid="mon-activite-fournee">
          {entry.elements.map((el) => {
            const content = (
              <span className="flex min-w-0 items-center gap-2">
                <span aria-hidden="true" className="flex h-4 w-4 flex-none items-center justify-center rounded border border-encre/30 text-ton-succes">
                  {el.checkmark && <Checkmark />}
                </span>
                <span className="text-sm text-encre [overflow-wrap:anywhere]">{el.title}</span>
                {el.checkmark && <span className="sr-only">, faite</span>}
              </span>
            );
            return (
              <li key={el.id}>
                {el.link ? (
                  <AppLink link={el.link} className={`flex min-h-11 min-w-0 items-center rounded-lg px-2 no-underline hover:bg-survol-liste ${focus}`}>
                    {content}
                  </AppLink>
                ) : (
                  <span className="flex min-h-11 items-center px-2">{content}</span>
                )}
              </li>
            );
          })}
        </ul>
      )}
    </div>
  );
}
