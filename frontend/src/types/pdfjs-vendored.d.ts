// PDF.js 4.10.38 vendorisé pour la v1 (vendor/javascript/pdfjs.js et son
// worker, build ESM), importé tel quel par la liseuse des carnets v2 : une
// seule copie dans le dépôt, aucune dépendance npm de plus. Seule la surface
// utilisée est typée.
declare module "*/vendor/javascript/pdfjs.js" {
  export interface PageViewport {
    width: number;
    height: number;
  }
  export interface PDFPageProxy {
    getViewport(options: { scale: number }): PageViewport;
    render(options: { canvasContext: CanvasRenderingContext2D; viewport: PageViewport }): { promise: Promise<void> };
  }
  export interface PDFDocumentProxy {
    numPages: number;
    getPage(n: number): Promise<PDFPageProxy>;
    destroy(): Promise<void>;
  }
  export const GlobalWorkerOptions: { workerSrc: string };
  export function getDocument(options: { url: string; withCredentials?: boolean }): { promise: Promise<PDFDocumentProxy> };
}
