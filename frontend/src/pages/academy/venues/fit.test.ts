import { describe, expect, it } from "vitest";
import type { VenueCard } from "../../../api/academyVenues";
import { distance, fit, judge, ORIGINS, summary, tariffs } from "./fit";

const venue = (v: Partial<VenueCard> = {}): VenueCard => ({
  id: 1, name: "Lieu", kind: null, address: "", town: null, point: null, capacity: null, pricing: "", cover_url: null, photos_count: 0,
  upcoming_count: 0, past_count: 0, next_session: null, has_room: null, has_forest_garden: null, has_accommodation: null, has_kitchen: null,
  has_public_transport: null, room_details: "", forest_garden_details: "", accommodation_details: "", kitchen_details: "", public_transport_details: "", ...v,
});

describe("fit", () => {
  it("fits when every need is met", () => {
    expect(fit(venue({ capacity: 15, has_room: true }), 15, ["room"]).verdict).toBe("fits");
  });
  it("never rules out what nobody wrote down", () => {
    expect(fit(venue(), 15, ["room", "kitchen"])).toEqual({ verdict: "check", why: "À vérifier : la capacité, la salle, la cuisine" });
  });
  it("says why a venue does not fit, before what is unknown", () => {
    expect(fit(venue({ capacity: 16, has_forest_garden: false }), 17, ["room", "forest_garden"])).toEqual({
      verdict: "unfit",
      why: "16 places, il en faut 17, pas de jardin-forêt",
    });
  });
  it("ignores a lack one did not ask about", () => {
    expect(fit(venue({ capacity: 20, has_kitchen: false }), 10, []).verdict).toBe("fits");
  });
});

it("puts the best first, then the nearest, then those off the map", () => {
  const ok = { capacity: 20, has_room: true };
  const list = judge(
    [
      venue({ id: 1, point: [50.467, 4.867] }),
      venue({ id: 2, ...ok }),
      venue({ id: 3, ...ok, point: [50.846, 4.352] }),
      venue({ id: 4, ...ok, point: [50.428, 4.925] }),
      venue({ id: 5, capacity: 3 }),
    ],
    15, ["room"], ORIGINS[0]!.point,
  );
  expect(list.map((v) => v.id)).toEqual([4, 3, 2, 1, 5]);
});

it("counts kilometres as the crow flies", () => {
  expect(distance(ORIGINS[0]!.point, ORIGINS[1]!.point)).toBe(56);
});

it("sums a venue up with what is known only", () => {
  expect(summary(venue({ capacity: 16, has_room: true, room_details: "Écran TV", has_kitchen: false }))).toBe("16 places · Écran TV");
  expect(summary(venue())).toBe("");
});

it("reads one tariff a line, and a remark without an amount", () => {
  expect(tariffs("Petite salle : 140 €\n\nPrix en semaine")).toEqual([
    { label: "Petite salle", amount: "140 €" },
    { label: "Prix en semaine", amount: null },
  ]);
});
