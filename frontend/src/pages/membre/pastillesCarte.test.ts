import { describe, expect, it } from "vitest";
import { CHEVAUCHEMENT, colonnesPour, eventail, placerPastilles, ZOOM_SEPARATION } from "./pastillesCarte";

// Une projection de Mercator simplifiée, assez fidèle pour compter des pixels :
// 256 px pour 360° au zoom 0, doublés à chaque cran.
const projeter = (zoom: number) => (lat: number, lng: number) => {
  const echelle = 256 * 2 ** zoom;
  const s = Math.sin((lat * Math.PI) / 180);
  return { x: ((lng + 180) / 360) * echelle, y: (0.5 - Math.log((1 + s) / (1 - s)) / (4 * Math.PI)) * echelle };
};

const commune = (cle: string, lat: number, lng: number) => ({ cle, lat, lng });

describe("placerPastilles : des positions arrondies à la commune qui s'empilent", () => {
  // Trois communes que l'arrondi du serveur pose au même point.
  const memePoint = [commune("namur", 50.47, 4.87), commune("jambes", 50.47, 4.87), commune("salzinnes", 50.47, 4.87)];

  it("au même point, aucun zoom ne les séparerait : chaque commune garde sa pastille, en éventail", () => {
    const pastilles = placerPastilles(memePoint, projeter(8), 8);
    expect(pastilles.map((p) => p.communes.map((c) => c.cle))).toEqual([["namur"], ["jambes"], ["salzinnes"]]);
    // Toutes posées sur le même point de la carte…
    expect(new Set(pastilles.map((p) => p.ancre.cle))).toEqual(new Set(["namur"]));
    // …et décalées à l'écran assez pour ne plus se chevaucher.
    const decalages = pastilles.map((p) => p.decalage);
    expect(new Set(decalages.map((d) => d.join(","))).size).toBe(3);
    decalages.forEach((a, i) =>
      decalages.slice(i + 1).forEach((b) => {
        expect(Math.abs(a[0] - b[0]) >= CHEVAUCHEMENT.x || Math.abs(a[1] - b[1]) >= CHEVAUCHEMENT.y).toBe(true);
      }),
    );
  });

  it("le décalage est déterministe : la même carte donne toujours le même dessin, à tout zoom", () => {
    const a = placerPastilles(memePoint, projeter(8), 8).map((p) => p.decalage);
    const b = placerPastilles(memePoint, projeter(15), 15).map((p) => p.decalage);
    expect(a).toEqual(b);
    expect(a).toEqual(eventail(3));
  });

  it("deux communes proches mais distinctes : groupées en dézoomant, en éventail au zoom de séparation", () => {
    const proches = [commune("namur", 50.47, 4.87), commune("jambes", 50.46, 4.88)];
    const loin = placerPastilles(proches, projeter(8), 8);
    expect(loin).toHaveLength(1);
    expect(loin[0]!.communes.map((c) => c.cle)).toEqual(["namur", "jambes"]);
    expect(loin[0]!.decalage).toEqual([0, 0]);

    const pres = placerPastilles(proches, projeter(ZOOM_SEPARATION), ZOOM_SEPARATION);
    expect(pres.every((p) => p.communes.length === 1)).toBe(true);
    expect(pres).toHaveLength(2);
  });

  it("une commune seule n'est jamais décalée", () => {
    const seules = placerPastilles([commune("namur", 50.47, 4.87), commune("liege", 50.63, 5.57)], projeter(8), 8);
    expect(seules.map((p) => [p.communes.length, p.decalage])).toEqual([
      [1, [0, 0]],
      [1, [0, 0]],
    ]);
  });

  it("sur une carte étroite, l'éventail tient en deux colonnes", () => {
    expect(colonnesPour(288)).toBe(2);
    expect(colonnesPour(800)).toBe(3);
    const neuf = eventail(9, 2);
    expect(new Set(neuf.map(([x]) => x))).toEqual(new Set([-52, 52]));
    expect(Math.max(...neuf.map(([x]) => x)) - Math.min(...neuf.map(([x]) => x))).toBeLessThan(eventail(9, 3)[2]![0] - eventail(9, 3)[0]![0]);
    const etroit = placerPastilles(
      Array.from({ length: 5 }, (_, i) => commune(`c${i}`, 50.47, 4.87)),
      projeter(10),
      10,
      colonnesPour(288),
    );
    expect(etroit.map((p) => p.decalage)).toEqual(eventail(5, 2));
  });

  it("l'éventail est une grille centrée sur le point", () => {
    expect(eventail(2)).toEqual([
      [-52, 0],
      [52, 0],
    ]);
    const quatre = eventail(4);
    expect(quatre.reduce((t, [x, y]) => [t[0] + x, t[1] + y], [0, 0])).toEqual([0, 0]);
  });
});
