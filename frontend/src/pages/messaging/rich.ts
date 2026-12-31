// Le HTML de l'éditeur de la Messagerie : ce qu'il sait relire (brouillons de la
// v1, collages, message à modifier) et ce qu'il envoie. Le serveur reste le seul
// juge (ActionText assainit au rendu) ; ceci garde l'éditeur propre et sûr.

const TAGS = new Set(["P", "BR", "DIV", "STRONG", "B", "EM", "I", "S", "U", "DEL", "STRIKE", "A", "BLOCKQUOTE", "PRE", "CODE", "UL", "OL", "LI", "H1", "H2", "H3", "H4", "H5", "H6", "SUP", "SUB", "HR"]);
// Ce qui part avec son contenu, jamais déballé.
const DISCARDED = new Set(["SCRIPT", "STYLE", "IFRAME", "OBJECT", "EMBED", "TEMPLATE", "NOSCRIPT", "SVG", "MATH", "HEAD", "TITLE", "META", "LINK"]);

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
export const RECORD = "ACTION-TEXT-ATTACHMENT";
const RECORD_ATTRIBUTES = ["sgid", "signed-id", "content-type", "filename", "filesize", "width", "height", "previewable", "presentation", "caption", "url"];
export const CONTENT_TYPE = /^application\/vnd\.actiontext\./i;
const urlSure = (url: string) => /^(https?:\/\/|\/rails\/active_storage\/)/i.test(url.trim());

// Un bloc gardé (`<bloc-garde cle genre>`) : une vidéo, un cadre intégré, un bloc dépliable…
// que l'éditeur ne sait pas éditer. Le serveur ne rend jamais ces balises à l'éditeur : il
// les remplace par ce jeton opaque (`PreservedBlocks`), et ne le reprend que s'il désigne un
// bloc DÉJÀ stocké dans ce corps. Ici seul un jeton de forme valide survit, sans contenu.
export const GUARD_BLOCK = "BLOC-GARDE";
export const BLOCK_KINDS: Record<string, string> = {
  video: "Vidéo",
  audio: "Son",
  media: "Média",
  cadre: "Cadre intégré",
  objet: "Objet intégré",
  depliable: "Bloc dépliable",
  definitions: "Liste de définitions",
};
const BLOCK_KEY = /^bloc:[0-9a-f]{64}$/;

function cleanBlock(el: Element, doc: Document): Node[] {
  const key = el.getAttribute("cle") ?? "";
  const kind = el.getAttribute("genre") ?? "";
  if (!BLOCK_KEY.test(key) || !Object.hasOwn(BLOCK_KINDS, kind)) return [];
  const block = doc.createElement("bloc-garde");
  block.setAttribute("cle", key);
  block.setAttribute("genre", kind);
  return [block];
}

function cleanRecord(el: Element, doc: Document): Node[] {
  const withFile = Boolean(el.getAttribute("sgid") || el.getAttribute("signed-id"));
  const type = el.getAttribute("content-type") ?? "";
  // Même règle que `RichBodyWithAttachments.piece_sans_sgid_gardable?` : un `content` présent.
  const content = !withFile && CONTENT_TYPE.test(type) && Boolean(el.getAttribute("content")) && !/action-text-attachment/i.test(el.getAttribute("content") ?? "");
  const remote = !withFile && !content && /^image\//i.test(type) && urlSure(el.getAttribute("url") ?? "");
  if (!withFile && !content && !remote) return [];
  const record = doc.createElement("action-text-attachment");
  for (const name of content ? [...RECORD_ATTRIBUTES, "content"] : RECORD_ATTRIBUTES) {
    const v = el.getAttribute(name);
    if (v === null || (name === "url" && !urlSure(v))) continue;
    record.setAttribute(name, v);
  }
  return [record];
}

// Le texte d'une note garde en plus ses tableaux, son surlignage et ses cases à
// cocher (`avance`). Le miroir serveur est `RichEditor` et `Note#editable_in_app?`.
const TABLE = new Set(["TABLE", "THEAD", "TBODY", "TFOOT", "TR", "TH", "TD"]);
const STYLE_ON = /^\s*(?:(?:background-color|color)\s*:\s*[#\w\s(),.%-]{1,60}\s*;?\s*)+$/i;
const NUMBER = /^\d{1,3}$/;

const hrefOn = (href: string) => /^(https?:|mailto:)/i.test(href.trim());

function clean(node: Node, doc: Document, advance = false): Node[] {
  if (node.nodeType === Node.TEXT_NODE) return [doc.createTextNode(node.textContent ?? "")];
  if (node.nodeType !== Node.ELEMENT_NODE) return [];
  const el = node as Element;
  if (DISCARDED.has(el.tagName)) return [];
  if (el.tagName === RECORD) return cleanRecord(el, doc);
  if (el.tagName === GUARD_BLOCK) return cleanBlock(el, doc);
  // Une image brute (un vieux corps ActionText) : gardée si son adresse est sûre.
  if (el.tagName === "IMG") {
    const src = el.getAttribute("src") ?? "";
    if (!urlSure(src)) return [];
    const img = doc.createElement("img");
    img.setAttribute("src", src.trim());
    for (const name of ["alt", "width", "height"]) {
      const v = el.getAttribute(name);
      if (v !== null && (name === "alt" || NUMBER.test(v))) img.setAttribute(name, v);
    }
    return [img];
  }
  const children = [...el.childNodes].flatMap((n) => clean(n, doc, advance));
  if (advance) {
    if (TABLE.has(el.tagName)) {
      const t = doc.createElement(el.tagName.toLowerCase());
      for (const name of el.tagName === "TD" || el.tagName === "TH" ? ["colspan", "rowspan"] : []) {
        const v = el.getAttribute(name);
        if (v && NUMBER.test(v)) t.setAttribute(name, v);
      }
      children.forEach((n) => t.appendChild(n));
      return [t];
    }
    if (el.tagName === "MARK") {
      const m = doc.createElement("mark");
      const style = el.getAttribute("style");
      // Un surlignage sans couleur dite garde la couleur de l'éditeur v1.
      m.setAttribute("style", style && STYLE_ON.test(style) ? style.trim() : "background-color: rgba(229, 223, 6, 0.3)");
      children.forEach((n) => m.appendChild(n));
      return [m];
    }
    // Un surlignage posé par le navigateur (`hiliteColor`) est un span à fond coloré.
    if (el.tagName === "SPAN" && /background-color/i.test(el.getAttribute("style") ?? "") && STYLE_ON.test(el.getAttribute("style") ?? "")) {
      const m = doc.createElement("mark");
      m.setAttribute("style", (el.getAttribute("style") ?? "").trim());
      children.forEach((n) => m.appendChild(n));
      return [m];
    }
    // Une liste de tâches de Lexical : le marqueur `__lexicallisttype` sur la liste,
    // `role`, `aria-checked` et `tabindex` sur chaque ligne (l'éditeur v1 les relit).
    if (el.tagName === "UL" && el.getAttribute("__lexicallisttype") === "check") {
      const ul = doc.createElement("ul");
      ul.setAttribute("__lexicallisttype", "check");
      children.forEach((n) => ul.appendChild(n));
      return [ul];
    }
    if (el.tagName === "LI" && el.getAttribute("role") === "checkbox") {
      const li = doc.createElement("li");
      li.setAttribute("role", "checkbox");
      if (el.getAttribute("tabindex") === "-1") li.setAttribute("tabindex", "-1");
      li.setAttribute("aria-checked", el.getAttribute("aria-checked") === "true" ? "true" : "false");
      children.forEach((n) => li.appendChild(n));
      return [li];
    }
  }
  if (!TAGS.has(el.tagName)) return children;
  const name = el.tagName === "STRIKE" ? "s" : el.tagName.toLowerCase();
  const own = doc.createElement(name);
  if (name === "a") {
    const href = el.getAttribute("href") ?? "";
    if (!hrefOn(href)) return children;
    own.setAttribute("href", href.trim());
  }
  children.forEach((n) => own.appendChild(n));
  return [own];
}

export function sanitize(html: string, advance = false): string {
  const source = new DOMParser().parseFromString(`<body>${html}</body>`, "text/html");
  const output = document.implementation.createHTMLDocument("");
  const container = output.createElement("div");
  [...source.body.childNodes].flatMap((n) => clean(n, output, advance)).forEach((n) => container.appendChild(n));
  return container.innerHTML;
}

// Le corps n'a ni texte ni pièce jointe ni bloc gardé : seul un corps vraiment vide s'envoie vide
// (un corps qui ne porte qu'un fichier est un corps).
export function emptyBody(html: string): boolean {
  if (textOf(html)) return false;
  return !new DOMParser().parseFromString(`<body>${html}</body>`, "text/html").body.querySelector("action-text-attachment, bloc-garde");
}

export function textOf(html: string): string {
  const doc = new DOMParser().parseFromString(`<body>${html}</body>`, "text/html");
  return (doc.body.textContent ?? "").replace(/\u00a0/g, " ").trim();
}

const escape = (t: string) => t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

// Un texte simple en paragraphes, comme `chat_edit_prefill` de la v1.
export const textInHtml = (text: string) =>
  text
    .split("\n")
    .map((l) => `<p>${l ? escape(l) : "<br>"}</p>`)
    .join("");

// Sans accents ni casse, pour filtrer les personnes à citer.
export const fold = (t: string) => t.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();

// Un corps que l'éditeur sait garder : seul ce que `assainir` jetterait avec son
// contenu (une image brute, une vidéo, un cadre, un formulaire…) en est exclu, ainsi
// qu'une pièce sans sgid qui n'est ni un contenu de l'éditeur v1 ni une image web.
// Repli de la règle serveur (`RichEditor.relisible_avec_pieces?`) quand elle manque :
// même règle, un `<img>` brut doit lui aussi avoir une adresse web ou du stockage.
// Une vidéo ou un cadre BRUTS restent refusés ici : sans le jeton du serveur
// (`bloc-garde`), l'éditeur les perdrait. Le serveur, lui, les garde (`PreservedBlocks`).
const RAW = /<(video|audio|iframe|object|embed|details|dl)\b/i;
export function keepableBody(html: string): boolean {
  if (!html.trim()) return true;
  if (RAW.test(html)) return false;
  const doc = new DOMParser().parseFromString(`<body>${html}</body>`, "text/html");
  if ([...doc.body.querySelectorAll("img")].some((i) => !urlSure(i.getAttribute("src") ?? ""))) return false;
  return [...doc.body.querySelectorAll("action-text-attachment")].every((p) => cleanRecord(p, document).length === 1);
}
