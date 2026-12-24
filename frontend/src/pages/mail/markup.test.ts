import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { byWord, parse, parseInline, plain, serialize, serializeInline } from "./markup";

type Example = { name: string; body: string; again?: string; text: string };
const { examples } = JSON.parse(readFileSync(resolve(process.cwd(), "../test/fixtures/files/mail_markup.json"), "utf8")) as { examples: Example[] };

describe("Mail, light Markdown", () => {
  it.each(examples)("$name", ({ body, again, text }) => {
    const written = serialize(parse(body));
    expect(written).toBe(again ?? body);
    expect(serialize(parse(written))).toBe(written);
    expect(plain(body).replace(/•/g, "-")).toBe(text.replace(/^ +(?=[-\d])/gm, ""));
  });

  it("keeps marks away from the spaces around them", () => {
    expect(serializeInline([{ text: "On passe " }, { text: " mardi ", bold: true }, { text: "matin" }])).toBe("On passe  **mardi** matin");
    expect(serializeInline([{ text: "a ", bold: true }, { text: "b", bold: true, italic: true }, { text: " ", italic: true }])).toBe("**a *b*** ");
    expect(parseInline("**a *b*** ")).toEqual([{ text: "a ", bold: true }, { text: "b", bold: true, italic: true }, { text: " " }]);
  });

  it("gives each word its marks, to compare two texts", () => {
    expect(byWord("**on passe** mardi\n- *a b*\n   1. c")).toBe("**on** **passe** mardi\n• *a* *b*\n\u20031. c");
  });
});
