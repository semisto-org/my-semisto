// How a message written in Terranova is laid out: the few signs of Markdown its
// discussions use (**bold**, *italic*, ~~struck~~, `code`, lists, « > » quotes).
// The same reading as over there (its `collab/chat/format.ts`). Nothing is ever
// read as HTML.

export type Mark = "bold" | "italic" | "strike" | "code";

/** A stretch of text with its marks. */
export type Span = { text: string; marks: Mark[] };

export type Block =
  | { kind: "text"; spans: Span[] }
  | { kind: "quote"; spans: Span[] }
  | { kind: "bullets"; items: Span[][] }
  | { kind: "numbers"; start: number; items: Span[][] };

const SIGNS: [string, Mark][] = [
  ["**", "bold"],
  ["~~", "strike"],
  ["`", "code"],
  ["*", "italic"],
  ["_", "italic"],
];
const WORD = /[\p{L}\p{N}_]/u;
const SPACE = /\s/;
const URL_HERE = /https?:\/\/[^\s<>"']+/iy;

/** Where the sign opened at `from` closes, or -1: on the same line, against the text, never inside a word. */
function closing(text: string, sign: string, from: number): number {
  for (let j = from + 1; j <= text.length - sign.length; j++) {
    if (text[j] === "\n") return -1;
    if (!text.startsWith(sign, j)) continue;
    // Of « *** », the last signs close.
    while (text.startsWith(sign, j + 1)) j++;
    if (sign === "*" && text[j - 1] === "*") continue;
    const after = text[j + sign.length];
    if (SPACE.test(text[j - 1] ?? "") || (after !== undefined && WORD.test(after))) continue;
    return j;
  }
  return -1;
}

/** Where the line of `from` ends. */
function lineEnd(text: string, from: number): number {
  const end = text.indexOf("\n", from);
  return end < 0 ? text.length : end;
}

/** Reads the marks inside a line or a paragraph. A link keeps its signs. */
export function formatSpans(text: string, marks: Mark[] = []): Span[] {
  const spans: Span[] = [];
  let plain = "";
  // A sign that does not close before the end of its line does not for a later one either: looked for once.
  const unclosed = new Map<string, number>();
  const flush = () => {
    if (plain) spans.push({ text: plain, marks });
    plain = "";
  };
  let i = 0;
  scan: while (i < text.length) {
    URL_HERE.lastIndex = i;
    const url = URL_HERE.exec(text);
    if (url) {
      const link = url[0].replace(/[*_~`]+$/, "");
      plain += link;
      i += link.length;
      continue;
    }
    for (const [sign, mark] of SIGNS) {
      if (marks.includes(mark) || !text.startsWith(sign, i)) continue;
      const before = text[i - 1];
      const from = i + sign.length;
      const next = text[from];
      if ((before !== undefined && WORD.test(before)) || next === undefined || SPACE.test(next)) continue;
      if (next === sign[0] && (sign !== "**" || text[from + 1] === "*")) continue;
      if (from < (unclosed.get(sign) ?? 0)) continue;
      const end = closing(text, sign, from);
      if (end < 0) {
        unclosed.set(sign, lineEnd(text, from));
        continue;
      }
      const inner = text.slice(from, end);
      flush();
      spans.push(...(mark === "code" ? [{ text: inner, marks: [...marks, mark] }] : formatSpans(inner, [...marks, mark])));
      i = end + sign.length;
      continue scan;
    }
    plain += text[i];
    i++;
  }
  flush();
  return spans;
}

const BULLET = /^ {0,3}[-*•] +(\S.*)$/;
const NUMBER = /^ {0,3}(\d{1,3})[.)] +(\S.*)$/;
const QUOTE = /^> ?(.*)$/;

/** Splits a message into paragraphs, lists and quotes. */
export function formatBlocks(body: string): Block[] {
  const blocks: Block[] = [];
  let lines: string[] = [];
  let kind: "text" | "quote" = "text";
  const flush = () => {
    const text = lines.join("\n").replace(/^(?:[ \t]*\n)+|\s+$/g, "");
    if (text) blocks.push({ kind, spans: formatSpans(text) });
    lines = [];
  };
  for (const line of body.split("\n")) {
    const bullet = BULLET.exec(line);
    const number = bullet ? null : NUMBER.exec(line);
    const last = blocks[blocks.length - 1];
    if (bullet) {
      const open = lines.length === 0;
      flush();
      if (open && last?.kind === "bullets") last.items.push(formatSpans(bullet[1] ?? ""));
      else blocks.push({ kind: "bullets", items: [formatSpans(bullet[1] ?? "")] });
    } else if (number) {
      const open = lines.length === 0;
      flush();
      if (open && last?.kind === "numbers") last.items.push(formatSpans(number[2] ?? ""));
      else blocks.push({ kind: "numbers", start: Number(number[1]), items: [formatSpans(number[2] ?? "")] });
    } else {
      const quote = QUOTE.exec(line);
      const wanted = quote ? "quote" : "text";
      if (wanted !== kind) flush();
      kind = wanted;
      lines.push(quote ? (quote[1] ?? "") : line);
    }
  }
  flush();
  return blocks;
}

// The plain text of a message, cut where it means something.
export type Token = { kind: "text" | "mention" | "link"; value: string } | { kind: "element"; value: string; url: string };

const escaped = (text: string) => text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const longestFirst = (words: string[]) =>
  [...new Set(words)]
    .filter(Boolean)
    .sort((a, b) => b.length - a.length)
    .map(escaped)
    .join("|");

/** Finds « @someone », « #element of the map » and the links. */
export function tokenize(text: string, mentions: string[], elements: { name: string; url: string }[]): Token[] {
  const people = longestFirst(mentions);
  const names = longestFirst(elements.map((e) => e.name));
  const pattern = new RegExp(
    [
      people && `(?<![\\p{L}\\p{N}_@])@(?:${people})(?![\\p{L}\\p{N}_])`,
      names && `(?<![\\p{L}\\p{N}_#])#(?:${names})(?![\\p{L}\\p{N}_])`,
      "https?:\\/\\/[^\\s<>\"']+",
    ]
      .filter(Boolean)
      .join("|"),
    "giu",
  );
  const tokens: Token[] = [];
  let last = 0;
  for (const match of text.matchAll(pattern)) {
    let value = match[0];
    if (match.index > last) tokens.push({ kind: "text", value: text.slice(last, match.index) });
    const element = value.startsWith("#") ? elements.find((e) => e.name.toLowerCase() === value.slice(1).toLowerCase()) : undefined;
    if (element) tokens.push({ kind: "element", value, url: element.url });
    else if (value.startsWith("@")) tokens.push({ kind: "mention", value });
    else {
      value = value.replace(/[.,;:!?)\]]+$/, "");
      tokens.push({ kind: "link", value });
    }
    last = match.index + value.length;
  }
  if (last < text.length) tokens.push({ kind: "text", value: text.slice(last) });
  return tokens;
}
