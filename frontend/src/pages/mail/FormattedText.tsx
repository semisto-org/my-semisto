import "../../styles/mail.css";
import { parse, parseInline, type List, type Run } from "./markup";

// What is written in the editor, shown: bold, italic, lists.

export const Runs = ({ runs }: { runs: Run[] }) => runs.map((r, i) => (r.bold && r.italic ? <strong key={i}><em>{r.text}</em></strong> : r.bold ? <strong key={i}>{r.text}</strong> : r.italic ? <em key={i}>{r.text}</em> : r.text));

/** A few words of it, over one line or several. */
export const Inline = ({ text }: { text: string }) => <Runs runs={parseInline(text)} />;

function Items({ list }: { list: List }) {
  const items = list.items.map((item, i) => (
    <li key={i}>
      <Runs runs={item.runs} />
      {item.lists.map((l, j) => <Items key={j} list={l} />)}
    </li>
  ));
  return list.ordered ? <ol start={list.start}>{items}</ol> : <ul>{items}</ul>;
}

export function FormattedText({ body, className = "" }: { body: string; className?: string }) {
  return (
    <div className={`mail-text ${className}`}>
      {parse(body).map((b, i) => (b.type === "list" ? <Items key={i} list={b} /> : <p key={i}>{b.runs.length ? <Runs runs={b.runs} /> : <br />}</p>))}
    </div>
  );
}
