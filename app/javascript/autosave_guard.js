// #1169 — LE GARDE-FOU PARTAGÉ DES SAUVEGARDES AUTOMATIQUES.
//
// « Une sauvegarde de fond ne vide jamais rien » — règle générale consignée
// dans l'ISA le 2026-09-09, née d'un incident vécu : Michael a perdu des notes
// écrites avant une réunion.
//
// LE MÉCANISME, pour qu'on n'ait plus à le redécouvrir. Turbo prend un CLONE DE
// CACHE de la page avant chaque visite. Ce clone déclenche `disconnect()` sur
// les contrôleurs Stimulus qu'il porte — et sur le clone, `<lexxy-editor>` est
// un custom element qui n'a PAS été promu : sa `value` est une chaîne vide qui
// ne veut RIEN dire. Un `#flush()` posé dans `disconnect()` envoie alors un
// corps vide, et le serveur écrase la note. Le même piège guette au premier
// rendu (l'élément entre dans le DOM avant d'être hydraté) et à `beforeunload`.
//
// Vider est un geste HUMAIN EXPLICITE : il passe par une frappe, donc par un
// `lexxy:change`, donc par `touched`, et il s'enregistre par la sauvegarde
// débattue qui suit — jamais par celle qui part en fermant l'onglet.
//
// Ce module est écrit pour être partagé. `meeting_notes_controller.js` et
// `notes_pad_controller.js` portent encore le patron sans garde (c'est l'objet
// de l'issue #1173) ; quand elle atterrira, c'est ICI qu'elle doit venir
// plutôt que d'écrire un quatrième garde-fou.

// La valeur de l'éditeur riche d'un sous-arbre, ou `null` quand il n'y a rien
// à lire — pas d'éditeur, ou un éditeur non hydraté. `null` n'est PAS la
// chaîne vide : c'est toute la différence entre « l'utilisateur a effacé » et
// « l'élément n'est pas prêt ».
export function valeurDeLEditeur(root) {
  const editor = root.querySelector("lexxy-editor")
  if (!editor) return null

  const value = editor.value
  return typeof value === "string" ? value : null
}

// « Ce HTML ne dit rien » — `<div><br></div>` est du vide habillé, et c'est
// exactement ce qu'un éditeur rendu puis vidé produit.
export function estVide(html) {
  return String(html)
    .replace(/<[^>]*>/g, " ")
    .replace(/&nbsp;/g, " ")
    .replace(/\s+/g, "")
    .length === 0
}

// LA question, posée avant chaque envoi : « est-ce que j'ai le droit d'écrire
// ça ? ». Deux refus, un seul principe.
//   • `background` — la sauvegarde part de `disconnect()` / `beforeunload` :
//     elle n'a le droit d'écrire QUE du contenu. Jamais de vide.
//   • `!touched` — personne n'a tapé et le champ se lit vide : c'est l'éditeur
//     qui n'est pas prêt, pas un texte effacé.
export function refuserDeVider({ value, background = false, touched = false }) {
  if (!estVide(value)) return false

  return background || !touched
}
