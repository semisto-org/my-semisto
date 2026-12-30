import { describe, expect, it } from "vitest";
import checkboxes from "./messageFormatCases.json";
import { formatBlocks } from "./messageFormat";
import { htmlToSigns, signsToHtml } from "./messageSigns";

// The marks of a stretch come in one order or the other: the same thing.
const read = (body: string) =>
  JSON.stringify(formatBlocks(body), (key, value: unknown) => (key === "marks" ? [...(value as string[])].sort() : value));

describe("What is written here, sent to Terranova", () => {
  it.each([
    ["<p>Bonjour <strong>Lou</strong>, <em>merci</em> !</p>", "Bonjour **Lou**, _merci_ !"],
    ["<p>un</p><p>deux<br>trois</p><p><br></p><p>quatre</p>", "un\ndeux\ntrois\n\nquatre"],
    ["À prendre :<ul><li>bêches</li><li><b>gants </b>épais</li></ul>Merci", "À prendre :\n- bêches\n- **gants** épais\nMerci"],
    ["<ol><li>creuser</li><li>planter<ul><li>le saule</li></ul></li><li>arroser</li></ol>", "1. creuser\n2. planter\n- le saule\n3. arroser"],
    ["<blockquote>dit hier<br>et avant</blockquote><p>D'accord</p>", "> dit hier\n> et avant\nD'accord"],
    ["<p><strong>Très <em><s>vraiment</s></em></strong></p>", "**Très ~~_vraiment_~~**"],
    ["<p>dé<b>place</b>ment</p>", "déplacement"],
    ["<p><b>oui</b><i>(non)</i></p>", "oui(non)"],
    ["<p>@Lou\u00a0le <u>plan</u></p><h2>Samedi</h2>", "@Lou le plan\n**Samedi**"],
    ["<pre>a * b\nc</pre>", "`a * b`\n`c`"],
    ['<p><a href="https://exemple.org/plan">https://exemple.org/plan</a> et <a href="https://exemple.org/">le site</a></p>', "https://exemple.org/plan et le site (https://exemple.org/)"],
    ["<p>  <br></p>", ""],
  ])("%s", (html, body) => expect(htmlToSigns(html)).toBe(body));

  it.each(checkboxes)("comes back the same after an edit: $body", ({ body }) => {
    expect(read(htmlToSigns(signsToHtml(body)))).toBe(read(body));
  });
});
