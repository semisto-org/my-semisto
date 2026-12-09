// Le HTML de l'éditeur de la Messagerie : ce qu'il sait relire (brouillons de la
// v1, collages, message à modifier) et ce qu'il envoie. Le serveur reste le seul
// juge (ActionText assainit au rendu) ; ceci garde l'éditeur propre et sûr.

const BALISES = new Set(["P", "BR", "DIV", "STRONG", "B", "EM", "I", "S", "U", "DEL", "STRIKE", "A", "BLOCKQUOTE", "PRE", "CODE", "UL", "OL", "LI", "H1", "H2", "H3", "H4"]);
// Ce qui part avec son contenu, jamais déballé.
const JETES = new Set(["SCRIPT", "STYLE", "IFRAME", "OBJECT", "EMBED", "TEMPLATE", "NOSCRIPT", "SVG", "MATH", "HEAD", "TITLE", "META", "LINK"]);

// Une pièce jointe (`<action-text-attachment>`), telle que ActionText la stocke :
// elle traverse l'éditeur comme un bloc atomique. `sgid` : un fichier déjà joint ;
// `signed-id` : un fichier neuf, envoyé par envoi direct, que le serveur joint à
// l'enregistrement. Rien d'autre ne passe, et jamais de `content` (du HTML).
export const PIECE = "ACTION-TEXT-ATTACHMENT";
const ATTRIBUTS_PIECE = ["sgid", "signed-id", "content-type", "filename", "filesize", "width", "height", "previewable", "presentation", "caption", "url"];
const urlSure = (url: string) => /^(https?:\/\/|\/rails\/active_storage\/)/i.test(url.trim());

// Le texte d'une note garde en plus ses tableaux, son surlignage et ses cases à
// cocher (`avance`). Rien d'autre ne passe : le miroir serveur est `Note#editable_in_app?`.
const TABLEAU = new Set(["TABLE", "THEAD", "TBODY", "TFOOT", "TR", "TH", "TD"]);
const STYLE_SUR = /^\s*(?:(?:background-color|color)\s*:\s*[#\w\s(),.%-]{1,60}\s*;?\s*)+$/i;
const NOMBRE = /^\d{1,3}$/;

const hrefSur = (href: string) => /^(https?:|mailto:)/i.test(href.trim());

function nettoyer(noeud: Node, doc: Document, avance = false): Node[] {
  if (noeud.nodeType === Node.TEXT_NODE) return [doc.createTextNode(noeud.textContent ?? "")];
  if (noeud.nodeType !== Node.ELEMENT_NODE) return [];
  const el = noeud as Element;
  if (JETES.has(el.tagName)) return [];
  if (el.tagName === PIECE) {
    if (!el.getAttribute("sgid") && !el.getAttribute("signed-id")) return [];
    const piece = doc.createElement("action-text-attachment");
    for (const nom of ATTRIBUTS_PIECE) {
      const v = el.getAttribute(nom);
      if (v === null || (nom === "url" && !urlSure(v))) continue;
      piece.setAttribute(nom, v);
    }
    return [piece];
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

// Le corps n'a ni texte ni pièce jointe : seul un corps vraiment vide s'envoie vide
// (un corps qui ne porte qu'un fichier est un corps).
export function corpsVide(html: string): boolean {
  if (texteDe(html)) return false;
  return !new DOMParser().parseFromString(`<body>${html}</body>`, "text/html").body.querySelector("action-text-attachment");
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
