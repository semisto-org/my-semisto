// ISC-1437 — le paquet vendu de la co-édition : UN module ESM auto-contenu,
// construit par `bun build` (voir config/importmap.rb). Tout ce que
// app/javascript/collab/* importe passe par ici — une seule instance de Yjs.
export * as Y from "yjs"
export { Awareness, encodeAwarenessUpdate, applyAwarenessUpdate, removeAwarenessStates } from "y-protocols/awareness"
export { EditorState } from "prosemirror-state"
export { EditorView } from "prosemirror-view"
export { Schema, DOMParser, DOMSerializer } from "prosemirror-model"
export { schema as basicSchema } from "prosemirror-schema-basic"
export { addListNodes, wrapInList, splitListItem, liftListItem, sinkListItem } from "prosemirror-schema-list"
export { keymap } from "prosemirror-keymap"
export { baseKeymap, toggleMark, setBlockType, chainCommands, exitCode } from "prosemirror-commands"
export { inputRules, wrappingInputRule, textblockTypeInputRule } from "prosemirror-inputrules"
export { ySyncPlugin, yCursorPlugin, yUndoPlugin, undo, redo, prosemirrorToYXmlFragment } from "y-prosemirror"
