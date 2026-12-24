import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { byWord, linkTo, parse, parseInline, plain, serialize, serializeInline } from "./markup";

type Example = { name: string; body: string; again?: string; text: string; plain?: string };
const { examples } = JSON.parse(readFileSync(resolve(process.cwd(), "../test/fixtures/files/mail_markup.json"), "utf8")) as { examples: Example[] };

describe("Mail, light Markdown", () => {
  it.each(examples)("$name", ({ body, again, text, plain: shown }) => {
    const written = serialize(parse(body));
    expect(written).toBe(again ?? body);
    expect(serialize(parse(written))).toBe(written);
    expect(plain(body).replace(/•/g, "-")).toBe((shown ?? text).replace(/^ +(?=[-\d])/gm, ""));
  });

  it("keeps marks away from the spaces around them", () => {
    expect(serializeInline([{ text: "On passe " }, { text: " mardi ", bold: true }, { text: "matin" }])).toBe("On passe  **mardi** matin");
    expect(serializeInline([{ text: "a ", bold: true }, { text: "b", bold: true, italic: true }, { text: " ", italic: true }])).toBe("**a *b*** ");
    expect(parseInline("**a *b*** ")).toEqual([{ text: "a ", bold: true }, { text: "b", bold: true, italic: true }, { text: " " }]);
  });

  it("gives each word its marks, to compare two texts", () => {
    expect(byWord("voir [le *plan*](https://exemple.org/a) ici")).toBe("voir le *plan* (https://exemple.org/a) ici");
    expect(byWord("**on passe** mardi\n- *a b*\n   1. c")).toBe("**on** **passe** mardi\n• *a* *b*\n\u20031. c");
  });

  it("reads an address as people write it, and nothing that could run", () => {
    expect(["semisto.exemple.org/plan", " https://exemple.org ", "odile@exemple.org", "https://exemple.org/a_(b)", "exemple.org:8080?a=1"].map(linkTo)).toEqual(["https://semisto.exemple.org/plan", "https://exemple.org", "mailto:odile@exemple.org", "https://exemple.org/a_%28b%29", "https://exemple.org:8080?a=1"]);
    expect(["", "le plan", "plan", "javascript:alert(1)", "data:text/html,a", "12.50", "https://a b"].map(linkTo)).toEqual([null, null, null, null, null, null, null]);
  });
});
