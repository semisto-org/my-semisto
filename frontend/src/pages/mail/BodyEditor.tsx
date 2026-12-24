import { forwardRef, useImperativeHandle, useLayoutEffect, useRef, type RefObject } from "react";
import { baseKeymap, chainCommands, toggleMark } from "prosemirror-commands";
import { history, redo, undo } from "prosemirror-history";
import { inputRules, undoInputRule, wrappingInputRule } from "prosemirror-inputrules";
import { keymap } from "prosemirror-keymap";
import { Fragment, Schema, Slice, type Mark, type Node, type NodeType } from "prosemirror-model";
import { marks } from "prosemirror-schema-basic";
import { bulletList, liftListItem, orderedList, sinkListItem, splitListItem, wrapInList } from "prosemirror-schema-list";
import { EditorState, NodeSelection, Plugin, Selection, TextSelection, type Command, type Transaction } from "prosemirror-state";
import { Decoration, DecorationSet, EditorView } from "prosemirror-view";
import { FOCUS } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import "../../styles/mail.css";
import { LinkButton } from "./LinkButton";
import { ADDRESS, isBare, linkTo, parse, serialize, type Block, type List, type Picture, type Run } from "./markup";
import { pastedFiles } from "./pictures";

// Where the text of an email is written, with bold, italic, links, lists and pictures. It takes and
// gives light Markdown (`markup.ts`), which is what drafts, templates and Nova hold.

const schema = new Schema({
  nodes: {
    doc: { content: "block+" },
    paragraph: { content: "inline*", group: "block", parseDOM: [{ tag: "p" }], toDOM: () => ["p", 0] },
    bullet_list: { ...bulletList, content: "list_item+", group: "block" },
    ordered_list: { ...orderedList, content: "list_item+", group: "block" },
    // One line and its sub-lists; the commands pass through more (`oneLineEach`).
    list_item: { content: "paragraph block*", defining: true, parseDOM: [{ tag: "li" }], toDOM: () => ["li", 0] },
    // One of the files of the email, by its name.
    picture: {
      inline: true,
      group: "inline",
      draggable: true,
      attrs: { name: {}, width: { default: null } },
      parseDOM: [{ tag: "img[data-picture]", getAttrs: (img) => ({ name: img.getAttribute("data-picture"), width: Number(img.getAttribute("width")) || null }) }],
      toDOM: ({ attrs }) => ["img", { "data-picture": attrs.name as string, width: attrs.width as number | null, alt: attrs.name as string }],
      leafText: () => "\ufffc",
    },
    text: { group: "inline" },
  },
  marks: {
    // Outside the others, as `markup.ts` writes it; what is typed after a link is not in it.
    link: {
      attrs: { href: {} },
      inclusive: false,
      parseDOM: [{ tag: "a[href]", getAttrs: (a) => {
        const href = linkTo(a.getAttribute("href") ?? "");
        return href && !isBare(a.textContent ?? "", href) ? { href } : false;
      } }],
      toDOM: (mark) => ["a", { href: mark.attrs.href as string, title: mark.attrs.href as string }, 0],
    },
    strong: marks.strong,
    em: marks.em,
  },
});
const { paragraph, bullet_list, ordered_list, list_item, picture } = schema.nodes as Record<"paragraph" | "bullet_list" | "ordered_list" | "list_item" | "picture", NodeType>;
const isList = (node: Node) => node.type === bullet_list || node.type === ordered_list;
const strong = schema.marks.strong!;
const em = schema.marks.em!;
const link = schema.marks.link!;
const hrefIn = (all: readonly Mark[]) => link.isInSet(all)?.attrs.href as string | undefined;

const line = (runs: Run[]): Node => paragraph.create(null, runs.map((r) => r.picture ? picture.create(r.picture) : schema.text(r.text, [...(r.link ? [link.create({ href: r.link })] : []), ...(r.bold ? [strong.create()] : []), ...(r.italic ? [em.create()] : [])])));
const listNode = (list: List): Node => (list.ordered ? ordered_list : bullet_list).create(list.ordered ? { order: list.start } : null, list.items.map((i) => list_item.create(null, [line(i.runs), ...i.lists.map(listNode)])));
const nodesOf = (body: string): Node[] => parse(body).map((b) => (b.type === "line" ? line(b.runs) : listNode(b)));
const docOf = (body: string): Node => schema.topNodeType.create(null, nodesOf(body));

const runsOf = (node: Node): Run[] => {
  const runs: Run[] = [];
  const has = (all: readonly Mark[], type: typeof strong) => all.some((m) => m.type === type);
  node.forEach((t) => {
    if (t.type === picture) return void runs.push({ text: "", picture: t.attrs as Picture });
    const href = hrefIn(t.marks);
    runs.push({ text: t.text ?? "", ...(has(t.marks, strong) && { bold: true as const }), ...(has(t.marks, em) && { italic: true as const }), ...(href && { link: href }) });
  });
  return runs;
};
const listOf = (node: Node): List => {
  const list: List = { type: "list", ordered: node.type === ordered_list, start: Number(node.attrs.order ?? 1), items: [] };
  node.forEach((item) => list.items.push({ runs: runsOf(item.firstChild!), lists: item.children.filter(isList).map(listOf) }));
  return list;
};
const bodyOf = (doc: Node): string => serialize(doc.children.map((n): Block => (n.type === paragraph ? { type: "line", runs: runsOf(n) } : listOf(n))));

export type Format = "bold" | "italic" | "bullets" | "numbers";

/** Where the caret or the selection is: what can be bold, or a link. */
export type Here = { formats: Format[]; link: string | null };
export const NOWHERE: Here = { formats: [], link: null };

/** The link that the caret or the whole selection is in. */
function linkAt({ selection: { $from, $to } }: EditorState): { from: number; to: number; href: string } | null {
  if (!$from.sameParent($to)) return null;
  let found: { from: number; to: number; href: string } | null = null;
  let last: { from: number; to: number; href: string } | null = null;
  $from.parent.forEach((node, offset) => {
    const from = $from.start() + offset;
    const href = hrefIn(node.marks);
    if (!href) last = null;
    else if (last?.href === href) last.to = from + node.nodeSize;
    else last = { from, to: from + node.nodeSize, href };
    if (last && last.from <= $from.pos && last.to >= $to.pos) found = last;
  });
  return found;
}

/** null when a picture stands among the words. */
const textIn = (doc: Node, from: number, to: number) => { const text = doc.textBetween(from, to); return text.includes("\ufffc") ? null : text; };

/** What a link would be made of: the link one is in, or the words selected, without the spaces around them. */
function linkable(state: EditorState): { from: number; to: number; text: string | null; href: string | null } {
  const at = linkAt(state);
  const { from, to, $from, $to } = state.selection;
  if (at) return { ...at, text: textIn(state.doc, at.from, at.to) };
  // Beside a picture, not in its place.
  if (state.selection instanceof NodeSelection) return { from: to, to, text: "", href: null };
  if (!$from.sameParent($to)) return { from, to, text: null, href: null };
  const text = textIn(state.doc, from, to);
  if (text === null) return { from, to, text, href: null };
  const before = text.length - text.trimStart().length;
  return text.trim() ? { from: from + before, to: from + before + text.trim().length, text: text.trim(), href: null } : { from, to, text, href: null };
}

/** Without the pictures that are not files of this email: a text copied from another one. */
const known = (content: Fragment, has: (name: string) => boolean): Fragment => {
  const kept: Node[] = [];
  content.forEach((n) => { if (n.type !== picture || has(n.attrs.name as string)) kept.push(n.isLeaf ? n : n.copy(known(n.content, has))); });
  return Fragment.from(kept);
};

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

/** An address one has only typed is a link when the email arrives: it looks like one here too. */
const addresses = new Plugin({
  props: {
    decorations({ doc }) {
      const found: Decoration[] = [];
      doc.descendants((node, pos) => {
        if (node.isText && !hrefIn(node.marks)) for (const m of node.text!.matchAll(ADDRESS)) found.push(Decoration.inline(pos + m.index, pos + m.index + m[0].length, { class: "mail-address" }));
      });
      return DecorationSet.create(doc, found);
    },
  },
});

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
  addresses,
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

export type BodyHandle = {
  /** The caret stays where it was, or goes to one end. */
  focus: (at?: "start" | "end") => void;
  toggle: (format: Format) => void;
  /** The link one is in, or what one would make a link of. `text` is null when it covers several lines. */
  link: () => { text: string | null; href: string | null };
  /** Those words lead to this address, or nowhere any more. */
  setLink: (href: string | null, text?: string) => void;
  /** The text as it is, at the caret. */
  type: (text: string) => void;
  /** A whole text at the caret, always above the signature; there too when nobody has put the caret in the text. */
  insert: (body: string, signature: string) => void;
  /** Pictures at the caret, each on its own line, above the signature too. */
  place: (pictures: Picture[], signature: string) => void;
};

/** Where the email has files: what it shows, and what one pastes. */
export type Files = { urlOf: (name: string) => string | undefined; onPaste: (files: File[]) => void };

type Props = {
  value: string;
  onChange: (body: string) => void;
  onHere?: (here: Here) => void;
  /** Ctrl+K, or ⌘ K. */
  onLink?: () => void;
  files?: Files;
  className?: string;
  label?: string;
  labelledBy?: string;
  describedBy?: string;
  invalid?: boolean;
};

export const BodyEditor = forwardRef<BodyHandle, Props>(function BodyEditor({ value, onChange, onHere, onLink, files, className = "", label, labelledBy, describedBy, invalid }, ref) {
  const place = useRef<HTMLDivElement>(null);
  const view = useRef<EditorView | null>(null);
  // What the outside knows: anything else in `value` comes from elsewhere.
  const current = useRef(value);
  const touched = useRef(false);
  const tell = useRef({ onChange, onHere, onLink, files });
  tell.current = { onChange, onHere, onLink, files };
  const urlOf = (name: string) => tell.current.files?.urlOf(name);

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
    let here = "";
    const editor = new EditorView(place.current, {
      state: EditorState.create({ doc: docOf(current.current), plugins: plugins() }),
      attributes,
      handleDOMEvents: { focus: () => { touched.current = true; return false; } },
      handleKeyDown(_, e) {
        if (!(e.metaKey || e.ctrlKey) || e.key.toLowerCase() !== "k" || !tell.current.onLink) return false;
        tell.current.onLink();
        return true;
      },
      nodeViews: { picture: (node, view, at) => pictureView(node, view, at, urlOf) },
      transformPasted: (slice) => new Slice(known(slice.content, (name) => !!urlOf(name)), slice.openStart, slice.openEnd),
      // An address pasted over a few words makes them a link.
      handlePaste(_, e) {
        const files = tell.current.files ? pastedFiles(e.clipboardData) : [];
        if (files.length) {
          tell.current.files!.onPaste(files);
          return true;
        }
        const { from, to, text } = linkable(editor.state);
        const pasted = e.clipboardData?.getData("text/plain").trim() ?? "";
        const href = /^https?:\/\/\S+$/i.test(pasted) ? linkTo(pasted) : null;
        if (editor.state.selection.empty || !href || !text?.trim() || linkTo(text)) return false;
        editor.dispatch(editor.state.tr.addMark(from, to, link.create({ href })));
        return true;
      },
      clipboardTextParser: (text) => Slice.maxOpen(Fragment.from(nodesOf(text))),
      clipboardTextSerializer: (slice) => slice.content.textBetween(0, slice.content.size, "\n"),
      dispatchTransaction(tr: Transaction) {
        const before = editor.state.doc;
        editor.updateState(editor.state.apply(tr));
        if (!before.eq(editor.state.doc) && !tr.getMeta("outside")) {
          current.current = bodyOf(editor.state.doc);
          tell.current.onChange(current.current);
        }
        const now: Here = { formats: activeIn(editor.state), link: linkAt(editor.state)?.href ?? null };
        if (JSON.stringify(now) !== here) {
          here = JSON.stringify(now);
          tell.current.onHere?.(now);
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

  // Another version of the text may give the same name to another picture.
  useLayoutEffect(() => {
    place.current?.querySelectorAll<HTMLImageElement>("img[data-picture]").forEach((img) => {
      const url = files?.urlOf(img.dataset.picture!);
      if (url && img.getAttribute("src") !== url) img.src = url;
    });
  });

  // Changed from outside: a first name filled in, a text of Nova. Only what differs
  // is replaced, so the caret stays where it was.
  useLayoutEffect(() => {
    const editor = view.current;
    if (!editor || value === current.current) return;
    current.current = value;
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
    link() {
      const editor = view.current;
      if (!editor) return { text: "", href: null };
      const { text, href } = linkable(editor.state);
      return { text, href };
    },
    setLink(href, text) {
      const editor = view.current;
      if (!editor) return;
      const { doc, tr } = editor.state;
      const { from, to, text: before } = linkable(editor.state);
      let end = to;
      if (text !== undefined && text !== before) {
        const inside = doc.resolve(from < to ? from + 1 : from).marks();
        tr.replaceWith(from, to, schema.text(text, link.removeFromSet(inside)));
        end = from + text.length;
      }
      tr.removeMark(from, end, link);
      if (href && !isBare(tr.doc.textBetween(from, end), href)) tr.addMark(from, end, link.create({ href }));
      if (from !== end) tr.setSelection(TextSelection.create(tr.doc, end));
      editor.dispatch(tr.removeStoredMark(link).scrollIntoView());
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
    place(pictures, signature) {
      const editor = view.current;
      if (!editor) return;
      // The caret waits below them.
      const lines = [...pictures.map((p) => paragraph.create(null, picture.create(p))), paragraph.create()];
      editor.dispatch(inserted(editor.state, lines, signature, touched.current).scrollIntoView());
      touched.current = true;
      editor.focus();
    },
  }), []);

  return <div ref={place} className="contents" />;
});

/** The picture, and the way to take it out without a keyboard. */
function pictureView(node: Node, view: EditorView, at: () => number | undefined, urlOf: (name: string) => string | undefined) {
  const { name, width } = node.attrs as Picture;
  const dom = document.createElement("span");
  dom.className = "mail-picture";
  const img = document.createElement("img");
  img.dataset.picture = img.alt = name;
  if (width) img.style.setProperty("--width", `${width}px`);
  img.src = urlOf(name) ?? "";
  const remove = document.createElement("button");
  remove.type = "button";
  remove.setAttribute("aria-label", `Retirer ${name}`);
  remove.dataset.hint = "Retirer l'image";
  remove.innerHTML = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M6 6l12 12M18 6 6 18"/></svg>';
  remove.addEventListener("click", () => {
    const from = at();
    if (from !== undefined) view.dispatch(view.state.tr.delete(from, from + 1));
    view.focus();
  });
  dom.append(img, remove);
  return { dom, stopEvent: (e: Event) => remove.contains(e.target as HTMLElement) };
}

function inserted(state: EditorState, blocks: Node[], signature: string, atCaret: boolean): Transaction {
  const tr = state.tr;
  // The signature is the last blocks, after an empty line; `limit` closes the block above.
  const signed = signature && bodyOf(state.doc).endsWith(signature) ? nodesOf(signature).length - 1 : 0;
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

type BarProps = {
  editor: RefObject<BodyHandle | null>;
  here: Here;
  /** Opens the link panel, for the keyboard. */
  asking: RefObject<(() => void) | null>;
  className?: string;
  /** Sizes the buttons for the place they are in. */
  look: string;
  /** Where nothing can open above it. */
  boxed?: boolean;
  /** Where the email has files. */
  onPicture?: () => void;
};

/** What one can do to the text. */
export function FormatBar({ editor, here, asking, className = "", look, boxed, onPicture }: BarProps) {
  const button = `inline-flex flex-none items-center justify-center text-prune hover:bg-survol-liste ${look}`;
  return (
    <div role="group" aria-label="Mise en forme" className={`flex items-center ${className}`}>
      {BUTTONS.map(({ format, name, keys, icon }) => (
        <button
          key={format}
          type="button"
          aria-label={name}
          data-hint={`${name} (${MOD} ${keys})`}
          aria-pressed={here.formats.includes(format)}
          // The caret, and the phone's keyboard, stay in the text.
          onMouseDown={(e) => e.preventDefault()}
          onClick={() => editor.current?.toggle(format)}
          className={`${button} aria-pressed:bg-tuile-lavande aria-pressed:text-encre ${FOCUS}`}
        >
          <Icon name={icon} size={17} />
        </button>
      ))}
      {onPicture && (
        <button type="button" aria-label="Image dans le texte" data-hint="Image dans le texte" onClick={onPicture} className={`${button} ${FOCUS}`}>
          <Icon name="image" size={17} />
        </button>
      )}
      <LinkButton editor={editor} link={here.link} asking={asking} keys={`${MOD} K`} className={button} boxed={boxed} />
    </div>
  );
}
