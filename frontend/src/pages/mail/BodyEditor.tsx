import { forwardRef, useImperativeHandle, useLayoutEffect, useRef } from "react";
import { baseKeymap, chainCommands, toggleMark } from "prosemirror-commands";
import { history, redo, undo } from "prosemirror-history";
import { inputRules, undoInputRule, wrappingInputRule } from "prosemirror-inputrules";
import { keymap } from "prosemirror-keymap";
import { Fragment, Schema, Slice, type Mark, type Node, type NodeType } from "prosemirror-model";
import { marks } from "prosemirror-schema-basic";
import { bulletList, liftListItem, orderedList, sinkListItem, splitListItem, wrapInList } from "prosemirror-schema-list";
import { EditorState, Plugin, Selection, TextSelection, type Command, type Transaction } from "prosemirror-state";
import { EditorView } from "prosemirror-view";
import { FOCUS } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import "../../styles/mail.css";
import { parse, serialize, type Block, type List, type Run } from "./markup";

// Where the text of an email is written, with bold, italic and lists. It takes and
// gives light Markdown (`markup.ts`), which is what drafts, templates and Nova hold.

const schema = new Schema({
  nodes: {
    doc: { content: "block+" },
    paragraph: { content: "text*", group: "block", parseDOM: [{ tag: "p" }], toDOM: () => ["p", 0] },
    bullet_list: { ...bulletList, content: "list_item+", group: "block" },
    ordered_list: { ...orderedList, content: "list_item+", group: "block" },
    // One line and its sub-lists; the commands pass through more (`oneLineEach`).
    list_item: { content: "paragraph block*", defining: true, parseDOM: [{ tag: "li" }], toDOM: () => ["li", 0] },
    text: {},
  },
  marks: { strong: marks.strong, em: marks.em },
});
const { paragraph, bullet_list, ordered_list, list_item } = schema.nodes as Record<"paragraph" | "bullet_list" | "ordered_list" | "list_item", NodeType>;
const isList = (node: Node) => node.type === bullet_list || node.type === ordered_list;
const strong = schema.marks.strong!;
const em = schema.marks.em!;

const line = (runs: Run[]): Node => paragraph.create(null, runs.map((r) => schema.text(r.text, [...(r.bold ? [strong.create()] : []), ...(r.italic ? [em.create()] : [])])));
const listNode = (list: List): Node => (list.ordered ? ordered_list : bullet_list).create(list.ordered ? { order: list.start } : null, list.items.map((i) => list_item.create(null, [line(i.runs), ...i.lists.map(listNode)])));
const nodesOf = (body: string): Node[] => parse(body).map((b) => (b.type === "line" ? line(b.runs) : listNode(b)));
const docOf = (body: string): Node => schema.topNodeType.create(null, nodesOf(body));

const runsOf = (node: Node): Run[] => {
  const runs: Run[] = [];
  const has = (all: readonly Mark[], type: typeof strong) => all.some((m) => m.type === type);
  node.forEach((t) => runs.push({ text: t.text ?? "", ...(has(t.marks, strong) && { bold: true as const }), ...(has(t.marks, em) && { italic: true as const }) }));
  return runs;
};
const listOf = (node: Node): List => {
  const list: List = { type: "list", ordered: node.type === ordered_list, start: Number(node.attrs.order ?? 1), items: [] };
  node.forEach((item) => list.items.push({ runs: runsOf(item.firstChild!), lists: item.children.filter(isList).map(listOf) }));
  return list;
};
const bodyOf = (doc: Node): string => serialize(doc.children.map((n): Block => (n.type === paragraph ? { type: "line", runs: runsOf(n) } : listOf(n))));

export type Format = "bold" | "italic" | "bullets" | "numbers";

/** The innermost list the caret is in. */
function listAt(state: EditorState): { node: Node; pos: number } | null {
  const { $from } = state.selection;
  for (let d = $from.depth; d > 0; d--) if (isList($from.node(d))) return { node: $from.node(d), pos: $from.before(d) };
  return null;
}

const toggleList = (type: NodeType): Command => (state, dispatch) => {
  const list = listAt(state);
  if (!list) return wrapInList(type)(state, dispatch);
  if (list.node.type === type) return liftListItem(list_item)(state, dispatch);
  dispatch?.(state.tr.setNodeMarkup(list.pos, type));
  return true;
};

const FORMATS: Record<Format, Command> = { bold: toggleMark(strong), italic: toggleMark(em), bullets: toggleList(bullet_list), numbers: toggleList(ordered_list) };

function activeIn(state: EditorState): Format[] {
  const { from, to, empty, $from } = state.selection;
  const marked = (type: typeof strong) => (empty ? !!type.isInSet(state.storedMarks ?? $from.marks()) : state.doc.rangeHasMark(from, to, type));
  const list = listAt(state)?.node.type;
  return [...(marked(strong) ? ["bold" as const] : []), ...(marked(em) ? ["italic" as const] : []), ...(list === bullet_list ? ["bullets" as const] : list === ordered_list ? ["numbers" as const] : [])];
}

/** From the first letter to the last one: the list commands act on lines, not on the whole document. */
const selectText: Command = ({ doc, tr }, dispatch) => {
  dispatch?.(tr.setSelection(TextSelection.between(Selection.atStart(doc).$from, Selection.atEnd(doc).$to)));
  return true;
};

/** At the start of an item, Backspace takes it out of its list, as word processors do. */
const leaveList: Command = (state, dispatch) => {
  const { $cursor } = state.selection as TextSelection;
  return !!$cursor && $cursor.parentOffset === 0 && $cursor.depth > 1 && liftListItem(list_item)(state, dispatch);
};

/** Two lines in one item, after a paste or a joined line, become two items. */
const oneLineEach = new Plugin({
  appendTransaction(_, __, state) {
    const cuts: number[] = [];
    state.doc.descendants((node, pos) => {
      if (node.type === list_item) node.forEach((child, offset, i) => { if (i > 0 && child.type === paragraph) cuts.push(pos + 1 + offset); });
    });
    if (!cuts.length) return null;
    const tr = state.tr;
    for (const cut of cuts.reverse()) tr.split(cut);
    return tr;
  },
});

const plugins = () => [
  history(),
  oneLineEach,
  inputRules({
    rules: [
      wrappingInputRule(/^\s*[-•*]\s$/, bullet_list),
      wrappingInputRule(/^(\d{1,3})[.)]\s$/, ordered_list, (m) => ({ order: Number(m[1]) }), (m, node) => node.childCount + Number(node.attrs.order) === Number(m[1])),
    ],
  }),
  keymap({
    "Mod-b": FORMATS.bold, "Mod-B": FORMATS.bold, "Mod-i": FORMATS.italic, "Mod-I": FORMATS.italic,
    "Mod-Shift-7": FORMATS.numbers, "Mod-Shift-8": FORMATS.bullets,
    "Mod-a": selectText,
    "Mod-z": undo, "Mod-Shift-z": redo, "Mod-Shift-Z": redo, "Mod-y": redo,
    Backspace: chainCommands(undoInputRule, leaveList),
    Enter: splitListItem(list_item),
    "Shift-Enter": chainCommands(splitListItem(list_item), baseKeymap.Enter!),
    Tab: sinkListItem(list_item),
    "Shift-Tab": liftListItem(list_item),
  }),
  keymap(baseKeymap),
];

/** The address of a link stays readable once the link is gone. */
function readableLinks(html: string): string {
  const doc = new DOMParser().parseFromString(html, "text/html");
  doc.querySelectorAll("a[href]").forEach((a) => {
    const href = a.getAttribute("href")!;
    const text = a.textContent!.trim();
    if (/^https?:/i.test(href) && text && text.replace(/\/$/, "") !== href.replace(/\/$/, "")) a.append(` (${href})`);
  });
  return doc.body.innerHTML;
}

export type BodyHandle = {
  /** The caret stays where it was, or goes to one end. */
  focus: (at?: "start" | "end") => void;
  toggle: (format: Format) => void;
  /** The text as it is, at the caret. */
  type: (text: string) => void;
  /** A whole text at the caret, always above the signature; there too when nobody has put the caret in the text. */
  insert: (body: string, signature: string) => void;
};

type Props = {
  value: string;
  onChange: (body: string) => void;
  onFormats?: (formats: Format[]) => void;
  className?: string;
  label?: string;
  labelledBy?: string;
  describedBy?: string;
  invalid?: boolean;
};

export const BodyEditor = forwardRef<BodyHandle, Props>(function BodyEditor({ value, onChange, onFormats, className = "", label, labelledBy, describedBy, invalid }, ref) {
  const place = useRef<HTMLDivElement>(null);
  const view = useRef<EditorView | null>(null);
  // What the outside knows: anything else in `value` comes from elsewhere.
  const known = useRef(value);
  const touched = useRef(false);
  const tell = useRef({ onChange, onFormats });
  tell.current = { onChange, onFormats };

  const attributes = {
    role: "textbox",
    "aria-multiline": "true",
    class: `mail-text ${className}`,
    ...(label && { "aria-label": label }),
    ...(labelledBy && { "aria-labelledby": labelledBy }),
    ...(describedBy && { "aria-describedby": describedBy }),
    ...(invalid && { "aria-invalid": "true" }),
  };
  const look = JSON.stringify(attributes);

  useLayoutEffect(() => {
    let formats = "";
    const editor = new EditorView(place.current, {
      state: EditorState.create({ doc: docOf(known.current), plugins: plugins() }),
      attributes,
      handleDOMEvents: { focus: () => { touched.current = true; return false; } },
      transformPastedHTML: readableLinks,
      clipboardTextParser: (text) => Slice.maxOpen(Fragment.from(nodesOf(text))),
      clipboardTextSerializer: (slice) => slice.content.textBetween(0, slice.content.size, "\n"),
      dispatchTransaction(tr: Transaction) {
        const before = editor.state.doc;
        editor.updateState(editor.state.apply(tr));
        if (!before.eq(editor.state.doc) && !tr.getMeta("outside")) {
          known.current = bodyOf(editor.state.doc);
          tell.current.onChange(known.current);
        }
        const now = activeIn(editor.state);
        if (now.join() !== formats) {
          formats = now.join();
          tell.current.onFormats?.(now);
        }
      },
    });
    view.current = editor;
    return () => {
      view.current = null;
      editor.destroy();
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useLayoutEffect(() => {
    view.current?.setProps({ attributes: JSON.parse(look) as Record<string, string> });
  }, [look]);

  // Changed from outside: a first name filled in, a text of Nova. Only what differs
  // is replaced, so the caret stays where it was.
  useLayoutEffect(() => {
    const editor = view.current;
    if (!editor || value === known.current) return;
    known.current = value;
    const now = editor.state.doc;
    const next = docOf(value);
    const start = now.content.findDiffStart(next.content);
    const end = now.content.findDiffEnd(next.content);
    if (start === null || !end) return;
    const overlap = Math.max(0, start - Math.min(end.a, end.b));
    editor.dispatch(editor.state.tr.replace(start, end.a + overlap, next.slice(start, end.b + overlap)).setMeta("outside", true));
  }, [value]);

  useImperativeHandle(ref, () => ({
    focus(at) {
      const editor = view.current;
      if (!editor) return;
      if (at) editor.dispatch(editor.state.tr.setSelection(at === "start" ? Selection.atStart(editor.state.doc) : Selection.atEnd(editor.state.doc)));
      editor.focus();
    },
    toggle(format) {
      const editor = view.current;
      if (!editor) return;
      FORMATS[format](editor.state, editor.dispatch, editor);
      editor.focus();
    },
    type(text) {
      const editor = view.current;
      if (!editor) return;
      editor.dispatch(editor.state.tr.insertText(text).scrollIntoView());
      editor.focus();
    },
    insert(body, signature) {
      const editor = view.current;
      if (!editor) return;
      editor.dispatch(inserted(editor.state, nodesOf(body), signature, touched.current).scrollIntoView());
      editor.focus();
    },
  }), []);

  return <div ref={place} className="contents" />;
});

function inserted(state: EditorState, blocks: Node[], signature: string, atCaret: boolean): Transaction {
  const tr = state.tr;
  // The signature is the last lines, each a paragraph; `limit` closes the block above.
  const signed = signature && bodyOf(state.doc).endsWith(signature) ? signature.split("\n").length - 1 : 0;
  let limit = state.doc.content.size;
  for (let i = 0; i < signed; i++) limit -= state.doc.child(state.doc.childCount - 1 - i).nodeSize;
  const end = Selection.near(state.doc.resolve(limit), -1).to;
  const from = atCaret ? Math.min(state.selection.from, end) : end;
  const to = atCaret ? Math.max(from, Math.min(state.selection.to, end)) : end;
  if (to > from) tr.deleteRange(from, to);
  const $at = tr.doc.resolve(tr.mapping.map(from));
  const before = $at.parent.textBetween(0, $at.parentOffset);

  // A few words go on with the line.
  if (blocks.length === 1 && blocks[0]!.type === paragraph) {
    const added = before && !/\s$/.test(before) ? Fragment.from(schema.text(" ")).append(blocks[0]!.content) : blocks[0]!.content;
    tr.insert($at.pos, added);
    return tr.setSelection(TextSelection.create(tr.doc, $at.pos + added.size));
  }
  // The rest stands apart: in place of an empty line, or one line below.
  const inList = $at.depth > 1;
  const after = $at.parent.content.cut($at.parentOffset);
  let start = $at.before(1);
  let gone = $at.after(1);
  let nodes = blocks;
  if (inList || before) {
    if (!inList && after.size) nodes = [...nodes, paragraph.create(null, after)];
    if (!inList && after.size) tr.delete($at.pos, $at.end());
    start = gone = tr.doc.resolve($at.pos).after(1);
    nodes = [paragraph.create(), ...nodes];
  } else if (after.size) gone = start;
  tr.replaceWith(start, gone, nodes);
  const size = [...nodes].slice(0, nodes.length - (!inList && before && after.size ? 1 : 0)).reduce((sum, n) => sum + n.nodeSize, 0);
  return tr.setSelection(Selection.near(tr.doc.resolve(start + size), -1));
}

const BUTTONS: { format: Format; name: string; keys: string; icon: "bold" | "italic" | "bullets" | "numbers" }[] = [
  { format: "bold", name: "Gras", keys: "B", icon: "bold" },
  { format: "italic", name: "Italique", keys: "I", icon: "italic" },
  { format: "bullets", name: "Liste à puces", keys: "Maj 8", icon: "bullets" },
  { format: "numbers", name: "Liste numérotée", keys: "Maj 7", icon: "numbers" },
];
const MOD = typeof navigator !== "undefined" && /Mac|iPhone|iPad/.test(navigator.platform) ? "⌘" : "Ctrl";

/** What one can do to the text; `look` sizes the buttons for the place they are in. */
export function FormatBar({ active, onToggle, className = "", look }: { active: Format[]; onToggle: (format: Format) => void; className?: string; look: string }) {
  return (
    <div role="group" aria-label="Mise en forme" className={`flex items-center ${className}`}>
      {BUTTONS.map(({ format, name, keys, icon }) => (
        <button
          key={format}
          type="button"
          aria-label={name}
          title={`${name} (${MOD} ${keys})`}
          aria-pressed={active.includes(format)}
          // The caret, and the phone's keyboard, stay in the text.
          onMouseDown={(e) => e.preventDefault()}
          onClick={() => onToggle(format)}
          className={`inline-flex flex-none items-center justify-center text-prune hover:bg-survol-liste aria-pressed:bg-tuile-lavande aria-pressed:text-encre ${look} ${FOCUS}`}
        >
          <Icon name={icon} size={17} />
        </button>
      ))}
    </div>
  );
}
