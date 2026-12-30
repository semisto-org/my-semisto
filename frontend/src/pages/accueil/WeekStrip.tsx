import { useState } from "react";
import { Link } from "react-router";
import { SANS_FILTRE, useAgenda, type Evenement } from "../../api/agenda";
import { clock } from "../../app/myBar/time";
import { useAnnouncer } from "../../lib/announce";
import { ajouterJours, dateLongue, joursEntre, jourSemaineCourt, lundiDe, numeroDuJour } from "../../lib/dates";
import { useEcranLarge } from "../../lib/ecranLarge";
import { classesBouton, FOCUS } from "../../ui/Button";
import { AvatarStack } from "../../ui/Avatar";
import { Card } from "../../ui/Card";
import { poleFromKey, type Pole } from "../../ui/PoleChip";
import { LienEvenement } from "../agenda/LienEvenement";
import { FournisseurPanneau, PanneauEvenement } from "../agenda/PanneauEvenement";
import { enTete, joursDe } from "../agenda/placement";
import { CardHead, HeadLink, homeCard, plural } from "./parts";

// « La semaine chez Semisto »: the week of the whole collective in one strip,
// Monday to Sunday. From md up, seven columns with the events of each day, opened
// in the Agenda's panel. On a phone, seven days with a dot per event; a day opens
// the Agenda there.

const PER_DAY = 3;

// The pole's full colour, with the text that reads on it (4.5:1 at least).
const SOLID: Record<Pole, string> = {
  design: "bg-pole-design-fort text-encre",
  academy: "bg-pole-academy-fort text-white",
  nursery: "bg-pole-nursery-fort text-encre",
  heroes: "bg-pole-heroes-fort text-white",
  asso: "bg-pole-asso-fort text-white",
};

// « 10h », « 9h30 ».
const shortHour = (iso: string) => {
  const [h, m] = clock(iso).split(":");
  return `${Number(h)}h${m === "00" ? "" : m}`;
};

export function eventsByDay(days: string[], events: Evenement[]): Map<string, Evenement[]> {
  return new Map(
    days.map((day) => [
      day,
      events.filter((e) => {
        const [from, to] = enTete(e) ? joursDe(e) : [joursDe(e)[0], joursDe(e)[0]];
        return from <= day && day <= to;
      }),
    ]),
  );
}

export function WeekStrip({ today }: { today: string }) {
  const monday = lundiDe(today);
  const sunday = ajouterJours(monday, 6);
  const agenda = useAgenda(monday, sunday, SANS_FILTRE);
  const wide = useEcranLarge();
  const [open, setOpen] = useState<{ e: Evenement; origin: HTMLElement | null } | null>(null);
  const [message, announce] = useAnnouncer();

  const data = agenda.data;
  const hubName = (id: number) => ((data?.hubs.length ?? 0) > 1 ? (data?.hubs.find((h) => h.id === id)?.name ?? null) : null);
  const days = eventsByDay(joursEntre(monday, sunday), data?.evenements ?? []);

  return (
    <FournisseurPanneau value={(e, origin) => setOpen({ e, origin })}>
      <Card className={`${homeCard} md:pb-6!`} aria-labelledby="t-week" data-testid="home-week">
        <CardHead id="t-week" title="La semaine chez Semisto">
          <HeadLink to="/agenda">{wide ? "Ouvrir l'agenda" : "Agenda"}</HeadLink>
        </CardHead>
        {agenda.isError && !data ? (
          <div role="alert" className="flex flex-wrap items-center gap-3 py-4">
            <p className="m-0">Impossible de charger la semaine.</p>
            <button type="button" onClick={() => void agenda.refetch()} className={classesBouton("primary")}>
              Réessayer
            </button>
          </div>
        ) : (
          <ol className={`m-0 grid list-none grid-cols-7 p-0 ${wide ? "gap-1.5 lg:gap-2.5" : ""}`} aria-busy={agenda.isFetching}>
            {[...days].map(([day, events]) => (wide ? <DayColumn key={day} day={day} events={events} today={today} hubName={hubName} poleLabel={(k) => data?.poles.find((p) => p.key === k)?.label} /> : <DayDots key={day} day={day} events={events} today={today} />))}
          </ol>
        )}
        <p role="status" className="sr-only">
          {message}
        </p>
        {open && (
          <PanneauEvenement
            key={open.e.id}
            e={open.e}
            origine={open.origin}
            nomDuHub={hubName}
            libelleDuPole={(key) => data?.poles.find((p) => p.key === key)?.label}
            onFermer={() => setOpen(null)}
            onSupprime={(text) => {
              setOpen(null);
              announce(text);
              void agenda.refetch();
            }}
          />
        )}
      </Card>
    </FournisseurPanneau>
  );
}

function DayColumn({ day, events, today, hubName, poleLabel }: { day: string; events: Evenement[]; today: string; hubName: (id: number) => string | null; poleLabel: (key: string) => string | undefined }) {
  const isToday = day === today;
  const hidden = events.length - PER_DAY;
  const shown = hidden > 1 ? events.slice(0, PER_DAY) : events;
  return (
    <li className={`min-h-[122px] min-w-0 rounded-2xl p-2 lg:p-3 ${isToday ? "bg-survol-liste" : "bg-fond-vide"}`}>
      <p className="m-0 mb-2 text-secondaire font-bold" aria-current={isToday ? "date" : undefined}>
        <span className="sr-only">{dateLongue(day)}</span>
        <span aria-hidden="true" className={`whitespace-nowrap ${isToday ? "inline-block rounded-full bg-encre px-2.5 py-0.5 text-white" : "inline-block py-0.5 text-texte-discret"}`}>
          {jourSemaineCourt(day)} {numeroDuJour(day)}
        </span>
      </p>
      <ul className="m-0 flex list-none flex-col gap-1.5 p-0">
        {shown.map((e) => {
          const pole = poleFromKey(e.pole);
          const label = poleLabel(e.pole);
          const people = e.people ?? e.organizers;
          return (
            <li key={e.id}>
              <LienEvenement e={e} className={`block rounded-menu p-1.5 leading-tight no-underline transition-[filter] hover:brightness-95 lg:p-2.5 ${e.cancelled ? "bg-encre/7 text-encre-douce" : SOLID[pole]} ${FOCUS}`}>
                {e.cancelled && <span className="sr-only">Annulé : </span>}
                {!enTete(e) && <span className="mb-0.5 block text-secondaire font-bold">{shortHour(e.starts_at)} </span>}
                <span className={`line-clamp-4 text-secondaire font-black leading-tight hyphens-auto [overflow-wrap:anywhere] lg:line-clamp-3 lg:text-corps ${e.cancelled ? "line-through" : ""}`}>{e.title}</span>
                {label && <span className="sr-only">, pôle {label}</span>}
                {hubName(e.hub_id) && <span className="sr-only">, {hubName(e.hub_id)}</span>}
                {people.length > 0 && (
                  <>
                    <span className="sr-only">, avec </span>
                    <span className="mt-2 hidden lg:flex">
                      <AvatarStack names={people} total={e.people_count} size={26} />
                    </span>
                    <span className="mt-2 flex lg:hidden">
                      <AvatarStack names={people} total={e.people_count} max={1} size={24} />
                    </span>
                  </>
                )}
              </LienEvenement>
            </li>
          );
        })}
        {hidden > 1 && (
          <li>
            <Link to={`/agenda?date=${day}`} className={`text-secondaire font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`}>
              Et {hidden} autres
            </Link>
          </li>
        )}
      </ul>
    </li>
  );
}

function DayDots({ day, events, today }: { day: string; events: Evenement[]; today: string }) {
  const isToday = day === today;
  const kept = events.filter((e) => !e.cancelled);
  const count = kept.length;
  return (
    <li>
      <Link
        to={`/agenda?date=${day}`}
        aria-current={isToday ? "date" : undefined}
        aria-label={`${dateLongue(day)}, ${count === 0 ? "rien de prévu" : `${count} ${plural(count, "événement", "événements")}`}`}
        className={`flex min-h-11 flex-col items-center rounded-menu py-2 no-underline ${isToday ? "bg-encre text-white" : "text-encre hover:bg-survol-liste"} ${FOCUS}`}
      >
        <span className="text-pastille">{jourSemaineCourt(day).charAt(0)}</span>
        <span className="text-base font-black leading-snug">{numeroDuJour(day)}</span>
        <span className="mt-1 flex h-1.5 gap-[3px]">
          {kept.slice(0, 3).map((e) => (
            <span key={e.id} className="size-1.5 rounded-full" style={{ background: isToday ? "var(--color-tuile-ble)" : `var(--color-pole-${poleFromKey(e.pole)}-fort)` }} />
          ))}
        </span>
      </Link>
    </li>
  );
}
