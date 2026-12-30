import { useId, useState, type KeyboardEvent } from "react";
import { everyMailbox, type MailboxEntry, type MailConversation, type MailOverview, type MailPerson, type MailTransfer } from "../../api/mail";
import { MAILBOX_COLORS } from "../../mail/colors";
import { Avatar } from "../../ui/Avatar";
import { Button } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { calledName, commentDate } from "./format";
import { flat, PeopleList, round, square } from "./Gestures";
import { Popover } from "./Popover";

// A conversation changes mailbox: the emails themselves move, in Gmail too.

/** `assignee_id` is left out when the person in charge stays the same. */
export type TransferTo = { mailbox: MailboxEntry; assignee_id?: number | null };

/** Where these conversations can go: the shared mailboxes that are connected, their own aside. */
export const destinations = (overview: MailOverview, from: number[]) => overview.mailboxes.filter((m) => m.status === "active" && !(from.length === 1 && m.id === from[0]));

export function TransferButton({ conversation, overview, onTransfer, compact }: { conversation: MailConversation; overview: MailOverview; onTransfer: (to: TransferTo) => void; compact: boolean }) {
  const mailboxes = destinations(overview, [conversation.mailbox.id]);
  const connected = everyMailbox(overview).some((m) => m.id === conversation.mailbox.id && m.status === "active");
  if (mailboxes.length === 0 || !connected || conversation.moving) return null;
  return (
    <Popover label="Transférer" sheet="phone" className={`${compact ? round : square} aria-expanded:bg-tuile-lavande`} width="w-[382px]" trigger={<Icon name="transfer" size={compact ? 20 : 15} />}>
      {(close) => (
        <TransferPanel
          mailboxes={mailboxes}
          overview={overview}
          assignee={conversation.newsletter === null ? conversation.assignee : false}
          hint={`L'email original change de boîte, avec ses pièces jointes${conversation.mailbox.personal ? ". Toute l'équipe pourra le lire." : " et ses commentaires."} ${calledName(conversation.correspondent) ?? "L'expéditeur"} ne voit rien.`}
          onCancel={close}
          onTransfer={(to) => { close(); onTransfer(to); }}
        />
      )}
    </Popover>
  );
}

export function TransferPanel({ mailboxes, overview, assignee: assigned, hint, onCancel, onTransfer }: {
  mailboxes: MailboxEntry[];
  overview: MailOverview;
  /** undefined: several conversations, whose people in charge differ; false: an issue of a newsletter, nobody is. */
  assignee: MailPerson | null | undefined | false;
  hint: string;
  onCancel: () => void;
  onTransfer: (to: TransferTo) => void;
}) {
  const [query, setQuery] = useState("");
  const [chosen, setChosen] = useState(mailboxes[0]?.id);
  const [person, setPerson] = useState(assigned || (assigned === false ? null : assigned));
  const id = useId();
  const words = flat(query.trim());
  const shown = words ? mailboxes.filter((m) => flat(`${m.name} ${m.email_address}`).includes(words)) : mailboxes;
  const mailbox = shown.find((m) => m.id === chosen) ?? shown[0];
  const go = () => mailbox && onTransfer(assigned === false || person === assigned ? { mailbox } : { mailbox, assignee_id: person?.id ?? null });

  const onKeyDown = (e: KeyboardEvent) => {
    if (e.key === "ArrowDown" || e.key === "ArrowUp") {
      e.preventDefault();
      const i = shown.findIndex((m) => m.id === mailbox?.id) + (e.key === "ArrowDown" ? 1 : -1);
      if (shown[i]) setChosen(shown[i].id);
    } else if (e.key === "Enter") {
      e.preventDefault();
      go();
    }
  };

  return (
    <div className="flex flex-col px-1 pb-1 pt-1.5 md:p-3">
      <h3 className="m-0 text-h3-carte font-black text-encre">Transférer vers</h3>
      <p className="m-0 mt-0.5 text-secondaire text-texte-discret">{hint}</p>
      <label className="relative mt-3 flex items-center">
        <span className="sr-only">Chercher une boîte</span>
        <span aria-hidden="true" className="pointer-events-none absolute left-3 text-texte-discret"><Icon name="search" size={16} /></span>
        <input
          type="text"
          role="combobox"
          aria-expanded="true"
          aria-controls={`${id}-list`}
          aria-activedescendant={mailbox ? `${id}-${mailbox.id}` : undefined}
          autoComplete="off"
          value={query}
          placeholder="Chercher une boîte"
          onChange={(e) => setQuery(e.target.value)}
          onKeyDown={onKeyDown}
          className="h-11 w-full rounded-champ border border-filet-champ bg-white pl-[37px] pr-3 text-base text-encre placeholder:text-texte-discret focus:border-prune focus:outline-1 focus:outline-prune md:h-10 md:text-courant"
        />
      </label>
      <ul id={`${id}-list`} role="listbox" aria-label="Boîtes" className="m-0 mt-1.5 max-h-[40dvh] list-none overflow-y-auto p-0">
        {shown.map((m) => {
          const current = m.id === mailbox?.id;
          return (
            <li
              key={m.id}
              id={`${id}-${m.id}`}
              role="option"
              aria-selected={current}
              onPointerDown={(e) => e.preventDefault()}
              onClick={() => setChosen(m.id)}
              className={`flex h-[42px] cursor-pointer items-center gap-3 rounded-[10px] px-3.5 text-courant text-encre ${current ? "bg-survol-liste font-bold shadow-[inset_3px_0_0_var(--color-prune)]" : "hover:bg-survol-liste"}`}
            >
              <span aria-hidden="true" className={`h-[9px] w-[9px] flex-none rounded-full ${MAILBOX_COLORS[m.color].dot}`} />
              <span className="flex-none">{m.name}</span>
              <span className="min-w-0 flex-1 truncate text-right text-secondaire font-normal text-texte-discret">{m.email_address}</span>
            </li>
          );
        })}
        {shown.length === 0 && <li className="flex h-[42px] items-center px-3.5 text-courant text-texte-discret">Aucune boîte de ce nom</li>}
      </ul>
      {assigned !== false && <>
      <p className="m-0 mb-1 mt-3 text-secondaire font-bold text-encre">Attribuer à</p>
      <Popover
        label={`Attribuer à : ${person === undefined ? "sans changement" : (person?.name ?? "personne")}`}
        side="top"
        align="left"
        width="w-full"
        className="flex h-11 w-full items-center gap-2.5 rounded-champ border border-filet-champ bg-white px-3 text-courant text-encre hover:bg-canevas md:h-10"
        trigger={
          <>
            {person && <Avatar name={person.name} size={22} outline={false} />}
            <span className={`min-w-0 flex-1 truncate text-left ${person ? "" : "text-texte-discret"}`}>{person === undefined ? "Sans changement" : person ? person.short_name : "Personne"}</span>
            <Icon name="chevronDown" size={15} />
          </>
        }
      >
        {(close) => <PeopleList me={overview.me} people={overview.people} assignee={person} onPick={(picked) => { close(); setPerson(overview.people.find((p) => p.id === picked) ?? null); }} />}
      </Popover>
      </>}
      <div className="mt-4 flex justify-end gap-2">
        <Button className="max-md:h-11" onClick={onCancel}>Annuler</Button>
        <Button variant="primary" className="max-md:h-11" disabled={!mailbox} onClick={go}>Transférer</Button>
      </div>
    </div>
  );
}

/** In the thread: who moved it, and from where. */
export function TransferLine({ transfer }: { transfer: MailTransfer }) {
  const { status, author, from, to, at } = transfer;
  const by = author ? ` par ${author.short_name}` : "";
  // `null`: someone's own mailbox, which the others are not told about.
  const home = from ?? "sa boîte d'origine";
  return (
    <p className="m-0 flex-none text-balance px-2 text-center text-secondaire text-texte-discret">
      <span aria-hidden="true" className="mr-1.5 inline-flex align-[-3px]"><Icon name="transfer" size={15} /></span>
      {status === "moving" ? `Transfert ${to ? `vers ${to} ` : ""}en cours. Tu pourras répondre dans un instant.`
      : status === "failed" ? `Le transfert${to ? ` vers ${to}` : ""} n'a pas marché : la conversation est restée dans ${home}.`
      : `Transférée${by}${from ? ` depuis ${from}` : " depuis sa boîte personnelle"}, ${commentDate(at)}`}
    </p>
  );
}

const PROBLEMS: Record<string, string> = {
  being_answered: "Une réponse est en train de partir. Réessaie dans un instant.",
  email_scheduled: "Un email est programmé dans cette conversation. Envoie-le ou reprends-le d'abord.",
  being_moved: "Cette conversation est déjà en cours de transfert.",
  gone: "Cette conversation n'est plus ici.",
  mailbox_inactive: "Cette boîte n'est plus connectée.",
  personal_mailbox: "Un email de ta boîte personnelle ne s'attribue pas. Transfère-le d'abord vers une boîte partagée.",
  in_review: "Une réponse est en relecture : elle doit partir ou être abandonnée avant de revenir dans une boîte personnelle.",
  impersonation_refused: "On ne transfère pas au nom de quelqu'un d'autre.",
};
export const transferProblem = (code: string | undefined) => PROBLEMS[code ?? ""] ?? "Le transfert n'a pas marché. Réessaie.";
