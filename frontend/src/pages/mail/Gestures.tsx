import { useId, useMemo, useState, type KeyboardEvent } from "react";
import type { MailChange, MailConversation, MailPerson } from "../../api/mail";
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
  const { assignee } = conversation;
  const label = !assignee ? "Attribuer" : assignee.id === me ? "Attribuée à toi" : `Attribuée à ${assignee.short_name}`;
  return (
    <Popover
      label={label}
      align="left"
      width="w-72"
      className={`inline-flex h-9 min-w-0 max-w-full items-center gap-1.5 rounded-full border-encre/14 bg-white text-secondaire font-bold text-encre hover:bg-canevas @min-[44rem]/mail:h-[29px] @min-[44rem]/mail:border @min-[44rem]/mail:pr-2.5 ${assignee ? "px-1" : "border px-3 @min-[44rem]/mail:pl-2.5"}`}
      trigger={
        <>
          {assignee ? <Avatar name={assignee.name} size={21} outline={false} /> : <Icon name="espaceMembre" size={15} />}
          <span className="max-w-[11rem] truncate">{label}</span>
          <Icon name="chevronBas" size={13} />
        </>
      }
    >
      {(close) => <PeopleList me={me} people={people} assignee={assignee} onPick={(id) => { close(); onChange({ assignee_id: id }); }} />}
    </Popover>
  );
}

type Choice = { id: number | null; label: string; name: string | null };

export function PeopleList({ me, people, assignee, onPick }: { me: number; people: MailPerson[]; /** undefined: several conversations, given to different people. */ assignee: MailPerson | null | undefined; onPick: (id: number | null) => void }) {
  const [query, setQuery] = useState("");
  const [active, setActive] = useState(0);
  const id = useId();
  const choices = useMemo<Choice[]>(() => {
    const mine = people.find((p) => p.id === me);
    const all: Choice[] = [
      ...(mine && assignee?.id !== me ? [{ id: me, label: "Je m'en occupe", name: mine.name }] : []),
      ...people.filter((p) => p.id !== me && p.id !== assignee?.id).map((p) => ({ id: p.id, label: p.name, name: p.name })),
      ...(assignee === null ? [] : [{ id: null, label: assignee ? "Ne plus l'attribuer" : "Ne plus les attribuer", name: null }]),
    ];
    const words = flat(query.trim());
    return words ? all.filter((c) => flat(`${c.label} ${c.name ?? ""}`).includes(words)) : all;
  }, [people, me, assignee, query]);

  const onKeyDown = (e: KeyboardEvent) => {
    if (e.key === "ArrowDown" || e.key === "ArrowUp") {
      e.preventDefault();
      setActive((a) => Math.min(Math.max(a + (e.key === "ArrowDown" ? 1 : -1), 0), choices.length - 1));
    } else if (e.key === "Enter") {
      e.preventDefault();
      const choice = choices[active];
      if (choice) onPick(choice.id);
    }
  };

  return (
    <>
      <label className="relative mb-1.5 flex items-center">
        <span className="sr-only">Chercher une personne</span>
        <span aria-hidden="true" className="pointer-events-none absolute left-3 text-texte-discret"><Icon name="recherche" size={15} /></span>
        <input
          type="text"
          role="combobox"
          aria-expanded="true"
          aria-controls={`${id}-list`}
          aria-activedescendant={choices[active] ? `${id}-${active}` : undefined}
          autoComplete="off"
          value={query}
          placeholder="Chercher une personne"
          onChange={(e) => { setQuery(e.target.value); setActive(0); }}
          onKeyDown={onKeyDown}
          className="h-11 w-full rounded-[10px] border border-encre/14 bg-white pl-9 pr-3 text-base text-encre placeholder:text-texte-discret focus:border-prune focus:outline-1 focus:outline-prune md:h-9 md:text-courant"
        />
      </label>
      <ul id={`${id}-list`} role="listbox" aria-label="Personnes" className="m-0 max-h-72 list-none overflow-y-auto p-0">
        {choices.map((c, i) => (
          <li
            key={c.id ?? "none"}
            id={`${id}-${i}`}
            role="option"
            aria-selected={i === active}
            onPointerDown={(e) => e.preventDefault()}
            onMouseEnter={() => setActive(i)}
            onClick={() => onPick(c.id)}
            className={`${popoverItem} cursor-pointer ${i === active ? "bg-survol-liste" : ""} ${c.id === me ? "font-bold" : ""} ${c.id === null ? "text-texte-discret" : ""}`}
          >
            {c.name ? <Avatar name={c.name} size={24} outline={false} /> : <span aria-hidden="true" className="inline-flex w-6 justify-center"><Icon name="fermer" size={15} /></span>}
            <span className="min-w-0 flex-1 truncate">{c.label}</span>
          </li>
        ))}
        {choices.length === 0 && <li className="flex min-h-10 items-center px-2.5 text-courant text-texte-discret">Personne de ce nom</li>}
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
        title={compact ? (back ? "Remettre à traiter" : "Marquer comme traitée") : undefined}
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
              <Icon name="heures" size={compact ? 20 : 15} />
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

export function MoreActions({ onUnread, compact }: { onUnread: () => void; compact: boolean }) {
  return (
    <Popover label="Autres actions" className={compact ? round : square} width="w-56" trigger={<Icon name="points" size={compact ? 20 : 15} />}>
      {(close) => (
        <button type="button" className={popoverItem} onClick={() => { close(); onUnread(); }}>
          <Icon name="mail" size={16} />
          Marquer comme non lue
        </button>
      )}
    </Popover>
  );
}
