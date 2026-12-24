// The text of an email is kept as light Markdown: `**bold**`, `*italic*`,
// `[words](https://address)`, `- item` and `1. item`, sub-lists 3 spaces further.
// An address on its own is written as it is. One line is one paragraph.
// `![photo.jpg](attached 480)` shows the attached picture of that name, 480 pixels
// wide; the width may be left out. The server
// reads it in the same way when the email leaves (`Mailboxes::Markup`): both are
// tested on the same examples (`test/fixtures/files/mail_markup.json`).

/** `text` is empty when it is a picture. */
export type Run = { text: string; bold?: true; italic?: true; link?: string; picture?: Picture };
export type Picture = { name: string; width: number | null };
export type List = { type: "list"; ordered: boolean; start: number; items: Item[] };
export type Item = { runs: Run[]; lists: List[] };
export type Block = { type: "line"; runs: Run[] } | List;

const ITEM = /^([ \t]*)([-•*]|\d{1,3}[.)])[ \t]+(.*)$/;
const ESCAPED = /[\\*\-•.)[\]]/;
const TARGET = "(?:https?://|mailto:|tel:)(?:[^\\s()<>]|\\([^\\s()<>]*\\))+";
const LINK = new RegExp(`\\[((?:\\\\.|[^[\\]\\\\])+)\\]\\((${TARGET})\\)`, "iy");
const PICTURE = /!\[((?:\\.|[^[\]\\])+)\]\(attached(?: (\d{1,4}))?\)/y;
/** An address written in a text, without the full stop after it. */
export const ADDRESS = /https?:\/\/[^\s<]+[^\s<.,;:!?)\]'"]/g;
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

/** What someone typed or pasted as the address of a link, once it is one that can be followed. */
export function linkTo(typed: string): string | null {
  const text = typed.trim();
  const whole = /^(https?:\/\/|mailto:|tel:)/i.test(text) ? text : /^[^\s@/:]+@[^\s@/:]+\.[^\s@/:]+$/.test(text) ? `mailto:${text}` : /^[^\s/:@]+\.[^\s/:@.\d][^\s/:@.]+(:\d+)?([/?#]\S*)?$/.test(text) ? `https://${text}` : "";
  return new RegExp(`^${TARGET}$`, "i").test(whole) ? canonical(whole) : null;
}

const canonical = (link: string) => link.replace(/\(/g, "%28").replace(/\)/g, "%29");
/** As one reads it: « odile@exemple.org », not « mailto:odile@exemple.org ». */
export const shownAddress = (link: string) => link.replace(/^(mailto|tel):/i, "");
const sameAddress = (text: string, link: string) => text.trim().replace(/\/$/, "") === shownAddress(link).replace(/\/$/, "");
/** The words are the address: nothing more to say, mail programs make it a link by themselves. */
export const isBare = (text: string, link: string) => sameAddress(text, link) && (/^(mailto|tel):/i.test(link) || text.trim().replace(ADDRESS, "") === "");

/** Stars switch bold (two) and italic (one) on and off; those without a match stay stars. */
export function parseInline(line: string): Run[] {
  const parts: { text: string; stars: number; marks: number; opens: boolean; closes: boolean; link?: string; picture?: Picture }[] = [];
  const read = (from: number, end: number, link?: string) => {
    for (let i = from; i < end; ) {
      if (line[i] === "*") {
        let stars = 0;
        while (i + stars < end && line[i + stars] === "*") stars++;
        parts.push({ text: "*".repeat(stars), stars: stars > 3 ? 0 : stars, marks: 0, opens: /^\S/.test(line.slice(i + stars)), closes: /\S$/.test(line.slice(0, i)), link });
        i += stars;
        continue;
      }
      LINK.lastIndex = i;
      const found = link || line[i] !== "[" ? null : LINK.exec(line);
      if (found) {
        read(i + 1, i + 1 + found[1]!.length, canonical(found[2]!));
        i += found[0].length;
        continue;
      }
      PICTURE.lastIndex = i;
      const shown = link || line[i] !== "!" ? null : PICTURE.exec(line);
      if (shown) {
        parts.push({ text: "", stars: 0, marks: 0, opens: false, closes: false, picture: { name: shown[1]!.replace(/\\([\\*\-•.)[\]])/g, "$1"), width: shown[2] ? Number(shown[2]) : null } });
        i += shown[0].length;
        continue;
      }
      let text = "";
      do {
        if (line[i] === "\\" && ESCAPED.test(line[i + 1] ?? "")) i++;
        text += line[i++];
      } while (i < end && line[i] !== "*" && line[i] !== "[" && line[i] !== "!");
      parts.push({ text, stars: 0, marks: 0, opens: false, closes: false, link });
    }
  };
  read(0, line.length);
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
    if (part.picture) runs.push({ text: "", picture: part.picture });
    else push(runs, part.stars ? "*".repeat(part.stars - part.marks) : part.text, on, part.link);
  }
  return runs;
}

function push(runs: Run[], text: string, marks: number, link?: string) {
  if (!text) return;
  const last = runs.at(-1);
  if (last && !last.picture && marksOf(last) === marks && last.link === link) last.text += text;
  else runs.push({ text, ...(marks & BOLD ? { bold: true as const } : {}), ...(marks & ITALIC ? { italic: true as const } : {}), ...(link ? { link } : {}) });
}

const marksOf = (run: Run) => (run.bold ? BOLD : 0) | (run.italic ? ITALIC : 0);

export const serialize = (blocks: Block[]): string => blocks.flatMap((b) => (b.type === "line" ? [serializeLine(b.runs)] : listLines(b, 0))).join("\n");

const listLines = (list: List, depth: number): string[] =>
  list.items.flatMap((item, i) => [`${"   ".repeat(depth)}${list.ordered ? `${list.start + i}.` : "-"} ${serializeInline(item.runs)}`, ...item.lists.flatMap((l) => listLines(l, depth + 1))]);

/** A line that only looks like an item of a list is not one. */
const serializeLine = (runs: Run[]) => serializeInline(runs).replace(/^([ \t]*)(?:([-•])|(\d{1,3})([.)]))(?=[ \t])/, (_, spaces, dash, number, dot) => (dash ? `${spaces}\\${dash}` : `${spaces}${number}\\${dot}`));

type Word = { text: string; picture?: Picture; marks: number; blank: boolean; link?: string; /** Those of the whole link, which stay around it. */ around: number };

export function serializeInline(runs: Run[]): string {
  const words: Word[] = runs.flatMap((r): Word[] => r.picture ? [{ text: "", picture: r.picture, marks: 0, blank: false, around: 0 }] : r.text.split(/(\s+)/).filter(Boolean).map((text) => ({ text, marks: marksOf(r), blank: !text.trim(), link: r.link, around: marksOf(r) })));
  const beside = (i: number, step: 1 | -1) => {
    let j = i + step;
    while (words[j]?.blank) j += step;
    return words[j];
  };
  // A space is in a link, or takes a mark, only when both its neighbours do: `**a** b`, never `**a **b`.
  words.forEach((word, i) => { if (word.blank && !(beside(i, -1)?.link === word.link && beside(i, 1)?.link === word.link)) word.link = undefined; });
  for (let i = 0; i < words.length; ) {
    const link = words[i]!.link;
    let end = i + 1;
    while (end < words.length && words[end]!.link === link) end++;
    if (link) {
      const linked = words.slice(i, end);
      const around = linked.filter((w) => !w.blank).reduce((all, w) => all & w.marks, BOLD | ITALIC);
      if (isBare(linked.map((w) => w.text).join(""), link)) linked.forEach((w) => { w.link = undefined; });
      else linked.forEach((w) => { w.around = around; });
    }
    i = end;
  }
  words.forEach((word, i) => {
    if (!word.blank) return;
    const [before, after] = [beside(i, -1), beside(i, 1)];
    word.marks = word.link ? before!.marks & after!.marks : (before?.around ?? 0) & (after?.around ?? 0);
    if (!word.link) word.around = word.marks;
  });
  let on = 0;
  let line = "";
  const to = (marks: number) => {
    line += "*".repeat(on ^ marks);
    on = marks;
  };
  let last: Word | undefined;
  for (const word of [...words, { text: "", marks: 0, around: 0, blank: true, link: undefined }]) {
    if (last?.link !== word.link) {
      if (last?.link) {
        to(last.around);
        line += `](${last.link})`;
      }
      to(word.around);
      if (word.link) line += "[";
    }
    to(word.marks);
    line += word.picture ? `![${word.picture.name.replace(/[\\*[\]]/g, "\\$&")}](attached${word.picture.width ? ` ${word.picture.width}` : ""})`
      : word.link ? word.text.replace(/[\\*[\]]/g, "\\$&") : word.text.replace(/[\\*]|\](?=\()/g, "\\$&");
    last = word;
  }
  return line;
}

/** A picture, where only text can show. */
const named = (picture: Picture) => `[image : ${picture.name}]`;
const words = (runs: Run[]) => runs.map((r) => (r.picture ? named(r.picture) : r.text)).join("");

const everyRun = (body: string): Run[] => {
  const inList = (list: List): Run[] => list.items.flatMap((i) => [...i.runs, ...i.lists.flatMap(inList)]);
  return parse(body).flatMap((b) => (b.type === "line" ? b.runs : inList(b)));
};
/** The names of the pictures the text shows. */
export const picturesIn = (body: string): string[] => [...new Set(everyRun(body).flatMap((r) => r.picture?.name ?? []))];

/** The text without the pictures `keep` refuses; a line that held nothing else goes with them. */
export function withoutPictures(body: string, keep: (name: string) => boolean = () => false): string {
  if (picturesIn(body).every(keep)) return body;
  const left = (runs: Run[]) => runs.filter((r) => !r.picture || keep(r.picture.name));
  const inList = (list: List): List => ({ ...list, items: list.items.map((i) => ({ runs: left(i.runs), lists: i.lists.map(inList) })) });
  return serialize(parse(body).flatMap((b): Block[] => {
    if (b.type === "list") return [inList(b)];
    const runs = left(b.runs);
    return b.runs.length > runs.length && !words(runs).trim() && !runs.some((r) => r.picture) ? [] : [{ type: "line", runs }];
  }));
}

/** Without the marks, for a line of a list or a search. */
export const plain = (body: string): string => {
  const lines = (list: List): string[] => list.items.flatMap((item, i) => [`${list.ordered ? `${list.start + i}.` : "•"} ${words(item.runs)}`, ...item.lists.flatMap(lines)]);
  return parse(body).flatMap((b) => (b.type === "line" ? [words(b.runs)] : lines(b))).join("\n");
};

/** Each word with its own marks, so that two texts can be compared word by word. The address of a link follows it. */
export const byWord = (body: string): string => {
  const each = (runs: Run[]) =>
    runs.map(({ link, ...r }, i) => {
      // One word, however its file is called.
      if (r.picture) return serializeInline([{ text: named(r.picture).replace(/\s/g, "_") }]);
      const text = r.text.split(/(\s+)/).filter(Boolean).map((word) => serializeInline([{ ...r, text: word }])).join("");
      return link && runs[i + 1]?.link !== link && !isBare(r.text, link) ? `${text} (${serializeInline([{ text: shownAddress(link) }])})` : text;
    }).join("");
  const lines = (list: List, depth: number): string[] =>
    list.items.flatMap((item, i) => [`${"\u2003".repeat(depth)}${list.ordered ? `${list.start + i}.` : "•"} ${each(item.runs)}`, ...item.lists.flatMap((l) => lines(l, depth + 1))]);
  return parse(body).flatMap((b) => (b.type === "line" ? [each(b.runs)] : lines(b, 0))).join("\n");
};
