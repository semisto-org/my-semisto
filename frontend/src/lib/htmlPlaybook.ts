// Le HTML d'une page ou d'un chapitre du Playbook, tel que l'écran l'injecte.
// Le serveur l'envoie déjà assaini (rendu d'ActionText, où `playbook_corps`
// n'ajoute que des lecteurs vidéo à adresse reconstruite) ; on le repasse ici
// par une liste blanche, pour que l'écran ne fasse confiance qu'à ce qu'il sait
// afficher : texte mis en forme, liens, images et pièces jointes d'ActionText,
// et un <iframe> seulement vers le lecteur YouTube sans cookie ou Vimeo.

const BALISES = new Set([
  "P", "BR", "DIV", "SPAN", "STRONG", "B", "EM", "I", "S", "U", "DEL", "INS", "STRIKE", "A", "BLOCKQUOTE", "PRE", "CODE",
  "UL", "OL", "LI", "H1", "H2", "H3", "H4", "H5", "H6", "HR", "FIGURE", "FIGCAPTION", "IMG",
  "TABLE", "THEAD", "TBODY", "TR", "TH", "TD",
]);
// Ce qui part avec son contenu, jamais déballé.
const JETES = new Set(["SCRIPT", "STYLE", "OBJECT", "EMBED", "TEMPLATE", "NOSCRIPT", "SVG", "MATH", "HEAD", "TITLE", "META", "LINK", "FORM", "INPUT", "BUTTON", "TEXTAREA", "SELECT"]);

// Les seuls lecteurs admis : ceux que `PlaybookHelper#playbook_video_src` construit.
const LECTEURS = [/^https:\/\/www\.youtube-nocookie\.com\/embed\/[\w-]{5,}$/, /^https:\/\/player\.vimeo\.com\/video\/\d{5,}$/];
export const lecteurAdmis = (src: string) => LECTEURS.some((r) => r.test(src));

// Un chemin du site, jamais « //hôte » ni « /\hôte » (que les navigateurs lisent
// comme une adresse vers un autre site).
const cheminDuSite = (url: string) => /^\/(?![/\\])/.test(url);
const lienSur = (href: string) => /^(https?:|mailto:)/i.test(href) || cheminDuSite(href);
const imageSure = (src: string) => /^https:/i.test(src) || cheminDuSite(src);

function nettoyer(noeud: Node, doc: Document): Node[] {
  if (noeud.nodeType === Node.TEXT_NODE) return [doc.createTextNode(noeud.textContent ?? "")];
  if (noeud.nodeType !== Node.ELEMENT_NODE) return [];
  const el = noeud as Element;
  if (JETES.has(el.tagName)) return [];
  if (el.tagName === "IFRAME") {
    const src = (el.getAttribute("src") ?? "").trim();
    if (!lecteurAdmis(src)) return [];
    const cadre = doc.createElement("iframe");
    cadre.setAttribute("src", src);
    cadre.setAttribute("title", (el.getAttribute("title") ?? "").trim() || "Vidéo");
    cadre.setAttribute("loading", "lazy");
    cadre.setAttribute("allow", "fullscreen; picture-in-picture");
    cadre.setAttribute("allowfullscreen", "");
    return [cadre];
  }
  const enfants = [...el.childNodes].flatMap((n) => nettoyer(n, doc));
  if (!BALISES.has(el.tagName)) return enfants;
  const nom = el.tagName === "STRIKE" ? "s" : el.tagName.toLowerCase();
  const propre = doc.createElement(nom);
  if (nom === "a") {
    const href = (el.getAttribute("href") ?? "").trim();
    if (!lienSur(href)) return enfants;
    propre.setAttribute("href", href);
  }
  if (nom === "img") {
    const src = (el.getAttribute("src") ?? "").trim();
    if (!imageSure(src)) return [];
    propre.setAttribute("src", src);
    propre.setAttribute("alt", el.getAttribute("alt") ?? "");
    for (const a of ["width", "height"]) {
      const v = el.getAttribute(a);
      if (v && /^\d+$/.test(v)) propre.setAttribute(a, v);
    }
  }
  if (nom === "div" && el.classList.contains("playbook-video")) propre.setAttribute("class", "playbook-video");
  if ((nom === "td" || nom === "th") && /^\d+$/.test(el.getAttribute("colspan") ?? "")) propre.setAttribute("colspan", el.getAttribute("colspan")!);
  enfants.forEach((n) => propre.appendChild(n));
  return [propre];
}

export function htmlPlaybook(html: string): string {
  const source = new DOMParser().parseFromString(`<body>${html}</body>`, "text/html");
  const sortie = document.implementation.createHTMLDocument("");
  const conteneur = sortie.createElement("div");
  [...source.body.childNodes].flatMap((n) => nettoyer(n, sortie)).forEach((n) => conteneur.appendChild(n));
  return conteneur.innerHTML;
}
