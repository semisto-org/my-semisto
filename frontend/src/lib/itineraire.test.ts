import { describe, expect, it } from "vitest";
import { lieuAVisiter, lienItineraireTexte } from "./itineraire";

describe("itinéraire vers un lieu en texte", () => {
  it("garde une adresse, écarte un lien de visio et un lieu à définir", () => {
    expect(lieuAVisiter("Les 4 Sources, Rue du Rivage 12, 5530 Yvoir")).toBe("Les 4 Sources, Rue du Rivage 12, 5530 Yvoir");
    expect(lieuAVisiter("Salle du fond · https://meet.google.com/abc-defg-hij")).toBe("Salle du fond");
    expect(lieuAVisiter("https://meet.google.com/abc-defg-hij")).toBeNull();
    expect(lieuAVisiter("à définir")).toBeNull();
    expect(lieuAVisiter("En ligne")).toBeNull();
    expect(lieuAVisiter("Sur place")).toBeNull();
    expect(lieuAVisiter(null)).toBeNull();
  });

  it("le texte part encodé dans la destination", () => {
    expect(lienItineraireTexte("Rue du Rivage 12, Yvoir")).toBe("https://www.google.com/maps/dir/?api=1&destination=Rue%20du%20Rivage%2012%2C%20Yvoir");
  });
});
