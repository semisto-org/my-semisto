import { useEffect, useState } from "react";
import { Link, useNavigate } from "react-router";
import { useMailSenders, type MailConversation, type MailFilters, type MailView, type MailboxEntry } from "../../api/mail";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { addressName, dayIn, daysLabel } from "./format";
import { SearchList } from "./Gestures";
import { Dot } from "./MailNav";
import { pill } from "./Newsletters";
import { pathOf } from "./paths";
import { Popover, popoverItem } from "./Popover";

// A search narrowed to a mailbox, someone, some days, what carries a file. All
// of it is in the address.

type Search = Extract<MailView, { kind: "search" }>;

const Trigger = ({ children }: { children: string }) => (
  <>
    <span className="min-w-0 truncate">{children}</span>
    <Icon name="chevronDown" size={13} />
  </>
);

export function SearchFilters({ view, mailboxes, found }: { view: Search; mailboxes: MailboxEntry[]; found: MailConversation[] }) {
  const navigate = useNavigate();
  const narrow = (filters: MailFilters) => navigate(pathOf({ ...view, ...filters }), { replace: true });
  return (
    <div role="group" aria-label="Filtrer" className="flex min-w-0 flex-wrap gap-1.5">
      {mailboxes.length > 1 && <MailboxFilter mailboxes={mailboxes} chosen={view.mailboxId} onPick={(mailboxId) => narrow({ mailboxId })} />}
      <SenderFilter view={view} name={found.find((c) => c.correspondent.email === view.from)?.correspondent.name ?? null} onPick={(from) => narrow({ from })} />
      <DaysFilter since={view.since} through={view.through} onPick={(since, through) => narrow({ since, through })} />
      <Link to={pathOf({ ...view, files: !view.files })} replace aria-current={view.files ? "true" : undefined} className={pill(!!view.files)}>
        <Icon name="trombone" size={14} />
        Avec pièce jointe
      </Link>
    </div>
  );
}

function MailboxFilter({ mailboxes, chosen, onPick }: { mailboxes: MailboxEntry[]; chosen: number | undefined; onPick: (id: number | undefined) => void }) {
  const mailbox = mailboxes.find((m) => m.id === chosen);
  return (
    <Popover label={mailbox ? `Boîte : ${mailbox.name}` : "Toutes les boîtes"} align="left" sheet="phone" width="w-72" className={`${pill(!!mailbox)} max-w-56`} trigger={<Trigger>{mailbox?.name ?? "Toutes les boîtes"}</Trigger>}>
      {(close) => (
        <SearchList
          label="Boîtes"
          search="Chercher une boîte"
          none="Aucune boîte de ce nom"
          choices={[
            ...(mailbox ? [{ id: null, label: "Toutes les boîtes", lead: null, className: "font-bold" }] : []),
            ...mailboxes.filter((m) => m !== mailbox).map((m) => ({ id: m.id, label: m.name, lead: <span className="inline-flex w-[17px] flex-none justify-center"><Dot mailbox={m} /></span> })),
          ]}
          onPick={(id) => { close(); onPick(id ?? undefined); }}
        />
      )}
    </Popover>
  );
}

function SenderFilter({ view, name, onPick }: { view: Search; name: string | null; onPick: (email: string | undefined) => void }) {
  const said = name ?? view.from;
  return (
    <Popover label={said ? `Expéditeur : ${said}` : "Expéditeur"} align="left" sheet="phone" width="w-96" className={`${pill(!!view.from)} max-w-56`} trigger={<Trigger>{said ?? "Expéditeur"}</Trigger>}>
      {(close) => <Senders view={view} onPick={(email) => { close(); onPick(email); }} />}
    </Popover>
  );
}

// Those who wrote what is found, then whoever one types.
function Senders({ view, onPick }: { view: Search; onPick: (email: string | undefined) => void }) {
  const [typed, setTyped] = useState("");
  const [asked, setAsked] = useState("");
  useEffect(() => {
    const timer = window.setTimeout(() => setAsked(typed), 200);
    return () => window.clearTimeout(timer);
  }, [typed]);
  const senders = useMailSenders(view, asked);
  const known = senders.data ?? [];
  return (
    <SearchList
      label="Expéditeurs"
      search="Nom ou adresse"
      none={senders.isPending ? "Chargement…" : "Personne de ce nom"}
      onType={setTyped}
      choices={[
        ...(view.from && !typed ? [{ id: null, label: "Tous les expéditeurs", lead: null, className: "font-bold" }] : []),
        ...known.map((s, i) => ({ id: i, label: addressName(s), hint: s.name ? (s.email ?? undefined) : undefined, lead: <Avatar name={addressName(s)} size={24} outline={false} /> })),
      ]}
      onPick={(i) => onPick(i === null ? undefined : (known[i]?.email ?? undefined))}
    />
  );
}

const LATELY: [string, number][] = [["7 derniers jours", 6], ["30 derniers jours", 29], ["12 derniers mois", 364]];

function DaysFilter({ since, through, onPick }: { since: string | undefined; through: string | undefined; onPick: (since: string | undefined, through: string | undefined) => void }) {
  const said = daysLabel(since, through);
  return (
    <Popover label={said ? `Date : ${said}` : "Date"} align="left" sheet="phone" width="w-72" className={`${pill(!!said)} max-w-64`} trigger={<Trigger>{said ?? "Date"}</Trigger>}>
      {(close) => (
        <>
          {said && <button type="button" className={`${popoverItem} font-bold`} onClick={() => { close(); onPick(undefined, undefined); }}>Toutes les dates</button>}
          {LATELY.map(([label, days]) => (
            <button key={days} type="button" className={popoverItem} onClick={() => { close(); onPick(dayIn(-days), undefined); }}>{label}</button>
          ))}
          <Between since={since} through={through} onPick={(from, to) => { close(); onPick(from, to); }} />
        </>
      )}
    </Popover>
  );
}

const DAY = "h-11 w-full min-w-0 rounded-[10px] border border-filet-champ bg-white px-2 text-base font-normal text-encre focus:border-prune focus:outline-1 focus:outline-prune md:h-9 md:text-courant";

// One of the two is enough.
function Between({ since, through, onPick }: { since: string | undefined; through: string | undefined; onPick: (since: string | undefined, through: string | undefined) => void }) {
  const [from, setFrom] = useState(since ?? "");
  const [to, setTo] = useState(through ?? "");
  return (
    <form
      className="mt-1.5 grid grid-cols-2 gap-2 border-t border-encre/8 px-2.5 pb-1.5 pt-3"
      onSubmit={(e) => {
        e.preventDefault();
        onPick(from || undefined, to || undefined);
      }}
    >
      <label className="flex min-w-0 flex-col gap-1 text-libelle font-bold text-texte-discret">
        Du
        <input type="date" value={from} max={to || undefined} onChange={(e) => setFrom(e.target.value)} className={DAY} />
      </label>
      <label className="flex min-w-0 flex-col gap-1 text-libelle font-bold text-texte-discret">
        Au
        <input type="date" value={to} min={from || undefined} onChange={(e) => setTo(e.target.value)} className={DAY} />
      </label>
      <button type="submit" disabled={!from && !to} className="col-span-2 mt-1 h-11 rounded-full bg-encre px-4 text-secondaire font-bold text-white hover:bg-encre-douce focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune disabled:opacity-40 md:h-9">
        Appliquer
      </button>
    </form>
  );
}
