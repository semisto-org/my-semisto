import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { useNavigate } from "react-router";
import { useSearch, type Conversation } from "../../api/messaging";
import { TIMEZONE } from "../../lib/dates";
import { threadLink, linkToMessage } from "./Thread";
import { field as fieldClass, Dialog, focus } from "./Management";

// Chercher dans une conversation, comme `messagerie/recherche` en v1 : tous
// les mots tapés (accents et casse ignorés), « De : » parmi celles et ceux
// qui ont écrit ici, les 50 plus récents. Un résultat ouvre la conversation
// autour du message (ou son fil), le focus posé sur lui.

const KEYSTROKE_WAITING = 300;
const when = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { timeZone: TIMEZONE, day: "numeric", month: "long", year: "numeric", hour: "2-digit", minute: "2-digit" }).format(new Date(iso));

// Surligner les mots cherchés, accents et casse ignorés, en gardant le texte
// tel qu'il est écrit (`highlight_unaccented` en v1). Chaque caractère est
// replié seul et garde son index : « œ » ou un accent ne décalent rien.
// Comme `I18n.transliterate` au serveur : « œ » et « æ » valent « oe » et « ae ».
const fold = (t: string) =>
  t
    .normalize("NFD")
    .replace(/\p{Diacritic}/gu, "")
    .toLowerCase()
    .replace(/œ/g, "oe")
    .replace(/æ/g, "ae");
export function highlight(text: string, words: string[]): ReactNode[] {
  const needles = words.map((m) => fold(m.trim())).filter(Boolean);
  if (needles.length === 0) return [text];
  const car = [...text];
  let folded = "";
  const origin: number[] = [];
  car.forEach((c, i) => {
    const p = fold(c) || c.toLowerCase();
    for (const _ of p) origin.push(i);
    folded += p;
  });
  // Les plages trouvées, dans le texte d'origine, fusionnées si elles se touchent.
  const ranges: [number, number][] = [];
  for (const a of needles) {
    for (let at = folded.indexOf(a); at !== -1; at = folded.indexOf(a, at + a.length)) ranges.push([origin[at]!, origin[at + a.length - 1]! + 1]);
  }
  ranges.sort((x, y) => x[0] - y[0]);
  const merge: [number, number][] = [];
  for (const [d, f] of ranges) {
    const der = merge[merge.length - 1];
    if (der && d <= der[1]) der[1] = Math.max(der[1], f);
    else merge.push([d, f]);
  }
  const output: ReactNode[] = [];
  let cursor = 0;
  merge.forEach(([d, f], k) => {
    if (d > cursor) output.push(car.slice(cursor, d).join(""));
    output.push(
      <mark key={k} className="rounded bg-tuile-ble px-0.5 text-encre">
        {car.slice(d, f).join("")}
      </mark>,
    );
    cursor = f;
  });
  if (cursor < car.length) output.push(car.slice(cursor).join(""));
  return output;
}

// From md up, the search is a field in the conversation header and its
// results drop below it; on a phone, the magnifier button opens the dialog.
export function ConversationSearch({ hubId, c }: { hubId: number | null; c: Conversation }) {
  const [isOpen, setOpen] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  const label = c.location === "canal" ? "Rechercher dans ce canal" : "Rechercher dans cette conversation";
  return (
    <>
      <OnlineSearch hubId={hubId} c={c} label={label} />
      <button
        ref={trigger}
        type="button"
        aria-haspopup="dialog"
        aria-label={label}
        title={label}
        onClick={() => setOpen(true)}
        className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste md:hidden ${focus}`}
      >
        <svg aria-hidden="true" width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round">
          <circle cx="11" cy="11" r="7" />
          <path d="m20 20-3.5-3.5" />
        </svg>
      </button>
      {isOpen && <SearchDialog hubId={hubId} c={c} title={label} close={() => setOpen(false)} return_to={trigger} />}
    </>
  );
}

// Opening a result: a reply kept in its thread opens the thread; a root, or a
// reply also sent to the channel, opens in the conversation at the message (v1).
function useOpenResult(hubId: number | null, c: Conversation) {
  const navigate = useNavigate();
  return (r: Result) =>
    navigate(r.root_thread_id && !r.in_flow ? threadLink(c.location, c.id, r.root_thread_id, hubId, `message=${r.id}`) : linkToMessage(c.location, c.id, r.id, hubId));
}

function OnlineSearch({ hubId, c, label: label }: { hubId: number | null; c: Conversation; label: string }) {
  const [input, setInput] = useState("");
  const [isOpen, setOpen] = useState(false);
  const box = useRef<HTMLDivElement>(null);
  const fieldRef = useRef<HTMLInputElement>(null);
  const listId = useId();
  const open = useOpenResult(hubId, c);
  const visible = isOpen && input.trim() !== "";
  // A click outside closes the results; the typed words stay.
  useEffect(() => {
    if (!visible) return;
    const outside = (e: PointerEvent) => {
      if (!box.current?.contains(e.target as Node)) setOpen(false);
    };
    document.addEventListener("pointerdown", outside);
    return () => document.removeEventListener("pointerdown", outside);
  }, [visible]);
  return (
    <div
      ref={box}
      role="search"
      className="relative hidden md:block"
      onKeyDown={(e) => {
        if (e.key !== "Escape") return;
        e.preventDefault();
        e.stopPropagation();
        if (visible) setOpen(false);
        else setInput("");
        fieldRef.current?.focus();
      }}
    >
      <label className="relative flex items-center">
        <span className="sr-only">{label}</span>
        <span aria-hidden="true" className="pointer-events-none absolute left-2.5 text-texte-discret">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round">
            <circle cx="11" cy="11" r="7" />
            <path d="m20 20-3.5-3.5" />
          </svg>
        </span>
        <input
          ref={fieldRef}
          type="search"
          value={input}
          onChange={(e) => {
            setInput(e.target.value);
            setOpen(true);
          }}
          onClick={() => setOpen(true)}
          placeholder="Rechercher"
          aria-controls={visible ? listId : undefined}
          aria-expanded={visible}
          autoComplete="off"
          className={`h-[29px] w-40 rounded-icone border border-encre/20 bg-white pl-8 pr-2 text-pastille text-encre transition-[width] placeholder:text-texte-discret focus:w-64 lg:w-48 lg:focus:w-72 ${visible || input ? "w-64 lg:w-72" : ""} ${focus}`}
        />
      </label>
      {visible && (
        <div className="absolute right-0 top-full z-30 mt-2 w-[26rem] max-w-[calc(100vw-2rem)] rounded-[14px] border border-encre/10 bg-white p-3 shadow-menu">
          <SearchResults
            hubId={hubId}
            c={c}
            input={input}
            listId={listId}
            open_action={(r) => {
              setOpen(false);
              open(r);
            }}
          />
        </div>
      )}
    </div>
  );
}

type Result = NonNullable<ReturnType<typeof useSearch>["data"]>["results"][number];

// The author filter, the count, the results: shared by the header field and the dialog.
function SearchResults({ hubId, c, input, listId, open_action: open }: { hubId: number | null; c: Conversation; input: string; listId: string; open_action: (r: Result) => void }) {
  const [words, setWords] = useState("");
  const [de, setOf] = useState<number | null>(null);
  useEffect(() => {
    const t = window.setTimeout(() => setWords(input.trim()), input.trim() ? KEYSTROKE_WAITING : 0);
    return () => window.clearTimeout(t);
  }, [input]);
  const search = useSearch(hubId, c.location, c.id, words, de);
  const results = words ? (search.data?.results ?? []) : [];
  const inRoute = search.isFetching || words !== input.trim();
  const n = results.length;
  const account = search.data?.cap ? (n > 1 ? `Les ${n} messages les plus récents` : "Le message le plus récent") : `${n} message${n > 1 ? "s" : ""}`;
  return (
    <div className="flex flex-col gap-2">
      {(search.data?.authors.length ?? 0) > 1 && (
        <label className="flex flex-col gap-1 text-sm font-bold text-encre-douce">
          <span className="sr-only">Auteur</span>
          <select value={de ?? ""} onChange={(e) => setOf(e.target.value ? Number(e.target.value) : null)} className={`${fieldClass} font-normal`}>
            <option value="">De : tout le monde</option>
            {search.data!.authors.map((a) => (
              <option key={a.id} value={a.id}>
                De : {a.name}
              </option>
            ))}
          </select>
        </label>
      )}
      <p role="status" className="sr-only">
        {!words || inRoute ? "" : n === 0 ? "Aucun message ne contient ces mots." : `${account}.`}
      </p>
      {search.isError && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          La recherche n'a pas abouti. Réessaie.
        </p>
      )}
      {!words && !input.trim() ? (
        <p className="m-0 text-sm text-texte-discret">Tape un ou plusieurs mots. Les accents et les majuscules ne comptent pas.</p>
      ) : n === 0 ? (
        <p className="m-0 text-sm text-texte-discret">{inRoute ? "Recherche…" : "Aucun message ne contient ces mots."}</p>
      ) : (
        <>
          <p aria-hidden="true" className="m-0 text-pastille font-bold text-texte-discret">
            {account}
          </p>
          <ul id={listId} aria-label="Résultats" aria-busy={inRoute || undefined} className="m-0 max-h-[min(24rem,50dvh)] list-none overflow-y-auto rounded-lg border border-encre/10 p-1">
            {results.map((r) => (
              <li key={r.id}>
                <button
                  type="button"
                  onClick={() => open(r)}
                  className={`flex min-h-11 w-full flex-col items-start gap-0.5 rounded-lg px-2 py-2 text-left hover:bg-survol-liste ${focus}`}
                >
                  <span className="text-sm text-texte-discret">
                    <span className="font-bold text-encre">{r.author?.name ?? "Quelqu'un"}</span>, {when(r.created_at)}
                    {r.root_thread_id && !r.in_flow ? ", dans un fil" : ""}
                  </span>
                  <span className="line-clamp-3 text-[15px] text-encre [overflow-wrap:anywhere]">{highlight(r.excerpt, search.data?.words ?? [])}</span>
                </button>
              </li>
            ))}
          </ul>
        </>
      )}
    </div>
  );
}

function SearchDialog({
  hubId,
  c,
  title: title,
  close: close,
  return_to: back,
}: {
  hubId: number | null;
  c: Conversation;
  title: string;
  close: () => void;
  return_to: React.RefObject<HTMLElement | null>;
}) {
  const [input, setInput] = useState("");
  const withoutBack = useRef(false);
  const listId = useId();
  const go = useOpenResult(hubId, c);
  return (
    <Dialog title={title} close={close} return_to={back} withoutBack={withoutBack}>
      <div className="flex flex-col gap-2">
        <label className="flex flex-col gap-1 text-sm font-bold text-encre-douce">
          Mots à chercher
          <input
            type="search"
            value={input}
            onChange={(e) => setInput(e.target.value)}
            placeholder={`Rechercher dans ${c.name}`}
            aria-controls={listId}
            autoComplete="off"
            className={`${fieldClass} font-normal`}
          />
        </label>
        <SearchResults
          hubId={hubId}
          c={c}
          input={input}
          listId={listId}
          open_action={(r) => {
            withoutBack.current = true;
            close();
            go(r);
          }}
        />
      </div>
    </Dialog>
  );
}
