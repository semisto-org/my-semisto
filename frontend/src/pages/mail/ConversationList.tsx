import type { UseInfiniteQueryResult, InfiniteData } from "@tanstack/react-query";
import { Link } from "react-router";
import type { MailConversation, MailDelivery, MailOverview, MailStatus, MailView } from "../../api/mail";
import { MAILBOX_COLORS } from "../../mail/colors";
import { Avatar } from "../../ui/Avatar";
import { Echec, echecInitial } from "../../ui/Echec";
import { Icon } from "../../ui/Icon";
import { Skeleton } from "../../ui/Retours";
import { addressName, reminderDay, shortDate, subjectOf } from "./format";
import { StoppedMails } from "./Outbox";
import { hasStatus, pathOf } from "./paths";

const STATUSES: [MailStatus, string][] = [["to_handle", "À traiter"], ["waiting", "En attente"], ["done", "Traité"]];

const EMPTY: Record<MailStatus, string> = {
  to_handle: "Rien à traiter ici.",
  waiting: "Rien en attente ici.",
  done: "Rien de traité ici pour l'instant.",
};

type Pages = UseInfiniteQueryResult<InfiniteData<{ conversations: MailConversation[]; next: string | null }>>;

export function ConversationList({ title, view, status, list, openId, overview, leaving, onTakeBack }: { title: string; view: MailView; status: MailStatus; list: Pages; openId: number | null; overview: MailOverview; leaving: number[]; onTakeBack: (d: MailDelivery) => void }) {
  const rows = list.data?.pages.flatMap((p) => p.conversations).filter((c) => !leaving.includes(c.id)) ?? [];
  const mailbox = view.kind === "mailbox" ? overview.mailboxes.find((m) => m.id === view.mailboxId) : undefined;
  const importing = mailbox ? mailbox.importing : overview.mailboxes.some((m) => m.importing);
  const unasked = view.kind === "search" && !view.query;
  return (
    <>
      <div className="flex-none p-3 @min-[44rem]/mail:px-4 @min-[44rem]/mail:pb-3.5 @min-[44rem]/mail:pt-[18px]">
        <div className={`${mailbox ? "mb-2.5" : ""} ${hasStatus(view) ? "@min-[44rem]/mail:mb-3" : ""}`}>
          <h2 className={`m-0 truncate text-h2 font-black leading-tight text-encre ${hasStatus(view) ? "sr-only @min-[44rem]/mail:not-sr-only" : ""}`}>{title}</h2>
          {mailbox && <p className="m-0 truncate px-1 text-secondaire text-texte-discret @min-[44rem]/mail:mt-0.5 @min-[44rem]/mail:px-0" title={mailbox.email_address}>{mailbox.email_address}</p>}
        </div>
        {hasStatus(view) && (
          <nav aria-label="Statut" className="flex rounded-full border border-encre/14 bg-white p-[3px]">
            {STATUSES.map(([value, label]) => (
              <Link
                key={value}
                to={pathOf(view, value)}
                aria-current={value === status ? "true" : undefined}
                className={`flex h-[34px] flex-1 items-center justify-center whitespace-nowrap rounded-full px-2 text-secondaire font-bold no-underline focus-visible:outline-2 focus-visible:outline-offset-1 focus-visible:outline-prune @min-[44rem]/mail:h-[30px] ${value === status ? "bg-prune text-white" : "text-encre-douce hover:text-encre"}`}
              >
                {label}
              </Link>
            ))}
          </nav>
        )}
      </div>
      <StoppedMails deliveries={overview.stopped} onTakeBack={onTakeBack} />
      {mailbox && mailbox.status !== "active" && (
        <p className="m-0 mx-3 mb-3 flex-none rounded-champ bg-tuile-ble px-3 py-2.5 text-secondaire text-ton-attention @min-[44rem]/mail:mx-4">
          {mailbox.status === "access_lost" ? "Google a coupé l'accès : les nouveaux emails n'arrivent plus. Un admin du hub peut reconnecter la boîte." : "Cette boîte est déconnectée : ses emails restent lisibles, les nouveaux n'arrivent plus."}
        </p>
      )}
      <div className="relative min-h-0 flex-1 overflow-y-auto overscroll-contain" data-testid="mail-list">
        {unasked ? null : echecInitial(list) ? (
          <div className="p-4"><Echec quoi="les emails" requete={list} /></div>
        ) : list.isPending ? (
          <div className="px-4 py-3"><Skeleton lignes={5} label="Chargement des emails" /></div>
        ) : rows.length === 0 ? (
          <p className="m-0 border-t border-encre/7 px-4 py-8 text-center text-courant text-texte-discret">
            {importing ? "Les emails arrivent, les plus récents d'abord." : view.kind === "search" ? "Aucun email trouvé." : view.kind === "sent" ? "Aucun email envoyé." : EMPTY[status]}
          </p>
        ) : (
          <>
            <ul className="m-0 list-none border-b border-encre/7 p-0">
              {rows.map((c) => (
                <Row key={c.id} conversation={c} to={pathOf(view, status, c.id)} open={c.id === openId} sent={view.kind === "sent"} />
              ))}
            </ul>
            {list.hasNextPage && (
              <div className="flex justify-center p-3">
                <button
                  type="button"
                  onClick={() => void list.fetchNextPage()}
                  aria-disabled={list.isFetchingNextPage || undefined}
                  className="inline-flex h-[38px] items-center rounded-full border border-encre/15 bg-white px-4 text-secondaire font-bold text-encre hover:bg-canevas focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
                >
                  {list.isFetchingNextPage ? "Chargement…" : "Voir plus"}
                </button>
              </div>
            )}
          </>
        )}
      </div>
    </>
  );
}

function Row({ conversation: c, to, open, sent }: { conversation: MailConversation; to: string; open: boolean; sent: boolean }) {
  const quiet = open ? "text-encre-douce" : "text-texte-discret";
  return (
    <li className="border-t border-encre/7">
      <Link
        to={to}
        aria-current={open ? "true" : undefined}
        data-conversation={c.id}
        className={`block px-4 py-3 text-encre no-underline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune ${open ? "bg-tuile-lavande" : "hover:bg-survol-liste"}`}
      >
        <span className="flex items-center gap-2">
          {c.unread && <span role="img" aria-label="Non lu" className="h-2 w-2 flex-none rounded-full bg-prune" />}
          <span className={`min-w-0 flex-1 truncate text-[14.5px] ${c.unread ? "font-black" : "font-bold"}`}>
            {sent && <span className="font-normal">À </span>}
            {addressName(c.correspondent)}
          </span>
          <span className={`flex-none text-libelle ${quiet}`}>{shortDate(c.at)}</span>
        </span>
        <span className={`mt-[3px] block truncate text-courant ${c.unread ? "font-bold" : ""}`}>{subjectOf(c.subject)}</span>
        <span className={`mt-0.5 block truncate text-secondaire ${quiet}`}>{c.snippet}</span>
        <span className="mt-2 flex h-[22px] items-center gap-2">
          <MailboxPill mailbox={c.mailbox} onTint={open} />
          <span className="flex-1" />
          {c.status === "waiting" && c.waiting_until && (
            <span className={`inline-flex items-center gap-1 text-libelle font-bold ${quiet}`} title="Rappel">
              <Icon name="heures" size={14} />
              {reminderDay(c.waiting_until)}
            </span>
          )}
          {c.comments_count > 0 && (
            <span className="inline-flex items-center gap-1 text-libelle font-bold text-encre-douce">
              <Icon name="fil" size={15} />
              <span aria-hidden="true">{c.comments_count}</span>
              <span className="sr-only">{c.comments_count} commentaire{c.comments_count > 1 ? "s" : ""}</span>
            </span>
          )}
          {c.assignee && <Avatar name={c.assignee.name} size={22} outline={false} annoncer />}
        </span>
      </Link>
    </li>
  );
}

export function MailboxPill({ mailbox, onTint = false }: { mailbox: MailConversation["mailbox"]; onTint?: boolean }) {
  return (
    <span className={`flex-none truncate rounded-full px-[9px] py-[3px] text-pastille font-bold leading-[1.2] ${MAILBOX_COLORS[mailbox.color].pill} ${onTint ? "bg-white!" : ""}`}>{mailbox.name}</span>
  );
}
