import { describe, expect, it } from "vitest";
import { OVERLAP, columnsFor, fan, placeBadges, ZOOM_SEPARATION } from "./cardBadges";

// Une projection de Mercator simplifiée, assez fidèle pour compter des pixels :
// 256 px pour 360° au zoom 0, doublés à chaque cran.
const project = (zoom: number) => (lat: number, lng: number) => {
  const scale = 256 * 2 ** zoom;
  const s = Math.sin((lat * Math.PI) / 180);
  return { x: ((lng + 180) / 360) * scale, y: (0.5 - Math.log((1 + s) / (1 - s)) / (4 * Math.PI)) * scale };
};

const municipality = (key: string, lat: number, lng: number) => ({ key: key, lat, lng });

describe("placerPastilles : des positions arrondies à la commune qui s'empilent", () => {
  // Trois communes que l'arrondi du serveur pose au même point.
  const samePoint = [municipality("namur", 50.47, 4.87), municipality("jambes", 50.47, 4.87), municipality("salzinnes", 50.47, 4.87)];

  it("au même point, aucun zoom ne les séparerait : chaque commune garde sa pastille, en éventail", () => {
    const badges = placeBadges(samePoint, project(8), 8);
    expect(badges.map((p) => p.municipalities.map((c) => c.key))).toEqual([["namur"], ["jambes"], ["salzinnes"]]);
    // Toutes posées sur le même point de la carte…
    expect(new Set(badges.map((p) => p.anchor.key))).toEqual(new Set(["namur"]));
    // …et décalées à l'écran assez pour ne plus se chevaucher.
    const offsets = badges.map((p) => p.offset);
    expect(new Set(offsets.map((d) => d.join(","))).size).toBe(3);
    offsets.forEach((a, i) =>
      offsets.slice(i + 1).forEach((b) => {
        expect(Math.abs(a[0] - b[0]) >= OVERLAP.x || Math.abs(a[1] - b[1]) >= OVERLAP.y).toBe(true);
      }),
    );
  });

  it("le décalage est déterministe : la même carte donne toujours le même dessin, à tout zoom", () => {
    const a = placeBadges(samePoint, project(8), 8).map((p) => p.offset);
    const b = placeBadges(samePoint, project(15), 15).map((p) => p.offset);
    expect(a).toEqual(b);
    expect(a).toEqual(fan(3));
  });

  it("deux communes proches mais distinctes : groupées en dézoomant, en éventail au zoom de séparation", () => {
    const near = [municipality("namur", 50.47, 4.87), municipality("jambes", 50.46, 4.88)];
    const far = placeBadges(near, project(8), 8);
    expect(far).toHaveLength(1);
    expect(far[0]!.municipalities.map((c) => c.key)).toEqual(["namur", "jambes"]);
    expect(far[0]!.offset).toEqual([0, 0]);

    const nearby = placeBadges(near, project(ZOOM_SEPARATION), ZOOM_SEPARATION);
    expect(nearby.every((p) => p.municipalities.length === 1)).toBe(true);
    expect(nearby).toHaveLength(2);
  });

  it("une commune seule n'est jamais décalée", () => {
    const only = placeBadges([municipality("namur", 50.47, 4.87), municipality("liege", 50.63, 5.57)], project(8), 8);
    expect(only.map((p) => [p.municipalities.length, p.offset])).toEqual([
      [1, [0, 0]],
      [1, [0, 0]],
    ]);
  });

  it("sur une carte étroite, l'éventail tient en deux colonnes", () => {
    expect(columnsFor(288)).toBe(2);
    expect(columnsFor(800)).toBe(3);
    const fresh = fan(9, 2);
    expect(new Set(fresh.map(([x]) => x))).toEqual(new Set([-52, 52]));
    expect(Math.max(...fresh.map(([x]) => x)) - Math.min(...fresh.map(([x]) => x))).toBeLessThan(fan(9, 3)[2]![0] - fan(9, 3)[0]![0]);
    const narrow = placeBadges(
      Array.from({ length: 5 }, (_, i) => municipality(`c${i}`, 50.47, 4.87)),
      project(10),
      10,
      columnsFor(288),
    );
    expect(narrow.map((p) => p.offset)).toEqual(fan(5, 2));
  });

  it("l'éventail est une grille centrée sur le point", () => {
    expect(fan(2)).toEqual([
      [-52, 0],
      [52, 0],
    ]);
    const four = fan(4);
    expect(four.reduce((t, [x, y]) => [t[0] + x, t[1] + y], [0, 0])).toEqual([0, 0]);
  });
});
