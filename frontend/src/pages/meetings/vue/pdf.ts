import type { PDFDocumentProxy, RenderTask } from "pdfjs-dist";

// Le PDF des slides, rendu dans le navigateur par pdf.js (chargé à la demande :
// la vue réunion ne le paie que quand un point a des slides). Un document
// ouvert sert à toutes les vignettes et à toutes les slides de la page.

let bibliotheque: Promise<typeof import("pdfjs-dist")> | null = null;
function pdfjs() {
  bibliotheque ??= Promise.all([import("pdfjs-dist"), import("pdfjs-dist/build/pdf.worker.min.mjs?url")]).then(([lib, worker]) => {
    lib.GlobalWorkerOptions.workerSrc = worker.default;
    return lib;
  });
  return bibliotheque;
}

const ouverts = new Map<string, Promise<PDFDocumentProxy>>();
export function ouvrirPdf(url: string): Promise<PDFDocumentProxy> {
  let doc = ouverts.get(url);
  if (!doc) {
    doc = pdfjs().then((lib) => lib.getDocument({ url }).promise);
    doc.catch(() => ouverts.delete(url));
    ouverts.set(url, doc);
  }
  return doc;
}

// Le nombre de pages d'un PDF choisi, avant de l'envoyer.
export async function compterPages(fichier: File): Promise<number> {
  const lib = await pdfjs();
  const tache = lib.getDocument({ data: new Uint8Array(await fichier.arrayBuffer()) });
  const n = (await tache.promise).numPages;
  void tache.destroy();
  return n;
}

// Dessine la page `index` (de 0) dans le canevas, au plus grand qui tienne dans
// la boîte, net sur un écran Retina. Rend la taille affichée.
export async function dessinerPage(
  url: string,
  index: number,
  canevas: HTMLCanvasElement,
  boite: { largeur: number; hauteur: number },
  annule: { tache?: RenderTask | null },
): Promise<{ largeur: number; hauteur: number }> {
  const doc = await ouvrirPdf(url);
  const page = await doc.getPage(Math.min(doc.numPages, Math.max(1, index + 1)));
  const brute = page.getViewport({ scale: 1 });
  const echelle = Math.min(boite.largeur / brute.width, boite.hauteur / brute.height);
  const dpr = Math.min(window.devicePixelRatio || 1, 2);
  const vue = page.getViewport({ scale: echelle * dpr });
  canevas.width = Math.floor(vue.width);
  canevas.height = Math.floor(vue.height);
  const largeur = Math.floor(brute.width * echelle);
  const hauteur = Math.floor(brute.height * echelle);
  canevas.style.width = `${largeur}px`;
  canevas.style.height = `${hauteur}px`;
  annule.tache?.cancel();
  const tache = page.render({ canvas: canevas, viewport: vue });
  annule.tache = tache;
  await tache.promise;
  return { largeur, hauteur };
}
