import type { HomeEvent } from "../../api/home";
import { clock, inHowLong, isOngoing, isOver, startsSoon } from "../../app/myBar/time";
import { jourDe } from "../../lib/dates";
import { ouvrirRecording } from "../../lib/v1";
import { FOCUS } from "../../ui/Button";
import { Icon } from "../../ui/Icon";

// The dark card at the top of the home page: today's meeting under way, else the
// next one today. Nothing left today: no card, the week strip says what follows.

export function nextMeeting(events: HomeEvent[] | null, today: string, now: Date): HomeEvent | null {
  return (events ?? []).find((e) => !e.all_day && !e.cancelled && jourDe(e.starts_at) === today && !isOver(e, now)) ?? null;
}

// « 10h00 », as the mockup writes the hours.
const hour = (iso: string) => clock(iso).replace(":", "h");

function withWhom({ people = [], people_others: others = 0 }: HomeEvent): string | null {
  if (people.length === 0) return null;
  const names = others > 0 ? [...people, `${others} ${others > 1 ? "autres" : "autre"}`] : people;
  return `avec ${new Intl.ListFormat("fr", { type: "conjunction" }).format(names)}`;
}

const button = `inline-flex h-11 flex-none items-center justify-center gap-2 rounded-full px-4 text-courant font-bold no-underline md:h-[38px] ${FOCUS}`;

export function NextMeeting({ event: e, now, hub }: { event: HomeEvent; now: Date; hub: string | null }) {
  const ongoing = isOngoing(e, now);
  const when = e.ends_at ? `${hour(e.starts_at)} à ${hour(e.ends_at)}` : hour(e.starts_at);
  // A video link given as the place reads « en ligne ».
  const where = e.location && !/^https?:\/\//i.test(e.location.trim()) ? e.location : e.video_url ? "en ligne" : null;
  return (
    <section
      data-testid="home-next-meeting"
      aria-label={ongoing ? "Maintenant" : "Prochaine réunion"}
      className="sur-encre flex flex-col gap-4 rounded-carte bg-encre p-[18px] text-white shadow-carte-douce md:flex-row md:items-center md:justify-between md:px-[26px] md:py-[22px]"
    >
      <div className="min-w-0">
        <p className="m-0 text-courant font-bold text-tuile-ble">{ongoing ? (e.ends_at ? `En ce moment, jusqu'à ${hour(e.ends_at)}` : "En ce moment") : inHowLong(e.starts_at, now)}</p>
        <h2 className="m-0 mt-0.5 text-xl font-black leading-tight tracking-tight [overflow-wrap:anywhere] md:text-[23px]">{e.title}</h2>
        <p className="m-0 mt-1 text-corps text-texte-sur-encre">{[when, where, withWhom(e), hub].filter(Boolean).join(", ")}</p>
      </div>
      <div className="flex flex-none flex-wrap gap-2">
        {e.video_url && startsSoon(e, now) && (
          <a href={e.video_url} target="_blank" rel="noreferrer noopener" aria-label={`Rejoindre la visio « ${e.title} »`} className={`${button} bg-white text-encre hover:bg-canevas`}>
            <Icon name="visio" size={17} />
            Rejoindre
          </a>
        )}
        <a href={ouvrirRecording(e.id)} className={`${button} bg-white/12 text-white hover:bg-white/20`}>
          {e.has_agenda ? "Voir l'ordre du jour" : "Voir la réunion"}
        </a>
      </div>
    </section>
  );
}
