import { useState } from "react";
import { Link } from "react-router";
import type { MapRef, MapRoom, MapRooms, MapSide } from "../../../api/mapRooms";
import { mapLink } from "../Thread";
import { ClientTag } from "./ClientSide";
import { MapTile } from "./MapOutline";

// The rows of « Projets de design » in the column of the Messagerie, and what
// it says when Terranova has nothing to give.

const MAX_SHOWN = 30;

export function whyNothing(code: string | undefined, emailUnproven = false): string {
  if (emailUnproven)
    return "Ton adresse e-mail a changé et n'est pas encore confirmée. Connecte-toi une fois avec un code reçu à cette adresse pour voir ces discussions.";
  if (code === "unknown_member")
    return "Terranova ne te reconnaît pas dans l'équipe. Si tu y as un compte avec une autre adresse, ajoute-la et confirme-la dans ton compte.";
  if (code === "several_members") return "Tes adresses mènent à deux comptes différents dans Terranova. Garde dans ton compte celle que tu utilises là-bas.";
  return "Terranova ne répond pas pour l'instant. Ces discussions reviendront d'elles-mêmes.";
}

// When a project was last spoken in, on either side.
const lastSpoken = (room: MapRoom) => [room.last?.at ?? "", room.client?.last?.at ?? ""].sort()[1]!;

/** The most recent first. */
export const sortRooms = (rooms: MapRoom[]) =>
  [...rooms].sort((a, b) => lastSpoken(b).localeCompare(lastSpoken(a)) || a.name.localeCompare(b.name, "fr"));

/** Each side of each project where something waits: a client's words have their own line. */
export const unreadSides = (rooms: MapRoom[]) =>
  rooms.flatMap((room) =>
    (["team", "client"] as const)
      .map((side) => ({ room, side, unread: (side === "client" ? room.client?.unread : room.unread) ?? 0 }))
      .filter((line) => line.unread > 0),
  );

// How a side of a map is named among the conversations that can be open.
export const placeOf = (side: MapSide): "map" | "client" => (side === "client" ? "client" : "map");
export const sideOf = (place: "map" | "client"): MapSide => (place === "client" ? "client" : "team");

const plural = (n: number, one: string, many: string) => `${n} ${n > 1 ? many : one}`;

export function MapRoomRow({
  room,
  side = "team",
  hubId,
  current,
  className,
  onChoose,
}: {
  room: MapRoom;
  side?: MapSide;
  hubId: number | null;
  current: boolean;
  // The look of a row of the column, by its state.
  className: string;
  onChoose?: (map: MapRef) => void;
}) {
  const map = { id: room.id, side };
  const { unread, mentions, open } = side === "client" && room.client ? room.client : room;
  return (
    <li>
      <Link
        to={mapLink(map, hubId)}
        onClick={(e) => {
          if (!onChoose || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
          e.preventDefault();
          onChoose(map);
        }}
        title={room.name}
        data-conversation={`${placeOf(side)}-${room.id}`}
        aria-current={current ? "page" : undefined}
        className={className}
      >
        <MapTile outline={room.outline} />
        <span className="line-clamp-2 min-w-0 flex-1 py-1 leading-[1.3] [overflow-wrap:anywhere]">{room.name}</span>
        {side === "client" && <ClientTag />}
        {!open && <span className="flex-none rounded-full bg-encre/7 px-1.5 text-[11px] font-bold leading-[18px] text-encre-douce">clos</span>}
        {unread > 0 && !current && (
          <span className={`flex-none rounded-full px-1.5 text-[11px] font-black leading-[18px] text-white ${mentions > 0 ? "bg-alerte" : "bg-encre"}`}>
            <span aria-hidden="true">
              {mentions > 0 && "@ "}
              {unread}
            </span>
            <span className="sr-only">
              {plural(unread, "message non lu", "messages non lus")}
              {mentions > 0 && `, ${plural(mentions, "mention", "mentions")}`}
            </span>
          </span>
        )}
      </Link>
    </li>
  );
}

/** The section under its title: the rows (30, then all), or why there is none. */
export function MapRoomSection({
  maps,
  rooms,
  searching,
  folded,
  row,
}: {
  maps: MapRooms;
  // Sorted, and already narrowed by the search.
  rooms: MapRoom[];
  searching: boolean;
  folded: boolean;
  row: (room: MapRoom) => React.ReactNode;
}) {
  const [all, setAll] = useState(false);
  if (maps.state !== "ready") {
    if (folded || searching) return null;
    return (
      <div className="px-2 text-courant text-texte-discret">
        <p className="m-0">{whyNothing(maps.state, maps.email_unproven)}</p>
        {maps.state !== "unreachable" && (
          <Link
            to="/account/password"
            className="mt-1 inline-flex min-h-11 items-center font-bold text-prune underline underline-offset-2 focus-visible:outline-2 focus-visible:outline-prune md:min-h-8"
          >
            Voir mes adresses
          </Link>
        )}
      </div>
    );
  }
  const cut = !all && !searching && !folded && rooms.length > MAX_SHOWN;
  const shown = cut ? rooms.filter((r, i) => i < MAX_SHOWN || r.unread > 0) : rooms;
  return (
    <>
      <ul className="m-0 list-none p-0">{shown.map(row)}</ul>
      {!searching && !folded && rooms.length === 0 && <p className="m-0 px-2 text-courant text-texte-discret">Aucun projet pour l'instant.</p>}
      {cut && shown.length < rooms.length && (
        <button
          type="button"
          onClick={() => setAll(true)}
          className="flex min-h-11 items-center rounded-ligne bg-transparent px-2 text-courant font-bold text-prune hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune md:min-h-8"
        >
          Voir les {rooms.length} projets
        </button>
      )}
    </>
  );
}
