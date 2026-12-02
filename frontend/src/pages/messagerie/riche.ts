// Le HTML de l'éditeur de la Messagerie : ce qu'il sait relire (brouillons de la
// v1, collages, message à modifier) et ce qu'il envoie. Le serveur reste le seul
// juge (ActionText assainit au rendu) ; ceci garde l'éditeur propre et sûr.

const BALISES = new Set(["P", "BR", "DIV", "STRONG", "B", "EM", "I", "S", "U", "DEL", "STRIKE", "A", "BLOCKQUOTE", "PRE", "CODE", "UL", "OL", "LI", "H1", "H2", "H3", "H4"]);
// Ce qui part avec son contenu, jamais déballé.
const JETES = new Set(["SCRIPT", "STYLE", "IFRAME", "OBJECT", "EMBED", "TEMPLATE", "NOSCRIPT", "SVG", "MATH", "HEAD", "TITLE", "META", "LINK"]);

const hrefSur = (href: string) => /^(https?:|mailto:)/i.test(href.trim());

function nettoyer(noeud: Node, doc: Document): Node[] {
  if (noeud.nodeType === Node.TEXT_NODE) return [doc.createTextNode(noeud.textContent ?? "")];
  if (noeud.nodeType !== Node.ELEMENT_NODE) return [];
  const el = noeud as Element;
  if (JETES.has(el.tagName)) return [];
  const enfants = [...el.childNodes].flatMap((n) => nettoyer(n, doc));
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

export function assainir(html: string): string {
  const source = new DOMParser().parseFromString(`<body>${html}</body>`, "text/html");
  const sortie = document.implementation.createHTMLDocument("");
  const conteneur = sortie.createElement("div");
  [...source.body.childNodes].flatMap((n) => nettoyer(n, sortie)).forEach((n) => conteneur.appendChild(n));
  return conteneur.innerHTML;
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
