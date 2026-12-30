import type { PDFDocumentProxy, RenderTask } from "pdfjs-dist";

// Le PDF des slides, rendu dans le navigateur par pdf.js (chargé à la demande :
// la vue réunion ne le paie que quand un point a des slides). Un document
// ouvert sert à toutes les vignettes et à toutes les slides de la page.

let library: Promise<typeof import("pdfjs-dist")> | null = null;
function pdfjs() {
  library ??= Promise.all([import("pdfjs-dist"), import("pdfjs-dist/build/pdf.worker.min.mjs?url")]).then(([lib, worker]) => {
    lib.GlobalWorkerOptions.workerSrc = worker.default;
    return lib;
  });
  return library;
}

const open = new Map<string, Promise<PDFDocumentProxy>>();
export function openPdf(url: string): Promise<PDFDocumentProxy> {
  let doc = open.get(url);
  if (!doc) {
    doc = pdfjs().then((lib) => lib.getDocument({ url }).promise);
    doc.catch(() => open.delete(url));
    open.set(url, doc);
  }
  return doc;
}

// Le nombre de pages d'un PDF choisi, avant de l'envoyer.
export async function countPages(file: File): Promise<number> {
  const lib = await pdfjs();
  const task = lib.getDocument({ data: new Uint8Array(await file.arrayBuffer()) });
  const n = (await task.promise).numPages;
  void task.destroy();
  return n;
}

// Dessine la page `index` (de 0) dans le canevas, au plus grand qui tienne dans
// la boîte, net sur un écran Retina. Rend la taille affichée.
export async function drawPage(
  url: string,
  index: number,
  canvas: HTMLCanvasElement,
  box: { largeur: number; hauteur: number },
  cancelled: { tache?: RenderTask | null },
): Promise<{ largeur: number; hauteur: number }> {
  const doc = await openPdf(url);
  const page = await doc.getPage(Math.min(doc.numPages, Math.max(1, index + 1)));
  const raw = page.getViewport({ scale: 1 });
  const scale = Math.min(box.largeur / raw.width, box.hauteur / raw.height);
  const dpr = Math.min(window.devicePixelRatio || 1, 2);
  const view = page.getViewport({ scale: scale * dpr });
  canvas.width = Math.floor(view.width);
  canvas.height = Math.floor(view.height);
  const width = Math.floor(raw.width * scale);
  const height = Math.floor(raw.height * scale);
  canvas.style.width = `${width}px`;
  canvas.style.height = `${height}px`;
  cancelled.tache?.cancel();
  const task = page.render({ canvas: canvas, viewport: view });
  cancelled.tache = task;
  await task.promise;
  return { largeur: width, hauteur: height };
}
