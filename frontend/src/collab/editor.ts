import * as Y from "yjs";
import { EditorState } from "prosemirror-state";
import { EditorView } from "prosemirror-view";
import { Schema, DOMParser, DOMSerializer } from "prosemirror-model";
import { schema as basicSchema } from "prosemirror-schema-basic";
import { addListNodes, wrapInList, splitListItem, liftListItem, sinkListItem } from "prosemirror-schema-list";
import { keymap } from "prosemirror-keymap";
import { baseKeymap, toggleMark, setBlockType, chainCommands, exitCode } from "prosemirror-commands";
import { inputRules, wrappingInputRule, textblockTypeInputRule } from "prosemirror-inputrules";
import { ySyncPlugin, yCursorPlugin, yUndoPlugin, undo, redo, prosemirrorToYXmlFragment } from "y-prosemirror";
import { CableProvider, type CollabStatus } from "./cableProvider";

export const schema = new Schema({
  nodes: addListNodes(basicSchema.spec.nodes, "paragraph block*", "block"),
  marks: basicSchema.spec.marks,
});

const FRAGMENT = "prosemirror";
const PALETTE = [ "#3B82F6", "#D97706", "#059669", "#DC2626", "#7C3AED", "#DB2777", "#0891B2", "#65A30D" ];
export const colorOf = (id: number) => PALETTE[Math.abs(Number(id) || 0) % PALETTE.length]!;

const isInList = (state: EditorState) => {
  const { $from } = state.selection;
  for (let d = $from.depth; d > 0; d--) {
    if ($from.node(d).type === schema.nodes.list_item) return true;
  }
  return false;
};

const toggleTitle = (state: EditorState, dispatch?: (tr: import("prosemirror-state").Transaction) => void) => {
  const { $from } = state.selection;
  const already = $from.parent.type === schema.nodes.heading;
  return setBlockType(already ? schema.nodes.paragraph! : schema.nodes.heading!, already ? {} : { level: 2 })(state, dispatch);
};

const toggleList = (type: import("prosemirror-model").NodeType) => (state: EditorState, dispatch?: (tr: import("prosemirror-state").Transaction) => void) => {
  if (isInList(state)) return liftListItem(schema.nodes.list_item!)(state, dispatch);
  return wrapInList(type)(state, dispatch);
};

export const commands = {
  gras: toggleMark(schema.marks.strong!),
  italique: toggleMark(schema.marks.em!),
  titre: toggleTitle,
  liste: toggleList(schema.nodes.bullet_list!),
  numerotee: toggleList(schema.nodes.ordered_list!),
};

export type Command = keyof typeof commands;

export const active = (state: EditorState, name: Command) => {
  const { from, $from, to, empty } = state.selection;
  switch (name) {
    case "gras":
    case "italique": {
      const mark = name === "gras" ? schema.marks.strong! : schema.marks.em!;
      if (empty) return Boolean(mark.isInSet(state.storedMarks || $from.marks()));
      return state.doc.rangeHasMark(from, to, mark);
    }
    case "titre":
      return $from.parent.type === schema.nodes.heading;
    case "liste":
    case "numerotee": {
      const type = name === "liste" ? schema.nodes.bullet_list! : schema.nodes.ordered_list!;
      for (let d = $from.depth; d > 0; d--) if ($from.node(d).type === type) return true;
      return false;
    }
    default:
      return false;
  }
};

const rules = inputRules({
  rules: [
    wrappingInputRule(/^\s*([-*])\s$/, schema.nodes.bullet_list!),
    wrappingInputRule(
      /^(\d+)\.\s$/,
      schema.nodes.ordered_list!,
      (m) => ({ order: +m[1]! }),
      (m, node) => node.childCount + node.attrs.order === +m[1]!,
    ),
    wrappingInputRule(/^\s*>\s$/, schema.nodes.blockquote!),
    textblockTypeInputRule(/^(#{1,3})\s$/, schema.nodes.heading!, (m) => ({ level: m[1]!.length })),
  ],
});

const keys = keymap({
  "Mod-z": undo,
  "Shift-Mod-z": redo,
  "Mod-y": redo,
  "Mod-b": commands.gras,
  "Mod-i": commands.italique,
  Enter: splitListItem(schema.nodes.list_item!),
  Tab: sinkListItem(schema.nodes.list_item!),
  "Shift-Tab": liftListItem(schema.nodes.list_item!),
  "Mod-Enter": chainCommands(exitCode, (state, dispatch) => {
    dispatch?.(state.tr.replaceSelectionWith(schema.nodes.hard_break!.create()).scrollIntoView());
    return true;
  }),
});

export const toHtml = (doc: import("prosemirror-model").Node) => {
  const container = window.document.createElement("div");
  container.appendChild(DOMSerializer.fromSchema(schema).serializeFragment(doc.content));
  return container.innerHTML;
};

export const fromHtml = (html: string) => {
  const container = window.document.createElement("div");
  container.innerHTML = html;
  return DOMParser.fromSchema(schema).parse(container);
};

export type CollabEditorHandle = {
  html: () => string;
  vide: () => boolean;
  run: (name: Command) => void;
  provider: CableProvider;
  destroy: () => void;
};

export function moveUp({
  element,
  subjectType,
  subjectId,
  user,
  onLocalChange,
  onStatus,
  onSelection,
}: {
  element: HTMLElement;
  subjectType: string;
  subjectId: number;
  user: { id: number; name: string };
  onLocalChange?: () => void;
  onStatus?: (state: CollabStatus) => void;
  onSelection?: (state: EditorState) => void;
}): CollabEditorHandle {
  const ydoc = new Y.Doc();
  const fragment = ydoc.getXmlFragment(FRAGMENT);
  const provider = new CableProvider(ydoc, { subjectType, subjectId });
  provider.awareness.setLocalStateField("user", { name: user.name, color: colorOf(user.id) });
  provider.onStatus = (state) => {
    onStatus?.(state);
    if (view && state === "readonly") view.setProps({ editable: () => false });
  };

  provider.onSeed = (html) => {
    if (fragment.length > 0) return;
    ydoc.transact(() => prosemirrorToYXmlFragment(fromHtml(html), fragment), "seed");
  };

  const state = EditorState.create({
    schema,
    plugins: [
      ySyncPlugin(fragment),
      yCursorPlugin(provider.awareness),
      yUndoPlugin(),
      rules,
      keys,
      keymap(baseKeymap),
    ],
  });

  const view = new EditorView(element, {
    state,
    editable: () => !provider.readonly,
    attributes: { class: "ProseMirror tn-collab-editor", role: "textbox", "aria-multiline": "true" },
    // `this` = the view (ProseMirror binds it). Never close over `view`:
    // ySyncPlugin dispatches during construction, before `view` exists.
    dispatchTransaction(this: EditorView, tr) {
      const fresh = this.state.apply(tr);
      this.updateState(fresh);
      onSelection?.(fresh);
    },
  });

  const onUpdate = (_update: Uint8Array, origin: unknown) => {
    if (origin === provider || origin === "seed") return;
    onLocalChange?.();
  };
  ydoc.on("update", onUpdate);

  return {
    provider,
    html: () => toHtml(view.state.doc),
    vide: () => view.state.doc.textContent.trim().length === 0,
    run(name) {
      const command = commands[name];
      if (!command) return;
      command(view.state, view.dispatch.bind(view));
      view.focus();
    },
    destroy() {
      ydoc.off("update", onUpdate);
      provider.destroy();
      view.destroy();
      ydoc.destroy();
    },
  };
}
