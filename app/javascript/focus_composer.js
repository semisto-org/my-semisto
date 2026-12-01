// #800 — donner le focus à un champ de composeur, éditeur riche compris.
//
// Écrit UNE fois pour deux appelants (le raccourci ⇧C dans `keyboard_controller`
// et la révélation d'une section dans `composer_actions_controller`), parce que
// les deux se sont cassés au même endroit et pour la même raison.
//
// Deux pièges, tous deux mesurés dans un vrai Chrome :
//
//   1. `<lexxy-editor>.focus()` NE FOCALISE RIEN. La méthode existe (Lexxy
//      0.9.31, `focus()` → `this.editor.focus(...)`), mais après l'appel
//      `document.activeElement` reste `<body>`. Il faut viser le
//      `[contenteditable]` que l'élément enveloppe — c'est là que la frappe
//      atterrit de toute façon. Vrai aussi avant promotion : l'import de Lexxy
//      est dynamique, donc l'élément est un HTMLElement nu pendant un instant.
//
//   2. Un éditeur riche n'est jamais seul dans son coin de DOM : le partiel
//      `shared/_rich_editor` pose la BARRE D'OUTILS juste avant lui, et cette
//      barre porte le champ d'insertion de lien — un `<input type=url>`, ni
//      caché ni désactivé. Un sélecteur à plat le trouve donc EN PREMIER (ordre
//      du document), et déplier « Notes » focalisait la boîte de dialogue de
//      lien au lieu de l'éditeur. Mesuré : `FIRST MATCH TAG: INPUT type=url`.
//      D'où deux passes — l'éditeur d'abord, les champs ordinaires ensuite.
//      Là où une section a un éditeur riche, « le champ du composeur » EST
//      l'éditeur ; ailleurs, c'est son premier champ visible.
//
// Les deux ratés se ressemblaient à l'écran (« ça ne fait rien »), et c'est
// précisément pour ça qu'ils vivent ici plutôt que recopiés dans deux fichiers.
export const EDITEURS_RICHES = "lexxy-editor, trix-editor"
export const CHAMPS_SIMPLES = "input:not([type=hidden]), select, textarea"

// Le champ à focaliser dans `root` : son éditeur riche s'il en a un, sinon son
// premier champ ordinaire.
export function findComposerField(root) {
  if (!root) return null

  return root.querySelector(EDITEURS_RICHES) || root.querySelector(CHAMPS_SIMPLES)
}

// Focalise `el`, en retombant sur son contenteditable si `el` refuse le focus.
// Renvoie `true` si le focus a bien atterri dedans.
export function focusComposerField(el) {
  if (!el) return false

  el.focus()
  if (el === document.activeElement || el.contains(document.activeElement)) return true

  const editable = el.querySelector("[contenteditable]")
  editable?.focus()
  return !!editable && (editable === document.activeElement || el.contains(document.activeElement))
}
