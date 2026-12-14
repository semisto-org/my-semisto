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
export const couleurDe = (id: number) => PALETTE[Math.abs(Number(id) || 0) % PALETTE.length]!;

const estDansListe = (state: EditorState) => {
  const { $from } = state.selection;
  for (let d = $from.depth; d > 0; d--) {
    if ($from.node(d).type === schema.nodes.list_item) return true;
  }
  return false;
};

const basculerTitre = (state: EditorState, dispatch?: (tr: import("prosemirror-state").Transaction) => void) => {
  const { $from } = state.selection;
  const deja = $from.parent.type === schema.nodes.heading;
  return setBlockType(deja ? schema.nodes.paragraph! : schema.nodes.heading!, deja ? {} : { level: 2 })(state, dispatch);
};

const basculerListe = (type: import("prosemirror-model").NodeType) => (state: EditorState, dispatch?: (tr: import("prosemirror-state").Transaction) => void) => {
  if (estDansListe(state)) return liftListItem(schema.nodes.list_item!)(state, dispatch);
  return wrapInList(type)(state, dispatch);
};

export const commandes = {
  gras: toggleMark(schema.marks.strong!),
  italique: toggleMark(schema.marks.em!),
  titre: basculerTitre,
  liste: basculerListe(schema.nodes.bullet_list!),
  numerotee: basculerListe(schema.nodes.ordered_list!),
};

export type Commande = keyof typeof commandes;

export const actif = (state: EditorState, nom: Commande) => {
  const { from, $from, to, empty } = state.selection;
  switch (nom) {
    case "gras":
    case "italique": {
      const mark = nom === "gras" ? schema.marks.strong! : schema.marks.em!;
      if (empty) return Boolean(mark.isInSet(state.storedMarks || $from.marks()));
      return state.doc.rangeHasMark(from, to, mark);
    }
    case "titre":
      return $from.parent.type === schema.nodes.heading;
    case "liste":
    case "numerotee": {
      const type = nom === "liste" ? schema.nodes.bullet_list! : schema.nodes.ordered_list!;
      for (let d = $from.depth; d > 0; d--) if ($from.node(d).type === type) return true;
      return false;
    }
    default:
      return false;
  }
};

const regles = inputRules({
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

const touches = keymap({
  "Mod-z": undo,
  "Shift-Mod-z": redo,
  "Mod-y": redo,
  "Mod-b": commandes.gras,
  "Mod-i": commandes.italique,
  Enter: splitListItem(schema.nodes.list_item!),
  Tab: sinkListItem(schema.nodes.list_item!),
  "Shift-Tab": liftListItem(schema.nodes.list_item!),
  "Mod-Enter": chainCommands(exitCode, (state, dispatch) => {
    dispatch?.(state.tr.replaceSelectionWith(schema.nodes.hard_break!.create()).scrollIntoView());
    return true;
  }),
});

export const versHtml = (doc: import("prosemirror-model").Node) => {
  const conteneur = window.document.createElement("div");
  conteneur.appendChild(DOMSerializer.fromSchema(schema).serializeFragment(doc.content));
  return conteneur.innerHTML;
};

export const depuisHtml = (html: string) => {
  const conteneur = window.document.createElement("div");
  conteneur.innerHTML = html;
  return DOMParser.fromSchema(schema).parse(conteneur);
};

export type EditeurCollabHandle = {
  html: () => string;
  vide: () => boolean;
  executer: (nom: Commande) => void;
  provider: CableProvider;
  detruire: () => void;
};

export function monter({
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
  onStatus?: (etat: CollabStatus) => void;
  onSelection?: (state: EditorState) => void;
}): EditeurCollabHandle {
  const ydoc = new Y.Doc();
  const fragment = ydoc.getXmlFragment(FRAGMENT);
  const provider = new CableProvider(ydoc, { subjectType, subjectId });
  provider.awareness.setLocalStateField("user", { name: user.name, color: couleurDe(user.id) });
  provider.onStatus = (etat) => {
    onStatus?.(etat);
    if (view && etat === "readonly") view.setProps({ editable: () => false });
  };

  provider.onSeed = (html) => {
    if (fragment.length > 0) return;
    ydoc.transact(() => prosemirrorToYXmlFragment(depuisHtml(html), fragment), "seed");
  };

  const state = EditorState.create({
    schema,
    plugins: [
      ySyncPlugin(fragment),
      yCursorPlugin(provider.awareness),
      yUndoPlugin(),
      regles,
      touches,
      keymap(baseKeymap),
    ],
  });

  const view = new EditorView(element, {
    state,
    editable: () => !provider.readonly,
    attributes: { class: "ProseMirror tn-collab-editor", role: "textbox", "aria-multiline": "true" },
    // `this` = the view (ProseMirror binds it) — never close over `view`:
    // ySyncPlugin dispatches during construction, before `view` exists.
    dispatchTransaction(this: EditorView, tr) {
      const nouveau = this.state.apply(tr);
      this.updateState(nouveau);
      onSelection?.(nouveau);
    },
  });

  const surMiseAJour = (_update: Uint8Array, origin: unknown) => {
    if (origin === provider || origin === "seed") return;
    onLocalChange?.();
  };
  ydoc.on("update", surMiseAJour);

  return {
    provider,
    html: () => versHtml(view.state.doc),
    vide: () => view.state.doc.textContent.trim().length === 0,
    executer(nom) {
      const commande = commandes[nom];
      if (!commande) return;
      commande(view.state, view.dispatch.bind(view));
      view.focus();
    },
    detruire() {
      ydoc.off("update", surMiseAJour);
      provider.destroy();
      view.destroy();
      ydoc.destroy();
    },
  };
}
