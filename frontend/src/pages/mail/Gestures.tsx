import { useId, useState, type KeyboardEvent, type ReactNode } from "react";
import type { MailBin, MailChange, MailConversation, MailPerson } from "../../api/mail";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { dayIn, reminderDay } from "./format";
import { Popover, popoverItem } from "./Popover";

// What one does with a conversation: who takes it, and where it stands.

export type Change = (change: Omit<MailChange, "id">) => void;

export const small = "inline-flex h-11 items-center gap-1.5 whitespace-nowrap rounded-full border border-encre/14 bg-white px-3.5 text-secondaire font-bold text-encre hover:bg-canevas @min-[44rem]/mail:h-[29px] @min-[44rem]/mail:px-[13px]";
export const round = "inline-flex h-11 w-11 flex-none items-center justify-center rounded-full bg-white text-prune shadow-carte-douce hover:bg-survol-liste";
export const square = "inline-flex h-[29px] w-[29px] flex-none items-center justify-center rounded-icone border border-encre/14 bg-white text-prune hover:bg-canevas";

export const flat = (text: string) => text.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

export function AssignButton({ conversation, me, people, onChange }: { conversation: MailConversation; me: number; people: MailPerson[]; onChange: Change }) {
  const { assignee: assigned } = conversation;
  const label = !assigned ? "Attribuer" : assigned.id === me ? "Attribuée à toi" : `Attribuée à ${assigned.short_name}`;
  return (
    <Popover
      label={label}
      align="left"
      width="w-72"
      className={`inline-flex h-9 min-w-0 max-w-full items-center gap-1.5 rounded-full border-encre/14 bg-white text-secondaire font-bold text-encre hover:bg-canevas @min-[44rem]/mail:h-[29px] @min-[44rem]/mail:border @min-[44rem]/mail:pr-2.5 ${assigned ? "px-1" : "border px-3 @min-[44rem]/mail:pl-2.5"}`}
      trigger={
        <>
          {assigned ? <Avatar name={assigned.name} size={21} outline={false} /> : <Icon name="memberSpace" size={15} />}
          <span className="max-w-[11rem] truncate">{label}</span>
          <Icon name="chevronDown" size={13} />
        </>
      }
    >
      {(close) => <PeopleList me={me} people={people} assignee={assigned} onPick={(id) => { close(); onChange({ assignee_id: id }); }} />}
    </Popover>
  );
}

export function PeopleList({ me, people, assignee: assigned, onPick }: { me: number; people: MailPerson[]; /** undefined: several conversations, given to different people. */ assignee: MailPerson | null | undefined; onPick: (id: number | null) => void }) {
  const mine = people.find((p) => p.id === me);
  const face = (name: string) => <Avatar name={name} size={24} outline={false} />;
  const choices: Choice[] = [
    ...(mine && assigned?.id !== me ? [{ id: me, label: "Je m'en occupe", words: mine.name, lead: face(mine.name), className: "font-bold" }] : []),
    ...people.filter((p) => p.id !== me && p.id !== assigned?.id).map((p) => ({ id: p.id, label: p.name, lead: face(p.name) })),
    ...(assigned === null ? [] : [{ id: null, label: assigned ? "Ne plus l'attribuer" : "Ne plus les attribuer", lead: <NoOne />, className: "text-texte-discret" }]),
  ];
  return <SearchList label="Personnes" search="Chercher une personne" none="Personne de ce nom" choices={choices} onPick={onPick} />;
}

export const NoOne = () => <span aria-hidden="true" className="inline-flex w-6 justify-center"><Icon name="close" size={15} /></span>;

export type Choice = { id: number | null; label: string; /** Found by them too. */ words?: string; lead: ReactNode; hint?: string; className?: string };

/** What one picks by typing a few letters: people, newsletters. `onType`: the server looks for them. */
export function SearchList({ label, search, none, choices, onPick, onType }: { label: string; search: string; none: string; choices: Choice[]; onPick: (id: number | null) => void; onType?: (typed: string) => void }) {
  const [query, setQuery] = useState("");
  const [active, setActive] = useState(0);
  const id = useId();
  const words = flat(query.trim());
  const shown = words && !onType ? choices.filter((c) => flat(`${c.label} ${c.words ?? ""}`).includes(words)) : choices;

  const onKeyDown = (e: KeyboardEvent) => {
    if (e.key === "ArrowDown" || e.key === "ArrowUp") {
      e.preventDefault();
      setActive((a) => Math.min(Math.max(a + (e.key === "ArrowDown" ? 1 : -1), 0), shown.length - 1));
    } else if (e.key === "Enter") {
      e.preventDefault();
      const choice = shown[active];
      if (choice) onPick(choice.id);
    }
  };

  return (
    <>
      <label className="relative mb-1.5 flex items-center">
        <span className="sr-only">{search}</span>
        <span aria-hidden="true" className="pointer-events-none absolute left-3 text-texte-discret"><Icon name="search" size={15} /></span>
        <input
          type="text"
          role="combobox"
          aria-expanded="true"
          aria-controls={`${id}-list`}
          aria-activedescendant={shown[active] ? `${id}-${active}` : undefined}
          autoComplete="off"
          value={query}
          placeholder={search}
          onChange={(e) => { setQuery(e.target.value); setActive(0); onType?.(e.target.value.trim()); }}
          onKeyDown={onKeyDown}
          className="h-11 w-full rounded-[10px] border border-encre/14 bg-white pl-9 pr-3 text-base text-encre placeholder:text-texte-discret focus:border-prune focus:outline-1 focus:outline-prune md:h-9 md:text-courant"
        />
      </label>
      <ul id={`${id}-list`} role="listbox" aria-label={label} className="m-0 max-h-72 list-none overflow-y-auto p-0">
        {shown.map((c, i) => (
          <li
            key={c.id ?? "none"}
            id={`${id}-${i}`}
            role="option"
            aria-selected={i === active}
            onPointerDown={(e) => e.preventDefault()}
            onMouseEnter={() => setActive(i)}
            onClick={() => onPick(c.id)}
            className={`${popoverItem} cursor-pointer ${i === active ? "bg-survol-liste" : ""} ${c.className ?? ""}`}
          >
            {c.lead}
            <span className="min-w-0 flex-1 truncate">{c.label}</span>
            {c.hint && <span className="flex-none text-libelle text-texte-discret">{c.hint}</span>}
          </li>
        ))}
        {shown.length === 0 && <li className="flex min-h-10 items-center px-2.5 text-courant text-texte-discret">{none}</li>}
      </ul>
    </>
  );
}

/** « Traité », « En attente », or back to « À traiter ». `compact`: the round buttons of a phone. */
export function StatusButtons({ conversation, onChange, compact }: { conversation: MailConversation; onChange: Change; compact: boolean }) {
  const { status, waiting_until } = conversation;
  const back = status === "done";
  const waitingLabel = status !== "waiting" ? "En attente" : waiting_until ? `En attente jusqu'au ${reminderDay(waiting_until)}` : "En attente";
  return (
    <>
      <button
        type="button"
        onClick={() => onChange({ status: back ? "to_handle" : "done" })}
        aria-label={compact ? (back ? "Remettre à traiter" : "Marquer comme traitée") : undefined}
        data-hint={compact ? (back ? "Remettre à traiter" : "Marquer comme traitée") : undefined}
        className={`${compact ? round : small} focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune`}
      >
        <Icon name={back ? "inboxTray" : "check"} size={compact ? 20 : 15} />
        {!compact && (back ? "Remettre à traiter" : "Traité")}
      </button>
      {!back && (
        <Popover
          label={waitingLabel}
          className={`${compact ? round : small} ${status === "waiting" ? "bg-tuile-lavande!" : ""}`}
          trigger={
            <>
              <Icon name="hours" size={compact ? 20 : 15} />
              {!compact && waitingLabel}
            </>
          }
        >
          {(close) => <WaitingChoices waiting={status === "waiting"} onPick={(change) => { close(); onChange(change); }} />}
        </Popover>
      )}
    </>
  );
}

const REMINDERS: [string, number][] = [["Demain", 1], ["Dans 3 jours", 3], ["Dans une semaine", 7]];

export function WaitingChoices({ waiting, onPick }: { waiting: boolean; onPick: Change }) {
  const [picking, setPicking] = useState(false);
  const [date, setDate] = useState("");
  const tomorrow = dayIn(1);
  const wait = (until: string | null) => onPick({ status: "waiting", waiting_until: until });
  return (
    <>
      <p className="m-0 px-2.5 pb-1 pt-1.5 text-libelle font-bold text-texte-discret">Me le rappeler</p>
      {REMINDERS.map(([label, days]) => (
        <button key={days} type="button" className={popoverItem} onClick={() => wait(dayIn(days))}>
          <span className="flex-1">{label}</span>
          <span className="text-libelle text-texte-discret">{reminderDay(dayIn(days))}</span>
        </button>
      ))}
      {picking ? (
        <form
          className="flex items-center gap-1.5 px-1 py-0.5"
          onSubmit={(e) => {
            e.preventDefault();
            if (date >= tomorrow) wait(date);
          }}
        >
          <input
            type="date"
            aria-label="Date du rappel"
            autoFocus
            required
            min={tomorrow}
            value={date}
            onChange={(e) => setDate(e.target.value)}
            className="h-10 min-w-0 flex-1 rounded-[10px] border border-filet-champ bg-white px-2 text-base text-encre focus:border-prune focus:outline-1 focus:outline-prune md:h-9 md:text-courant"
          />
          <button type="submit" className="h-10 flex-none rounded-full bg-encre px-3.5 text-secondaire font-bold text-white hover:bg-encre-douce focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune md:h-9">
            Valider
          </button>
        </form>
      ) : (
        <button type="button" className={popoverItem} onClick={() => setPicking(true)}>Choisir une date</button>
      )}
      <button type="button" className={popoverItem} onClick={() => wait(null)}>Sans rappel</button>
      {waiting && (
        <button type="button" className={`${popoverItem} mt-1 rounded-none border-t border-encre/8 font-bold`} onClick={() => onPick({ status: "to_handle" })}>Remettre à traiter</button>
      )}
    </>
  );
}

/** At the bottom of the menu of a conversation. */
export function BinItems({ onBin, spamOnly = false }: { onBin: (as: MailBin["as"]) => void; /** « Supprimer » has its own button. */ spamOnly?: boolean }) {
  return (
    <div className="mt-1 border-t border-encre/8 pt-1">
      <button type="button" className={popoverItem} onClick={() => onBin("spam")}>
        <Icon name="spam" size={16} />
        Signaler comme spam
      </button>
      {!spamOnly && (
        <button type="button" className={popoverItem} onClick={() => onBin("trash")}>
          <Icon name="trash" size={16} />
          Supprimer
        </button>
      )}
    </div>
  );
}

/** On a wide screen; on a phone it is in the menu. */
export const DeleteButton = ({ onDelete }: { onDelete: () => void }) => (
  <button type="button" aria-label="Supprimer la conversation" data-hint="Supprimer" onClick={onDelete} className={`${square} focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune`}>
    <Icon name="trash" size={15} />
  </button>
);

export function MoreActions({ bookmark, onTask, onForward, onUnread, onFile, onBin, compact }: { /** On a phone, where its button has no room. */ bookmark?: (close: () => void) => ReactNode; onBin?: (as: MailBin["as"]) => void; /** The latest email. */ onForward?: () => void; onTask: () => void; onUnread: () => void; /** On a phone, where its button has no room. */ onFile?: () => void; compact: boolean }) {
  return (
    <Popover label="Autres actions" className={compact ? round : square} width="w-64" trigger={<Icon name="points" size={compact ? 20 : 15} />}>
      {(close) => (
        <>
          <button type="button" className={popoverItem} onClick={() => { close(); onTask(); }}>
            <Icon name="tasks" size={16} />
            Créer une tâche
          </button>
          {bookmark?.(close)}
          {onForward && (
            <button type="button" className={popoverItem} onClick={() => { close(); onForward(); }}>
              <Icon name="forward" size={16} />
              Faire suivre
            </button>
          )}
          <button type="button" className={popoverItem} onClick={() => { close(); onUnread(); }}>
            <Icon name="mail" size={16} />
            Marquer comme non lue
          </button>
          {onFile && (
            <button type="button" className={popoverItem} onClick={() => { close(); onFile(); }}>
              <Icon name="newsletter" size={16} />
              Ranger dans les newsletters
            </button>
          )}
          {onBin && <BinItems spamOnly={!compact} onBin={(as) => { close(); onBin(as); }} />}
        </>
      )}
    </Popover>
  );
}
