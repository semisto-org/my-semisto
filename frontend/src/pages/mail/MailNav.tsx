import type { ReactNode } from "react";
import { Link } from "react-router";
import { asksSomething, everyMailbox, type MailboxEntry, type MailOverview, type MailView } from "../../api/mail";
import { MAILBOX_COLORS } from "../../mail/colors";
import { Icon, type IconName } from "../../ui/Icon";
import { ConnectPersonal } from "./PersonalMailbox";
import { pathOf, sameView } from "./paths";
import { useDrop, type Selection } from "./Selection";

// The mailboxes: a column on a wide screen, a row of pills elsewhere.

const FIXED: { view: MailView; label: string; icon: IconName; count?: "mine" | "unassigned" | "newsletters" | "reviews"; waiting?: "reviews" | "drafts"; unit?: string }[] = [
  { view: { kind: "mine" }, label: "À moi", icon: "espaceMembre", count: "mine" },
  { view: { kind: "reviews" }, label: "Relectures", icon: "oeil", count: "reviews", waiting: "reviews", unit: "pour toi" },
  { view: { kind: "drafts" }, label: "Brouillons", icon: "brouillons", waiting: "drafts", unit: "à relire" },
  { view: { kind: "unassigned" }, label: "À attribuer", icon: "inboxTray", count: "unassigned" },
  { view: { kind: "newsletters" }, label: "Newsletters", icon: "newsletter", count: "newsletters", unit: "non lues" },
  { view: { kind: "sent" }, label: "Envoyés", icon: "plane" },
  { view: { kind: "bin" }, label: "Corbeille", icon: "corbeille" },
];

export const viewTitle = (view: MailView, mailboxes: MailboxEntry[]) =>
  view.kind === "search" ? (asksSomething(view) ? "Résultats" : "Recherche") : view.kind === "mailbox" ? (mailboxes.find((m) => m.id === view.mailboxId)?.name ?? "Boîte") : FIXED.find((f) => f.view.kind === view.kind)!.label;

// « Relectures » and « Brouillons » are there while there is something in them.
const shown = (overview: MailOverview, view: MailView) => FIXED.filter((f) => !f.waiting || view.kind === f.view.kind || overview[f.waiting].length > 0);
const countOf = (overview: MailOverview, f: (typeof FIXED)[number]) => (f.count ? overview.counts[f.count] : f.waiting ? overview[f.waiting].length : 0);

const boxView = (m: MailboxEntry): MailView => ({ kind: "mailbox", mailboxId: m.id });
const TROUBLE: Partial<Record<MailboxEntry["status"], string>> = { access_lost: "À reconnecter", disconnected: "Déconnectée" };

export const Dot = ({ mailbox }: { mailbox: MailboxEntry }) => mailbox.personal ? <Icon name="cadenas" size={15} /> : <span aria-hidden="true" className={`h-[9px] w-[9px] flex-none rounded-full ${MAILBOX_COLORS[mailbox.color].dot}`} />;

export function MailColumn({ overview, view, selection }: { overview: MailOverview; view: MailView; selection: Selection }) {
  return (
    <>
      <ul className="m-0 flex list-none flex-col gap-px p-0">
        {shown(overview, view).map((f) => (
          <NavRow key={f.label} to={f.view} current={sameView(f.view, view)} lead={<Icon name={f.icon} size={17} />} label={f.label} count={countOf(overview, f)} unit={f.unit} />
        ))}
      </ul>
      {overview.mailboxes.length > 0 && (
        <>
          <h2 className="mb-1.5 mt-5 px-2.5 text-sur-titre font-black uppercase tracking-sur-titre text-texte-discret">Boîtes partagées</h2>
          <ul className="m-0 flex list-none flex-col gap-px p-0">
            {overview.mailboxes.map((m) => (
              <NavRow
                key={m.id}
                to={boxView(m)}
                current={sameView(boxView(m), view)}
                lead={<span className="inline-flex w-[17px] justify-center"><Dot mailbox={m} /></span>}
                label={m.name}
                count={m.to_handle}
                trouble={TROUBLE[m.status]}
                onDrop={dropOn(m, selection)}
              />
            ))}
          </ul>
        </>
      )}
      <Personal overview={overview} view={view} />
    </>
  );
}

function Personal({ overview: { personal }, view }: { overview: MailOverview; view: MailView }) {
  const { mailbox, can_connect } = personal;
  if (!mailbox && !can_connect) return null;
  const lead = <Icon name="cadenas" size={17} />;
  return (
    <>
      <h2 className="mb-1.5 mt-5 px-2.5 text-sur-titre font-black uppercase tracking-sur-titre text-texte-discret">Personnelle</h2>
      {mailbox ? (
        <ul className="m-0 list-none p-0">
          <NavRow to={boxView(mailbox)} current={sameView(boxView(mailbox), view)} lead={lead} label={mailbox.name} count={mailbox.to_handle} trouble={TROUBLE[mailbox.status]} />
        </ul>
      ) : (
        <ConnectPersonal className="flex h-[34px] w-full items-center gap-[9px] rounded-ligne px-2.5 text-left text-[14.5px] text-encre-douce hover:bg-survol-liste hover:text-encre focus-visible:outline-2 focus-visible:outline-prune">
          {lead}
          Connecter ma boîte
        </ConnectPersonal>
      )}
      <p className="m-0 pl-9 pr-2.5 text-libelle text-texte-discret">Visible par toi uniquement</p>
    </>
  );
}

// Only what comes from another mailbox can be put down on this one.
const dropOn = (m: MailboxEntry, { dragged, move }: Selection) => (m.status === "active" && dragged?.some((c) => c.mailbox.id !== m.id) ? () => move(dragged, { mailbox: m }) : undefined);

function NavRow({ to, current, lead, label, count, unit = "à traiter", trouble, onDrop }: { to: MailView; current: boolean; lead: ReactNode; label: string; count: number; unit?: string; trouble?: string; onDrop?: () => void }) {
  const { over, zone } = useDrop(!!onDrop, () => onDrop?.());
  return (
    <li {...zone}>
      <Link
        to={pathOf(to)}
        aria-current={current ? "page" : undefined}
        className={`flex h-[34px] items-center gap-[9px] rounded-ligne px-2.5 text-[14.5px] no-underline focus-visible:outline-2 focus-visible:outline-prune ${over ? "bg-white font-black text-encre outline-2 outline-vert-action" : current ? "bg-tuile-lavande font-black text-encre" : "text-encre-douce hover:bg-survol-liste hover:text-encre"}`}
      >
        {lead}
        <span className="min-w-0 flex-1 truncate">{label}</span>
        {trouble && <span role="img" aria-label={trouble} title={trouble} className="h-2 w-2 flex-none rounded-full bg-alerte" />}
        {count > 0 && (
          <span className="text-secondaire font-bold text-encre-douce">
            {count}
            <span className="sr-only"> {unit}</span>
          </span>
        )}
      </Link>
    </li>
  );
}

export function MailPills({ overview, view, selection }: { overview: MailOverview; view: MailView; selection: Selection }) {
  const pills = [
    ...shown(overview, view).map((f) => ({ to: f.view, label: f.label, dot: null as MailboxEntry | null, count: f.waiting ? countOf(overview, f) : 0, unit: f.unit })),
    ...everyMailbox(overview).map((m) => ({ to: boxView(m), label: m.name, dot: m, count: 0, unit: undefined })),
  ];
  return (
    <ul className="m-0 -mx-3 flex list-none gap-1.5 overflow-x-auto px-3 pb-3 [scrollbar-width:none] md:mx-0 md:px-0">
      {pills.map(({ to, label, dot, count, unit }) => {
        return <Pill key={pathOf(to)} to={to} label={label} dot={dot} count={count} unit={unit} current={sameView(to, view)} onDrop={dot && !dot.personal ? dropOn(dot, selection) : undefined} />;
      })}
      {overview.personal.can_connect && !overview.personal.mailbox && (
        <li className="flex-none">
          <ConnectPersonal className="inline-flex h-9 items-center gap-2 whitespace-nowrap rounded-full border border-dashed border-encre/25 px-3.5 text-bouton font-bold text-encre focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune">
            <Icon name="cadenas" size={15} />
            Connecter ma boîte
          </ConnectPersonal>
        </li>
      )}
    </ul>
  );
}

function Pill({ to, label, dot, count, unit, current, onDrop }: { to: MailView; label: string; dot: MailboxEntry | null; count: number; unit?: string; current: boolean; onDrop?: () => void }) {
  const { over, zone } = useDrop(!!onDrop, () => onDrop?.());
  return (
    <li className="flex-none" {...zone}>
      <Link
        to={pathOf(to)}
        aria-current={current ? "page" : undefined}
        ref={current ? (el) => el?.scrollIntoView?.({ block: "nearest", inline: "nearest" }) : undefined}
        className={`inline-flex h-9 items-center gap-2 whitespace-nowrap rounded-full border px-3.5 text-bouton font-bold no-underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune ${over ? "border-vert-action bg-white text-encre inset-ring inset-ring-vert-action" : current ? "border-encre bg-encre text-white" : "border-encre/14 bg-white text-encre"}`}
      >
        {dot && <Dot mailbox={dot} />}
        {label}
        {count > 0 && <span className={`rounded-full px-1.5 text-libelle ${current ? "bg-white/20" : "bg-tuile-lavande"}`}>{count}<span className="sr-only"> {unit}</span></span>}
      </Link>
    </li>
  );
}
