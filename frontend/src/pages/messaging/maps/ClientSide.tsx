import { Link } from "react-router";
import type { MapGuest, MapRef, MapRoom, MapSide } from "../../../api/mapRooms";
import { itYa } from "../../../lib/dates";
import { Avatar } from "../../../ui/Avatar";
import { Icon } from "../../../ui/Icon";
import { mapLink } from "../Thread";

// « Avec le client »: the second conversation of a map, that people outside the
// team read. Everything here is meant to make that impossible to miss: its own
// colour, who reads it, and whom the send button writes to.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";

// Names of groups, and the articles before them: shortened they would say nothing.
const GROUPS = /^(asbl|association|commune|ville|école|ecole|famille|ferme|collectif|comité|service|société|monsieur|madame|m\.|mr|mme|le|la|les|l'.*)$/i;

/** « Nora » for « Nora Lejeune », the whole name for « Commune d'Exempleville ». */
export function shortName(name: string): string {
  const words = name.trim().split(/\s+/);
  return words.length > 3 || GROUPS.test(words[0] ?? "") ? name.trim() : (words[0] ?? "");
}

function joined(names: string[]): string {
  if (names.length < 2) return names[0] ?? "";
  return `${names.slice(0, -1).join(", ")} et ${names[names.length - 1]!}`;
}

/** « Nora », « Nora et 2 autres »: short enough for a button. */
export function addressees(guests: MapGuest[]): string {
  const [first, ...others] = guests.map((g) => shortName(g.name));
  if (!first) return "";
  return others.length === 0 ? first : `${first} et ${others.length === 1 ? others[0] : `${others.length} autres`}`;
}

export const ClientTag = () => (
  <span className="flex-none self-center rounded-full bg-client-teinte px-2 text-[11px] font-bold leading-[18px] text-client-texte">Client</span>
);

/** Who reads, said above the messages for as long as they are on screen. */
export function ClientBanner({ guests, open, url, compact }: { guests: MapGuest[]; open: boolean; url: string; compact: boolean }) {
  const names = guests.map((g) => shortName(g.name));
  const silent = guests.filter((g) => !g.emails).map((g) => shortName(g.name));
  const byEmail = guests.length > silent.length;
  return (
    <div
      data-testid="client-banner"
      className={`flex shrink-0 items-start gap-2.5 rounded-ligne bg-client-teinte px-3.5 py-2.5 text-courant leading-snug text-client-texte ${compact ? "mb-1.5" : "mx-4 mb-1.5 mt-3 md:mx-6"}`}
    >
      <span className="mt-px flex-none">
        <Icon name="eye" size={18} />
      </span>
      {guests.length === 0 ? (
        <p className="m-0 min-w-0">
          <strong>Personne ne lit encore de l'autre côté.</strong>
          {open && (
            <>
              {" "}
              <a href={url} target="_blank" rel="noopener noreferrer" className={`font-bold text-client-texte underline ${focus}`}>
                Invite le client dans Terranova
              </a>{" "}
              pour lui écrire.
            </>
          )}
        </p>
      ) : (
        <p className="m-0 min-w-0">
          <strong>
            {joined(names)} {names.length > 1 ? "lisent" : "lit"} cette conversation.
          </strong>
          {open && byEmail && ` Tes messages ${names.length > 1 ? "leur" : "lui"} arrivent par e-mail, les réponses reviennent ici.`}
          {open && silent.length === 1 && ` ${silent[0]} a coupé ses e-mails et ne verra tes messages que sur sa page.`}
          {open && silent.length > 1 && ` ${joined(silent)} ont coupé leurs e-mails et ne verront tes messages que sur leur page.`}
        </p>
      )}
    </div>
  );
}

/** The two sides of a project. `choose`: in the side panel, which has no address. */
export function Sides({ room, map, hubId, choose, wide }: { room: MapRoom | undefined; map: MapRef; hubId: number | null; choose?: (side: MapSide) => void; wide: boolean }) {
  const side = (of: MapSide, label: string, unread: number) => {
    const current = map.side === of;
    const look = `inline-flex min-h-11 flex-1 items-center justify-center gap-1.5 whitespace-nowrap rounded-full px-4 text-courant font-bold no-underline ${wide ? "" : "md:min-h-8 md:flex-none"} ${focus} ${
      current ? (of === "client" ? "bg-client text-white" : "bg-encre text-white") : "bg-transparent text-encre hover:bg-white/70"
    }`;
    const inside = (
      <>
        {label}
        {unread > 0 && !current && (
          <span className="rounded-full bg-encre px-1.5 text-[11px] font-black leading-[18px] text-white">
            <span aria-hidden="true">{unread}</span>
            <span className="sr-only">{unread > 1 ? `${unread} messages non lus` : "1 message non lu"}</span>
          </span>
        )}
      </>
    );
    return choose ? (
      <button type="button" aria-current={current ? "page" : undefined} onClick={() => choose(of)} className={look}>
        {inside}
      </button>
    ) : (
      <Link to={mapLink({ id: map.id, side: of }, hubId)} aria-current={current ? "page" : undefined} className={look}>
        {inside}
      </Link>
    );
  };
  return (
    <nav aria-label="Avec qui" className={`order-last flex w-full rounded-full bg-tuile-lavande/60 p-1 ${wide ? "" : "md:order-none md:w-auto"}`}>
      {side("team", "Équipe", room?.unread ?? 0)}
      {side("client", "Avec le client", room?.client?.unread ?? 0)}
    </nav>
  );
}

/** « De l'autre côté »: who they are, and when they were last there. */
export function OtherSide({ guests, open, url }: { guests: MapGuest[]; open: boolean; url: string }) {
  return (
    <section aria-labelledby="map-other-side" className="mt-3 flex flex-col gap-2">
      <h3 id="map-other-side" className="m-0 text-courant font-black text-encre">
        De l'autre côté
      </h3>
      {guests.length > 0 && (
        <ul className="m-0 flex list-none flex-col gap-2.5 p-0">
          {guests.map((g) => (
            <li key={g.id} className="flex items-center gap-2.5">
              <Avatar name={g.name} size={32} color="var(--color-client)" src={null} />
              <span className="min-w-0 flex-1">
                <span className="block truncate text-courant font-bold text-encre">{g.name}</span>
                <span className="block text-pastille text-texte-discret">
                  {g.last_read_at ? `Page ouverte ${itYa(g.last_read_at)}` : "Page pas encore ouverte"}
                  {!g.emails && ", e-mails coupés"}
                </span>
              </span>
            </li>
          ))}
        </ul>
      )}
      {open && (
        <a href={url} target="_blank" rel="noopener noreferrer" className={`inline-flex min-h-9 items-center self-start text-courant font-bold text-prune underline underline-offset-2 ${focus}`}>
          Inviter quelqu'un
        </a>
      )}
    </section>
  );
}
