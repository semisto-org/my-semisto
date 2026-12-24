import { useEffect, useId, useState, type KeyboardEvent } from "react";
import { useMailRecipients, type MailAddress } from "../../api/mail";
import { Icon } from "../../ui/Icon";
import { readAddresses } from "./draft";
import { addressName } from "./format";

// Who an email goes to: one types an address or part of a name, the people we
// already wrote with are offered. An address is taken on Enter, a comma, or when
// leaving the field.
export function RecipientField({ label, value, onChange, autoFocus = false, children }: { label: string; value: MailAddress[]; onChange: (people: MailAddress[]) => void; autoFocus?: boolean; children?: React.ReactNode }) {
  const [text, setText] = useState("");
  const [query, setQuery] = useState("");
  const [active, setActive] = useState(-1);
  const [focused, setFocused] = useState(false);
  const id = useId();
  useEffect(() => {
    const timer = window.setTimeout(() => setQuery(text.trim()), 200);
    return () => window.clearTimeout(timer);
  }, [text]);
  const known = useMailRecipients(query);
  const taken = new Set(value.map((p) => p.email));
  const offers = focused && text.trim().length >= 2 ? (known.data ?? []).filter((p) => !taken.has(p.email)) : [];

  const add = (people: MailAddress[], rest = "") => {
    const fresh = people.filter((p, i) => !taken.has(p.email) && people.findIndex((q) => q.email === p.email) === i);
    if (fresh.length) onChange([...value, ...fresh]);
    setText(rest);
    setActive(-1);
  };
  const take = () => {
    const { found, rest } = readAddresses(text);
    if (found.length) add(found, rest);
    return found.length > 0;
  };

  const onKeyDown = (e: KeyboardEvent) => {
    if ((e.key === "ArrowDown" || e.key === "ArrowUp") && offers.length) {
      e.preventDefault();
      setActive((a) => Math.min(Math.max(a + (e.key === "ArrowDown" ? 1 : -1), 0), offers.length - 1));
    } else if (e.key === "Enter" || e.key === "," || e.key === ";") {
      const offer = e.key === "Enter" ? (offers[active] ?? (readAddresses(text).found.length ? undefined : offers[0])) : undefined;
      if (e.key === "Enter" || text.trim()) e.preventDefault();
      if (offer) add([offer]);
      else take();
    } else if (e.key === "Backspace" && !text && value.length) {
      onChange(value.slice(0, -1));
    } else if (e.key === "Escape" && offers.length) {
      e.stopPropagation();
      setFocused(false);
    }
  };

  return (
    <div className="relative flex min-h-11 items-start gap-2 border-b border-encre/8 py-1.5 @min-[44rem]/mail:min-h-9">
      <label htmlFor={id} className="w-10 flex-none pt-1.5 text-secondaire text-texte-discret @min-[44rem]/mail:pt-1">{label}</label>
      <div className="flex min-w-0 flex-1 flex-wrap items-center gap-1">
        {value.map((p) => (
          <span key={p.email} title={p.email ?? undefined} className="inline-flex h-8 max-w-full items-center rounded-full bg-tuile-lavande pl-3 text-secondaire font-bold text-encre @min-[44rem]/mail:h-[26px]">
            <span className="truncate">{addressName(p)}</span>
            <button type="button" aria-label={`Retirer ${addressName(p)}`} onClick={() => onChange(value.filter((q) => q.email !== p.email))} className="inline-flex h-8 w-8 flex-none items-center justify-center rounded-full text-prune hover:text-encre focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune @min-[44rem]/mail:h-[26px] @min-[44rem]/mail:w-[26px]">
              <Icon name="fermer" size={12} />
            </button>
          </span>
        ))}
        <input
          id={id}
          type="text"
          inputMode="email"
          autoCapitalize="none"
          autoCorrect="off"
          autoComplete="off"
          spellCheck={false}
          role="combobox"
          aria-expanded={offers.length > 0}
          aria-controls={`${id}-list`}
          aria-activedescendant={offers[active] ? `${id}-${active}` : undefined}
          autoFocus={autoFocus}
          value={text}
          onChange={(e) => {
            const typed = e.target.value;
            // Several addresses pasted at once.
            if (/[,;\n]/.test(typed)) {
              const { found, rest } = readAddresses(typed);
              if (found.length) return add(found, rest);
            }
            setText(typed);
            setActive(-1);
            setFocused(true);
          }}
          onFocus={() => setFocused(true)}
          onBlur={() => {
            setFocused(false);
            take();
          }}
          onKeyDown={onKeyDown}
          className="h-8 min-w-8 flex-1 focus:min-w-32 border-0 bg-transparent p-0 text-base text-encre focus:outline-none @min-[44rem]/mail:h-[26px] @min-[44rem]/mail:text-courant"
        />
      </div>
      {children}
      {offers.length > 0 && (
        <ul id={`${id}-list`} role="listbox" aria-label={`${label}, propositions`} className="absolute left-10 right-0 top-full z-30 m-0 max-h-64 list-none overflow-y-auto rounded-menu bg-white p-1.5 shadow-menu">
          {offers.map((p, i) => (
            <li
              key={p.email}
              id={`${id}-${i}`}
              role="option"
              aria-selected={i === active}
              onPointerDown={(e) => e.preventDefault()}
              onMouseEnter={() => setActive(i)}
              onClick={() => add([p])}
              className={`flex min-h-11 cursor-pointer flex-col justify-center rounded-[10px] px-2.5 py-1 @min-[44rem]/mail:min-h-10 ${i === active ? "bg-survol-liste" : ""}`}
            >
              <span className="truncate text-courant font-bold">{addressName(p)}</span>
              {p.name && <span className="truncate text-libelle text-texte-discret">{p.email}</span>}
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
