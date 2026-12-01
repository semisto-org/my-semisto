import {
  Y, EditorState, EditorView, Schema, DOMParser, DOMSerializer, basicSchema as basic,
  addListNodes, wrapInList, splitListItem, liftListItem, sinkListItem,
  keymap, baseKeymap, toggleMark, setBlockType, chainCommands, exitCode,
  inputRules, wrappingInputRule, textblockTypeInputRule,
  ySyncPlugin, yCursorPlugin, yUndoPlugin, undo, redo, prosemirrorToYXmlFragment
} from "collab-vendor"
import { CableProvider } from "collab/cable_provider"

// ISC-1437→1441 (2026-09-21) — L'ÉDITEUR CO-ÉDITÉ d'une note de point : ProseMirror
// lié à un document Yjs (`ySyncPlugin`), curseurs des autres (`yCursorPlugin`),
// annulation qui ne défait que SES frappes (`yUndoPlugin`), transport ActionCable
// (`CableProvider`). Ce module est importé en DYNAMIQUE par le contrôleur
// Stimulus `collab-note` : rien de tout ça ne pèse sur les pages sans note.
//
// Le schéma est volontairement court — paragraphes, titres, listes, citation,
// gras, italique, code, lien — parce que l'HTML produit doit rester ce
// qu'ActionText sait ranger et que `trix-content` sait afficher.
export const schema = new Schema({
  nodes: addListNodes(basic.spec.nodes, "paragraph block*", "block"),
  marks: basic.spec.marks
})

const FRAGMENT = "prosemirror" // le nom du XmlFragment dans le Y.Doc

// Une couleur stable par personne : la même dans tous les onglets, sans table.
const PALETTE = [ "#3B82F6", "#D97706", "#059669", "#DC2626", "#7C3AED", "#DB2777", "#0891B2", "#65A30D" ]
export const couleurDe = (id) => PALETTE[Math.abs(Number(id) || 0) % PALETTE.length]

const estDansListe = (state) => {
  const { $from } = state.selection
  for (let d = $from.depth; d > 0; d--) {
    if ($from.node(d).type === schema.nodes.list_item) return true
  }
  return false
}

const basculerTitre = (state, dispatch) => {
  const { $from } = state.selection
  const deja = $from.parent.type === schema.nodes.heading
  return setBlockType(deja ? schema.nodes.paragraph : schema.nodes.heading, deja ? {} : { level: 2 })(state, dispatch)
}

const basculerListe = (type) => (state, dispatch) => {
  if (estDansListe(state)) return liftListItem(schema.nodes.list_item)(state, dispatch)
  return wrapInList(type)(state, dispatch)
}

export const commandes = {
  gras: toggleMark(schema.marks.strong),
  italique: toggleMark(schema.marks.em),
  titre: basculerTitre,
  liste: basculerListe(schema.nodes.bullet_list),
  numerotee: basculerListe(schema.nodes.ordered_list)
}

// « Ce bouton est-il allumé pour la sélection courante ? »
export const actif = (state, nom) => {
  const { from, $from, to, empty } = state.selection
  switch (nom) {
    case "gras":
    case "italique": {
      const mark = nom === "gras" ? schema.marks.strong : schema.marks.em
      if (empty) return Boolean(mark.isInSet(state.storedMarks || $from.marks()))
      return state.doc.rangeHasMark(from, to, mark)
    }
    case "titre": return $from.parent.type === schema.nodes.heading
    case "liste":
    case "numerotee": {
      const type = nom === "liste" ? schema.nodes.bullet_list : schema.nodes.ordered_list
      for (let d = $from.depth; d > 0; d--) if ($from.node(d).type === type) return true
      return false
    }
    default: return false
  }
}

const regles = inputRules({
  rules: [
    wrappingInputRule(/^\s*([-*])\s$/, schema.nodes.bullet_list),
    wrappingInputRule(/^(\d+)\.\s$/, schema.nodes.ordered_list, (m) => ({ order: +m[1] }),
      (m, node) => node.childCount + node.attrs.order === +m[1]),
    wrappingInputRule(/^\s*>\s$/, schema.nodes.blockquote),
    textblockTypeInputRule(/^(#{1,3})\s$/, schema.nodes.heading, (m) => ({ level: m[1].length }))
  ]
})

const touches = keymap({
  "Mod-z": undo,
  "Shift-Mod-z": redo,
  "Mod-y": redo,
  "Mod-b": commandes.gras,
  "Mod-i": commandes.italique,
  "Enter": splitListItem(schema.nodes.list_item),
  "Tab": sinkListItem(schema.nodes.list_item),
  "Shift-Tab": liftListItem(schema.nodes.list_item),
  "Mod-Enter": chainCommands(exitCode, (state, dispatch) => {
    dispatch(state.tr.replaceSelectionWith(schema.nodes.hard_break.create()).scrollIntoView())
    return true
  })
})

export const versHtml = (doc) => {
  const conteneur = document.createElement("div")
  conteneur.appendChild(DOMSerializer.fromSchema(schema).serializeFragment(doc.content))
  return conteneur.innerHTML
}

export const depuisHtml = (html) => {
  const conteneur = document.createElement("div")
  conteneur.innerHTML = html
  return DOMParser.fromSchema(schema).parse(conteneur)
}

// Monte l'éditeur dans `element`. `user` = { id, name } pour les curseurs.
// `onLocalChange(doc)` est appelé à chaque transaction locale qui change le
// document (jamais pour ce qui arrive des autres) ; `onStatus(etat)` reçoit
// connecting · online · offline · readonly · rejected ; `onSelection(state)`
// suit la sélection pour la barre d'outils.
export function monter({ element, subjectType, subjectId, user, onLocalChange, onStatus, onSelection }) {
  const ydoc = new Y.Doc()
  const fragment = ydoc.getXmlFragment(FRAGMENT)
  const provider = new CableProvider(ydoc, { subjectType, subjectId })
  provider.awareness.setLocalStateField("user", { name: user.name, color: couleurDe(user.id) })
  provider.onStatus = (etat) => {
    onStatus?.(etat)
    if (view && etat === "readonly") view.setProps({ editable: () => false })
  }

  // ISC-1439 — le semis, quand le serveur nous l'a confié : l'HTML ActionText
  // existant devient le contenu initial du document Yjs. L'origine `seed`
  // n'est pas une frappe : elle ne déclenche pas la persistance HTML (elle
  // serait identique) mais elle PART au serveur comme toute mise à jour.
  provider.onSeed = (html) => {
    if (fragment.length > 0) return
    ydoc.transact(() => prosemirrorToYXmlFragment(depuisHtml(html), fragment), "seed")
  }

  const state = EditorState.create({
    schema,
    plugins: [
      ySyncPlugin(fragment),
      yCursorPlugin(provider.awareness),
      yUndoPlugin(),
      regles,
      touches,
      keymap(baseKeymap)
    ]
  })

  const view = new EditorView(element, {
    state,
    editable: () => !provider.readonly,
    attributes: { class: "trix-content tn-collab-editor", role: "textbox", "aria-multiline": "true" },
    // `this` = la vue (ProseMirror l'appelle liée) — jamais `view` : le plugin
    // de synchro Yjs dispatche DÈS la construction, avant que `view` existe
    // (mesuré : « Cannot access view before initialization »).
    dispatchTransaction(tr) {
      const nouveau = this.state.apply(tr)
      this.updateState(nouveau)
      onSelection?.(nouveau)
    }
  })

  // Une transaction LOCALE = une mise à jour Yjs dont l'origine n'est ni le
  // fournisseur (arrivée du réseau) ni le semis.
  const surMiseAJour = (_update, origin) => {
    if (origin === provider || origin === "seed") return
    onLocalChange?.(view.state.doc)
  }
  ydoc.on("update", surMiseAJour)

  return {
    view,
    provider,
    ydoc,
    html: () => versHtml(view.state.doc),
    vide: () => view.state.doc.textContent.trim().length === 0,
    executer(nom) {
      const commande = commandes[nom]
      if (!commande) return
      commande(view.state, view.dispatch)
      view.focus()
    },
    detruire() {
      ydoc.off("update", surMiseAJour)
      provider.destroy()
      view.destroy()
      ydoc.destroy()
    }
  }
}
