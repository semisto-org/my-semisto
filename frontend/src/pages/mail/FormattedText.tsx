import { Fragment, type ReactNode } from "react";
import "../../styles/mail.css";
import { ADDRESS, parse, parseInline, type List, type Run } from "./markup";

// What is written in the editor, shown: bold, italic, links, lists.

const Address = ({ to, children }: { to: string; children: ReactNode }) => <a href={to} title={to} target="_blank" rel="noopener noreferrer">{children}</a>;

/** An address on its own can be followed too. */
const withAddresses = (text: string): ReactNode => {
  const found = [...text.matchAll(ADDRESS)];
  return found.length ? found.map((m, i) => <Fragment key={i}>{text.slice(i ? found[i - 1]!.index + found[i - 1]![0].length : 0, m.index)}<Address to={m[0]}>{m[0]}</Address>{i === found.length - 1 && text.slice(m.index + m[0].length)}</Fragment>) : text;
};

export const Runs = ({ runs }: { runs: Run[] }) =>
  runs.map((r, i) => {
    const text = r.link ? <Address to={r.link}>{r.text}</Address> : withAddresses(r.text);
    return r.bold && r.italic ? <strong key={i}><em>{text}</em></strong> : r.bold ? <strong key={i}>{text}</strong> : r.italic ? <em key={i}>{text}</em> : <Fragment key={i}>{text}</Fragment>;
  });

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
