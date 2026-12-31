import { afterEach, describe, expect, it } from "vitest";
import { readVisits, rememberVisit, recentVisits } from "./visits";

describe("carnet des pages visitées", () => {
  afterEach(() => window.localStorage.clear());

  it("la plus récente en tête, sans doublon, l'accueil et la recherche exclus", () => {
    rememberVisit(1, "/projects/5", "Verger", 1);
    rememberVisit(1, "/", "Accueil", 2);
    rememberVisit(1, "/search", "Recherche", 3);
    rememberVisit(1, "/academy", "  Academy \n ", 4);
    rememberVisit(1, "/projects/5", "Verger des Sources", 5);
    expect(readVisits(1).map((v) => [v.path, v.title])).toEqual([
      ["/projects/5", "Verger des Sources"],
      ["/academy", "Academy"],
    ]);
  });

  it("par personne, et un stockage abîmé ne casse rien", () => {
    rememberVisit(1, "/projects/5", "Verger", 1);
    expect(recentVisits(2, "/")).toEqual([]);
    expect(recentVisits(undefined, "/")).toEqual([]);
    window.localStorage.setItem("my-semisto:visites:4", JSON.stringify([{ chemin: "/projects/5", titre: "Verger", quand: 1 }]));
    expect(readVisits(4)).toEqual([{ path: "/projects/5", title: "Verger", at: 1 }]);
    window.localStorage.setItem("my-semisto:visites:3", "{pas du json");
    expect(readVisits(3)).toEqual([]);
  });
});
