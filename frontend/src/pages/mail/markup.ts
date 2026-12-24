// The text of an email is kept as light Markdown: `**bold**`, `*italic*`, `- item`
// and `1. item`, sub-lists 3 spaces further. One line is one paragraph. The server
// reads it in the same way when the email leaves (`Mailboxes::Markup`): both are
// tested on the same examples (`test/fixtures/files/mail_markup.json`).

export type Run = { text: string; bold?: true; italic?: true };
export type List = { type: "list"; ordered: boolean; start: number; items: Item[] };
export type Item = { runs: Run[]; lists: List[] };
export type Block = { type: "line"; runs: Run[] } | List;

const ITEM = /^([ \t]*)([-•*]|\d{1,3}[.)])[ \t]+(.*)$/;
const ESCAPED = /[\\*\-•.)]/;
const ITALIC = 1;
const BOLD = 2;

const width = (spaces: string) => spaces.replace(/\t/g, "    ").length;

export function parse(body: string): Block[] {
  const blocks: Block[] = [];
  // The lists the line above is in, the outermost first.
  let open: { indent: number; list: List }[] = [];
  for (const line of body.replace(/\r/g, "").split("\n")) {
    const [, spaces = "", marker = "", text = ""] = ITEM.exec(line) ?? [];
    if (!marker) {
      open = [];
      blocks.push({ type: "line", runs: parseInline(line) });
      continue;
    }
    const indent = width(spaces);
    const ordered = /\d/.test(marker);
    const item: Item = { runs: parseInline(text), lists: [] };
    while (open.length > 1 && indent < open.at(-1)!.indent) open.pop();
    const last = open.at(-1);
    if (last && indent < last.indent + 2 && last.list.ordered === ordered) {
      last.list.items.push(item);
      continue;
    }
    const list: List = { type: "list", ordered, start: ordered ? parseInt(marker, 10) : 1, items: [item] };
    if (last && indent >= last.indent + 2) last.list.items.at(-1)!.lists.push(list);
    else {
      open.pop();
      const above = open.at(-1);
      if (above) above.list.items.at(-1)!.lists.push(list);
      else blocks.push(list);
    }
    open.push({ indent, list });
  }
  return blocks;
}

/** Stars switch bold (two) and italic (one) on and off; those without a match stay stars. */
export function parseInline(line: string): Run[] {
  const parts: { text: string; stars: number; marks: number; opens: boolean; closes: boolean }[] = [];
  for (let i = 0; i < line.length; ) {
    let text = "";
    let stars = 0;
    if (line[i] === "*") {
      while (line[i + stars] === "*") stars++;
      text = "*".repeat(stars);
    } else {
      let j = i;
      for (; j < line.length && line[j] !== "*"; j++) {
        if (line[j] === "\\" && ESCAPED.test(line[j + 1] ?? "")) j++;
        text += line[j];
      }
      parts.push({ text, stars: 0, marks: 0, opens: false, closes: false });
      i = j;
      continue;
    }
    if (stars > 3) stars = 0;
    parts.push({ text, stars, marks: 0, opens: /^\S/.test(line.slice(i + text.length)), closes: /\S$/.test(line.slice(0, i)) });
    i += text.length;
  }
  for (const mark of [ITALIC, BOLD]) {
    let from: (typeof parts)[number] | null = null;
    for (const part of parts) {
      if (!(part.stars & mark)) continue;
      if (from && part.closes) {
        from.marks |= mark;
        part.marks |= mark;
        from = null;
      } else if (!from && part.opens) from = part;
    }
  }
  const runs: Run[] = [];
  let on = 0;
  for (const part of parts) {
    on ^= part.marks;
    push(runs, part.stars ? "*".repeat(part.stars - part.marks) : part.text, on);
  }
  return runs;
}

function push(runs: Run[], text: string, marks: number) {
  if (!text) return;
  const last = runs.at(-1);
  if (last && marksOf(last) === marks) last.text += text;
  else runs.push({ text, ...(marks & BOLD ? { bold: true as const } : {}), ...(marks & ITALIC ? { italic: true as const } : {}) });
}

const marksOf = (run: Run) => (run.bold ? BOLD : 0) | (run.italic ? ITALIC : 0);

export const serialize = (blocks: Block[]): string => blocks.flatMap((b) => (b.type === "line" ? [serializeLine(b.runs)] : listLines(b, 0))).join("\n");

const listLines = (list: List, depth: number): string[] =>
  list.items.flatMap((item, i) => [`${"   ".repeat(depth)}${list.ordered ? `${list.start + i}.` : "-"} ${serializeInline(item.runs)}`, ...item.lists.flatMap((l) => listLines(l, depth + 1))]);

/** A line that only looks like an item of a list is not one. */
const serializeLine = (runs: Run[]) => serializeInline(runs).replace(/^([ \t]*)(?:([-•])|(\d{1,3})([.)]))(?=[ \t])/, (_, spaces, dash, number, dot) => (dash ? `${spaces}\\${dash}` : `${spaces}${number}\\${dot}`));

export function serializeInline(runs: Run[]): string {
  // A space takes a mark only when both its neighbours have it: `**a** b`, never `**a **b`.
  const words = runs.flatMap((r) => r.text.split(/(\s+)/).filter(Boolean).map((text) => ({ text, marks: marksOf(r), blank: !text.trim() })));
  words.forEach((word, i) => {
    if (!word.blank) return;
    const before = words.slice(0, i).reverse().find((w) => !w.blank)?.marks ?? 0;
    const after = words.slice(i + 1).find((w) => !w.blank)?.marks ?? 0;
    word.marks = before & after;
  });
  let on = 0;
  let line = "";
  for (const { text, marks } of [...words, { text: "", marks: 0 }]) {
    line += "*".repeat(on ^ marks) + text.replace(/[\\*]/g, "\\$&");
    on = marks;
  }
  return line;
}

const words = (runs: Run[]) => runs.map((r) => r.text).join("");

/** Without the marks, for a line of a list or a search. */
export const plain = (body: string): string => {
  const lines = (list: List): string[] => list.items.flatMap((item, i) => [`${list.ordered ? `${list.start + i}.` : "•"} ${words(item.runs)}`, ...item.lists.flatMap(lines)]);
  return parse(body).flatMap((b) => (b.type === "line" ? [words(b.runs)] : lines(b))).join("\n");
};

/** Each word with its own marks, so that two texts can be compared word by word. */
export const byWord = (body: string): string => {
  const each = (runs: Run[]) => runs.flatMap((r) => r.text.split(/(\s+)/).filter(Boolean).map((text) => serializeInline([{ ...r, text }]))).join("");
  const lines = (list: List, depth: number): string[] =>
    list.items.flatMap((item, i) => [`${"\u2003".repeat(depth)}${list.ordered ? `${list.start + i}.` : "•"} ${each(item.runs)}`, ...item.lists.flatMap((l) => lines(l, depth + 1))]);
  return parse(body).flatMap((b) => (b.type === "line" ? [each(b.runs)] : lines(b, 0))).join("\n");
};
