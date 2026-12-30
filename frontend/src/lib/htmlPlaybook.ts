// Le HTML d'une page ou d'un chapitre du Playbook, tel que l'écran l'injecte.
// Le serveur l'envoie déjà assaini (rendu d'ActionText, où `playbook_corps`
// n'ajoute que des lecteurs vidéo à adresse reconstruite) ; on le repasse ici
// par une liste blanche, pour que l'écran ne fasse confiance qu'à ce qu'il sait
// afficher : texte mis en forme, liens, images et pièces jointes d'ActionText,
// et un <iframe> seulement vers le lecteur YouTube sans cookie ou Vimeo.

const TAGS = new Set([
  "P", "BR", "DIV", "SPAN", "STRONG", "B", "EM", "I", "S", "U", "DEL", "INS", "STRIKE", "A", "BLOCKQUOTE", "PRE", "CODE",
  "UL", "OL", "LI", "H1", "H2", "H3", "H4", "H5", "H6", "HR", "FIGURE", "FIGCAPTION", "IMG",
  "TABLE", "THEAD", "TBODY", "TR", "TH", "TD",
]);
// Ce qui part avec son contenu, jamais déballé.
const DISCARDED = new Set(["SCRIPT", "STYLE", "OBJECT", "EMBED", "TEMPLATE", "NOSCRIPT", "SVG", "MATH", "HEAD", "TITLE", "META", "LINK", "FORM", "INPUT", "BUTTON", "TEXTAREA", "SELECT"]);

// Les seuls lecteurs admis : ceux que `PlaybookHelper#playbook_video_src` construit.
const READERS = [/^https:\/\/www\.youtube-nocookie\.com\/embed\/[\w-]{5,}$/, /^https:\/\/player\.vimeo\.com\/video\/\d{5,}$/];
export const allowedReader = (src: string) => READERS.some((r) => r.test(src));

// Un chemin du site, jamais « //hôte » ni « /\hôte » (que les navigateurs lisent
// comme une adresse vers un autre site).
const sitePath = (url: string) => /^\/(?![/\\])/.test(url);
const linkOn = (href: string) => /^(https?:|mailto:)/i.test(href) || sitePath(href);
const imageSure = (src: string) => /^https:/i.test(src) || sitePath(src);

function clean(node: Node, doc: Document): Node[] {
  if (node.nodeType === Node.TEXT_NODE) return [doc.createTextNode(node.textContent ?? "")];
  if (node.nodeType !== Node.ELEMENT_NODE) return [];
  const el = node as Element;
  if (DISCARDED.has(el.tagName)) return [];
  if (el.tagName === "IFRAME") {
    const src = (el.getAttribute("src") ?? "").trim();
    if (!allowedReader(src)) return [];
    const frame = doc.createElement("iframe");
    frame.setAttribute("src", src);
    frame.setAttribute("title", (el.getAttribute("title") ?? "").trim() || "Vidéo");
    frame.setAttribute("loading", "lazy");
    frame.setAttribute("allow", "fullscreen; picture-in-picture");
    frame.setAttribute("allowfullscreen", "");
    return [frame];
  }
  const children = [...el.childNodes].flatMap((n) => clean(n, doc));
  if (!TAGS.has(el.tagName)) return children;
  const name = el.tagName === "STRIKE" ? "s" : el.tagName.toLowerCase();
  const own = doc.createElement(name);
  if (name === "a") {
    const href = (el.getAttribute("href") ?? "").trim();
    if (!linkOn(href)) return children;
    own.setAttribute("href", href);
  }
  if (name === "img") {
    const src = (el.getAttribute("src") ?? "").trim();
    if (!imageSure(src)) return [];
    own.setAttribute("src", src);
    own.setAttribute("alt", el.getAttribute("alt") ?? "");
    for (const a of ["width", "height"]) {
      const v = el.getAttribute(a);
      if (v && /^\d+$/.test(v)) own.setAttribute(a, v);
    }
  }
  if (name === "div" && el.classList.contains("playbook-video")) own.setAttribute("class", "playbook-video");
  if ((name === "td" || name === "th") && /^\d+$/.test(el.getAttribute("colspan") ?? "")) own.setAttribute("colspan", el.getAttribute("colspan")!);
  children.forEach((n) => own.appendChild(n));
  return [own];
}

export function htmlPlaybook(html: string): string {
  const source = new DOMParser().parseFromString(`<body>${html}</body>`, "text/html");
  const output = document.implementation.createHTMLDocument("");
  const container = output.createElement("div");
  [...source.body.childNodes].flatMap((n) => clean(n, output)).forEach((n) => container.appendChild(n));
  return container.innerHTML;
}
