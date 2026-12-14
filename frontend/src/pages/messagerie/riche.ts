// Le HTML de l'éditeur de la Messagerie : ce qu'il sait relire (brouillons de la
// v1, collages, message à modifier) et ce qu'il envoie. Le serveur reste le seul
// juge (ActionText assainit au rendu) ; ceci garde l'éditeur propre et sûr.

const BALISES = new Set(["P", "BR", "DIV", "STRONG", "B", "EM", "I", "S", "U", "DEL", "STRIKE", "A", "BLOCKQUOTE", "PRE", "CODE", "UL", "OL", "LI", "H1", "H2", "H3", "H4", "H5", "H6", "SUP", "SUB", "HR"]);
// Ce qui part avec son contenu, jamais déballé.
const JETES = new Set(["SCRIPT", "STYLE", "IFRAME", "OBJECT", "EMBED", "TEMPLATE", "NOSCRIPT", "SVG", "MATH", "HEAD", "TITLE", "META", "LINK"]);

// Une pièce jointe (`<action-text-attachment>`), telle que ActionText la stocke :
// elle traverse l'éditeur comme un bloc atomique, quelle que soit sa nature.
//  · `sgid` : une pièce déjà jointe (fichier, image, note vocale, ou un fichier devenu
//    introuvable) : tout ce que le serveur en dit (type, nom, légende, présentation)
//    ressort tel quel ;
//  · `signed-id` : un fichier neuf, envoyé par envoi direct, que le serveur joint à
//    l'enregistrement ;
//  · un contenu d'une autre nature de l'éditeur v1 (`content-type` en
//    `application/vnd.actiontext.…`, son `content` : un filet horizontal…) ;
//  · une image distante (`url` web ou du stockage, `content-type` d'image).
// Le serveur reste le juge : il ne garde que ce que le corps portait déjà (un sgid ou un
// contenu étranger ne s'attache jamais). Aucun HTML ne se glisse ailleurs que dans
// `content`, un attribut que le navigateur n'interprète pas.
export const PIECE = "ACTION-TEXT-ATTACHMENT";
const ATTRIBUTS_PIECE = ["sgid", "signed-id", "content-type", "filename", "filesize", "width", "height", "previewable", "presentation", "caption", "url"];
export const TYPE_CONTENU = /^application\/vnd\.actiontext\./i;
const urlSure = (url: string) => /^(https?:\/\/|\/rails\/active_storage\/)/i.test(url.trim());

// Un bloc gardé (`<bloc-garde cle genre>`) : une vidéo, un cadre intégré, un bloc dépliable…
// que l'éditeur ne sait pas éditer. Le serveur ne rend jamais ces balises à l'éditeur : il
// les remplace par ce jeton opaque (`BlocsGardes`), et ne le reprend que s'il désigne un
// bloc DÉJÀ stocké dans ce corps. Ici seul un jeton de forme valide survit, sans contenu.
export const BLOC_GARDE = "BLOC-GARDE";
export const GENRES_BLOC: Record<string, string> = {
  video: "Vidéo",
  audio: "Son",
  media: "Média",
  cadre: "Cadre intégré",
  objet: "Objet intégré",
  depliable: "Bloc dépliable",
  definitions: "Liste de définitions",
};
const CLE_BLOC = /^bloc:[0-9a-f]{64}$/;

function nettoyerBloc(el: Element, doc: Document): Node[] {
  const cle = el.getAttribute("cle") ?? "";
  const genre = el.getAttribute("genre") ?? "";
  if (!CLE_BLOC.test(cle) || !Object.hasOwn(GENRES_BLOC, genre)) return [];
  const bloc = doc.createElement("bloc-garde");
  bloc.setAttribute("cle", cle);
  bloc.setAttribute("genre", genre);
  return [bloc];
}

function nettoyerPiece(el: Element, doc: Document): Node[] {
  const avecFichier = Boolean(el.getAttribute("sgid") || el.getAttribute("signed-id"));
  const type = el.getAttribute("content-type") ?? "";
  // Même règle que `CorpsRicheAvecPieces.piece_sans_sgid_gardable?` : un `content` présent.
  const contenu = !avecFichier && TYPE_CONTENU.test(type) && Boolean(el.getAttribute("content")) && !/action-text-attachment/i.test(el.getAttribute("content") ?? "");
  const distante = !avecFichier && !contenu && /^image\//i.test(type) && urlSure(el.getAttribute("url") ?? "");
  if (!avecFichier && !contenu && !distante) return [];
  const piece = doc.createElement("action-text-attachment");
  for (const nom of contenu ? [...ATTRIBUTS_PIECE, "content"] : ATTRIBUTS_PIECE) {
    const v = el.getAttribute(nom);
    if (v === null || (nom === "url" && !urlSure(v))) continue;
    piece.setAttribute(nom, v);
  }
  return [piece];
}

// Le texte d'une note garde en plus ses tableaux, son surlignage et ses cases à
// cocher (`avance`). Le miroir serveur est `EditeurRiche` et `Note#editable_in_app?`.
const TABLEAU = new Set(["TABLE", "THEAD", "TBODY", "TFOOT", "TR", "TH", "TD"]);
const STYLE_SUR = /^\s*(?:(?:background-color|color)\s*:\s*[#\w\s(),.%-]{1,60}\s*;?\s*)+$/i;
const NOMBRE = /^\d{1,3}$/;

const hrefSur = (href: string) => /^(https?:|mailto:)/i.test(href.trim());

function nettoyer(noeud: Node, doc: Document, avance = false): Node[] {
  if (noeud.nodeType === Node.TEXT_NODE) return [doc.createTextNode(noeud.textContent ?? "")];
  if (noeud.nodeType !== Node.ELEMENT_NODE) return [];
  const el = noeud as Element;
  if (JETES.has(el.tagName)) return [];
  if (el.tagName === PIECE) return nettoyerPiece(el, doc);
  if (el.tagName === BLOC_GARDE) return nettoyerBloc(el, doc);
  // Une image brute (un vieux corps ActionText) : gardée si son adresse est sûre.
  if (el.tagName === "IMG") {
    const src = el.getAttribute("src") ?? "";
    if (!urlSure(src)) return [];
    const img = doc.createElement("img");
    img.setAttribute("src", src.trim());
    for (const nom of ["alt", "width", "height"]) {
      const v = el.getAttribute(nom);
      if (v !== null && (nom === "alt" || NOMBRE.test(v))) img.setAttribute(nom, v);
    }
    return [img];
  }
  const enfants = [...el.childNodes].flatMap((n) => nettoyer(n, doc, avance));
  if (avance) {
    if (TABLEAU.has(el.tagName)) {
      const t = doc.createElement(el.tagName.toLowerCase());
      for (const nom of el.tagName === "TD" || el.tagName === "TH" ? ["colspan", "rowspan"] : []) {
        const v = el.getAttribute(nom);
        if (v && NOMBRE.test(v)) t.setAttribute(nom, v);
      }
      enfants.forEach((n) => t.appendChild(n));
      return [t];
    }
    if (el.tagName === "MARK") {
      const m = doc.createElement("mark");
      const style = el.getAttribute("style");
      // Un surlignage sans couleur dite garde la couleur de l'éditeur v1.
      m.setAttribute("style", style && STYLE_SUR.test(style) ? style.trim() : "background-color: rgba(229, 223, 6, 0.3)");
      enfants.forEach((n) => m.appendChild(n));
      return [m];
    }
    // Un surlignage posé par le navigateur (`hiliteColor`) est un span à fond coloré.
    if (el.tagName === "SPAN" && /background-color/i.test(el.getAttribute("style") ?? "") && STYLE_SUR.test(el.getAttribute("style") ?? "")) {
      const m = doc.createElement("mark");
      m.setAttribute("style", (el.getAttribute("style") ?? "").trim());
      enfants.forEach((n) => m.appendChild(n));
      return [m];
    }
    // Une liste de tâches de Lexical : le marqueur `__lexicallisttype` sur la liste,
    // `role`, `aria-checked` et `tabindex` sur chaque ligne (l'éditeur v1 les relit).
    if (el.tagName === "UL" && el.getAttribute("__lexicallisttype") === "check") {
      const ul = doc.createElement("ul");
      ul.setAttribute("__lexicallisttype", "check");
      enfants.forEach((n) => ul.appendChild(n));
      return [ul];
    }
    if (el.tagName === "LI" && el.getAttribute("role") === "checkbox") {
      const li = doc.createElement("li");
      li.setAttribute("role", "checkbox");
      if (el.getAttribute("tabindex") === "-1") li.setAttribute("tabindex", "-1");
      li.setAttribute("aria-checked", el.getAttribute("aria-checked") === "true" ? "true" : "false");
      enfants.forEach((n) => li.appendChild(n));
      return [li];
    }
  }
  if (!BALISES.has(el.tagName)) return enfants;
  const nom = el.tagName === "STRIKE" ? "s" : el.tagName.toLowerCase();
  const propre = doc.createElement(nom);
  if (nom === "a") {
    const href = el.getAttribute("href") ?? "";
    if (!hrefSur(href)) return enfants;
    propre.setAttribute("href", href.trim());
  }
  enfants.forEach((n) => propre.appendChild(n));
  return [propre];
}

export function assainir(html: string, avance = false): string {
  const source = new DOMParser().parseFromString(`<body>${html}</body>`, "text/html");
  const sortie = document.implementation.createHTMLDocument("");
  const conteneur = sortie.createElement("div");
  [...source.body.childNodes].flatMap((n) => nettoyer(n, sortie, avance)).forEach((n) => conteneur.appendChild(n));
  return conteneur.innerHTML;
}

// Le corps n'a ni texte ni pièce jointe ni bloc gardé : seul un corps vraiment vide s'envoie vide
// (un corps qui ne porte qu'un fichier est un corps).
export function corpsVide(html: string): boolean {
  if (texteDe(html)) return false;
  return !new DOMParser().parseFromString(`<body>${html}</body>`, "text/html").body.querySelector("action-text-attachment, bloc-garde");
}

export function texteDe(html: string): string {
  const doc = new DOMParser().parseFromString(`<body>${html}</body>`, "text/html");
  return (doc.body.textContent ?? "").replace(/\u00a0/g, " ").trim();
}

const echapper = (t: string) => t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

// Un texte simple en paragraphes, comme `chat_edit_prefill` de la v1.
export const texteEnHtml = (texte: string) =>
  texte
    .split("\n")
    .map((l) => `<p>${l ? echapper(l) : "<br>"}</p>`)
    .join("");

// Sans accents ni casse, pour filtrer les personnes à citer.
export const plier = (t: string) => t.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();

// Un corps que l'éditeur sait garder : seul ce que `assainir` jetterait avec son
// contenu (une image brute, une vidéo, un cadre, un formulaire…) en est exclu, ainsi
// qu'une pièce sans sgid qui n'est ni un contenu de l'éditeur v1 ni une image web.
// Repli de la règle serveur (`EditeurRiche.relisible_avec_pieces?`) quand elle manque :
// même règle, un `<img>` brut doit lui aussi avoir une adresse web ou du stockage.
// Une vidéo ou un cadre BRUTS restent refusés ici : sans le jeton du serveur
// (`bloc-garde`), l'éditeur les perdrait. Le serveur, lui, les garde (`BlocsGardes`).
const BRUT = /<(video|audio|iframe|object|embed|details|dl)\b/i;
export function corpsGardable(html: string): boolean {
  if (!html.trim()) return true;
  if (BRUT.test(html)) return false;
  const doc = new DOMParser().parseFromString(`<body>${html}</body>`, "text/html");
  if ([...doc.body.querySelectorAll("img")].some((i) => !urlSure(i.getAttribute("src") ?? ""))) return false;
  return [...doc.body.querySelectorAll("action-text-attachment")].every((p) => nettoyerPiece(p, document).length === 1);
}
