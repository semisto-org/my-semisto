import type { KeyboardEvent, MouseEvent } from "react";
import type { UseInfiniteQueryResult, InfiniteData } from "@tanstack/react-query";
import { Link, useNavigate } from "react-router";
import { everyMailbox, type MailConversation, type MailDelivery, type MailOverview, type MailStatus, type MailView, type MailboxEntry } from "../../api/mail";
import { MAILBOX_COLORS } from "../../mail/colors";
import { Avatar } from "../../ui/Avatar";
import { Echec, echecInitial } from "../../ui/Echec";
import { Icon } from "../../ui/Icon";
import { Skeleton } from "../../ui/Retours";
import { leavingTime, listDay, shortLeaving, addressName, reminderDay, shortDate, subjectOf } from "./format";
import { SearchList } from "./Gestures";
import { ScheduledMails, StoppedMails } from "./Outbox";
import { IssueRow, NewsletterFilters, pill } from "./Newsletters";
import { Dot } from "./MailNav";
import { PersonalMenu, ReconnectPersonal } from "./PersonalMailbox";
import { hasStatus, pathOf } from "./paths";
import { Popover } from "./Popover";
import { CheckMark, SelectionBar, useDragRows, type Selection } from "./Selection";

const STATUSES: [MailStatus, string][] = [["to_handle", "À traiter"], ["waiting", "En attente"], ["done", "Traité"]];

const EMPTY: Record<MailStatus, string> = {
  to_handle: "Rien à traiter ici.",
  waiting: "Rien en attente ici.",
  done: "Rien de traité ici pour l'instant.",
};

type Pages = UseInfiniteQueryResult<InfiniteData<{ conversations: MailConversation[]; next: string | null }>>;

export function ConversationList({ title, view, status, list, openId, overview, leaving, selection, onTakeBack }: { title: string; view: MailView; status: MailStatus; list: Pages; openId: number | null; overview: MailOverview; leaving: number[]; selection: Selection; onTakeBack: (d: MailDelivery) => void }) {
  const rows = list.data?.pages.flatMap((p) => p.conversations).filter((c) => !leaving.includes(c.id)) ?? [];
  const mailbox = view.kind === "mailbox" ? everyMailbox(overview).find((m) => m.id === view.mailboxId) : undefined;
  const importing = mailbox ? mailbox.importing : everyMailbox(overview).some((m) => m.importing);
  const unasked = view.kind === "search" && !view.query;
  const results = view.kind === "search" && !unasked && everyMailbox(overview).length > 1 ? view : null;
  const selecting = selection.chosen !== null;
  // On a phone, the title gives its place to the three statuses.
  const beside = hasStatus(view) && !selecting;
  const { grab, ghost } = useDragRows(selection);
  const navigate = useNavigate();
  const letters = view.kind === "newsletters" ? view : null;
  const bin = view.kind === "bin" ? view : null;
  const chooser = !letters && (rows.length > 0 || selecting) ? (
    <ChooserButtons selecting={selecting} all={selection.chosen?.length === rows.length} onStart={selection.start} onAll={() => selection.all(rows)} onNone={() => selection.all([])} onStop={selection.stop} />
  ) : null;
  const menu = mailbox?.personal && overview.personal.can_connect && !selecting ? <PersonalMenu address={mailbox.email_address} /> : null;
  return (
    <>
      <div className="flex-none p-3 @min-[44rem]/mail:px-4 @min-[44rem]/mail:pb-3.5 @min-[44rem]/mail:pt-[18px]">
        <div className={`${mailbox || letters || results || bin ? "mb-2.5" : ""} ${hasStatus(view) ? "@min-[44rem]/mail:mb-3" : ""}`}>
          <div className="flex items-center gap-2">
            <h2 className={`m-0 min-w-0 flex-1 truncate text-h2 font-black leading-tight text-encre ${beside ? "sr-only @min-[44rem]/mail:not-sr-only" : "@max-[44rem]/mail:pl-1"}`}>{title}</h2>
            {beside ? <div className="hidden gap-1 @min-[44rem]/mail:flex">{chooser}{menu}</div> : chooser}
          </div>
          {mailbox && (
            <div className="flex items-center gap-2">
              <p className="m-0 min-w-0 flex-1 truncate px-1 text-secondaire text-texte-discret @min-[44rem]/mail:mt-0.5 @min-[44rem]/mail:px-0" title={mailbox.email_address}>{mailbox.email_address}</p>
              <div className="@min-[44rem]/mail:hidden">{menu}</div>
            </div>
          )}
        </div>
        {letters && <NewsletterFilters view={letters} onSender={(id) => navigate(pathOf({ ...letters, newsletterId: id ?? undefined }))} />}
        {bin && !selecting && <BinFilters view={bin} />}
        {results && <MailboxFilter mailboxes={everyMailbox(overview)} chosen={results.mailboxId} onPick={(id) => navigate(pathOf({ ...results, mailboxId: id ?? undefined }), { replace: true })} />}
        {hasStatus(view) && (
          <div className={`items-center gap-2 ${selecting ? "hidden @min-[44rem]/mail:flex" : "flex"}`}>
          <nav aria-label="Statut" className="flex min-w-0 flex-1 rounded-full border border-encre/14 bg-white p-[3px]">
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
          {!selecting && <div className="@min-[44rem]/mail:hidden">{chooser}</div>}
          </div>
        )}
      </div>
      <StoppedMails deliveries={overview.stopped} onTakeBack={onTakeBack} />
      {mailbox && mailbox.status !== "active" && (
        <div className="mx-3 mb-3 flex-none rounded-champ bg-tuile-ble px-3 py-2.5 text-secondaire text-ton-attention @min-[44rem]/mail:mx-4">
          {mailbox.status === "access_lost" ? `Google a coupé l'accès : les nouveaux emails n'arrivent plus.${mailbox.personal ? "" : " Un admin du hub peut reconnecter la boîte."}` : "Cette boîte est déconnectée : ses emails restent lisibles, les nouveaux n'arrivent plus."}
          {mailbox.personal && overview.personal.can_connect && <ReconnectPersonal />}
        </div>
      )}
      <div className="relative min-h-0 flex-1 overflow-y-auto overscroll-contain" data-testid="mail-list">
        {unasked ? null : echecInitial(list) ? (
          <div className="p-4"><Echec quoi="les emails" requete={list} /></div>
        ) : list.isPending ? (
          <div className="px-4 py-3"><Skeleton lignes={5} label="Chargement des emails" /></div>
        ) : rows.length === 0 ? (
          <>
          {view.kind === "sent" && <ScheduledMails overview={overview} onTakeBack={onTakeBack} />}
          <p className="m-0 border-t border-encre/7 px-4 py-8 text-center text-courant text-texte-discret">
            {importing && !bin ? "Les emails arrivent, les plus récents d'abord." : view.kind === "search" ? (view.mailboxId ? "Aucun email trouvé dans cette boîte." : "Aucun email trouvé.") : view.kind === "sent" ? "Aucun email envoyé." : bin ? (bin.spam ? "Aucun spam ces 30 derniers jours." : "La corbeille est vide.") : letters ? (letters.commented ? "Aucune newsletter commentée ici." : "Ouvre une newsletter dans une boîte pour la ranger ici.") : EMPTY[status]}
          </p>
          </>
        ) : (
          <>
            {view.kind === "sent" && !selecting && <ScheduledMails overview={overview} onTakeBack={onTakeBack} />}
            <ul className="m-0 list-none border-b border-encre/7 p-0">
              {letters ? rows.map((c) => <li key={c.id} className="border-t border-encre/7"><IssueRow issue={c} to={pathOf(view, status, c.id)} open={c.id === openId} /></li>) : rows.map((c) => (
                <li key={c.id} className="border-t border-encre/7" {...(bin ? {} : grab(c))}>
                  <Row
                    conversation={c}
                    to={pathOf(view, status, c.id)}
                    open={c.id === openId && !selecting}
                    sent={view.kind === "sent"}
                    ticked={selecting ? selection.has(c.id) : null}
                    faded={!!selection.dragged?.some((d) => d.id === c.id)}
                    onTick={(range) => selection.toggle(c, range ? rows : undefined)}
                  />
                </li>
              ))}
            </ul>
            {selecting && !bin && (selection.chosen?.length ?? 0) > 0 && everyMailbox(overview).length > 1 && (
              <p className="m-0 hidden px-4 py-3 text-secondaire text-texte-discret pointer-fine:@min-[60rem]/mail:block">{"Glisse les conversations sur une boîte, ou utilise «\u00a0Transférer\u00a0»."}</p>
            )}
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
      {selecting && <SelectionBar binned={!!bin} selection={selection} overview={overview} status={hasStatus(view) ? status : null} />}
      {ghost}
    </>
  );
}

// What one threw away, and what was taken for spam.
function BinFilters({ view }: { view: Extract<MailView, { kind: "bin" }> }) {
  return (
    <div role="group" aria-label="Filtrer" className="flex min-w-0 gap-1.5">
      <Link to={pathOf({ kind: "bin" })} aria-current={view.spam ? undefined : "true"} className={pill(!view.spam)}>Supprimés</Link>
      <Link to={pathOf({ kind: "bin", spam: true })} aria-current={view.spam ? "true" : undefined} className={pill(!!view.spam)}>Spam</Link>
    </div>
  );
}

// The results of a search, of one mailbox only.
function MailboxFilter({ mailboxes, chosen, onPick }: { mailboxes: MailboxEntry[]; chosen: number | undefined; onPick: (id: number | null) => void }) {
  const mailbox = mailboxes.find((m) => m.id === chosen);
  return (
    <div className="flex min-w-0">
      <Popover label={mailbox ? `Boîte : ${mailbox.name}` : "Toutes les boîtes"} align="left" width="w-72" className={`${pill(!!mailbox)} max-w-full`} trigger={<><span className="min-w-0 truncate">{mailbox?.name ?? "Toutes les boîtes"}</span><Icon name="chevronBas" size={13} /></>}>
        {(close) => (
          <SearchList
            label="Boîtes"
            search="Chercher une boîte"
            none="Aucune boîte de ce nom"
            choices={[
              ...(mailbox ? [{ id: null, label: "Toutes les boîtes", lead: null, className: "font-bold" }] : []),
              ...mailboxes.filter((m) => m !== mailbox).map((m) => ({ id: m.id, label: m.name, lead: <span className="inline-flex w-[17px] flex-none justify-center"><Dot mailbox={m} /></span> })),
            ]}
            onPick={(id) => { close(); onPick(id); }}
          />
        )}
      </Popover>
    </div>
  );
}

// « Sélectionner », then « Tout » and « Annuler ».
function ChooserButtons({ selecting, all, onStart, onAll, onNone, onStop }: { selecting: boolean; all: boolean; onStart: () => void; onAll: () => void; onNone: () => void; onStop: () => void }) {
  const focus = "focus-visible:outline-2 focus-visible:outline-offset-1 focus-visible:outline-prune";
  if (!selecting) {
    return (
      <button type="button" aria-label="Sélectionner" data-hint="Sélectionner" onClick={onStart} className={`inline-flex h-10 w-10 flex-none items-center justify-center rounded-full text-encre-douce hover:bg-survol-liste hover:text-encre @min-[44rem]/mail:-my-1 @min-[44rem]/mail:h-8 @min-[44rem]/mail:w-8 ${focus}`}>
        <Icon name="taches" size={19} />
      </button>
    );
  }
  const text = `inline-flex h-10 flex-none items-center rounded-ligne px-2 text-secondaire font-bold text-prune hover:bg-survol-liste @min-[44rem]/mail:-my-1 @min-[44rem]/mail:h-8 ${focus}`;
  return (
    <div className="-mr-2 flex flex-none">
      <button type="button" onClick={all ? onNone : onAll} className={text}>{all ? "Tout décocher" : "Tout cocher"}</button>
      <button type="button" onClick={onStop} className={text}>Annuler</button>
    </div>
  );
}

// A link to the conversation; while one selects, a box to tick (`ticked`).
function Row({ conversation: c, to, open, sent, ticked, faded, onTick }: { conversation: MailConversation; to: string; open: boolean; sent: boolean; ticked: boolean | null; faded: boolean; onTick: (range: boolean) => void }) {
  const lit = open || !!ticked;
  const quiet = lit ? "text-encre-douce" : "text-texte-discret";
  const look = `block px-4 py-3 text-encre no-underline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune ${lit ? "bg-tuile-lavande" : "hover:bg-survol-liste"} ${faded ? "opacity-50" : ""}`;
  const inside = <RowContent conversation={c} sent={sent} ticked={ticked} lit={lit} quiet={quiet} />;
  if (ticked === null) {
    return (
      <Link
        to={to}
        draggable={false}
        aria-current={open ? "true" : undefined}
        data-conversation={c.id}
        // With the shift key, one begins to select here.
        onClick={(e: MouseEvent) => { if (e.shiftKey) { e.preventDefault(); onTick(false); } }}
        className={look}
      >
        {inside}
      </Link>
    );
  }
  return (
    <div
      role="checkbox"
      aria-checked={ticked}
      tabIndex={0}
      data-conversation={c.id}
      onClick={(e) => onTick(e.shiftKey)}
      onMouseDown={(e) => { if (e.shiftKey) e.preventDefault(); }}
      onKeyDown={(e: KeyboardEvent) => { if (e.key === " " || e.key === "Enter") { e.preventDefault(); onTick(e.shiftKey); } }}
      className={`${look} cursor-pointer select-none`}
    >
      {inside}
    </div>
  );
}

function RowContent({ conversation: c, sent, ticked, lit, quiet }: { conversation: MailConversation; sent: boolean; ticked: boolean | null; lit: boolean; quiet: string }) {
  return (
    <>
        <span className="flex items-center gap-2">
          {ticked !== null && <CheckMark on={ticked} />}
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
          <MailboxPill mailbox={c.mailbox} onTint={lit} />
          <span className="flex-1" />
          {c.bin ? <span className={`min-w-0 truncate text-libelle ${quiet}`}>{c.bin.by ? `Par ${c.bin.by.short_name}, ` : c.bin.as === "spam" ? "Par Gmail, " : "Dans Gmail, "}{listDay(c.bin.at).toLowerCase()}</span> : <Standing conversation={c} quiet={quiet} />}
        </span>
    </>
  );
}

// What waits, what was said, and who has it.
function Standing({ conversation: c, quiet }: { conversation: MailConversation; quiet: string }) {
  return (
    <>
      {c.status === "waiting" && c.waiting_until && (
        <span className={`inline-flex items-center gap-1 text-libelle font-bold ${quiet}`} title="Rappel">
          <Icon name="heures" size={14} />
          {reminderDay(c.waiting_until)}
        </span>
      )}
      {c.scheduled_at && (
        <span className={`inline-flex items-center gap-1 text-libelle font-bold ${quiet}`} title={`Un email part ${leavingTime(c.scheduled_at)}`}>
          <Icon name="plane" size={14} />
          {shortLeaving(c.scheduled_at)}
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
    </>
  );
}

export function MailboxPill({ mailbox, onTint = false }: { mailbox: MailConversation["mailbox"]; onTint?: boolean }) {
  if (mailbox.personal) {
    return (
      <span className={`inline-flex flex-none items-center gap-1 rounded-full py-[3px] pl-[7px] pr-[9px] text-pastille font-bold leading-[1.2] text-encre-douce ${onTint ? "bg-white" : "bg-encre/6"}`}>
        <Icon name="cadenas" size={12} />
        {mailbox.name}
      </span>
    );
  }
  return (
    <span className={`flex-none truncate rounded-full px-[9px] py-[3px] text-pastille font-bold leading-[1.2] ${MAILBOX_COLORS[mailbox.color].pill} ${onTint ? "bg-white!" : ""}`}>{mailbox.name}</span>
  );
}
