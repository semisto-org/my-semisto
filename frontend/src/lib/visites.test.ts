import { afterEach, describe, expect, it } from "vitest";
import { lireVisites, memoriserVisite, visitesRecentes } from "./visites";

describe("carnet des pages visitées", () => {
  afterEach(() => window.localStorage.clear());

  it("la plus récente en tête, sans doublon, l'accueil et la recherche exclus", () => {
    memoriserVisite(1, "/projects/5", "Verger", 1);
    memoriserVisite(1, "/", "Accueil", 2);
    memoriserVisite(1, "/search", "Recherche", 3);
    memoriserVisite(1, "/academy", "  Academy \n ", 4);
    memoriserVisite(1, "/projects/5", "Verger des Sources", 5);
    expect(lireVisites(1).map((v) => [v.chemin, v.titre])).toEqual([
      ["/projects/5", "Verger des Sources"],
      ["/academy", "Academy"],
    ]);
  });

  it("par personne, et un stockage abîmé ne casse rien", () => {
    memoriserVisite(1, "/projects/5", "Verger", 1);
    expect(visitesRecentes(2, "/")).toEqual([]);
    expect(visitesRecentes(undefined, "/")).toEqual([]);
    window.localStorage.setItem("my-semisto:visites:3", "{pas du json");
    expect(lireVisites(3)).toEqual([]);
  });
});
