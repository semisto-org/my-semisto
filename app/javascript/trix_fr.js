// Import par EFFET DE BORD, et le dictionnaire lu sur `window`.
//
// `import Trix from "trix"` semble naturel et casse tout : l'asset servi est un
// bundle UMD, il n'expose AUCUN export ES. Le module lève
// « The requested module 'trix' does not provide an export named 'default' », et
// comme il est importé depuis `application.js`, l'exception emporte tout le
// graphe — Stimulus et Turbo morts sur CHAQUE page. Même piège qu'un CDN
// injoignable dans le bootstrap (#328). Le bundle finit par `window.Trix = Trix`,
// c'est donc là qu'on lit.
import "trix"

// LA BARRE D'OUTILS DE TRIX PARLAIT ANGLAIS, PARTOUT.
//
// « Bold, Italic, Strikethrough, Link, Heading, Quote, Code, Bullets, Numbers,
// Decrease Level, Increase Level, Attach Files, Undo, Redo » — sur chaque
// composeur de l'app : le fil d'un commentaire ancré du plan, un document, un
// message, une note de réunion. Le dictionnaire de Trix (`Trix.config.lang`,
// 26 clés) n'était jamais traduit, et ces libellés sont du TEXTE VISIBLE, pas
// seulement des infobulles.
//
// Ça contredit la règle du projet — l'interface est en français, et le design FR
// fait foi jusqu'aux valeurs des clés i18n. Les libellés ne peuvent pas venir de
// `config/locales` : Trix construit son HTML de barre AVANT que Rails n'ait un
// mot à dire, en lisant ce dictionnaire au premier `<trix-editor>` monté. D'où ce
// module, importé juste après Trix et avant `@rails/actiontext`.
//
// Vocabulaire : celui d'un éditeur de texte français, pas la traduction mot à
// mot. « Decrease Level » n'est pas « Diminuer le niveau » mais « Réduire le
// retrait » — c'est ce que le bouton fait à une liste.
Object.assign(window.Trix.config.lang, {
  attachFiles: "Joindre des fichiers",
  bold: "Gras",
  bullets: "Liste à puces",
  byte: "octet",
  bytes: "octets",
  captionPlaceholder: "Ajouter une légende…",
  code: "Code",
  heading1: "Titre",
  indent: "Augmenter le retrait",
  italic: "Italique",
  link: "Lien",
  numbers: "Liste numérotée",
  outdent: "Réduire le retrait",
  quote: "Citation",
  redo: "Rétablir",
  remove: "Retirer",
  strike: "Barré",
  undo: "Annuler",
  unlink: "Retirer le lien",
  url: "Adresse",
  urlPlaceholder: "Saisir une adresse web…",
  GB: "Go",
  KB: "ko",
  MB: "Mo",
  PB: "Po",
  TB: "To"
})
