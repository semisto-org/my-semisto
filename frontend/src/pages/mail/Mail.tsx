import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { asksSomething, everyMailbox, useChangeMailConversation, useMailConversations, useMailNews, useMailOverview, useRefreshMail, useTransferMail, type MailBin, type MailConversation, type MailDelivery, type MailDraft, type MailOverview, type MailReview, type MailView } from "../../api/mail";
import { useMe } from "../../api/me";
import { googleRefusal } from "../../mail/google";
import { Failure, initialFailure } from "../../ui/Failure";
import { Hints } from "../../ui/Hints";
import { Icon } from "../../ui/Icon";
import { Skeleton, ToastProvider, useToast } from "../../ui/Feedback";
import { useBin } from "./Bin";
import { Composer } from "./Composer";
import { Conversation } from "./Conversation";
import { ConversationList } from "./ConversationList";
import { DraftList, DraftScreen, useDraftBin } from "./Drafts";
import { draftOf, keepDraft, keyOfDelivery } from "./draft";
import { ForwardScreen } from "./Forward";
import type { Change } from "./Gestures";
import { MailColumn, MailPills, viewTitle } from "./MailNav";
import { UndoSend } from "./Outbox";
import { hasStatus, NEW_EMAIL, draftPath, pathOf, readPlace, type MailPlace } from "./paths";
import { ReviewList, ReviewScreen } from "./Reviews";
import { SelectionPane, useSelection, type Selection } from "./Selection";
import { transferProblem, type TransferTo } from "./Transfer";

// The Mail space (mock-up validated on 2026-12-23): the mailboxes, the
// conversations of one view, and the conversation itself. Three columns on a
// wide screen, two on a medium one, one at a time on a phone; the widths are
// those of the space itself, so a docked side panel counts.
//
// Everything is in the address (`paths.ts`). The list stays mounted while one
// goes from conversation to conversation: it keeps its place.

export function Mail() {
  return (
    <ToastProvider>
      <MailScreen />
    </ToastProvider>
  );
}

function MailScreen() {
  const splat = useParams()["*"] ?? "";
  const [params, setParams] = useSearchParams();
  const toast = useToast();
  const place = readPlace(splat, params);
  const overview = useMailOverview();
  useMailNews();
  const mailboxes = overview.data ? everyMailbox(overview.data) : [];

  // Back from Google: said once, then the address is clean again.
  const refused = params.get("refused");
  const connected = params.get("connected");
  useEffect(() => {
    if (!refused && !connected) return;
    toast(refused ? googleRefusal(refused) : "Ta boîte est connectée", undefined, "mail");
    setParams((p) => { p.delete("refused"); p.delete("connected"); return p; }, { replace: true });
  }, [refused, connected, setParams, toast]);

  const reading = place.conversationId !== null || place.reviewId !== null || place.draftId !== null || place.writing;
  const navigate = useNavigate();
  const selection = useSelection(pathOf(place.view, place.status), (ids, away) => {
    if (place.conversationId !== null && ids.includes(place.conversationId) && (away || place.view.kind === "mailbox")) navigate(pathOf(place.view, place.status));
  });

  return (
    // The height of the content area, as in the Messagerie: the lists scroll, never the page.
    <div
      data-page-mail=""
      className="@container/mail relative -mb-5 -mt-2 h-[calc(100dvh-1rem-4.75rem-env(safe-area-inset-bottom))] md:-mb-[calc(var(--spacing-reserve-bas)-5.5rem)] md:-ml-9 md:-mr-9 md:-mt-2 md:h-[calc(100dvh-1.5rem-5.5rem)] in-data-docked:lg:mr-0"
    >
      <Hints />
      <div className="flex h-full flex-col @min-[60rem]/mail:flex-row @min-[60rem]/mail:gap-5">
        <nav aria-label="Boîtes mail" className={`flex-none @min-[44rem]/mail:block @min-[60rem]/mail:w-[232px] ${reading ? "hidden" : ""}`}>
          <Heading place={place} canWrite={mailboxes.some((m) => m.status === "active")} selecting={selection.chosen !== null} />
          {overview.data ? (
            <>
              <div className="hidden @min-[60rem]/mail:block"><MailColumn overview={overview.data} view={place.view} selection={selection} /></div>
              <div className="@min-[60rem]/mail:hidden"><MailPills overview={overview.data} view={place.view} selection={selection} /></div>
            </>
          ) : null}
        </nav>
        <div className={`flex min-h-0 min-w-0 flex-1 flex-col @min-[44rem]/mail:flex-row @min-[44rem]/mail:overflow-hidden @min-[44rem]/mail:rounded-carte @min-[44rem]/mail:bg-white @min-[44rem]/mail:shadow-carte-douce ${reading ? "" : "overflow-hidden rounded-carte bg-white shadow-carte-douce"}`}>
          {initialFailure(overview) ? (
            <div className="p-6"><Failure quoi="tes boîtes mail" query={overview} /></div>
          ) : !overview.data ? (
            <div className="w-full p-6"><Skeleton lignes={5} label="Chargement des boîtes mail" /></div>
          ) : mailboxes.length === 0 ? (
            <NoMailbox />
          ) : (
            <Desk place={place} overview={overview.data} selection={selection} />
          )}
        </div>
      </div>
    </div>
  );
}

function Desk({ place, overview, selection }: { place: MailPlace; overview: MailOverview; selection: Selection }) {
  const { view, status, forwardId, reviewId, draftId, writing } = place;
  // A draft that answers opens in its conversation.
  const conversationId = place.conversationId ?? overview.drafts.find((d) => d.id === draftId)?.conversation_id ?? null;
  const nothing = conversationId === null && reviewId === null && draftId === null && !writing;
  const navigate = useNavigate();
  const toast = useToast();
  const list = useMailConversations(view, status);
  const change = useChangeMailConversation();
  const transfer = useTransferMail();
  const refresh = useRefreshMail();
  const listPane = useRef<HTMLElement>(null);
  // The answer that just left, and the conversations it takes out of the list
  // before the server has done so.
  const [sent, setSent] = useState<MailDelivery | null>(null);
  const [leaving, setLeaving] = useState<number[]>([]);
  // An email taken back opens its conversation afresh, on what was written.
  const [takenBack, setTakenBack] = useState(0);
  const title = viewTitle(view, everyMailbox(overview));
  const alone = () => listPane.current?.offsetParent === null;

  // What follows in the list, to open once this one is dealt with.
  const next = (id: number) => {
    const ids = list.data?.pages.flatMap((p) => p.conversations.map((c) => c.id)) ?? [];
    const i = ids.indexOf(id);
    return i < 0 ? null : (ids[i + 1] ?? ids[i - 1] ?? null);
  };

  const onChange: Change = (wanted) => {
    if (conversationId === null) return;
    const id = conversationId;
    const leaves = wanted.status !== undefined && wanted.status !== status && hasStatus(view);
    const then = leaves ? next(id) : id;
    change.mutate(
      { id, ...wanted },
      {
        onSuccess: () => {
          if (wanted.status !== undefined) {
            toast(
              wanted.status === "done" ? "Conversation traitée" : wanted.status === "waiting" ? "Conversation en attente" : "Conversation à traiter",
              wanted.status === "to_handle" ? undefined : () => change.mutate({ id, status: "to_handle" }),
              "mail",
            );
          }
          if (leaves) navigate(pathOf(view, status, alone() ? null : then));
        },
        onError: () => toast("Ça n'a pas marché. Réessaie.", undefined, "mail"),
      },
    );
  };

  const onTransfer = (before: MailConversation, { mailbox, ...person }: TransferTo) => {
    const { id } = before;
    const then = next(id);
    transfer.mutate(
      { id, mailbox_id: mailbox.id, ...person },
      {
        onSuccess: (moved) => {
          toast(`Conversation transférée vers ${mailbox.name}`, () => selection.undoMove([before], person.assignee_id !== undefined), "mail");
          if (!belongsTo(moved, view, overview.me)) navigate(pathOf(view, status, alone() ? null : then));
        },
        onError: (e) => toast(transferProblem(e instanceof ApiError ? e.code : undefined), undefined, "mail"),
      },
    );
  };

  const { throwAway: throwConversation } = useBin(toast);
  const onBin = (as: MailBin["as"]) => {
    if (conversationId === null) return;
    const then = hasStatus(view) || view.kind === "newsletters" || view.kind === "sent" || view.kind === "search" ? next(conversationId) : null;
    throwConversation(conversationId, as, () => navigate(pathOf(view, status, alone() ? null : then)));
  };

  // The view one looks at only holds work: what follows opens instead.
  const onFiled = () => {
    if (conversationId !== null && hasStatus(view)) navigate(pathOf(view, status, alone() ? null : next(conversationId)));
  };

  const onSent = (delivery: MailDelivery) => {
    setSent(delivery);
    const id = delivery.conversation_id;
    // The line that says so is in the conversation it comes from.
    if (delivery.forward) return void navigate(pathOf(view, status, delivery.forward.conversation_id));
    if (id === null || view.kind === "drafts") return void navigate(pathOf(view, status));
    if (!hasStatus(view) || status === (delivery.status === "scheduled" ? "waiting" : delivery.then)) return;
    const then = next(id);
    setLeaving((l) => [...l, id]);
    navigate(pathOf(view, status, alone() ? null : then));
  };

  // The card that takes its place says who has it now.
  const onPassed = (review: MailReview) => {
    if (writing || draftId !== null) navigate(review.conversation_id === null ? pathOf({ kind: "reviews" }, undefined, null, review.id) : pathOf({ kind: "reviews" }, undefined, review.conversation_id));
  };
  const onDropped = () => {
    toast("Email supprimé", undefined, "mail");
    if (reviewId !== null) navigate(pathOf(view));
  };

  const throwAway = useDraftBin(toast);
  const onDropDraft = (draft: MailDraft) => {
    throwAway(draft);
    if (view.kind === "drafts") navigate(pathOf(view));
  };

  const onTakeBack = (delivery: MailDelivery) => {
    setSent(null);
    setLeaving((l) => l.filter((id) => id !== delivery.conversation_id));
    if (delivery.draft) {
      setTakenBack((n) => n + 1);
      return void navigate(draftPath(delivery.draft.id));
    }
    keepDraft(overview.me, keyOfDelivery(delivery), draftOf(delivery));
    setTakenBack((n) => n + 1);
    if (delivery.forward) return void navigate(pathOf(view, status, delivery.forward.conversation_id, null, delivery.forward.message_id));
    navigate(delivery.conversation_id === null ? (delivery.review ? pathOf({ kind: "reviews" }, undefined, null, delivery.review.id) : NEW_EMAIL) : pathOf(view, status, delivery.conversation_id));
  };

  // It has left: a few seconds later the server has filed it.
  const later = useRef(0);
  useEffect(() => () => window.clearTimeout(later.current), []);
  const onGone = () => {
    const id = sent?.conversation_id;
    setSent(null);
    window.clearTimeout(later.current);
    later.current = window.setTimeout(() => {
      refresh();
      window.setTimeout(() => setLeaving((l) => l.filter((x) => x !== id)), 3000);
    }, 4000);
  };

  // Back from a conversation on a phone: the focus returns to its row.
  const left = useRef(conversationId);
  useEffect(() => {
    const previous = left.current;
    left.current = conversationId;
    if (previous !== null && conversationId === null) document.querySelector<HTMLElement>(`[data-conversation="${previous}"]`)?.focus();
  }, [conversationId]);

  return (
    <>
      <section ref={listPane} aria-label={title} className={`min-h-0 flex-1 flex-col @min-[44rem]/mail:flex @min-[44rem]/mail:w-[304px] @min-[44rem]/mail:flex-none @min-[44rem]/mail:border-r @min-[44rem]/mail:border-encre/10 ${view.kind === "newsletters" ? "@min-[60rem]/mail:w-[312px]" : "@min-[60rem]/mail:w-[352px]"} ${nothing ? "flex" : "hidden"}`}>
        {view.kind === "drafts" ? <DraftList overview={overview} openId={draftId} /> : view.kind === "reviews" ? <ReviewList overview={overview} openId={reviewId !== null ? `review-${reviewId}` : conversationId === null ? null : String(conversationId)} /> : <ConversationList title={title} view={view} status={status} list={list} openId={conversationId} overview={overview} leaving={leaving} selection={selection} onTakeBack={onTakeBack} />}
      </section>
      <section aria-label={writing || forwardId !== null ? "Écrire" : "Conversation"} className={`min-h-0 min-w-0 flex-1 flex-col @min-[44rem]/mail:flex ${nothing ? "hidden" : "flex"}`}>
        {selection.chosen !== null && !writing ? (
          <SelectionPane binned={view.kind === "bin"} selection={selection} overview={overview} status={hasStatus(view) ? status : null} />
        ) : writing ? (
          <Composer key={takenBack} overview={overview} onSent={onSent} onPassed={onPassed} onClose={() => navigate("/mail")} />
        ) : reviewId !== null ? (
          <ReviewScreen key={`${reviewId}-${takenBack}`} id={reviewId} overview={overview} back={{ to: pathOf(view), label: title }} onSent={onSent} onPassed={onPassed} onDropped={onDropped} />
        ) : draftId !== null && conversationId === null ? (
          <DraftScreen key={`${draftId}-${takenBack}`} id={draftId} overview={overview} back={{ to: pathOf(view), label: title }} onSent={onSent} onPassed={onPassed} onClose={() => navigate(pathOf(view))} onDrop={onDropDraft} />
        ) : conversationId === null ? (
          <Quiet icon="mail" title={view.kind === "newsletters" ? "Choisis une newsletter" : view.kind === "reviews" ? "Choisis un email" : view.kind === "drafts" ? "Choisis un brouillon" : "Choisis une conversation"} />
        ) : forwardId !== null ? (
          <ForwardScreen key={`${forwardId}-${takenBack}`} conversationId={conversationId} messageId={forwardId} overview={overview} onSent={onSent} onClose={() => navigate(pathOf(view, status, conversationId))} />
        ) : (
          <Conversation key={`${conversationId}-${draftId}-${takenBack}`} id={conversationId} draftId={draftId} overview={overview} back={{ to: pathOf(view, status), label: title }} onChange={onChange} onTransfer={onTransfer} onLeave={() => navigate(pathOf(view, status))} onFiled={onFiled} onSent={onSent} onPassed={onPassed} onDropped={onDropped} onDropDraft={onDropDraft} onForward={(messageId) => navigate(pathOf(view, status, conversationId, null, messageId))} onBin={onBin} toast={toast} />
        )}
      </section>
      {sent && <UndoSend key={sent.id} delivery={sent} onTakeBack={onTakeBack} onGone={onGone} />}
    </>
  );
}

// Whether a conversation still has its place in the view one looks at.
function belongsTo({ mailbox, assignee: assigned }: MailConversation, view: MailView, me: number): boolean {
  if (view.kind === "mailbox") return mailbox.id === view.mailboxId;
  if (view.kind === "unassigned") return assigned === null;
  if (view.kind === "newsletters" || view.kind === "reviews" || view.kind === "drafts" || view.kind === "bin") return true;
  return view.kind !== "mine" || assigned?.id === me;
}

// The title and the search: a field on a wide screen, a button that opens it on a phone.
function Heading({ place, canWrite, selecting }: { place: MailPlace; canWrite: boolean; selecting: boolean }) {
  const navigate = useNavigate();
  const searching = place.view.kind === "search";
  const asked = place.view.kind === "search" ? place.view.query : "";
  const filters = place.view.kind === "search" ? place.view : null;
  const [text, setText] = useState(asked);
  const field = useRef<HTMLInputElement>(null);
  const timer = useRef(0);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  // Another view chosen: the field empties; Back restores what was searched.
  useEffect(() => {
    if (document.activeElement !== field.current) setText(asked);
  }, [asked, searching]);

  const search = (value: string) => {
    setText(value);
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => navigate(value.trim() || (filters && asksSomething({ ...filters, query: "" })) ? pathOf({ ...filters, kind: "search", query: value.trim() }) : searching ? "/mail" : pathOf(place.view, place.status), { replace: searching }), 250);
  };

  return (
    <>
      <div className="mb-3 flex min-h-11 items-center justify-between gap-2 pl-1 @min-[60rem]/mail:min-h-9 @min-[60rem]/mail:pl-2.5">
        <h1 data-free-title="" className={`m-0 text-h1-mobile font-black leading-tight text-encre @min-[44rem]/mail:text-h2 ${searching ? "sr-only @min-[44rem]/mail:not-sr-only" : ""}`}>Mail</h1>
        {!searching && (
          <button
            type="button"
            aria-label="Chercher un email"
            onClick={() => navigate("/mail/search")}
            className="inline-flex h-11 w-11 flex-none items-center justify-center rounded-full bg-white text-prune shadow-carte-douce focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune @min-[44rem]/mail:hidden"
          >
            <Icon name="search" size={20} />
          </button>
        )}
        <div className={`min-w-0 flex-1 items-center gap-2 @min-[44rem]/mail:flex @min-[44rem]/mail:max-w-[300px] @min-[60rem]/mail:hidden ${searching ? "flex" : "hidden"}`}>
          <SearchField text={text} onSearch={search} autoFocus={searching && !asked && !(filters && asksSomething(filters))} filters={!searching} />
          {canWrite && <WriteButton className="hidden @min-[44rem]/mail:inline-flex" />}
          {searching && <Link to="/mail" className="flex-none text-courant font-bold text-prune no-underline @min-[44rem]/mail:hidden">Fermer</Link>}
        </div>
        {canWrite && <WriteButton className="hidden @min-[60rem]/mail:inline-flex" />}
      </div>
      {canWrite && !selecting && !place.writing && place.conversationId === null && place.reviewId === null && place.draftId === null && (
        <Link to={NEW_EMAIL} aria-label="Nouvel email" className="absolute bottom-3.5 right-3 z-10 inline-flex h-[50px] w-[50px] items-center justify-center rounded-2xl bg-encre text-bourgeon shadow-toast focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune @min-[44rem]/mail:hidden">
          <Icon name="compose" size={22} />
        </Link>
      )}
      <div className="mb-3 hidden @min-[60rem]/mail:block"><SearchField ref={field} text={text} onSearch={search} filters={!searching} /></div>
    </>
  );
}

const WriteButton = ({ className }: { className: string }) => (
  <Link to={NEW_EMAIL} aria-label="Nouvel email" data-hint="Nouvel email" className={`h-8 w-8 flex-none items-center justify-center rounded-[10px] bg-encre text-white hover:bg-encre-douce focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune ${className}`}>
    <Icon name="compose" size={16} />
  </Link>
);

function SearchField({ ref, text, onSearch, autoFocus = false, filters }: { ref?: React.Ref<HTMLInputElement>; text: string; onSearch: (text: string) => void; autoFocus?: boolean; /** The way to them, before anything is typed. */ filters: boolean }) {
  return (
    <div className="relative flex min-w-0 flex-1 items-center">
    <label className="relative flex min-w-0 flex-1 items-center">
      <span className="sr-only">Chercher un email</span>
      <span aria-hidden="true" className="pointer-events-none absolute left-3 text-texte-discret"><Icon name="search" size={16} /></span>
      <input
        ref={ref}
        type="search"
        value={text}
        autoFocus={autoFocus}
        placeholder="Chercher un email"
        onChange={(e) => onSearch(e.target.value)}
        className={`h-11 w-full rounded-champ border border-encre/14 bg-white pl-[37px] ${filters ? "pr-10" : "pr-3"} text-base text-encre placeholder:text-texte-discret focus:border-prune focus:outline-1 focus:outline-prune md:h-[38px] md:text-courant`}
      />
    </label>
    {filters && (
      <Link to="/mail/search" aria-label="Filtrer les emails" data-hint="Expéditeur, date, pièce jointe" className="absolute right-1 inline-flex h-[30px] w-[30px] items-center justify-center rounded-ligne text-encre-douce hover:bg-survol-liste hover:text-encre focus-visible:outline-2 focus-visible:outline-prune">
        <Icon name="filters" size={16} />
      </Link>
    )}
    </div>
  );
}

function Quiet({ icon, title, children }: { icon: "mail"; title: string; children?: ReactNode }) {
  return (
    <div className="flex flex-1 flex-col items-center justify-center gap-2 p-8 text-center">
      <span aria-hidden="true" className="mb-1.5 inline-flex h-[52px] w-[52px] items-center justify-center rounded-full bg-tuile-lavande text-prune"><Icon name={icon} size={22} /></span>
      <h2 className="m-0 text-h2 font-black text-encre">{title}</h2>
      {children}
    </div>
  );
}

function NoMailbox() {
  const me = useMe();
  const admin = me.data?.hubs.find((h) => h.id === me.data?.current_hub?.id)?.role === "admin";
  return (
    <Quiet icon="mail" title="Aucune boîte pour l'instant">
      {admin ? (
        <Link to="/hub/settings/mailboxes" className="mt-2 inline-flex h-[38px] items-center rounded-full bg-encre px-4 text-bouton font-bold text-white no-underline hover:bg-encre-douce focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune">Connecter une boîte</Link>
      ) : (
        <p className="m-0 max-w-sm text-courant text-texte-discret">Un admin du hub peut connecter la première.</p>
      )}
    </Quiet>
  );
}
