import { useEffect, useRef, useState } from "react";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  shortDay,
  longDay,
  weekDay,
  month,
  useCalendar,
  useSecondSaturdays,
  useOpenDate,
  type Calendar,
  type CalendarDate,
} from "../../api/academyExperience";
import { useMe } from "../../api/me";
import { AppLink, BookedAccess, button as buttonClass, card as cardClass, LoadingError, DateForm, focus, hours, uppercase, errorMessages, Tabs } from "./ExperienceShared";

// Semisto Experience, le calendrier des dates ouvertes aux formateur·rices,
// d'après l'écran v1 `/academio/experience` : les années, l'ouverture d'une
// date (repliée derrière le bouton d'en-tête), les deuxièmes samedis d'un
// geste, et une ligne par date regroupée par mois. Les volets formateur·rices,
// convention, répartition et messages ont leur page.

export type BackState = { announcement?: string; date?: number };

export function Experience() {
  const [params, setParams] = useSearchParams();
  const read = params.get("year");
  const year = read && /^\d{4}$/.test(read) ? Number(read) : null;
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const calendar = useCalendar(year, lens === true);
  const title = useRef<HTMLHeadingElement>(null);
  const location = useLocation();
  const navigate = useNavigate();
  const back = (location.state ?? {}) as BackState;
  const [announcement, setAnnouncement] = useState(back.announcement ?? "");
  const [open, setOpen] = useState(false);
  const [toFocus, setToFocus] = useState<number | "titre" | null>(back.date ?? (back.announcement ? "titre" : null));
  const trigger = useRef<HTMLButtonElement>(null);
  const rows = useRef(new Map<number, HTMLAnchorElement>());

  // Une annonce venue d'une autre page est lue une fois, puis oubliée.
  useEffect(() => {
    if (back.announcement) navigate(`${location.pathname}${location.search}`, { replace: true, state: null });
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // Le focus voulu après un geste : la ligne de la date, une fois chargée.
  useEffect(() => {
    if (toFocus === null || !calendar.data) return;
    const el = toFocus === "titre" ? title.current : rows.current.get(toFocus);
    if (el) {
      el.focus();
      setToFocus(null);
    }
  });

  const refuse = lens === false || (calendar.error instanceof ApiError && calendar.error.status === 403);
  const c = calendar.data;

  return (
    <div className="flex max-w-page flex-col gap-6">
      <header className="flex flex-wrap items-end justify-between gap-4">
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight focus:outline-none">
          Semisto Experience
        </h1>
        {c && c.types.length > 0 && (
          <button
            ref={trigger}
            type="button"
            aria-expanded={open}
            aria-controls="experience-ouvrir"
            onClick={() => setOpen(!open)}
            className={`${buttonClass} bg-encre text-white`}
          >
            Ouvrir une date
          </button>
        )}
      </header>

      {/* Vide, la ligne ne prend pas de place mais reste dans l'arbre : un lecteur
          d'écran n'annonce un role=status que s'il y était avant son texte. */}
      <p role="status" className="m-0 font-bold text-encre empty:sr-only">
        {announcement}
      </p>

      {refuse ? (
        <BookedAccess />
      ) : calendar.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de Semisto Experience…
        </p>
      ) : calendar.isError && !c ? (
        <LoadingError what="Semisto Experience" retry={() => void calendar.refetch().then(() => title.current?.focus())} />
      ) : c ? (
        <>
          <Tabs tabs={c.tabs} under={c.subtabs} panes={c.panes} active="dates" />
          {c.types.length === 0 ? (
            <section aria-labelledby="experience-sans-type" className={`${cardClass} p-6`}>
              <h2 id="experience-sans-type" className="m-0 text-xl font-black text-encre">
                Aucun type d'activité Semisto Experience
              </h2>
              <p className="mb-3 mt-2 text-encre-douce">Coche « Semisto Experience » dans le type d'activité concerné pour ouvrir ses dates aux formateur·rices.</p>
              <AppLink url={c.links.types} className={`${buttonClass} border border-encre/20 text-encre`}>
                Voir les types d'activité
              </AppLink>
            </section>
          ) : (
            <>
              {open && (
                <Open
                  calendar={c}
                  close={(created) => {
                    setOpen(false);
                    if (!created) {
                      trigger.current?.focus();
                      return;
                    }
                    setAnnouncement(`Date du ${longDay(created.date)} ouverte.`);
                    const an = Number(created.date.slice(0, 4));
                    if (an !== c.year) setParams({ year: String(an) });
                    setToFocus(created.id);
                  }}
                />
              )}
              <Years calendar={c} />
              {c.second_saturdays && <SecondSaturdays calendar={c} announce={setAnnouncement} focusTitle={() => title.current?.focus()} />}
              {c.dates.length > 0 ? (
                <Dates dates={c.dates} rows={rows.current} />
              ) : (
                <section aria-labelledby="experience-vide" className={`${cardClass} p-6`}>
                  <h2 id="experience-vide" className="m-0 text-xl font-black text-encre">
                    Aucune date ouverte en {c.year}
                  </h2>
                  <p className="mb-3 mt-2 text-encre-douce">Ouvre une date par mois : jour, horaire, lieu et thème de saison.</p>
                  {!open && (
                    <button type="button" onClick={() => setOpen(true)} className={`${buttonClass} bg-encre text-white`}>
                      Ouvrir une date
                    </button>
                  )}
                </section>
              )}
            </>
          )}
        </>
      ) : null}
    </div>
  );
}

function Open({ calendar: c, close }: { calendar: Calendar; close: (created?: { id: number; date: string }) => void }) {
  const open = useOpenDate();
  const [errors, setErrors] = useState<string[]>([]);
  const title = useRef<HTMLHeadingElement>(null);
  useEffect(() => title.current?.focus(), []);
  const m = c.template;
  return (
    <section id="experience-ouvrir" aria-labelledby="experience-ouvrir-titre" className={`${cardClass} max-w-3xl p-4 sm:p-6`}>
      <h2 id="experience-ouvrir-titre" ref={title} tabIndex={-1} className="m-0 mb-4 text-xl font-black text-encre focus:outline-none">
        Ouvrir une date
      </h2>
      <DateForm
        departure={{ date: m.date ?? "", start: m.start, finish: m.finish, type_id: m.type_id, venue_id: m.venue_id, theme: "", limit_date: "", notes: "", fermee: false }}
        types={c.types}
        locations={c.locations}
        closable={false}
        label="Ouvrir une date"
        save="Ouvrir la date"
        inProgress={open.isPending}
        errors={errors}
        send_out={(d) => {
          setErrors([]);
          open.mutate(d, {
            onSuccess: (r) => close({ id: r.experience_slot.id, date: String(r.experience_slot.date) }),
            onError: (e) => setErrors(errorMessages(e, "La date n'a pas pu être ouverte. Réessaie.")),
          });
        }}
        secondary={
          <button type="button" onClick={() => close()} className={`inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`}>
            Annuler
          </button>
        }
      />
    </section>
  );
}

function Years({ calendar: c }: { calendar: Calendar }) {
  return (
    <nav aria-label="Années">
      <ul className="m-0 flex list-none flex-wrap gap-1.5 p-0">
        {c.years.map((a) => (
          <li key={a}>
            <Link
              to={`/academy/experience?year=${a}`}
              aria-current={a === c.year ? "page" : undefined}
              className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-full px-3 text-sm font-bold tabular-nums no-underline ${focus} ${
                a === c.year ? "bg-encre text-white" : "border border-encre/14 bg-white text-encre-douce"
              }`}
            >
              {a}
            </Link>
          </li>
        ))}
      </ul>
    </nav>
  );
}

// Le rendez-vous fixe : un geste ouvre tous les deuxièmes samedis à venir de l'année.
function SecondSaturdays({ calendar: c, announce, focusTitle }: { calendar: Calendar; announce: (s: string) => void; focusTitle: () => void }) {
  const open = useSecondSaturdays();
  const [confirm, setConfirm] = useState(false);
  const [errors, setErrors] = useState<string[]>([]);
  const question = useRef<HTMLParagraphElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const label = `Ouvrir les deuxièmes samedis de ${c.year}`;
  const launch = () => {
    if (open.isPending) return;
    setErrors([]);
    const m = c.template;
    open.mutate(
      { year: c.year, template: { training_type_id: m.type_id, training_location_id: m.venue_id, start_time: m.start, end_time: m.finish } },
      {
        onSuccess: (r) => {
          const n = r.experience_slots.length;
          setConfirm(false);
          announce(
            n === 0
              ? `Aucun deuxième samedi de ${c.year} à ouvrir : ils ont déjà leur date, ou sont trop proches pour recevoir des propositions.`
              : n === 1
                ? `Un deuxième samedi de ${c.year} est ouvert.`
                : `${n} deuxièmes samedis de ${c.year} sont ouverts.`,
          );
          focusTitle();
        },
        onError: (e) => setErrors(errorMessages(e, "Les dates n'ont pas pu être ouvertes. Réessaie.")),
      },
    );
  };
  return (
    <div className="flex max-w-3xl flex-col gap-2">
      {confirm ? (
        <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-encre/14 bg-white px-4 py-3">
          <p ref={question} tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
            {label} ?
          </p>
          <button type="button" onClick={launch} aria-disabled={open.isPending || undefined} className={`${buttonClass} bg-encre text-white`}>
            {open.isPending ? "Ouverture…" : "Ouvrir"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirm(false);
              window.requestAnimationFrame(() => trigger.current?.focus());
            }}
            className={`inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`}
          >
            Annuler
          </button>
        </div>
      ) : (
        <button
          ref={trigger}
          type="button"
          onClick={() => {
            setConfirm(true);
            window.requestAnimationFrame(() => question.current?.focus());
          }}
          aria-describedby="experience-samedis-aide"
          className={`${buttonClass} self-start border border-encre/20 text-encre`}
        >
          {label}
        </button>
      )}
      <p id="experience-samedis-aide" className="m-0 text-sm text-texte-discret">
        Une date par deuxième samedi encore ouvrable (au moins trois mois devant soi, le temps des propositions), aux Jardins d'ici, avec les heures du
        formulaire. Les mois qui ont déjà une date restent tels quels.
      </p>
      {errors.length > 0 && (
        <p role="alert" className="m-0 font-bold text-encre">
          {errors.join(" ")}
        </p>
      )}
    </div>
  );
}

function Dates({ dates, rows }: { dates: CalendarDate[]; rows: Map<number, HTMLAnchorElement> }) {
  const byMonth = new Map<string, CalendarDate[]>();
  dates.forEach((d) => {
    const key = d.date.slice(0, 7);
    byMonth.set(key, [...(byMonth.get(key) ?? []), d]);
  });
  return (
    <div className="flex max-w-3xl flex-col gap-5">
      <p className="m-0 text-sm text-texte-discret">{dates.length > 1 ? `${dates.length} dates` : "1 date"}</p>
      {[...byMonth.entries()].map(([key, list]) => (
        <section key={key} aria-labelledby={`mois-${key}`} className="flex flex-col gap-2">
          <h2 id={`mois-${key}`} className="m-0 text-xs font-bold uppercase tracking-[0.13em] text-texte-discret">
            {month(`${key}-01`)}
          </h2>
          <ul className={`${cardClass} m-0 list-none overflow-hidden p-0`}>
            {list.map((d) => (
              <li key={d.id} className="border-b border-encre/10 last:border-0">
                <Row d={d} linkRef={(el) => (el ? rows.set(d.id, el) : rows.delete(d.id))} />
              </li>
            ))}
          </ul>
        </section>
      ))}
    </div>
  );
}

function Row({ d, linkRef }: { d: CalendarDate; linkRef: (el: HTMLAnchorElement | null) => void }) {
  const assigned = d.state === "assigned";
  const off = d.state === "closed" || d.state === "past";
  return (
    <Link
      ref={linkRef}
      to={d.url.slice(4)}
      data-testid="date"
      aria-labelledby={`date-${d.id}-jour date-${d.id}-etat`}
      aria-describedby={[`date-${d.id}-heures`, d.proposals > 0 && `date-${d.id}-propositions`, `date-${d.id}-theme`, (d.session || d.limit_date) && `date-${d.id}-suite`]
        .filter(Boolean)
        .join(" ")}
      className={`flex min-h-11 items-center gap-x-4 px-4 py-3 text-encre no-underline sm:px-5 ${focus} ${
        assigned ? "bg-tuile-pousse hover:bg-tuile-pousse" : "hover:bg-survol-liste"
      } ${off ? "text-texte-discret" : ""}`}
    >
      {/* Le nom de la ligne reste court (le jour et son état) ; les heures, le thème,
          le lieu et les propositions suivent en description. */}
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-center gap-x-2 gap-y-1">
          <span id={`date-${d.id}-jour`} className="font-bold">{uppercase(weekDay(d.date))}</span>
          <span id={`date-${d.id}-heures`} className="text-sm tabular-nums text-texte-discret">{hours(d.start, d.finish)}</span>
          <span
            id={`date-${d.id}-etat`}
            className={`rounded-full px-2 py-0.5 text-xs font-bold ring-1 ring-inset ${
              assigned ? "bg-tuile-pousse text-ton-succes ring-ton-succes/20" : "bg-encre/7 text-encre-douce ring-encre/10"
            }`}
          >
            {d.state_label}
          </span>
          {d.proposals > 0 && (
            <span id={`date-${d.id}-propositions`} className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune ring-1 ring-inset ring-prune/15">
              {d.proposals > 1 ? `${d.proposals} propositions` : "1 proposition"}
            </span>
          )}
        </div>
        <p id={`date-${d.id}-theme`} className="m-0 mt-0.5 break-words text-sm text-texte-discret">
          {d.theme ? <span className="text-encre">{d.theme}</span> : "Thème libre"}
          {d.location ? ` · ${d.location}` : ""}
        </p>
        {d.session ? (
          <p id={`date-${d.id}-suite`} className="m-0 mt-0.5 break-words text-xs text-texte-discret">{d.session.name}</p>
        ) : d.limit_date ? (
          <p id={`date-${d.id}-suite`} className="m-0 mt-0.5 text-xs tabular-nums text-texte-discret">propositions jusqu'au {shortDay(d.limit_date)}</p>
        ) : null}
      </div>
      <span aria-hidden="true" className="flex-none text-texte-discret">
        ›
      </span>
    </Link>
  );
}
