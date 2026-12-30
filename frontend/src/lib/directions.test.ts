import { describe, expect, it } from "vitest";
import { venueToVisit, textDirectionsLink } from "./directions";

describe("itinéraire vers un lieu en texte", () => {
  it("garde une adresse, écarte un lien de visio et un lieu à définir", () => {
    expect(venueToVisit("Les 4 Sources, Rue du Rivage 12, 5530 Yvoir")).toBe("Les 4 Sources, Rue du Rivage 12, 5530 Yvoir");
    expect(venueToVisit("Salle du fond · https://meet.google.com/abc-defg-hij")).toBe("Salle du fond");
    expect(venueToVisit("https://meet.google.com/abc-defg-hij")).toBeNull();
    expect(venueToVisit("à définir")).toBeNull();
    expect(venueToVisit("En ligne")).toBeNull();
    expect(venueToVisit("Sur place")).toBeNull();
    expect(venueToVisit(null)).toBeNull();
  });

  it("le texte part encodé dans la destination", () => {
    expect(textDirectionsLink("Rue du Rivage 12, Yvoir")).toBe("https://www.google.com/maps/dir/?api=1&destination=Rue%20du%20Rivage%2012%2C%20Yvoir");
  });
});
