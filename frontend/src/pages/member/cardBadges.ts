// Où poser les pastilles de la carte de l'annuaire, sans Leaflet : une fonction
// pure, testée à part (cardBadges.test.ts).
//
// Les positions arrivent au niveau de la COMMUNE (arrondies par le serveur, à
// ~1 km) : deux communes voisines peuvent donc tomber au même point, et aucun
// zoom ne les séparerait. Deux pastilles qui se chevaucheraient à l'écran
// partagent une pastille groupée, qu'un clic ouvre en zoomant ; mais quand le
// zoom n'y peut plus rien (zoom de séparation atteint, ou communes au même
// point), le groupe s'ouvre en éventail : chaque commune garde sa pastille,
// décalée de quelques pixels selon une grille fixe. Le décalage ne dépend que
// de l'ordre reçu, donc la même carte donne toujours le même dessin.

export type Point = { x: number; y: number };
export type Placeable = { cle: string; lat: number; lng: number };
// `ancre` : le point de la carte où la pastille est posée ; `decalage` : en
// pixels écran, à partir de ce point ([0, 0] hors éventail).
export type Badge<T extends Placeable> = { municipalities: T[]; anchor: T; offset: [number, number] };

// Le zoom maximal où une pastille groupée se laisse encore ouvrir en zoomant
// (c'est le maxZoom du recadrage) ; au-delà, elle s'ouvre en éventail.
export const ZOOM_SEPARATION = 13;
// Deux pastilles plus proches que ça, en pixels, se chevauchent.
export const OVERLAP = { x: 86, y: 52 } as const;
// Le pas de l'éventail : une pastille fait au plus ~11rem de large et ~60 px de haut.
export const NOT_FAN = { x: 104, y: 66 } as const;
// Sous cette largeur de carte (un téléphone), l'éventail tient en 2 colonnes :
// 3 colonnes font ~300 px, plus que la carte à 320 px d'écran.
export const NARROW_CARD = 400;
export const columnsFor = (cardWidth: number) => (cardWidth < NARROW_CARD ? 2 : 3);

export function placeBadges<T extends Placeable>(
  municipalities: T[],
  project: (lat: number, lng: number) => Point,
  zoom: number,
  maxColumns = 3,
): Badge<T>[] {
  const cluster: { pt: Point; municipalities: T[] }[] = [];
  municipalities.forEach((g) => {
    const pt = project(g.lat, g.lng);
    const near = cluster.find((c) => Math.abs(c.pt.x - pt.x) < OVERLAP.x && Math.abs(c.pt.y - pt.y) < OVERLAP.y);
    if (near) near.municipalities.push(g);
    else cluster.push({ pt, municipalities: [g] });
  });

  return cluster.flatMap(({ municipalities: group }) => {
    const anchor = group[0]!;
    if (group.length === 1) return [{ municipalities: group, anchor: anchor, offset: [0, 0] as [number, number] }];
    const samePoint = group.every((g) => g.lat === anchor.lat && g.lng === anchor.lng);
    if (zoom < ZOOM_SEPARATION && !samePoint) return [{ municipalities: group, anchor: anchor, offset: [0, 0] as [number, number] }];
    return fan(group.length, maxColumns).map((offset, i) => ({ municipalities: [group[i]!], anchor: anchor, offset: offset }));
  });
}

// Une grille presque carrée, centrée sur le point : 2 côte à côte, 3 et 4 en
// carré, etc., jamais plus de `maxColumns` de large. La première commune (la
// sienne, puis la plus peuplée) en haut à gauche.
export function fan(n: number, maxColumns = 3): [number, number][] {
  const columns = Math.max(1, Math.min(maxColumns, Math.ceil(Math.sqrt(n))));
  const rows = Math.ceil(n / columns);
  return Array.from({ length: n }, (_, i) => {
    const col = i % columns;
    const rank = Math.floor(i / columns);
    return [Math.round((col - (columns - 1) / 2) * NOT_FAN.x), Math.round((rank - (rows - 1) / 2) * NOT_FAN.y)];
  });
}
