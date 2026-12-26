import { Link } from "react-router";
import { useAnswerInvitation, type InvitationAnswer, type MailInvitation } from "../../api/mail";
import { FUSEAU, heure, jourDe } from "../../lib/dates";
import { FOCUS } from "../../ui/Button";
import { Icon } from "../../ui/Icon";

// A meeting an email invites to: when, where, who asks, and one's answer. The
// answer leaves by email to the organizer; accepted, the meeting is in the agenda.

const ANSWERS: { value: InvitationAnswer; label: string; me: string; other: string }[] = [
  { value: "accepted", label: "Oui", me: "Tu as accepté.", other: "a accepté." },
  { value: "tentative", label: "Peut-être", me: "Tu as répondu peut-être.", other: "a répondu peut-être." },
  { value: "declined", label: "Non", me: "Tu as refusé.", other: "a refusé." },
];

const say = (iso: string, options: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("fr-BE", { timeZone: FUSEAU, ...options }).format(new Date(iso));
const day = (iso: string) => say(iso, { weekday: "long", day: "numeric", month: "long", ...(jourDe(iso).slice(0, 4) === jourDe(new Date()).slice(0, 4) ? {} : { year: "numeric" }) });

/** « mardi 5 janvier 2027, 14:00 à 15:00 », « du lundi 4 janvier au mardi 5 janvier ». */
export function whenOf({ starts_at, ends_at, all_day }: Pick<MailInvitation, "starts_at" | "ends_at" | "all_day">) {
  if (jourDe(starts_at) !== jourDe(ends_at)) return all_day ? `du ${day(starts_at)} au ${day(ends_at)}` : `du ${day(starts_at)}, ${heure(starts_at)} au ${day(ends_at)}, ${heure(ends_at)}`;
  if (all_day) return `${day(starts_at)}, toute la journée`;
  return `${day(starts_at)}, ${heure(starts_at)}${starts_at === ends_at ? "" : ` à ${heure(ends_at)}`}`;
}

const EVERY = { daily: ["chaque jour", "tous les", "jours"], weekly: ["chaque semaine", "toutes les", "semaines"], monthly: ["chaque mois", "tous les", "mois"], yearly: ["chaque année", "tous les", "ans"] } as const;

export function repeatsOf({ freq, interval }: NonNullable<MailInvitation["repeats"]>) {
  const [one, every, several] = EVERY[freq];
  return interval === 1 ? one : `${every} ${interval} ${several}`;
}

export function Invitation({ invitation, me }: { invitation: MailInvitation; me?: number }) {
  const { title, location, video_url, starts_at, cancelled, past, organizer, repeats, answered_by, answerable, event_url } = invitation;
  const reply = useAnswerInvitation();
  const answer = reply.isPending ? reply.variables.answer : invitation.answer;
  const given = ANSWERS.find((a) => a.value === answer);
  const place = location && location !== video_url ? location : null;
  const inAgenda = !cancelled && (answer === "accepted" || answer === "tentative");
  const link = `inline-flex min-h-11 items-center rounded text-secondaire font-bold text-prune underline underline-offset-2 hover:text-encre @min-[44rem]/mail:min-h-0 ${FOCUS}`;

  const links = (
    <>
      {video_url && !cancelled && !past && <a href={video_url} target="_blank" rel="noopener noreferrer" className={link}>Rejoindre la visio</a>}
      {event_url ? <a href={event_url} className={link}>Voir l'événement</a> : inAgenda && <Link to={`/agenda?date=${jourDe(starts_at)}`} className={link}>Voir dans l'agenda</Link>}
    </>
  );

  return (
    <section aria-label={`Invitation : ${title ?? "sans titre"}`} className="mb-4 rounded-vide border border-encre/14 bg-white p-4">
      <div className="flex items-start gap-3.5">
        <span aria-hidden="true" className={`flex w-[52px] flex-none flex-col items-center rounded-champ py-1.5 leading-none ${cancelled || past ? "bg-canevas text-texte-discret" : "bg-tuile-lavande text-prune"}`}>
          <span className="text-libelle font-bold">{say(starts_at, { month: "short" })}</span>
          <span className="mt-1 text-h2 font-black tabular-nums text-encre">{say(starts_at, { day: "numeric" })}</span>
        </span>
        <div className="min-w-0 flex-1">
          <h3 className={`m-0 text-corps font-black text-encre [overflow-wrap:anywhere] ${cancelled ? "line-through" : ""}`}>{title ?? "Invitation"}</h3>
          <p className="m-0 mt-0.5 text-secondaire text-encre">
            <span className="inline-block first-letter:uppercase">{whenOf(invitation)}</span>
            {repeats && <span className="text-texte-discret">, {repeatsOf(repeats)}</span>}
          </p>
          {place && <p className="m-0 text-secondaire text-texte-discret [overflow-wrap:anywhere]">{place}</p>}
          <p className="m-0 text-secondaire text-texte-discret">Organisé par {organizer.name ?? organizer.email ?? "quelqu'un"}</p>
        </div>
        {(cancelled || past) && <span className={`flex-none rounded-full px-2.5 py-1 text-libelle font-bold ${cancelled ? "bg-tuile-rose text-alerte" : "bg-canevas text-texte-discret"}`}>{cancelled ? "Annulé" : "Passé"}</span>}
      </div>
      {answerable && (
        <div className="mt-3.5 flex flex-wrap items-center gap-x-3 gap-y-2">
          <div role="group" aria-label="Ta réponse" className="flex w-full gap-1.5 @min-[44rem]/mail:w-auto">
            {ANSWERS.map((a) => (
              <button
                key={a.value}
                type="button"
                aria-pressed={a.value === answer}
                aria-disabled={reply.isPending || undefined}
                onClick={() => { if (!reply.isPending && a.value !== answer) reply.mutate({ id: invitation.id, answer: a.value }); }}
                className={`inline-flex h-11 flex-1 items-center justify-center gap-1.5 whitespace-nowrap rounded-full px-4 text-secondaire font-bold transition-colors @min-[44rem]/mail:h-[38px] @min-[44rem]/mail:flex-none ${FOCUS} ${a.value === answer ? "bg-encre text-white" : "border border-encre/15 bg-white text-encre hover:bg-canevas"}`}
              >
                {a.value === answer && <Icon name="check" size={15} />}
                {a.label}
              </button>
            ))}
          </div>
          {links}
        </div>
      )}
      {!answerable && (inAgenda || event_url) && <div className="mt-3 flex flex-wrap gap-x-4 gap-y-1">{links}</div>}
      <p role="status" className="m-0 text-secondaire text-texte-discret empty:hidden not-empty:-mt-0.5 @min-[44rem]/mail:not-empty:mt-2.5">
        {reply.isPending ? "Envoi de ta réponse…" : given ? (answered_by && answered_by.id !== me ? `${answered_by.short_name} ${given.other}` : given.me) : ""}
        {reply.isSuccess && !reply.isPending && ` ${organizer.name ?? organizer.email} reçoit la réponse par email.`}
      </p>
      {reply.isError && <p role="alert" className="m-0 mt-2.5 text-secondaire font-bold text-alerte">La réponse n'est pas partie. Réessaie dans un instant.</p>}
    </section>
  );
}
