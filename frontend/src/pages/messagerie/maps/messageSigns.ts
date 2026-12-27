import { formatBlocks, formatSpans, type Mark, type Span } from "./messageFormat";

// Between the editor of the Messagerie (HTML) and a message of Terranova (plain
// text with a few signs of Markdown): what is written here to send it over
// there, and what was written over there to edit it here.

const SIGN: Record<Mark, string> = { bold: "**", strike: "~~", italic: "_", code: "`" };
const ORDER: Mark[] = ["bold", "strike", "italic", "code"];
const MARK_OF: Record<string, Mark> = { STRONG: "bold", B: "bold", EM: "italic", I: "italic", S: "strike", DEL: "strike", STRIKE: "strike", CODE: "code", PRE: "code" };
const BLOCKS = new Set(["P", "DIV", "UL", "OL", "LI", "BLOCKQUOTE", "PRE", "H1", "H2", "H3", "H4", "H5", "H6", "HR"]);
const WORD = /[\p{L}\p{N}_]/u;
const ANY_SIGN = /[*_~`]/;

const isBlock = (node: Node) => BLOCKS.has(node.nodeName);

/** One line written with its signs, as Terranova will read them. */
function lineOf(spans: Span[]): string {
  const plain = spans.map((s) => s.text).join("");
  const written = signed(spans, ORDER);
  // A few neighbourhoods no sign can say: better the words alone than stray signs.
  if (!ANY_SIGN.test(plain) && formatSpans(written).map((s) => s.text).join("") !== plain) return plain.trimEnd();
  return written.trimEnd();
}

function signed(spans: Span[], marks: Mark[], before = "", after = ""): string {
  const mark = marks[0];
  if (!mark) return spans.map((s) => s.text).join("");
  let out = "";
  for (let i = 0; i < spans.length; ) {
    const has = spans[i]!.marks.includes(mark);
    let end = i + 1;
    while (end < spans.length && spans[end]!.marks.includes(mark) === has) end++;
    const previous = out.at(-1) ?? before;
    const next = spans[end]?.text[0] ?? after;
    const inner = signed(spans.slice(i, end), marks.slice(1), has ? "" : previous, has ? "" : next);
    // The signs hold against the words, and never inside one.
    const [, lead, words, trail] = /^(\s*)([\s\S]*?)(\s*)$/.exec(inner)!;
    const held = has && words && (lead || !WORD.test(previous)) && (trail || !WORD.test(next)) && !(mark === "code" && words.includes("`"));
    out += held ? `${lead}${SIGN[mark]}${words}${SIGN[mark]}${trail}` : inner;
    i = end;
  }
  return out;
}

/** The lines of a stretch of text: each one its spans. */
function linesOf(nodes: Node[], marks: Mark[] = []): Span[][] {
  const lines: Span[][] = [[]];
  const add = (more: Span[][]) => {
    lines[lines.length - 1]!.push(...(more[0] ?? []));
    lines.push(...more.slice(1));
  };
  for (const node of nodes) {
    if (node.nodeType === Node.TEXT_NODE) {
      const text = (node.textContent ?? "").replace(/\u00a0/g, " ");
      add(text.split("\n").map((t) => (t ? [{ text: t, marks }] : [])));
    } else if (node.nodeName === "BR") lines.push([]);
    else if (node.nodeName === "A") add([linkSpans(node as HTMLAnchorElement, marks)]);
    else {
      const mark = MARK_OF[node.nodeName];
      add(linesOf([...node.childNodes], mark && !marks.includes(mark) ? [...marks, mark] : marks));
    }
  }
  return lines;
}

function linkSpans(link: HTMLAnchorElement, marks: Mark[]): Span[] {
  const url = link.getAttribute("href") ?? "";
  const text = (link.textContent ?? "").replace(/\s+/g, " ").trim();
  const bare = (s: string) => s.replace(/^(https?:\/\/|mailto:)/i, "").replace(/\/$/, "");
  if (!text || bare(text) === bare(url)) return [{ text: /^mailto:/i.test(url) ? bare(url) : url, marks }];
  return [{ text: `${text} (${url.replace(/^mailto:/i, "")})`, marks }];
}

// The line break that ends a block only holds it open in the editor.
const closed = (lines: Span[][]) => (lines.length > 1 && lines.at(-1)!.length === 0 ? lines.slice(0, -1) : lines);
const oneLine = (nodes: Node[]) => lineOf(closed(linesOf(nodes)).flatMap((line, i) => (i > 0 ? [{ text: " ", marks: [] }, ...line] : line)));

function write(node: Node, out: string[]) {
  const children = [...node.childNodes];
  if (node.nodeName === "UL" || node.nodeName === "OL") {
    let n = Number((node as Element).getAttribute("start") ?? 1);
    for (const item of children) {
      if (item.nodeName !== "LI") {
        if (isBlock(item)) write(item, out);
        continue;
      }
      // One level only: a list inside an item follows it.
      const inside = [...item.childNodes];
      const nested = inside.filter((c) => c.nodeName === "UL" || c.nodeName === "OL");
      const text = oneLine(inside.filter((c) => !nested.includes(c))).trim();
      if (text) out.push(`${node.nodeName === "UL" ? "-" : `${n++}.`} ${text}`);
      nested.forEach((list) => write(list, out));
    }
    return;
  }
  if (node.nodeName === "BLOCKQUOTE") {
    const quoted: string[] = [];
    writeAll(children, quoted);
    out.push(...quoted.map((line) => `> ${line}`));
    return;
  }
  if (node.nodeName === "HR") return;
  if (children.some(isBlock)) return writeAll(children, out);
  const mark = /^H\d$/.test(node.nodeName) ? "bold" : MARK_OF[node.nodeName];
  out.push(...closed(linesOf(children, mark ? [mark] : [])).map(lineOf));
}

function writeAll(nodes: Node[], out: string[]) {
  let loose: Node[] = [];
  const flush = () => {
    if (loose.length > 0) out.push(...closed(linesOf(loose)).map(lineOf));
    loose = [];
  };
  for (const node of nodes) {
    if (isBlock(node)) {
      flush();
      write(node, out);
    } else loose.push(node);
  }
  flush();
}

/** What the editor holds, as the text of a message of Terranova. */
export function htmlToSigns(html: string): string {
  const lines: string[] = [];
  writeAll([...new DOMParser().parseFromString(html, "text/html").body.childNodes], lines);
  return lines.join("\n").trim();
}

const TAG: Record<Mark, string> = { bold: "strong", strike: "s", italic: "em", code: "code" };
const escaped = (text: string) => text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br>");
const inline = (spans: Span[]) => spans.map((s) => s.marks.reduceRight((html, mark) => `<${TAG[mark]}>${html}</${TAG[mark]}>`, escaped(s.text))).join("");

/** A message of Terranova, as the editor opens it. */
export const signsToHtml = (body: string) =>
  formatBlocks(body)
    .map((block) => {
      if (block.kind === "text") return `<p>${inline(block.spans)}</p>`;
      if (block.kind === "quote") return `<blockquote>${inline(block.spans)}</blockquote>`;
      const items = block.items.map((item) => `<li>${inline(item)}</li>`).join("");
      return block.kind === "bullets" ? `<ul>${items}</ul>` : `<ol start="${block.start}">${items}</ol>`;
    })
    .join("");
