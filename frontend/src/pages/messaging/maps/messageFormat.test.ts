import { describe, expect, it } from "vitest";
import checkboxes from "./messageFormatCases.json";
import { joinPages, spokenSeats } from "./discussion";
import { formatBlocks, tokenize, type Mark, type Span } from "./messageFormat";
import type { MapMessage } from "../../../api/mapRooms";

const TAGS: Record<Mark, string> = { bold: "strong", italic: "em", strike: "s", code: "code" };
const escape = (text: string) => text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

// Neighbouring spans that share a mark are one element, as Terranova writes them.
function inline(spans: Span[], depth = 0): string {
  let html = "";
  for (let i = 0; i < spans.length; ) {
    const mark = spans[i]!.marks[depth];
    if (!mark) html += escape(spans[i++]!.text).replace(/\n/g, "<br>");
    else {
      let end = i + 1;
      while (spans[end]?.marks[depth] === mark) end++;
      html += `<${TAGS[mark]}>${inline(spans.slice(i, end), depth + 1)}</${TAGS[mark]}>`;
      i = end;
    }
  }
  return html;
}

const toHtml = (body: string) =>
  formatBlocks(body)
    .map((b) => {
      if (b.kind === "text") return `<p>${inline(b.spans)}</p>`;
      if (b.kind === "quote") return `<blockquote>${inline(b.spans)}</blockquote>`;
      const items = b.items.map((item) => `<li>${inline(item)}</li>`).join("");
      return b.kind === "bullets" ? `<ul>${items}</ul>` : `<ol${b.start === 1 ? "" : ` start="${b.start}"`}>${items}</ol>`;
    })
    .join("");

describe("A message written in Terranova", () => {
  // The same cases as in Terranova's own tests.
  it.each(checkboxes)("is laid out as over there: $body", ({ body, html }) => {
    expect(toHtml(body)).toBe(html);
  });

  it("finds people, elements of the map and links, and nothing inside a word", () => {
    const pond = { name: "Mare du bas", url: "https://terranova.exemple.org/maps/1?feature=3" };
    expect(tokenize("@Lou Demo, vois #Mare du bas (https://exemple.org/plan). lou@Lou", ["Lou Demo", "Lou"], [pond])).toEqual([
      { kind: "mention", value: "@Lou Demo" },
      { kind: "text", value: ", vois " },
      { kind: "element", value: "#Mare du bas", url: pond.url },
      { kind: "text", value: " (" },
      { kind: "link", value: "https://exemple.org/plan" },
      { kind: "text", value: "). lou@Lou" },
    ]);
  });
});

const message = (id: number, o: Partial<MapMessage> = {}): MapMessage => ({
  id, parent_id: null, deleted: false, body: `n° ${id}`, author: { id: 2, name: "Lou Demo" }, mine: false, client: false, by_email: false, can_edit: false, can_delete: false, created_at: new Date(Date.UTC(2026, 11, 1, 0, id)).toISOString(),
  edited: false, mentions: [], elements: [], location: null, applause: { count: 0, mine: false, names: [] }, voice: null, photo: null, document: null, to_check_on_site: null, ...o,
});
const ids = (messages: MapMessage[]) => messages.map((m) => m.id);

describe("joinPages", () => {
  it("keeps the older pages, drops what was removed, and places late answers", () => {
    const known = [message(1), message(5), message(6), message(7, { parent_id: 5 })];
    expect(ids(joinPages(known, [message(5), message(8)], true))).toEqual([1, 5, 8]);
    expect(ids(joinPages(known, [message(5), message(6), message(9, { parent_id: 5 })], true))).toEqual([1, 5, 6, 9]);
  });

  it("starts over when more came in than a page holds", () => {
    expect(ids(joinPages([message(1), message(2)], [message(80), message(81)], true))).toEqual([80, 81]);
  });

  it("empties with the discussion", () => {
    expect(joinPages([message(1)], [], false)).toEqual([]);
  });
});

it("numbers the last nine places, called after their element", () => {
  const seats = spokenSeats(Array.from({ length: 11 }, (_, i) => message(i + 1, { location: [4.9, 50.3], elements: i === 10 ? [{ id: 1, name: "Haie de saules", url: "#" }] : [] })));
  expect(seats.map((p) => [p.number, p.messageId])).toEqual([[1, 3], [2, 4], [3, 5], [4, 6], [5, 7], [6, 8], [7, 9], [8, 10], [9, 11]]);
  expect(seats[8]!.label).toBe("Haie de saules");
  expect(seats[0]!.label).toBe("n° 3");
});
