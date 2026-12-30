import type { MeetingPage } from "../../api/meetings";

type Venue = Pick<NonNullable<MeetingPage["training_location"]>, "latitude" | "longitude">;

// « Itinéraire » vers les coordonnées enregistrées du lieu de formation (le lien des pages publiques v1).
export function directionsLink(l: Venue): string {
  return `https://www.google.com/maps/dir/?api=1&destination=${l.latitude.toFixed(6)},${l.longitude.toFixed(6)}`;
}
