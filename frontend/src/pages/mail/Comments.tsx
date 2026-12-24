import { Fragment, useEffect, useId, useLayoutEffect, useMemo, useRef, useState, type KeyboardEvent, type ReactNode } from "react";
import { ApiError } from "../../api/client";
import { useAddMailComment, useEditMailComment, useRemoveMailComment, type Discussed, type MailAddress, type MailComment, type MailOverview, type MailPerson } from "../../api/mail";
import { useHauteurClavier } from "../../lib/clavier";
import { Avatar } from "../../ui/Avatar";
import { Button, FOCUS } from "../../ui/Button";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Icon } from "../../ui/Icon";
import { keepNote, readNote } from "./draft";
import { calledName, commentDate, longDate } from "./format";
import { withLinks } from "./MessageBody";
import { NovaMark } from "./Nova";
import { Popover, popoverItem } from "./Popover";

// What the team says to itself under the emails, always on yellow: nobody can
// take it for an answer. « @Camille » calls someone who has the Mail space.

/** `MailComment::BODY_MAX` on the server. */
const BODY_MAX = 5000;

/** Everyone a comment may call. */
const callable = ({ people, nova }: MailOverview) => (nova ? [...people, nova] : people);

const flat = (text: string) => text.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

export function refusal(e: unknown): string {
  return e instanceof ApiError && e.code === "impersonation_refused" ? "On ne commente pas au nom de quelqu'un d'autre." : "Ça n'a pas marché. Réessaie.";
}

export function Comments({ place, comments, correspondent, overview }: { place: Discussed; comments: MailComment[]; correspondent: MailAddress; overview: MailOverview }) {
  const outsider = calledName(correspondent);
  const what = comments.length > 1 ? "ces commentaires" : "ce commentaire";
  return (
    <section aria-label="Commentaires de l'équipe" data-comments="" className="flex flex-none flex-col gap-3 rounded-2xl bg-tuile-ble px-3.5 pb-3.5 pt-3 @min-[44rem]/mail:ml-12">
      <p className="m-0 flex items-center gap-2 text-secondaire font-bold text-ton-attention">
        <Icon name="cadenas" size={15} />
        <span className="min-w-0 [overflow-wrap:anywhere]">{outsider ? `Entre nous, ${outsider} ne voit pas ${what}` : "Entre nous"}</span>
      </p>
      <ul className="m-0 flex list-none flex-col gap-3 p-0">
        {comments.map((c) => <Comment key={c.id} comment={c} place={place} overview={overview} />)}
      </ul>
    </section>
  );
}

/** `plain`: beside a newsletter, where nobody answers anyone, away from the yellow. */
export function Comment({ comment: c, place, overview, plain = false }: { comment: MailComment; place: Discussed; overview: MailOverview; plain?: boolean }) {
  const [doing, setDoing] = useState<"edit" | "remove" | null>(null);
  const edit = useEditMailComment(place);
  const remove = useRemoveMailComment(place);
  const [text, setText] = useState(c.body);
  const problem = edit.error ?? remove.error;
  const row = useRef<HTMLLIElement>(null);
  useEffect(() => { if (doing) row.current?.scrollIntoView({ block: "nearest" }); }, [doing]);
  const stop = () => {
    setDoing(null);
    edit.reset();
    remove.reset();
  };
  const save = () => {
    if (edit.isPending || !text.trim()) return;
    if (text.trim() === c.body) return stop();
    edit.mutate({ comment: c.id, body: text }, { onSuccess: stop });
  };

  return (
    <li ref={row} data-comment={c.id} className="group flex scroll-mb-7 items-start gap-2.5">
      {c.nova ? <NovaMark size={plain ? 28 : 24} /> : <Avatar name={c.author?.name ?? "Ancien membre"} size={plain ? 28 : 24} outline={false} />}
      <div className="min-w-0 flex-1">
        <p className="m-0 text-courant leading-6 text-encre">
          <strong className="font-black">{c.author?.short_name ?? "Ancien membre"}</strong>{" "}
          <span className="text-encre-douce" title={longDate(c.at)}>{commentDate(c.at)}{c.edited && " · modifié"}</span>
        </p>
        {c.thinking ? (
          <p role="status" className="m-0 animate-pulse text-courant leading-normal text-encre-douce motion-reduce:animate-none">Je regarde…</p>
        ) : doing === "edit" ? (
          <div className="mt-1 flex flex-col gap-2">
            <div className={`rounded-champ border bg-white px-3 py-1.5 ${plain ? "border-filet-champ" : "border-ton-attention/40"}`}>
              <CommentField label="Modifier ton commentaire" value={text} onChange={setText} overview={overview} onSubmit={save} onEscape={stop} />
            </div>
            <div className="flex flex-wrap gap-2">
              <Button variant="primary" onClick={save} aria-disabled={edit.isPending || !text.trim() || undefined}>{edit.isPending ? "Un instant…" : "Enregistrer"}</Button>
              <Button onClick={stop}>Annuler</Button>
            </div>
          </div>
        ) : (
          <p className="m-0 whitespace-pre-wrap text-courant leading-normal text-encre [overflow-wrap:anywhere]"><WithMentions text={c.body} people={callable(overview)} /></p>
        )}
        {doing === "remove" && (
          <div className="mt-2">
            <ConfirmationEnLigne texte="Supprimer ce commentaire ?" libelle="Supprimer" danger nommeeParLaQuestion envoi={remove.isPending} onConfirmer={() => remove.mutate(c.id)} onAnnuler={stop} />
          </div>
        )}
        {problem && <p role="alert" className="m-0 mt-1 text-secondaire font-bold text-alerte">{refusal(problem)}</p>}
      </div>
      {(c.mine || (c.nova && !c.thinking)) && doing === null && (
        <span className="-my-2.5 -mr-2.5 flex-none transition-opacity @min-[44rem]/mail:my-[-3px] @min-[44rem]/mail:mr-0 [@media(hover:hover)]:opacity-0 focus-within:opacity-100 group-hover:opacity-100 has-[[aria-expanded=true]]:opacity-100">
          <Popover label={c.mine ? "Modifier ou supprimer" : "Supprimer"} width="w-48" className={`inline-flex h-11 w-11 items-center justify-center rounded-full @min-[44rem]/mail:h-[29px] @min-[44rem]/mail:w-[29px] ${plain ? "text-prune hover:bg-tuile-lavande" : "text-ton-attention hover:bg-ton-attention/10"}`} trigger={<Icon name="points" size={16} />}>
            {(close) => (
              <>
                {c.mine && <button type="button" className={popoverItem} onClick={() => { close(); setText(c.body); setDoing("edit"); }}><Icon name="crayon" size={16} />Modifier</button>}
                <button type="button" className={popoverItem} onClick={() => { close(); setDoing("remove"); }}><Icon name="corbeille" size={16} />Supprimer</button>
              </>
            )}
          </Popover>
        </span>
      )}
    </li>
  );
}

// « @Camille Lambert » or « @Camille », as the server recognises them (`MentionScan`).
function WithMentions({ text, people }: { text: string; people: MailPerson[] }) {
  const called = useMemo(() => {
    const names = [...new Set(people.flatMap((p) => [p.name, p.short_name]))].filter(Boolean).sort((a, b) => b.length - a.length);
    return names.length ? new RegExp(`(?<![\\p{L}\\d@])(@(?:${names.map((n) => n.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join("|")}))(?![\\p{L}\\d'-])`, "giu") : null;
  }, [people]);
  if (!called) return withLinks(text);
  return text.split(called).map((part, i) =>
    i % 2 === 0 ? <Fragment key={i}>{withLinks(part)}</Fragment> : <span key={i} className="rounded-md bg-tuile-lavande px-1.5 py-px font-bold text-prune">{part}</span>,
  );
}

/** Tabs of the place where one writes: to the correspondent, or between us. */
export function WritingTabs({ current, answerLabel = "Répondre", onSwitch }: { current: "answer" | "comment"; answerLabel?: string; onSwitch?: () => void }) {
  const tab = (mode: "answer" | "comment", label: string) => (
    <button
      type="button"
      aria-pressed={current === mode}
      onClick={current === mode ? undefined : onSwitch}
      className={`h-[31px] rounded-ligne px-3 text-secondaire text-encre ${current === mode ? `font-black ${mode === "answer" ? "bg-tuile-lavande" : "bg-white"}` : "font-bold hover:bg-encre/5"} ${FOCUS}`}
    >
      {label}
    </button>
  );
  return (
    <div role="group" aria-label="Écrire" className="hidden flex-none gap-1 @min-[44rem]/mail:flex">
      {(current === "answer" || onSwitch) && tab("answer", answerLabel)}
      {(current === "comment" || onSwitch) && tab("comment", "Commenter")}
    </div>
  );
}

// Docked under the conversation on every screen: one comments what one is reading.
export function CommentBox({ place, overview, answerLabel, onAnswer, onClose, onAdded }: { place: Discussed; overview: MailOverview; /** What one writes to the correspondent, when it is not « Répondre ». */ answerLabel?: string; onAnswer?: () => void; onClose: () => void; onAdded: (comment: MailComment) => void }) {
  const [text, setText] = useState(() => readNote(overview.me, place));
  const add = useAddMailComment(place);
  const keyboard = useHauteurClavier();
  useEffect(() => keepNote(overview.me, place, text), [overview.me, place, text]);

  const send = () => {
    if (add.isPending || !text.trim()) return;
    add.mutateAsync(text).then(
      (comment) => {
        keepNote(overview.me, place, "");
        onAdded(comment);
      },
      () => undefined,
    );
  };

  return (
    <section
      aria-label="Commenter"
      style={keyboard ? { marginBottom: keyboard } : undefined}
      className="flex max-h-[62%] flex-none flex-col rounded-b-carte bg-tuile-ble @min-[44rem]/mail:mx-6 @min-[44rem]/mail:mb-5 @min-[44rem]/mail:rounded-2xl @min-[44rem]/mail:border-[1.5px] @min-[44rem]/mail:border-ton-attention/40"
    >
      <header className="flex flex-none items-center gap-2 pl-4 pr-2 pt-1 @min-[44rem]/mail:px-2.5 @min-[44rem]/mail:pt-2">
        <WritingTabs current="comment" answerLabel={answerLabel} onSwitch={onAnswer} />
        <span className="flex min-w-0 flex-1 items-center gap-1.5 text-secondaire font-bold text-ton-attention @min-[44rem]/mail:justify-end @min-[44rem]/mail:font-normal">
          <Icon name="cadenas" size={14} />
          <span className="truncate">Visible par l'équipe seulement</span>
        </span>
        <button type="button" onClick={onClose} aria-label="Fermer" data-hint="Fermer" className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-full text-ton-attention hover:bg-ton-attention/10 @min-[44rem]/mail:h-[29px] @min-[44rem]/mail:w-[29px] ${FOCUS}`}>
          <Icon name="fermer" size={16} />
        </button>
      </header>
      <div className="px-4 py-1 @min-[44rem]/mail:px-3.5 @min-[44rem]/mail:pt-2">
        <CommentField label="Ton commentaire" placeholder="Écris à l'équipe, @ pour appeler quelqu'un" value={text} onChange={(t) => { add.reset(); setText(t); }} overview={overview} onSubmit={send} />
      </div>
      {add.error && <p role="alert" className="m-0 px-4 pt-1 text-secondaire font-bold text-alerte @min-[44rem]/mail:px-3.5">{refusal(add.error)}</p>}
      <footer className="flex flex-none px-4 pb-3 pt-2 @min-[44rem]/mail:px-3.5 @min-[44rem]/mail:pb-2.5">
        <Button variant="primary" onClick={send} aria-disabled={add.isPending || !text.trim() || undefined}>{add.isPending ? "Un instant…" : "Commenter"}</Button>
      </footer>
    </section>
  );
}

const CALLING = /(?:^|[\s(])@([\p{L}\d'-]*)$/u;
const SUGGESTIONS_MAX = 5;

export function CommentField({ label, placeholder, value, onChange, overview, onSubmit, onEscape, plain = false }: {
  label: string;
  placeholder?: string;
  value: string;
  onChange: (text: string) => void;
  overview: MailOverview;
  onSubmit: () => void;
  onEscape?: () => void;
  /** Always there, one line high, without taking the focus. */
  plain?: boolean;
}): ReactNode {
  const field = useRef<HTMLTextAreaElement>(null);
  const list = useId();
  const [asked, setAsked] = useState<string | null>(null);
  const [active, setActive] = useState(0);
  const caret = useRef<number | null>(null);
  const others = callable(overview).filter((p) => p.id !== overview.me);
  const found = asked === null ? [] : others.filter((p) => flat(p.name).split(/\s+/).some((w) => w.startsWith(flat(asked))) || flat(p.name).startsWith(flat(asked))).slice(0, SUGGESTIONS_MAX);
  const open = found.length > 0;
  const chosen = Math.min(active, found.length - 1);

  useEffect(() => {
    const el = field.current;
    if (plain) return;
    el?.focus({ preventScroll: true });
    el?.setSelectionRange(el.value.length, el.value.length);
  }, [plain]);

  useLayoutEffect(() => {
    const el = field.current;
    if (!el) return;
    el.style.height = "auto";
    el.style.height = `${el.scrollHeight}px`;
    if (caret.current !== null) {
      el.setSelectionRange(caret.current, caret.current);
      caret.current = null;
    }
  }, [value]);

  const look = () => {
    const el = field.current;
    if (!el) return;
    const next = el.selectionStart === el.selectionEnd ? (CALLING.exec(el.value.slice(0, el.selectionStart))?.[1] ?? null) : null;
    if (next !== asked) setActive(0);
    setAsked(next);
  };

  const pick = (person: MailPerson) => {
    const el = field.current;
    if (!el || asked === null) return;
    // Two people with the same first name: the whole name says which.
    const name = others.filter((p) => p.short_name === person.short_name).length > 1 ? person.name : person.short_name;
    const start = el.selectionStart - asked.length;
    const after = value.slice(el.selectionStart);
    const said = `${name}${/^\s/.test(after) ? "" : " "}`;
    caret.current = start + said.length;
    onChange(value.slice(0, start) + said + after);
    setAsked(null);
    el.focus({ preventScroll: true });
  };

  const onKeyDown = (e: KeyboardEvent) => {
    if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) {
      e.preventDefault();
      return onSubmit();
    }
    if (open) {
      if (e.key === "ArrowDown" || e.key === "ArrowUp") {
        e.preventDefault();
        return setActive((chosen + (e.key === "ArrowDown" ? 1 : -1) + found.length) % found.length);
      }
      if (e.key === "Enter" || e.key === "Tab") {
        e.preventDefault();
        return pick(found[chosen]!);
      }
    }
    if (e.key === "Escape" && (open || onEscape)) {
      e.preventDefault();
      e.stopPropagation();
      if (open) setAsked(null);
      else onEscape?.();
    }
  };

  return (
    <div className="relative">
      {open && (
        <ul id={list} role="listbox" aria-label="Appeler quelqu'un" className="absolute bottom-full left-0 z-30 m-0 mb-1.5 w-64 max-w-full list-none rounded-menu bg-white p-1.5 shadow-menu">
          {found.map((p, i) => (
            <li
              key={p.id}
              id={`${list}-${p.id}`}
              role="option"
              aria-selected={i === chosen}
              // Before the field loses the focus.
              onPointerDown={(e) => { e.preventDefault(); pick(p); }}
              onPointerMove={() => setActive(i)}
              className={`flex min-h-11 cursor-pointer items-center gap-2.5 rounded-[10px] px-2.5 text-courant text-encre md:min-h-10 ${i === chosen ? "bg-tuile-lavande" : ""}`}
            >
              {p.id === overview.nova?.id ? <NovaMark size={24} /> : <Avatar name={p.name} size={24} outline={false} />}
              <span className="min-w-0 truncate">{p.name}</span>
            </li>
          ))}
        </ul>
      )}
      <textarea
        ref={field}
        rows={plain ? 1 : 2}
        aria-label={label}
        role="combobox"
        aria-autocomplete="list"
        aria-expanded={open}
        aria-controls={open ? list : undefined}
        aria-activedescendant={open ? `${list}-${found[chosen]!.id}` : undefined}
        placeholder={placeholder}
        maxLength={BODY_MAX}
        value={value}
        onChange={(e) => { onChange(e.target.value); look(); }}
        onSelect={look}
        onBlur={() => setAsked(null)}
        onKeyDown={onKeyDown}
        className={`block max-h-48 w-full resize-none overflow-y-auto border-0 bg-transparent p-0 text-base leading-normal text-encre focus:outline-none @min-[44rem]/mail:text-courant ${plain ? "placeholder:text-texte-discret" : "placeholder:text-ton-attention/80"}`}
      />
    </div>
  );
}
