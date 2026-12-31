// Les emojis « comme sur Slack » : leurs noms (« :thumbsup: », « :tada: »),
// la recherche par nom et la frappe « :nom: ».
//
// La table est celle que le serveur lit pour l'import Slack
// (`config/emoji_shortcodes.json`, `Legacy::SlackEmojis`) : les noms de Slack
// (iamcal/emoji-data), complétés des alias GitHub. Une seule table, deux
// lecteurs : un nom qui marche dans l'historique importé marche à la frappe.
// Elle pèse 60 Ko : elle se charge à la demande (premier « : », première
// recherche), jamais au démarrage de l'app.

export type Emoji = { name: string; car: string };

let table: Promise<Emoji[]> | null = null;
let loaded: Emoji[] | null = null;

export function loadEmojis(): Promise<Emoji[]> {
  table ??= import("../../../config/emoji_shortcodes.json").then((m) => {
    const raw = (m.default ?? m) as Record<string, string>;
    loaded = Object.entries(raw).map(([name, car]) => ({ name: name, car }));
    return loaded;
  });
  return table;
}

// Ce qui est déjà là, sans attendre (vide tant que la table n'est pas venue).
export const emojisCharges = (): Emoji[] | null => loaded;

// Les noms sont ceux de Slack, en anglais. Pour qu'on trouve aussi en
// français, quelques mots courants renvoient à leur nom anglais (« coeur » →
// heart). Le début d'un mot suffit (« coe », « arbr »).
const FRENCH: Record<string, string[]> = {
  coeur: ["heart"], amour: ["heart", "kiss"], pouce: ["thumbsup", "thumbsdown"], ok: ["ok", "thumbsup"],
  merci: ["pray", "heart"], bravo: ["clap", "tada"], applaudir: ["clap"], fete: ["tada", "confetti", "partying"],
  rire: ["joy", "laughing", "rofl"], sourire: ["smile", "grin", "blush"], triste: ["cry", "sob", "disappointed"],
  pleurer: ["cry", "sob"], colere: ["angry", "rage"], peur: ["fearful", "scream"], fatigue: ["sleepy", "tired"],
  dormir: ["sleeping", "zzz"], clin: ["wink"], bisou: ["kiss"], reflechir: ["thinking"], yeux: ["eyes"],
  main: ["hand", "wave", "raised_hands"], salut: ["wave"], bonjour: ["wave", "sunny"], force: ["muscle"],
  feu: ["fire"], star: ["star"], soleil: ["sunny", "sun"], pluie: ["rain", "umbrella"], nuage: ["cloud"],
  neige: ["snow"], arbre: ["tree"], foret: ["deciduous_tree", "evergreen_tree"], feuille: ["leaf", "leaves"],
  plant: ["seedling", "potted_plant", "herb"], pousse: ["seedling"], fleur: ["flower", "blossom", "tulip", "sunflower"],
  pomme: ["apple"], poire: ["pear"], cerise: ["cherries"], fraise: ["strawberry"], raisin: ["grapes"],
  champignon: ["mushroom"], legume: ["carrot", "broccoli", "leafy_green"], carotte: ["carrot"], abeille: ["bee"],
  oiseau: ["bird"], papillon: ["butterfly"], ver: ["worm"], chien: ["dog"], chat: ["cat"], poule: ["chicken"],
  eau: ["droplet", "potable_water"], terre: ["earth", "seedling"], cafe: ["coffee"], gateau: ["cake"],
  biere: ["beer"], vin: ["wine"], fusee: ["rocket"], cadeau: ["gift"], calendrier: ["calendar", "date"],
  clock: ["clock", "alarm_clock"], attention: ["warning"], question: ["question"], valide: ["white_check_mark", "heavy_check_mark"],
  non: ["x", "no_entry"], oui: ["white_check_mark"], cent: ["100"], idee: ["bulb"], livre: ["book"], outil: ["hammer", "wrench"],
  bike: ["bike"], voiture: ["car"], maison: ["house"], musique: ["musical_note"], photo: ["camera"], argent: ["moneybag", "euro"],
};
const fold = (t: string) => t.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();

// Un nom tapé (« thu », « coeur ») : d'abord les noms qui COMMENCENT par lui,
// puis ceux dont un mot commence par lui, puis ceux qui le contiennent. Un
// même emoji n'apparaît qu'une fois (« +1 » et « thumbsup » sont un seul 👍).
export function searchEmojis(list: Emoji[], query: string, max = 8): Emoji[] {
  const q = query.trim().toLowerCase().replace(/^:|:$/g, "");
  if (!q) return [];
  const ranks: Emoji[][] = [[], [], []];
  for (const e of list) {
    if (e.name.startsWith(q)) ranks[0]!.push(e);
    else if (e.name.split(/[_-]/).some((word) => word.startsWith(q))) ranks[1]!.push(e);
    else if (e.name.includes(q)) ranks[2]!.push(e);
  }
  // Les mots français qui commencent par ce qu'on a tapé : leurs noms anglais
  // passent juste après les noms qui commencent par lui.
  const qf = fold(q);
  const translations = qf.length >= 2 ? Object.entries(FRENCH).filter(([fr]) => fr.startsWith(qf)).flatMap(([, within]) => within) : [];
  const translated: Emoji[] = [];
  for (const within of translations) {
    const exact = list.find((e) => e.name === within);
    if (exact) translated.push(exact);
    for (const e of list) if (e !== exact && e.name.split(/[_-]/).includes(within)) translated.push(e);
  }
  ranks.splice(1, 0, translated);
  const seen = new Set<string>();
  const output: Emoji[] = [];
  for (const [i, rank] of ranks.entries()) {
    // Les traductions gardent l'ordre de la table française (le plus parlant d'abord).
    if (i !== 1) rank.sort((a, b) => a.name.length - b.name.length || a.name.localeCompare(b.name));
    for (const e of rank) {
      if (seen.has(e.car)) continue;
      seen.add(e.car);
      output.push(e);
      if (output.length >= max) return output;
    }
  }
  return output;
}

// Le caractère d'un nom exact (« wink » → 😉), ou rien.
export function nameEmoji(list: Emoji[], name: string): string | null {
  const n = name.toLowerCase();
  return list.find((e) => e.name === n)?.car ?? null;
}
