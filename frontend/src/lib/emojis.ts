// Les emojis « comme sur Slack » : leurs noms (« :thumbsup: », « :tada: »),
// la recherche par nom et la frappe « :nom: ».
//
// La table est celle que le serveur lit pour l'import Slack
// (`config/emoji_shortcodes.json`, `Legacy::SlackEmojis`) : les noms de Slack
// (iamcal/emoji-data), complétés des alias GitHub. Une seule table, deux
// lecteurs : un nom qui marche dans l'historique importé marche à la frappe.
// Elle pèse 60 Ko : elle se charge à la demande (premier « : », première
// recherche), jamais au démarrage de l'app.

export type Emoji = { nom: string; car: string };

let table: Promise<Emoji[]> | null = null;
let chargee: Emoji[] | null = null;

export function chargerEmojis(): Promise<Emoji[]> {
  table ??= import("../../../config/emoji_shortcodes.json").then((m) => {
    const brut = (m.default ?? m) as Record<string, string>;
    chargee = Object.entries(brut).map(([nom, car]) => ({ nom, car }));
    return chargee;
  });
  return table;
}

// Ce qui est déjà là, sans attendre (vide tant que la table n'est pas venue).
export const emojisCharges = (): Emoji[] | null => chargee;

// Les noms sont ceux de Slack, en anglais. Pour qu'on trouve aussi en
// français, quelques mots courants renvoient à leur nom anglais (« coeur » →
// heart). Le début d'un mot suffit (« coe », « arbr »).
const FRANCAIS: Record<string, string[]> = {
  coeur: ["heart"], amour: ["heart", "kiss"], pouce: ["thumbsup", "thumbsdown"], ok: ["ok", "thumbsup"],
  merci: ["pray", "heart"], bravo: ["clap", "tada"], applaudir: ["clap"], fete: ["tada", "confetti", "partying"],
  rire: ["joy", "laughing", "rofl"], sourire: ["smile", "grin", "blush"], triste: ["cry", "sob", "disappointed"],
  pleurer: ["cry", "sob"], colere: ["angry", "rage"], peur: ["fearful", "scream"], fatigue: ["sleepy", "tired"],
  dormir: ["sleeping", "zzz"], clin: ["wink"], bisou: ["kiss"], reflechir: ["thinking"], yeux: ["eyes"],
  main: ["hand", "wave", "raised_hands"], salut: ["wave"], bonjour: ["wave", "sunny"], force: ["muscle"],
  feu: ["fire"], etoile: ["star"], soleil: ["sunny", "sun"], pluie: ["rain", "umbrella"], nuage: ["cloud"],
  neige: ["snow"], arbre: ["tree"], foret: ["deciduous_tree", "evergreen_tree"], feuille: ["leaf", "leaves"],
  plante: ["seedling", "potted_plant", "herb"], pousse: ["seedling"], fleur: ["flower", "blossom", "tulip", "sunflower"],
  pomme: ["apple"], poire: ["pear"], cerise: ["cherries"], fraise: ["strawberry"], raisin: ["grapes"],
  champignon: ["mushroom"], legume: ["carrot", "broccoli", "leafy_green"], carotte: ["carrot"], abeille: ["bee"],
  oiseau: ["bird"], papillon: ["butterfly"], ver: ["worm"], chien: ["dog"], chat: ["cat"], poule: ["chicken"],
  eau: ["droplet", "potable_water"], terre: ["earth", "seedling"], cafe: ["coffee"], gateau: ["cake"],
  biere: ["beer"], vin: ["wine"], fusee: ["rocket"], cadeau: ["gift"], calendrier: ["calendar", "date"],
  horloge: ["clock", "alarm_clock"], attention: ["warning"], question: ["question"], valide: ["white_check_mark", "heavy_check_mark"],
  non: ["x", "no_entry"], oui: ["white_check_mark"], cent: ["100"], idee: ["bulb"], livre: ["book"], outil: ["hammer", "wrench"],
  velo: ["bike"], voiture: ["car"], maison: ["house"], musique: ["musical_note"], photo: ["camera"], argent: ["moneybag", "euro"],
};
const plier = (t: string) => t.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();

// Un nom tapé (« thu », « coeur ») : d'abord les noms qui COMMENCENT par lui,
// puis ceux dont un mot commence par lui, puis ceux qui le contiennent. Un
// même emoji n'apparaît qu'une fois (« +1 » et « thumbsup » sont un seul 👍).
export function chercherEmojis(liste: Emoji[], requete: string, max = 8): Emoji[] {
  const q = requete.trim().toLowerCase().replace(/^:|:$/g, "");
  if (!q) return [];
  const rangs: Emoji[][] = [[], [], []];
  for (const e of liste) {
    if (e.nom.startsWith(q)) rangs[0]!.push(e);
    else if (e.nom.split(/[_-]/).some((mot) => mot.startsWith(q))) rangs[1]!.push(e);
    else if (e.nom.includes(q)) rangs[2]!.push(e);
  }
  // Les mots français qui commencent par ce qu'on a tapé : leurs noms anglais
  // passent juste après les noms qui commencent par lui.
  const qf = plier(q);
  const traductions = qf.length >= 2 ? Object.entries(FRANCAIS).filter(([fr]) => fr.startsWith(qf)).flatMap(([, en]) => en) : [];
  const traduits: Emoji[] = [];
  for (const en of traductions) {
    const exact = liste.find((e) => e.nom === en);
    if (exact) traduits.push(exact);
    for (const e of liste) if (e !== exact && e.nom.split(/[_-]/).includes(en)) traduits.push(e);
  }
  rangs.splice(1, 0, traduits);
  const vus = new Set<string>();
  const sortie: Emoji[] = [];
  for (const [i, rang] of rangs.entries()) {
    // Les traductions gardent l'ordre de la table française (le plus parlant d'abord).
    if (i !== 1) rang.sort((a, b) => a.nom.length - b.nom.length || a.nom.localeCompare(b.nom));
    for (const e of rang) {
      if (vus.has(e.car)) continue;
      vus.add(e.car);
      sortie.push(e);
      if (sortie.length >= max) return sortie;
    }
  }
  return sortie;
}

// Le caractère d'un nom exact (« wink » → 😉), ou rien.
export function emojiDuNom(liste: Emoji[], nom: string): string | null {
  const n = nom.toLowerCase();
  return liste.find((e) => e.nom === n)?.car ?? null;
}
