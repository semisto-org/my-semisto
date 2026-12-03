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
  "[&_a]:font-bold [&_a]:text-brand-700 [&_a]:underline [&_a:focus-visible]:outline-2 [&_a:focus-visible]:outline-brand-600 " +
  "[&_blockquote]:border-l-4 [&_blockquote]:border-loam-200 [&_blockquote]:pl-3 " +
  "[&_h3]:mt-3 [&_h3]:text-lg [&_h3]:font-extrabold [&_h4]:mt-3 [&_h4]:font-extrabold [&_h5]:mt-2 [&_h5]:font-bold [&_h6]:mt-2 [&_h6]:font-bold " +
  "[&_li]:my-0.5 [&_ol]:list-decimal [&_ol]:pl-6 [&_p]:my-2 [&_pre]:overflow-x-auto [&_pre]:whitespace-pre-wrap [&_pre]:rounded-lg [&_pre]:bg-loam-50 [&_pre]:p-3 [&_ul]:list-disc [&_ul]:pl-6";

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

export function RichText({ html, level = 3, className = "", ...rest }: { html: string; level?: number } & Omit<HTMLAttributes<HTMLDivElement>, "dangerouslySetInnerHTML" | "children">) {
  const propre = useMemo(() => demoteHeadings(assainir(html), level), [html, level]);
  return <div className={`${richTextClass} ${className}`} dangerouslySetInnerHTML={{ __html: propre }} {...rest} />;
}
