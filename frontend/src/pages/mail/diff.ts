// What changed between two texts, word by word.

export type Piece = { text: string; kind: "same" | "added" | "removed" };

/** Beyond this, comparing would freeze the screen: the middle shows as replaced. */
const CELLS_MAX = 4_000_000;

export function compare(before: string, after: string): Piece[] {
  const a = before.split(/(\s+)/).filter(Boolean);
  const b = after.split(/(\s+)/).filter(Boolean);
  let start = 0;
  while (start < a.length && start < b.length && a[start] === b[start]) start++;
  let end = 0;
  while (end < a.length - start && end < b.length - start && a[a.length - 1 - end] === b[b.length - 1 - end]) end++;
  const pieces: Piece[] = [];
  const add = (kind: Piece["kind"], text: string) => {
    const last = pieces.at(-1);
    if (!text) return;
    if (last?.kind === kind) last.text += text;
    else pieces.push({ kind, text });
  };
  add("same", a.slice(0, start).join(""));
  middle(a.slice(start, a.length - end), b.slice(start, b.length - end), add);
  add("same", a.slice(a.length - end).join(""));
  return pieces;
}

// The longest common run of words, by the usual table.
function middle(a: string[], b: string[], add: (kind: Piece["kind"], text: string) => void) {
  if (a.length * b.length > CELLS_MAX) {
    add("removed", a.join(""));
    add("added", b.join(""));
    return;
  }
  const wide = b.length + 1;
  const common = new Uint32Array((a.length + 1) * wide);
  for (let i = a.length - 1; i >= 0; i--) {
    for (let j = b.length - 1; j >= 0; j--) {
      common[i * wide + j] = a[i] === b[j] ? common[(i + 1) * wide + j + 1]! + 1 : Math.max(common[(i + 1) * wide + j]!, common[i * wide + j + 1]!);
    }
  }
  let i = 0;
  let j = 0;
  // Words replaced in a row read as one change: what went, then what came.
  let gone = "";
  let come = "";
  const flush = () => {
    add("removed", gone);
    add("added", come);
    gone = come = "";
  };
  while (i < a.length || j < b.length) {
    if (i < a.length && j < b.length && a[i] === b[j]) {
      const blank = !a[i]!.trim();
      const next = i + 1 < a.length && j + 1 < b.length && a[i + 1] === b[j + 1];
      // A space alone between two changes belongs to them.
      if (blank && (gone || come) && !next) {
        gone += a[i];
        come += b[j];
      } else {
        flush();
        add("same", a[i]!);
      }
      i++;
      j++;
    } else if (j >= b.length || (i < a.length && common[(i + 1) * wide + j]! >= common[i * wide + j + 1]!)) gone += a[i++];
    else come += b[j++];
  }
  flush();
}
