import type { ReactNode } from "react";
import { Link } from "react-router";
import type { MailboxEntry, MailOverview, MailView } from "../../api/mail";
import { MAILBOX_COLORS } from "../../mail/colors";
import { Icon, type IconName } from "../../ui/Icon";
import { pathOf, sameView } from "./paths";

// The mailboxes: a column on a wide screen, a row of pills elsewhere.

const FIXED: { view: MailView; label: string; icon: IconName; count?: "mine" | "unassigned" }[] = [
  { view: { kind: "mine" }, label: "À moi", icon: "espaceMembre", count: "mine" },
  { view: { kind: "unassigned" }, label: "À attribuer", icon: "inboxTray", count: "unassigned" },
  { view: { kind: "sent" }, label: "Envoyés", icon: "plane" },
];

export const viewTitle = (view: MailView, mailboxes: MailboxEntry[]) =>
  view.kind === "search" ? "Résultats" : view.kind === "mailbox" ? (mailboxes.find((m) => m.id === view.mailboxId)?.name ?? "Boîte") : FIXED.find((f) => f.view.kind === view.kind)!.label;

const boxView = (m: MailboxEntry): MailView => ({ kind: "mailbox", mailboxId: m.id });
const TROUBLE: Partial<Record<MailboxEntry["status"], string>> = { access_lost: "À reconnecter", disconnected: "Déconnectée" };

const Dot = ({ mailbox }: { mailbox: MailboxEntry }) => <span aria-hidden="true" className={`h-[9px] w-[9px] flex-none rounded-full ${MAILBOX_COLORS[mailbox.color].dot}`} />;

export function MailColumn({ overview, view }: { overview: MailOverview; view: MailView }) {
  return (
    <>
      <ul className="m-0 flex list-none flex-col gap-px p-0">
        {FIXED.map((f) => (
          <NavRow key={f.label} to={f.view} current={sameView(f.view, view)} lead={<Icon name={f.icon} size={17} />} label={f.label} count={f.count ? overview.counts[f.count] : 0} />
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
              />
            ))}
          </ul>
        </>
      )}
    </>
  );
}

function NavRow({ to, current, lead, label, count, trouble }: { to: MailView; current: boolean; lead: ReactNode; label: string; count: number; trouble?: string }) {
  return (
    <li>
      <Link
        to={pathOf(to)}
        aria-current={current ? "page" : undefined}
        className={`flex h-[34px] items-center gap-[9px] rounded-ligne px-2.5 text-[14.5px] no-underline focus-visible:outline-2 focus-visible:outline-prune ${current ? "bg-tuile-lavande font-black text-encre" : "text-encre-douce hover:bg-survol-liste hover:text-encre"}`}
      >
        {lead}
        <span className="min-w-0 flex-1 truncate">{label}</span>
        {trouble && <span role="img" aria-label={trouble} title={trouble} className="h-2 w-2 flex-none rounded-full bg-alerte" />}
        {count > 0 && (
          <span className="text-secondaire font-bold text-encre-douce">
            {count}
            <span className="sr-only"> à traiter</span>
          </span>
        )}
      </Link>
    </li>
  );
}

export function MailPills({ overview, view }: { overview: MailOverview; view: MailView }) {
  const pills = [
    ...FIXED.map((f) => ({ to: f.view, label: f.label, dot: null as MailboxEntry | null })),
    ...overview.mailboxes.map((m) => ({ to: boxView(m), label: m.name, dot: m })),
  ];
  return (
    <ul className="m-0 -mx-3 flex list-none gap-1.5 overflow-x-auto px-3 pb-3 [scrollbar-width:none] md:mx-0 md:px-0">
      {pills.map(({ to, label, dot }) => {
        const current = sameView(to, view);
        return (
          <li key={pathOf(to)} className="flex-none">
            <Link
              to={pathOf(to)}
              aria-current={current ? "page" : undefined}
              ref={current ? (el) => el?.scrollIntoView?.({ block: "nearest", inline: "nearest" }) : undefined}
              className={`inline-flex h-9 items-center gap-2 whitespace-nowrap rounded-full border px-3.5 text-bouton font-bold no-underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune ${current ? "border-encre bg-encre text-white" : "border-encre/14 bg-white text-encre"}`}
            >
              {dot && <Dot mailbox={dot} />}
              {label}
            </Link>
          </li>
        );
      })}
    </ul>
  );
}
