import { Fragment, useMemo, type ReactNode } from "react";
import { Link } from "react-router";
import type { MapMessage } from "../../../api/mapRooms";
import { FUSEAU, heure, ilYa } from "../../../lib/dates";
import { Avatar } from "../../../ui/Avatar";
import { Icon } from "../../../ui/Icon";
import { DocumentLink, Photo, VoiceNote } from "./MapFiles";
import { NumberPin } from "./MapOutline";
import { formatBlocks, tokenize, type Mark, type Span } from "./messageFormat";

// One message of a map's discussion, laid out like those of the Messagerie
// (`LigneDuFil`), with what only a map has: the spot it is pinned to and the
// elements it names. To read: answers are written in Terranova.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const MARKS: Record<Mark, (inner: ReactNode) => ReactNode> = {
  bold: (inner) => <strong>{inner}</strong>,
  italic: (inner) => <em>{inner}</em>,
  strike: (inner) => <s className="text-texte-discret">{inner}</s>,
  code: (inner) => <code className="rounded bg-canevas px-1 text-[0.9em]">{inner}</code>,
};

function Body({ m }: { m: MapMessage }) {
  const blocks = useMemo(() => formatBlocks(m.body), [m.body]);
  const plain = (text: string) =>
    tokenize(text, m.mentions, m.elements).map((token, i) => {
      if (token.kind === "text") return <Fragment key={i}>{token.value}</Fragment>;
      if (token.kind === "mention")
        return (
          <span key={i} className="rounded bg-tuile-lavande px-1 font-bold text-encre">
            {token.value}
          </span>
        );
      const url = token.kind === "element" ? token.url : token.value;
      return (
        <a
          key={i}
          href={url}
          target="_blank"
          rel="noopener noreferrer"
          className={token.kind === "element" ? "font-bold text-pole-heroes-texte" : "text-prune underline"}
        >
          {token.value}
        </a>
      );
    });
  const inline = (spans: Span[]) =>
    spans.map((span, i) => (
      <Fragment key={i}>
        {span.marks.reduceRight<ReactNode>((inner, mark) => MARKS[mark](inner), span.marks.includes("code") ? span.text : plain(span.text))}
      </Fragment>
    ));
  return (
    <div className="flex min-w-0 flex-col gap-1 text-[15px] leading-relaxed text-encre [overflow-wrap:anywhere]">
      {blocks.map((block, i) => {
        if (block.kind === "text")
          return (
            <p key={i} className="m-0 whitespace-pre-wrap">
              {inline(block.spans)}
            </p>
          );
        if (block.kind === "quote")
          return (
            <blockquote key={i} className="m-0 whitespace-pre-wrap border-l-4 border-encre/15 pl-3 text-encre-douce">
              {inline(block.spans)}
            </blockquote>
          );
        const items = block.items.map((item, j) => <li key={j}>{inline(item)}</li>);
        return block.kind === "bullets" ? (
          <ul key={i} className="m-0 list-disc pl-6">
            {items}
          </ul>
        ) : (
          <ol key={i} start={block.start} className="m-0 list-decimal pl-6">
            {items}
          </ol>
        );
      })}
    </div>
  );
}

const chip = `inline-flex min-h-11 max-w-full items-center gap-2 rounded-ligne bg-pole-heroes-teinte/60 px-2.5 text-courant font-bold text-pole-heroes-texte no-underline hover:bg-pole-heroes-teinte md:min-h-8 ${focus}`;

export function MapMessageRow({
  m,
  hubId,
  mapId,
  mapUrl,
  joined = false,
  spot,
  answers,
  threadLink,
}: {
  m: MapMessage;
  hubId: number | null;
  mapId: number;
  mapUrl: string;
  // Same author a few minutes after: neither avatar nor name.
  joined?: boolean;
  // The number of its spot on the sketch of the place.
  spot?: number;
  answers?: MapMessage[];
  threadLink?: string;
}) {
  const name = m.mine ? "Toi" : (m.author.name ?? "Quelqu'un");
  const said = new Set(tokenize(m.body, m.mentions, m.elements).flatMap((t) => (t.kind === "element" ? [t.url] : [])));
  const others = m.elements.filter((e) => !said.has(e.url));
  // The one element it names is what the spot is called.
  const called = m.location && m.elements.length === 1 ? m.elements[0]!.name : null;
  const chips = called ? [] : others;
  const where = { hubId, mapId, messageId: m.id };
  return (
    <article
      className={`group/msg flex gap-2.5 rounded-ligne px-2 hover:bg-canevas/70 focus-within:bg-canevas/70 md:gap-3 md:px-3 ${joined ? "py-0.5" : "mt-1.5 pb-0.5 pt-1.5"}`}
    >
      <span className="w-9 flex-none">
        {joined ? (
          <time
            dateTime={m.created_at}
            aria-hidden="true"
            className="hidden pt-[3px] text-right text-[11px] leading-5 text-texte-discret group-hover/msg:block"
          >
            {heure(m.created_at)}
          </time>
        ) : (
          <span className="block pt-0.5">
            <Avatar name={m.author.name ?? "?"} size={36} />
          </span>
        )}
      </span>
      <div className="min-w-0 flex-1">
        {joined ? (
          <p className="sr-only">
            {name}, {heure(m.created_at)}
          </p>
        ) : (
          <p className="m-0 flex flex-wrap items-baseline gap-x-2">
            <span className="text-courant font-black text-encre">{name}</span>
            <time
              dateTime={m.created_at}
              className="text-pastille text-texte-discret"
              title={new Intl.DateTimeFormat("fr-BE", { dateStyle: "full", timeStyle: "short", timeZone: FUSEAU }).format(new Date(m.created_at))}
            >
              {heure(m.created_at)}
            </time>
            {m.edited && <span className="text-pastille text-texte-discret">modifié</span>}
          </p>
        )}
        {m.deleted ? (
          <p className="m-0 text-[15px] italic text-texte-discret">Message supprimé.</p>
        ) : (
          <>
            {m.body && <Body m={m} />}
            {m.voice && <VoiceNote {...where} voice={m.voice} author={m.author.name ?? "quelqu'un"} />}
            {m.photo && <Photo {...where} photo={m.photo} mapUrl={mapUrl} />}
            {m.document && <DocumentLink {...where} document={m.document} />}
            {(m.location || chips.length > 0) && (
              <p className="m-0 mt-1.5 flex flex-wrap gap-1.5">
                {m.location && (
                  <a href={`${mapUrl}?message=${m.id}`} target="_blank" rel="noopener noreferrer" className={chip}>
                    {spot ? <NumberPin n={spot} /> : <Icon name="lieu" size={15} />}
                    {called && <span className="min-w-0 truncate">{called}</span>}
                    <span className="flex-none font-normal">Voir sur la carte</span>
                  </a>
                )}
                {chips.map((e) => (
                  <a key={e.id} href={e.url} target="_blank" rel="noopener noreferrer" className={chip}>
                    <Icon name="lieu" size={15} />
                    <span className="min-w-0 truncate">{e.name}</span>
                  </a>
                ))}
              </p>
            )}
          </>
        )}
        {(m.applause.count > 0 || m.to_check_on_site || (answers && answers.length > 0 && threadLink)) && (
          <p className="m-0 mb-1 mt-1.5 flex flex-wrap items-center gap-1.5">
            {m.applause.count > 0 && (
              <span
                title={m.applause.names.join(", ")}
                className={`inline-flex h-7 items-center gap-1.5 rounded-full border px-2.5 text-pastille font-bold text-encre ${m.applause.mine ? "border-prune/40 bg-tuile-lavande" : "border-encre/12 bg-white"}`}
              >
                <span aria-hidden="true">👏</span>
                <span aria-hidden="true">{m.applause.count}</span>
                <span className="sr-only">
                  Applaudi par {m.applause.names.join(", ")}
                  {m.applause.count > m.applause.names.length && " et d'autres"}
                </span>
              </span>
            )}
            {m.to_check_on_site && (
              <span className="inline-flex h-7 items-center rounded-full bg-tuile-ble px-2.5 text-pastille font-bold text-encre">
                {m.to_check_on_site.done ? "Vu sur place" : "À voir sur place"}
              </span>
            )}
            {answers && answers.length > 0 && threadLink && (
              <Link
                to={threadLink}
                data-map-thread={m.id}
                className={`inline-flex min-h-11 items-center gap-1.5 rounded-full bg-survol-liste pl-1 pr-3 text-pastille font-bold text-prune no-underline hover:bg-tuile-lavande md:min-h-7 ${focus}`}
              >
                <Avatar name={answers[answers.length - 1]!.author.name ?? "?"} size={20} outline={false} />
                <Icon name="fil" size={13} />
                {answers.length} réponse{answers.length > 1 ? "s" : ""}
                <span className="font-normal text-texte-discret">{ilYa(answers[answers.length - 1]!.created_at)}</span>
              </Link>
            )}
          </p>
        )}
      </div>
    </article>
  );
}
