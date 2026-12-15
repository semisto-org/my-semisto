import { describe, expect, it } from "vitest";
import { chargerEmojis, chercherEmojis, emojiDuNom } from "./emojis";

// La table des noms de Slack, la même que l'import (`config/emoji_shortcodes.json`).
describe("emojis", () => {
  it("cherche par nom : le début d'abord, un emoji une seule fois", async () => {
    const table = await chargerEmojis();
    expect(table.length).toBeGreaterThan(2000);
    const pouce = chercherEmojis(table, "thumbs");
    expect(pouce.map((e) => e.car)).toEqual(expect.arrayContaining(["👍", "👎"]));
    expect(new Set(pouce.map((e) => e.car)).size).toBe(pouce.length);
    expect(chercherEmojis(table, "heart")[0]!.car).toBe("❤️");
    expect(chercherEmojis(table, ":tada:")[0]!.car).toBe("🎉");
    expect(chercherEmojis(table, "  ")).toEqual([]);
  });

  it("trouve aussi en français : « coeur », « pomme », « fête »", async () => {
    const table = await chargerEmojis();
    expect(chercherEmojis(table, "coeur")[0]!.car).toBe("❤️");
    expect(chercherEmojis(table, "pomme").map((e) => e.car)).toEqual(expect.arrayContaining(["🍎", "🍏"]));
    expect(chercherEmojis(table, "fête")[0]!.car).toBe("🎉");
    expect(chercherEmojis(table, "arbr").map((e) => e.car)).toEqual(expect.arrayContaining(["🌳", "🌲"]));
  });

  it("un nom exact donne son caractère ; un nom inconnu, rien", async () => {
    const table = await chargerEmojis();
    expect(emojiDuNom(table, "+1")).toBe("👍");
    expect(emojiDuNom(table, "Wink")).toBe("😉");
    expect(emojiDuNom(table, "pas_un_emoji")).toBeNull();
  });
});
