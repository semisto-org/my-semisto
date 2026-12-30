import { describe, expect, it } from "vitest";
import { loadEmojis, searchEmojis, nameEmoji } from "./emojis";

// La table des noms de Slack, la même que l'import (`config/emoji_shortcodes.json`).
describe("emojis", () => {
  it("cherche par nom : le début d'abord, un emoji une seule fois", async () => {
    const table = await loadEmojis();
    expect(table.length).toBeGreaterThan(2000);
    const thumb = searchEmojis(table, "thumbs");
    expect(thumb.map((e) => e.car)).toEqual(expect.arrayContaining(["👍", "👎"]));
    expect(new Set(thumb.map((e) => e.car)).size).toBe(thumb.length);
    expect(searchEmojis(table, "heart")[0]!.car).toBe("❤️");
    expect(searchEmojis(table, ":tada:")[0]!.car).toBe("🎉");
    expect(searchEmojis(table, "  ")).toEqual([]);
  });

  it("trouve aussi en français : « coeur », « pomme », « fête »", async () => {
    const table = await loadEmojis();
    expect(searchEmojis(table, "coeur")[0]!.car).toBe("❤️");
    expect(searchEmojis(table, "pomme").map((e) => e.car)).toEqual(expect.arrayContaining(["🍎", "🍏"]));
    expect(searchEmojis(table, "fête")[0]!.car).toBe("🎉");
    expect(searchEmojis(table, "arbr").map((e) => e.car)).toEqual(expect.arrayContaining(["🌳", "🌲"]));
  });

  it("un nom exact donne son caractère ; un nom inconnu, rien", async () => {
    const table = await loadEmojis();
    expect(nameEmoji(table, "+1")).toBe("👍");
    expect(nameEmoji(table, "Wink")).toBe("😉");
    expect(nameEmoji(table, "pas_un_emoji")).toBeNull();
  });
});
