import { useMemo, type HTMLAttributes } from "react";
import { assainir } from "../pages/messagerie/riche";

// Rich text from the API, for any v2 screen. Sanitized once more on this side
// (the server already serves the sanitized ActionText render), links that read
// as links and take a visible focus, lists that keep their markers, long words
// and URLs that wrap. The headings of the text are pushed under the section that
// holds it: with `level` 3, an h1 becomes an h3 and an h2 an h4, so a written
// title never breaks the page outline.

export const richTextClass =
  "min-w-0 break-words leading-relaxed [overflow-wrap:anywhere] " +
  "[&_a]:font-bold [&_a]:text-prune [&_a]:underline [&_a:focus-visible]:outline-2 [&_a:focus-visible]:outline-prune " +
  "[&_blockquote]:border-l-4 [&_blockquote]:border-encre/10 [&_blockquote]:pl-3 " +
  "[&_h3]:mt-3 [&_h3]:text-lg [&_h3]:font-extrabold [&_h4]:mt-3 [&_h4]:font-extrabold [&_h5]:mt-2 [&_h5]:font-bold [&_h6]:mt-2 [&_h6]:font-bold " +
  "[&_img[data-agrandir]]:cursor-zoom-in [&_img[data-agrandir]:focus-visible]:outline-2 [&_img[data-agrandir]:focus-visible]:outline-prune [&_li]:my-0.5 [&_ol]:list-decimal [&_ol]:pl-6 [&_p]:my-2 [&_pre]:overflow-x-auto [&_pre]:whitespace-pre-wrap [&_pre]:rounded-lg [&_pre]:bg-fond-vide [&_pre]:p-3 [&_ul]:list-disc [&_ul]:pl-6";

export function demoteHeadings(html: string, level: number): string {
  const doc = new DOMParser().parseFromString(`<body>${html}</body>`, "text/html");
  doc.body.querySelectorAll("h1, h2, h3, h4, h5, h6").forEach((h) => {
    const n = Math.min(6, Number(h.tagName[1]) + level - 1);
    const neuf = doc.createElement(`h${n}`);
    while (h.firstChild) neuf.appendChild(h.firstChild);
    h.replaceWith(neuf);
  });
  return doc.body.innerHTML;
}

// Une image du texte assaini (sans lien autour) se prend à la souris et au clavier :
// la visionneuse de la coquille (`VisionneuseImages`) l'agrandit, demande de Mohammad.
export function marquerImages(html: string): string {
  const doc = new DOMParser().parseFromString(`<body>${html}</body>`, "text/html");
  doc.body.querySelectorAll("img").forEach((img) => {
    if (img.closest("a")) return;
    const alt = img.getAttribute("alt")?.trim();
    img.setAttribute("tabindex", "0");
    img.setAttribute("role", "button");
    img.setAttribute("data-agrandir", "");
    img.setAttribute("aria-label", alt ? `Agrandir l'image « ${alt} »` : "Agrandir l'image");
  });
  return doc.body.innerHTML;
}

export function RichText({ html, level = 3, className = "", ...rest }: { html: string; level?: number } & Omit<HTMLAttributes<HTMLDivElement>, "dangerouslySetInnerHTML" | "children">) {
  const propre = useMemo(() => marquerImages(demoteHeadings(assainir(html), level)), [html, level]);
  return <div className={`${richTextClass} ${className}`} dangerouslySetInnerHTML={{ __html: propre }} {...rest} />;
}
