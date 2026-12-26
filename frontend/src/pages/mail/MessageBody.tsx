import { useEffect, useMemo, useRef, useState } from "react";
import type { MailBody } from "../../api/mail";

// What an email says. Formatted, it is a whole document the server has cleaned
// (`Mailboxes::HtmlBody`), shown in a frame where nothing can run; plain, it is
// ours to lay out.

export function MessageBody({ body, title, links = true }: { body: MailBody; title: string; links?: boolean }) {
  return "html" in body ? <HtmlFrame html={body.html} title={title} /> : <PlainText text={body.text} quoted={body.quoted} links={links} />;
}

const ADDRESS = /(https?:\/\/[^\s<>"]+[^\s<>".,;:!?)\]'»]|[\w.+-]+@[\w-]+(?:\.[\w-]+)+)/g;

export function withLinks(text: string) {
  return text.split(ADDRESS).map((part, i) =>
    i % 2 === 0 ? part : (
      <a key={i} href={part.includes("://") ? part : `mailto:${part}`} target="_blank" rel="noopener noreferrer" className="text-prune underline">
        {part}
      </a>
    ),
  );
}

function PlainText({ text, quoted, links }: { text: string; quoted: string | null; links: boolean }) {
  const laid = links ? withLinks : (t: string) => t;
  return (
    <div className="text-corps leading-normal text-encre [overflow-wrap:anywhere]">
      {text ? text.split(/\n{2,}/).map((p, i) => <p key={i} className="m-0 whitespace-pre-wrap not-last:mb-2.5">{laid(p)}</p>) : !quoted && <p className="m-0 text-texte-discret">Cet email est vide.</p>}
      {quoted && (
        <details className="mt-2">
          <summary title="Afficher l'échange précédent" className="inline-flex h-6 cursor-pointer list-none items-center rounded-full bg-tuile-lavande px-2.5 font-black leading-none text-prune focus-visible:outline-2 focus-visible:outline-prune">
            <span aria-hidden="true">···</span>
            <span className="sr-only">Afficher l'échange précédent</span>
          </summary>
          <p className="m-0 mt-2 whitespace-pre-wrap border-l-2 border-encre/14 pl-3 text-courant text-texte-discret">{laid(quoted)}</p>
        </details>
      )}
    </div>
  );
}

// The app's own typeface, for the emails that do not choose theirs.
function lato(): string {
  const rules: string[] = [];
  for (const sheet of document.styleSheets) {
    let list: CSSRuleList;
    try {
      list = sheet.cssRules;
    } catch {
      continue;
    }
    for (const rule of list) {
      if (!(rule instanceof CSSFontFaceRule) || !/lato/i.test(rule.style.getPropertyValue("font-family"))) continue;
      rules.push(rule.cssText.replace(/url\("?([^")]+)"?\)/g, (_, url: string) => `url("${new URL(url, sheet.href ?? document.baseURI).href}")`));
    }
  }
  return rules.join("");
}

// Before the email's own styles, which win; the frame is as tall as what it holds, so nothing may be as tall as the frame.
const BASE = `html{display:flow-root;overflow:hidden}body{margin:0;font:15px/1.5 Lato,ui-sans-serif,system-ui,sans-serif;color:#2b2840;overflow-wrap:break-word}
a{color:#5b5781}img{max-width:100%}img[width]{height:auto}p{margin:0 0 10px}blockquote{margin:0 0 10px;padding-left:12px;border-left:2px solid rgba(43,40,64,.14)}
.ms-quote{margin-top:8px}.ms-quote>summary{display:inline-flex;align-items:center;height:24px;padding:0 10px;border-radius:99px;background:#e6e3f3;color:#5b5781;font:900 15px/1 Lato,sans-serif;cursor:pointer;list-style:none}
.ms-quote>summary::-webkit-details-marker{display:none}.ms-quote[open]>summary{margin-bottom:10px}`;
// A phone: the fixed widths of a newsletter give way, so that its text stays readable.
const AFTER = "html,body{height:auto!important;min-height:0!important}@media (max-width:480px){table,td,th,div{min-width:0!important;max-width:100%!important}table[width],table[style*=width]{width:100%!important}}";

function HtmlFrame({ html, title }: { html: string; title: string }) {
  const frame = useRef<HTMLIFrameElement>(null);
  const [height, setHeight] = useState(60);
  const source = useMemo(() => html.replace("<head>", `<head><style>${lato()}${BASE}</style>`).replace("</head>", `<style>${AFTER}</style></head>`), [html]);
  const stop = useRef<() => void>(() => undefined);
  useEffect(() => () => stop.current(), []);

  const follow = () => {
    stop.current();
    const page = frame.current?.contentDocument;
    const root = page?.documentElement;
    if (!frame.current || !page?.body || !root) return;
    const measure = () => {
      // A newsletter laid out for a wide screen is shrunk to fit, never cut.
      root.style.removeProperty("zoom");
      const room = frame.current?.clientWidth ?? 0;
      const wide = page.body.scrollWidth;
      if (room > 0 && wide > room + 1) root.style.setProperty("zoom", String(room / wide));
      setHeight(Math.ceil(root.getBoundingClientRect().height) + 1);
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(page.body);
    observer.observe(frame.current);
    stop.current = () => observer.disconnect();
  };

  return (
    <iframe
      ref={frame}
      title={title}
      srcDoc={source}
      sandbox="allow-same-origin allow-popups allow-popups-to-escape-sandbox"
      onLoad={follow}
      style={{ height }}
      className="block w-full border-0"
    />
  );
}
