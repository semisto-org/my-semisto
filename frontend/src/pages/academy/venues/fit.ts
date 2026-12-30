import type { Point, VenueCard, VenueFacts } from "../../../api/academyVenues";

// Does a venue suit an activity? A « non » rules it out and says why; what
// nobody wrote down is to check, and never rules a venue out.

export type Need = "room" | "forest_garden" | "accommodation" | "kitchen" | "transport";
export type Verdict = "fits" | "check" | "unfit";

type NeedRule = {
  key: Need;
  label: string;
  fact: "has_room" | "has_forest_garden" | "has_accommodation" | "has_kitchen" | "has_public_transport";
  details: keyof VenueFacts;
  lacking: string;
  unknown: string;
};

export const NEEDS: NeedRule[] = [
  { key: "room", label: "Salle", fact: "has_room", details: "room_details", lacking: "pas de salle", unknown: "la salle" },
  { key: "forest_garden", label: "Jardin-forêt", fact: "has_forest_garden", details: "forest_garden_details", lacking: "pas de jardin-forêt", unknown: "le jardin-forêt" },
  { key: "accommodation", label: "Hébergement", fact: "has_accommodation", details: "accommodation_details", lacking: "pas d'hébergement", unknown: "l'hébergement" },
  { key: "kitchen", label: "Cuisine", fact: "has_kitchen", details: "kitchen_details", lacking: "pas de vraie cuisine", unknown: "la cuisine" },
  { key: "transport", label: "Bus ou train", fact: "has_public_transport", details: "public_transport_details", lacking: "pas de bus ni de train", unknown: "le bus ou le train" },
];

const capital = (text: string) => text.charAt(0).toUpperCase() + text.slice(1);

export function fit(venue: VenueCard, people: number, needs: Need[]): { verdict: Verdict; why: string } {
  const lacking: string[] = [];
  const unknown: string[] = [];
  if (venue.capacity === null) unknown.push("la capacité");
  else if (venue.capacity < people) lacking.push(`${venue.capacity} ${venue.capacity > 1 ? "places" : "place"}, il en faut ${people}`);
  for (const need of NEEDS) {
    if (!needs.includes(need.key)) continue;
    if (venue[need.fact] === false) lacking.push(need.lacking);
    else if (venue[need.fact] === null) unknown.push(need.unknown);
  }
  if (lacking.length) return { verdict: "unfit", why: capital(lacking.join(", ")) };
  if (unknown.length) return { verdict: "check", why: `À vérifier : ${unknown.join(", ")}` };
  return { verdict: "fits", why: "Répond à tout ce que tu demandes" };
}

export const VERDICTS: Record<Verdict, { label: string; group: string; sign: string; tone: "success" | "warning" | "danger"; text: string }> = {
  fits: { label: "Convient", group: "Conviennent", sign: "✓", tone: "success", text: "text-ton-succes" },
  check: { label: "À vérifier", group: "À vérifier", sign: "?", tone: "warning", text: "text-ton-attention" },
  unfit: { label: "Ne convient pas", group: "Ne conviennent pas", sign: "×", tone: "danger", text: "text-ton-erreur" },
};

export const ORIGINS: { key: string; name: string; point: Point }[] = [
  { key: "namur", name: "Namur", point: [50.467, 4.867] },
  { key: "brussels", name: "Bruxelles", point: [50.846, 4.352] },
  { key: "liege", name: "Liège", point: [50.633, 5.567] },
];

// As the crow flies, in whole kilometres.
export function distance(a: Point, b: Point): number {
  const rad = Math.PI / 180;
  const h = Math.sin(((b[0] - a[0]) * rad) / 2) ** 2 + Math.cos(a[0] * rad) * Math.cos(b[0] * rad) * Math.sin(((b[1] - a[1]) * rad) / 2) ** 2;
  return Math.round(12742 * Math.asin(Math.sqrt(h)));
}

export type Judged = VenueCard & { verdict: Verdict; why: string; km: number | null };

const RANK: Record<Verdict, number> = { fits: 0, check: 1, unfit: 2 };

// The best first, then the nearest, those not on the map last.
export function judge(venues: VenueCard[], people: number, needs: Need[], origin: Point): Judged[] {
  return venues
    .map((v) => ({ ...v, ...fit(v, people, needs), km: v.point ? distance(origin, v.point) : null }))
    .sort((a, b) => RANK[a.verdict] - RANK[b.verdict] || (a.km ?? Infinity) - (b.km ?? Infinity) || a.name.localeCompare(b.name, "fr"));
}

// « 16 places · Écran TV et chauffage · hébergement » on a card.
export function summary(v: VenueCard): string {
  return [
    v.capacity !== null && `${v.capacity} ${v.capacity > 1 ? "places" : "place"}`,
    v.has_room && (v.room_details || "salle"),
    v.has_accommodation && (v.accommodation_details || "hébergement"),
    v.has_kitchen && (v.kitchen_details || "cuisine"),
    v.has_forest_garden && (v.forest_garden_details || "jardin-forêt"),
  ]
    .filter(Boolean)
    .join(" · ");
}

// One tariff a line: « Petite salle : 140 € ». A line without « : » is a remark.
export function tariffs(pricing: string): { label: string; amount: string | null }[] {
  return pricing
    .split("\n")
    .map((line) => line.trim())
    .filter(Boolean)
    .map((line) => {
      const cut = line.lastIndexOf(":");
      return cut > 0 && line.slice(cut + 1).trim() ? { label: line.slice(0, cut).trim(), amount: line.slice(cut + 1).trim() } : { label: line, amount: null };
    });
}
