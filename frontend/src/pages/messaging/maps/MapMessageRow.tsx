import { Fragment, useEffect, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link } from "react-router";
import type { MapMessage, MapPerson, MapRef } from "../../../api/mapRooms";
import { TIMEZONE, hour, itYa } from "../../../lib/dates";
import { Avatar } from "../../../ui/Avatar";
import { Icon } from "../../../ui/Icon";
import { RichEditor, type EditorHandle } from "../RichEditor";
import { menuItem as menuItemClass, FloatingMenu } from "../FloatingMenu";
import { DocumentLink, Photo, VoiceNote } from "./MapFiles";
import { NumberPin } from "./MapOutline";
import { formatBlocks, tokenize, type Mark, type Span } from "./messageFormat";
import { ClientTag } from "./ClientSide";
import { callable } from "./MapWriting";
import { htmlToSigns, signsToHtml } from "./messageSigns";

// One message of a map's discussion, laid out like those of the Messagerie
// (`ThreadRow`), with what only a map has: the spot it is pinned to and the
// elements it names. Its gestures are those of Terranova: applaud, answer in the
// thread, and change or delete what Terranova says this person may.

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

export type Gestures = {
  people: MapPerson[];
  applaud: (m: MapMessage) => void;
  // Null once it is saved, otherwise why it is not.
  edit: (m: MapMessage, body: string) => Promise<string | null>;
  remove: (m: MapMessage) => void;
};

const button = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold ${focus}`;
const shortcut = `hidden h-7 w-7 items-center justify-center rounded-md text-[15px] leading-none text-texte-discret no-underline hover:bg-survol-liste hover:text-encre md:inline-flex`;

function Editing({ m, gestures, close }: { m: MapMessage; gestures: Gestures; close: () => void }) {
  const field = useRef<EditorHandle>(null);
  const [initial] = useState(() => signsToHtml(m.body));
  const opened = useRef("");
  const [empty, setEmpty] = useState(false);
  const [saving, setSaving] = useState(false);
  const [failure, setFailure] = useState<string | null>(null);
  // Its words may all go only when something else is left of it.
  const wordsNeeded = !m.voice && !m.photo && !m.document;
  useEffect(() => {
    opened.current = field.current?.html() ?? "";
    field.current?.focus();
  }, []);
  const save = async (e: FormEvent) => {
    e.preventDefault();
    const html = field.current?.html() ?? "";
    const body = htmlToSigns(html);
    if (saving || (wordsNeeded && !body)) return;
    if (html === opened.current) return close();
    setFailure(null);
    setSaving(true);
    const why = await gestures.edit(m, body);
    setSaving(false);
    if (why) setFailure(why);
    else close();
  };
  return (
    <form onSubmit={(e) => void save(e)} className="mt-1 flex flex-col gap-2">
      <RichEditor
        ref={field}
        id={`map-edit-${m.id}`}
        emojis
        conversation
        lightMarks
        footer={(format) =>
          format && (
            <button
              type="button"
              aria-label="Mise en forme"
              title="Mise en forme"
              aria-pressed={format.open}
              aria-expanded={format.open}
              aria-controls={format.open ? format.barId : undefined}
              onMouseDown={(e) => e.preventDefault()}
              onClick={format.toggle}
              className={`inline-flex h-11 min-w-11 items-center justify-center rounded-lg px-2 text-[15px] font-bold tracking-tight text-encre-douce hover:bg-survol-liste aria-pressed:bg-tuile-lavande aria-pressed:text-encre md:h-8 md:min-w-8 ${focus}`}
            >
              <span aria-hidden="true">Aa</span>
            </button>
          )
        }
        label="Modifier ton message"
        initial={initial}
        onChange={(html) => setEmpty(!htmlToSigns(html))}
        onEscape={() => {
          close();
          return true;
        }}
        mentionnables={callable(gestures.people)}
      />
      {failure && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {failure}
        </p>
      )}
      <p className="m-0 flex flex-wrap justify-end gap-2">
        <button type="button" onClick={close} className={`${button} text-prune underline`}>
          Annuler
        </button>
        <button type="submit" aria-disabled={saving || (wordsNeeded && empty)} className={`${button} bg-encre text-white aria-disabled:opacity-60`}>
          {saving ? "Enregistrement…" : "Enregistrer"}
        </button>
      </p>
    </form>
  );
}

export function MapMessageRow({
  m,
  hubId,
  map,
  mapUrl,
  joined = false,
  spot,
  answers,
  threadLink,
  gestures,
}: {
  m: MapMessage;
  hubId: number | null;
  map: MapRef;
  mapUrl: string;
  // Same author a few minutes after: neither avatar nor name.
  joined?: boolean;
  // The number of its spot on the sketch of the place.
  spot?: number;
  answers?: MapMessage[];
  // Absent in the thread itself.
  threadLink?: string;
  // Absent on a closed project: it is only read.
  gestures?: Gestures;
}) {
  const [editing, setEditing] = useState(false);
  const menu = useRef<HTMLButtonElement>(null);
  // The menu steps aside for the editor, and takes the focus back after it.
  const edited = useRef(false);
  useEffect(() => {
    if (edited.current && !editing) menu.current?.focus({ preventScroll: true });
    edited.current = editing;
  }, [editing]);
  const active = gestures && !m.deleted ? gestures : null;
  const name = m.mine ? "Toi" : (m.author.name ?? "Quelqu'un");
  const said = new Set(tokenize(m.body, m.mentions, m.elements).flatMap((t) => (t.kind === "element" ? [t.url] : [])));
  const others = m.elements.filter((e) => !said.has(e.url));
  // The one element it names is what the spot is called.
  const called = m.location && m.elements.length === 1 ? m.elements[0]!.name : null;
  const chips = called ? [] : others;
  const where = { hubId, map, messageId: m.id };
  return (
    <article
      data-row={m.id}
      className={`group/msg relative flex gap-2.5 rounded-ligne px-2 hover:bg-canevas/70 focus-within:bg-canevas/70 md:gap-3 md:px-3 ${joined ? "py-0.5" : "mt-1.5 pb-0.5 pt-1.5"}`}
    >
      <span className="w-9 flex-none">
        {joined ? (
          <time
            dateTime={m.created_at}
            aria-hidden="true"
            className="hidden pt-[3px] text-right text-[11px] leading-5 text-texte-discret group-hover/msg:block"
          >
            {hour(m.created_at)}
          </time>
        ) : (
          <span className="block pt-0.5">
            <Avatar name={m.author.name ?? "?"} size={36} {...(m.client && { color: "var(--color-client)", src: null })} />
          </span>
        )}
      </span>
      <div className="min-w-0 flex-1">
        {/* Phone: the text flows around the ··· button, in the corner. */}
        {active && !editing && <span aria-hidden="true" className="float-right h-8 w-9 md:hidden" />}
        {joined ? (
          <p className="sr-only">
            {name}, {hour(m.created_at)}
          </p>
        ) : (
          <p className="m-0 flex flex-wrap items-baseline gap-x-2">
            <span className="text-courant font-black text-encre">{name}</span>
            {m.client && <ClientTag />}
            <time
              dateTime={m.created_at}
              className="text-pastille text-texte-discret"
              title={new Intl.DateTimeFormat("fr-BE", { dateStyle: "full", timeStyle: "short", timeZone: TIMEZONE }).format(new Date(m.created_at))}
            >
              {hour(m.created_at)}
            </time>
            {m.edited && <span className="text-pastille text-texte-discret">modifié</span>}
          </p>
        )}
        {m.deleted ? (
          <p className="m-0 text-[15px] italic text-texte-discret">Message supprimé.</p>
        ) : (
          <>
            {editing && active ? <Editing m={m} gestures={active} close={() => setEditing(false)} /> : m.body && <Body m={m} />}
            {m.voice && <VoiceNote {...where} voice={m.voice} author={m.author.name ?? "quelqu'un"} />}
            {m.photo && <Photo {...where} photo={m.photo} mapUrl={mapUrl} />}
            {m.document && <DocumentLink {...where} document={m.document} />}
            {(m.location || chips.length > 0) && (
              <p className="m-0 mt-1.5 flex flex-wrap gap-1.5">
                {m.location && (
                  <a href={`${mapUrl}?message=${m.id}`} target="_blank" rel="noopener noreferrer" className={chip}>
                    {spot ? <NumberPin n={spot} /> : <Icon name="place" size={15} />}
                    {called && <span className="min-w-0 truncate">{called}</span>}
                    <span className="flex-none font-normal">Voir sur la carte</span>
                  </a>
                )}
                {chips.map((e) => (
                  <a key={e.id} href={e.url} target="_blank" rel="noopener noreferrer" className={chip}>
                    <Icon name="place" size={15} />
                    <span className="min-w-0 truncate">{e.name}</span>
                  </a>
                ))}
              </p>
            )}
          </>
        )}
        {m.by_email && !m.deleted && (
          <p className="m-0 mt-1 flex items-center gap-1.5 text-pastille text-texte-discret">
            <Icon name="mail" size={14} /> Répondu par e-mail
          </p>
        )}
        {(m.applause.count > 0 || m.to_check_on_site || (answers && answers.length > 0 && threadLink)) && (
          <p className="m-0 mb-1 mt-1.5 flex flex-wrap items-center gap-1.5">
            {m.applause.count > 0 && <Applause m={m} toggle={active ? () => active.applaud(m) : undefined} />}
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
                <Icon name="thread" size={13} />
                {answers.length} réponse{answers.length > 1 ? "s" : ""}
                <span className="font-normal text-texte-discret">{itYa(answers[answers.length - 1]!.created_at)}</span>
              </Link>
            )}
          </p>
        )}
      </div>
      {active && !editing && (
        <div
          className={`absolute right-0 ${joined ? "-top-2" : "top-0"} md:-top-3.5 md:right-3 md:z-10 md:flex md:items-center md:gap-0.5 md:rounded-icone md:border md:border-encre/12 md:bg-white md:p-0.5 md:opacity-0 md:shadow-carte-douce md:group-focus-within/msg:opacity-100 md:group-hover/msg:opacity-100 md:has-[[aria-expanded=true]]:opacity-100`}
        >
          {/* Mouse shortcuts of the menu, which keeps every gesture for the keyboard. */}
          <button type="button" tabIndex={-1} title={applauseLabel(m)} aria-label={applauseLabel(m)} onClick={() => active.applaud(m)} className={shortcut}>
            👏
          </button>
          {threadLink && (
            <Link to={threadLink} state={{ composer: true }} tabIndex={-1} title="Répondre dans le fil" aria-label="Répondre dans le fil" className={shortcut}>
              <Icon name="thread" size={15} />
            </Link>
          )}
          <FloatingMenu messageId={m.id} label={`Actions sur ${m.mine ? "ton message" : `le message de ${name}`}`} bouton={menu}>
            {(choose, close) => (
              <>
                <button type="button" role="menuitem" onClick={choose(() => active.applaud(m))} className={menuItemClass}>
                  {applauseLabel(m)}
                </button>
                {threadLink && (
                  <Link to={threadLink} state={{ composer: true }} role="menuitem" onClick={close} className={`${menuItemClass} no-underline`}>
                    Répondre dans le fil
                  </Link>
                )}
                {m.can_edit && (
                  <button type="button" role="menuitem" onClick={choose(() => setEditing(true), false)} className={menuItemClass}>
                    Modifier
                  </button>
                )}
                {m.can_delete && (
                  <button type="button" role="menuitem" onClick={choose(() => active.remove(m))} className={`${menuItemClass} text-alerte!`}>
                    Supprimer
                  </button>
                )}
              </>
            )}
          </FloatingMenu>
        </div>
      )}
    </article>
  );
}

const applauseLabel = (m: MapMessage) => (m.applause.mine ? "Retirer ton applaudissement" : "Applaudir");

function Applause({ m, toggle }: { m: MapMessage; toggle?: () => void }) {
  const { count, mine, names } = m.applause;
  const look = `inline-flex h-8 min-w-11 items-center justify-center gap-1.5 rounded-full border px-2.5 text-pastille font-bold text-encre md:h-7 ${mine ? "border-prune/40 bg-tuile-lavande" : "border-encre/12 bg-white"}`;
  const who = `Applaudi par ${names.join(", ")}${count > names.length ? " et d'autres" : ""}`;
  const inside = (
    <>
      <span aria-hidden="true">👏</span>
      <span aria-hidden="true">{count}</span>
    </>
  );
  if (toggle)
    return (
      <button type="button" aria-pressed={mine} aria-label={`${who}. ${applauseLabel(m)}`} title={who} onClick={toggle} className={`${look} hover:border-prune/40 ${focus}`}>
        {inside}
      </button>
    );
  return (
    <span title={who} className={look}>
      {inside}
      <span className="sr-only">{who}</span>
    </span>
  );
}
