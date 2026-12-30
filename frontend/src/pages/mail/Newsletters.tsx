import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import {
  useAddMailComment, useFileNewsletter, useLeaveNewsletter, useMailNewsletterPreview, useMailNewsletters, useMailPresence, useMailReadMark, useUnfileNewsletter,
  type MailBin, type MailComment, type MailConversation, type MailMessage, type MailNewsletter, type MailOverview, type MailView,
} from "../../api/mail";
import { useHauteurClavier } from "../../lib/clavier";
import { Avatar } from "../../ui/Avatar";
import { Button, FOCUS } from "../../ui/Button";
import { Icon, type IconName } from "../../ui/Icon";
import { Skeleton, useToast } from "../../ui/Retours";
import { BookmarkButton } from "./BookmarkButton";
import { Comment, CommentField, refusal } from "./Comments";
import { keepNote, readNote } from "./draft";
import { addressName, listDay, longDate, longDay, sinceMonth, subjectOf } from "./format";
import { BinItems, round, SearchList, square } from "./Gestures";
import { Attachments, Message } from "./Message";
import { MessageBody } from "./MessageBody";
import { pathOf } from "./paths";
import { Popover, popoverItem, Sheet } from "./Popover";
import { TransferButton, TransferLine, type TransferTo } from "./Transfer";

// Newsletters leave the mailboxes and wait in one place, whichever mailbox
// receives them: nobody has to deal with them, everyone may say what they give
// them ideas for.

const plural = (n: number, one: string, many: string) => `${n} ${n > 1 ? many : one}`;
const listed = (names: string[]) => (names.length > 1 ? `${names.slice(0, -1).join(", ")} et ${names.at(-1)}` : (names[0] ?? ""));

// ── Filing one, taking it back, leaving the list ───────────────────────────────

const PROBLEMS: Record<string, string> = {
  ours: "Cet email vient d'une de nos boîtes : ce n'est pas une newsletter.",
  not_received: "Cette conversation n'a reçu aucun email à ranger.",
  being_moved: "Cette conversation est en cours de transfert. Réessaie dans un instant.",
  impersonation_refused: "On ne range pas au nom de quelqu'un d'autre.",
};
const problemOf = (e: unknown) => PROBLEMS[e instanceof ApiError ? (e.code ?? "") : ""] ?? "Ça n'a pas marché. Réessaie.";

export function NewsletterButton({ onOpen }: { onOpen: () => void }) {
  return (
    <button type="button" aria-label="Ranger dans les newsletters" data-hint="Ranger dans les newsletters" onClick={onOpen} className={`${square} ${FOCUS}`}>
      <Icon name="newsletter" size={15} />
    </button>
  );
}

const Point = ({ icon, title, children }: { icon: IconName; title: string; children: ReactNode }) => (
  <li className="flex items-start gap-3">
    <span aria-hidden="true" className="inline-flex h-[34px] w-[34px] flex-none items-center justify-center rounded-full bg-tuile-lavande text-prune"><Icon name={icon} size={17} /></span>
    <span className="min-w-0">
      <strong className="block text-courant font-black text-encre">{title}</strong>
      <span className="block text-courant text-texte-discret [overflow-wrap:anywhere]">{children}</span>
    </span>
  </li>
);

function Question({ title, note, action, busy, onAct, onClose, problem, children }: { title: string; note?: string; action: string | null; busy: boolean; onAct: () => void; onClose: () => void; problem?: string | null; children: ReactNode }) {
  return (
    <Sheet label={title} width="md:w-[480px]" onClose={onClose}>
      <div className="px-1 pb-1 pt-1.5 md:px-[18px] md:pb-[18px] md:pt-5">
        <h2 className="m-0 text-balance text-h2 font-black leading-tight text-encre">{title}</h2>
        <div className="mt-4">{children}</div>
        {problem && <p role="alert" className="m-0 mt-4 text-secondaire font-bold text-alerte">{problem}</p>}
        <div className="mt-6 flex flex-wrap items-center justify-end gap-2">
          {note && <p className="m-0 min-w-0 flex-1 basis-40 text-courant text-texte-discret">{note}</p>}
          <Button className="max-md:h-11" onClick={onClose}>{action ? "Annuler" : "Fermer"}</Button>
          {action && <Button variant="primary" className="max-md:h-11" aria-disabled={busy || undefined} onClick={() => !busy && onAct()}>{busy ? "Un instant…" : action}</Button>}
        </div>
      </div>
    </Sheet>
  );
}

export function FileQuestion({ conversation, onClose, onFiled }: { conversation: MailConversation; onClose: () => void; onFiled: () => void }) {
  const preview = useMailNewsletterPreview(conversation.id);
  const file = useFileNewsletter();
  const unfile = useUnfileNewsletter();
  const toast = useToast();
  const n = preview.data;
  const name = n?.name ?? addressName(conversation.correspondent);
  const others = n ? n.issues > 1 : false;
  const go = () =>
    file.mutate(conversation.id, {
      onSuccess: ({ id, issues }) => {
        toast(plural(issues, "numéro rangé dans les newsletters", "numéros rangés dans les newsletters"), () => unfile.mutate(id), "mail");
        onClose();
        onFiled();
      },
    });
  return (
    <Question title={`Ranger «\u00a0${name}\u00a0» dans les newsletters ?`} note={n && "Tu peux revenir en arrière."} action={preview.isError ? null : "Ranger"} busy={!n || file.isPending} onAct={go} onClose={onClose} problem={file.error && problemOf(file.error)}>
      {preview.isError ? (
        <p className="m-0 text-corps text-encre">{problemOf(preview.error)}</p>
      ) : !n ? (
        <Skeleton lignes={3} label="Recherche des numéros déjà reçus" />
      ) : (
        <ul className="m-0 flex list-none flex-col gap-4 p-0">
          <Point icon="newsletter" title={others ? `${n.issues} numéros déjà reçus sont rangés` : "Ce numéro est rangé"}>
            {others ? `${listed(n.mailboxes.map((m) => `${m.issues} dans ${m.name}`))}, dont celui-ci.` : `C'est le premier reçu dans ${conversation.mailbox.name}.`}
          </Point>
          <Point icon="flecheDroite" title="Les prochains y arrivent directement">Quelle que soit la boîte qui les reçoit.</Point>
          {n.by === "list" ? (
            <Point icon="espaceMembre" title="Leurs messages personnels restent dans la boîte">Si quelqu'un t'écrit, tu le vois comme d'habitude.</Point>
          ) : (
            <Point icon="espaceMembre" title="Tous les emails de cette adresse y vont">{n.sender}. Ce qui vient d'une autre adresse reste dans la boîte.</Point>
          )}
        </ul>
      )}
    </Question>
  );
}

function UnfileQuestion({ newsletter: n, onClose, onUnfiled }: { newsletter: MailNewsletter; onClose: () => void; onUnfiled: () => void }) {
  const unfile = useUnfileNewsletter();
  const toast = useToast();
  const go = () =>
    unfile.mutate(n.id, {
      onSuccess: () => {
        toast(`«\u00a0${n.name}\u00a0» est de retour dans les boîtes`, undefined, "mail");
        onClose();
        onUnfiled();
      },
    });
  return (
    <Question title={`Remettre «\u00a0${n.name}\u00a0» dans les boîtes ?`} action="Remettre" busy={unfile.isPending} onAct={go} onClose={onClose} problem={unfile.error && problemOf(unfile.error)}>
      <p className="m-0 text-corps text-encre">
        {n.issues > 1 ? `Les ${n.issues} numéros retrouvent leur boîte, leur statut et leurs commentaires. Les prochains y arriveront aussi.` : "Ce numéro retrouve sa boîte, son statut et ses commentaires. Les prochains y arriveront aussi."}
      </p>
      <p className="m-0 mt-2 text-courant text-texte-discret">Rangée{n.filed.by ? ` par ${n.filed.by.short_name}` : ""} le {longDay(n.filed.at)}.</p>
    </Question>
  );
}

function LeaveQuestion({ newsletter: n, onClose }: { newsletter: MailNewsletter; onClose: () => void }) {
  const leave = useLeaveNewsletter();
  const toast = useToast();
  const auto = n.unsubscribe.filter((w) => w.way === "automatic");
  const pages = n.unsubscribe.filter((w) => w.way === "page");
  const go = () =>
    leave.mutate(n.id, {
      onSuccess: ({ left }) => {
        toast(`Désabonnement demandé pour ${listed(left)}`, undefined, "mail");
        if (pages.length === 0) onClose();
      },
    });
  return (
    <Question
      title={`Désabonner Semisto de «\u00a0${n.name}\u00a0» ?`}
      action={auto.length > 0 && !leave.isSuccess ? "Désabonner" : null}
      busy={leave.isPending}
      onAct={go}
      onClose={onClose}
      problem={leave.error && (leave.error instanceof ApiError && leave.error.code === "unsubscribe_refused" ? "L'expéditeur n'a pas accepté. Le lien au bas de l'email peut encore marcher." : problemOf(leave.error))}
    >
      {auto.length > 0 && <p className="m-0 text-corps text-encre">{leave.isSuccess ? "C'est demandé." : `${listed(auto.map((w) => w.mailbox))} ne ${auto.length > 1 ? "la recevront" : "la recevra"} plus. Les numéros déjà reçus restent ici.`}</p>}
      {pages.length > 0 && (
        <div className={`flex flex-col items-start gap-2 ${auto.length > 0 ? "mt-3" : ""}`}>
          <p className="m-0 text-corps text-encre">{auto.length > 0 ? "Il reste à confirmer sur la page de l'expéditeur :" : "Ça se confirme sur la page de l'expéditeur :"}</p>
          {pages.map((w) => (
            <a key={w.mailbox} href={w.url!} target="_blank" rel="noopener noreferrer" className="text-corps font-bold text-prune underline">Ouvrir la page{n.unsubscribe.length > 1 ? ` pour ${w.mailbox}` : ""}</a>
          ))}
        </div>
      )}
    </Question>
  );
}

// ── The list ──────────────────────────────────────────────────────────────────

type NewslettersView = Extract<MailView, { kind: "newsletters" }>;
const PILL = "inline-flex h-9 flex-none items-center gap-1 whitespace-nowrap rounded-full border px-3 @min-[60rem]/mail:px-2.5 text-secondaire font-bold no-underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune @min-[44rem]/mail:h-8";
export const pill = (on: boolean) => `${PILL} ${on ? "border-encre bg-encre text-white" : "border-encre/14 bg-white text-encre hover:bg-canevas"}`;

export function NewsletterFilters({ view, onSender }: { view: NewslettersView; onSender: (id: number | null) => void }) {
  const letters = useMailNewsletters(true).data ?? [];
  const chosen = letters.find((n) => n.id === view.newsletterId);
  return (
    <div role="group" aria-label="Filtrer" className="flex min-w-0 gap-1.5">
      <Link to={pathOf({ kind: "newsletters" })} aria-current={!view.commented && !view.newsletterId ? "true" : undefined} className={pill(!view.commented && !view.newsletterId)}>Toutes</Link>
      <Link to={pathOf({ ...view, commented: !view.commented })} aria-current={view.commented ? "true" : undefined} className={pill(!!view.commented)}>Commentées</Link>
      <div className="min-w-0 *:max-w-full">
        <Popover label={chosen ? `Expéditeur : ${chosen.name}` : "Expéditeur"} align="right" width="w-72" className={`${pill(!!view.newsletterId)} max-w-full`} trigger={<><span className="min-w-0 truncate">{chosen?.name ?? "Expéditeur"}</span><Icon name="chevronBas" size={13} /></>}>
          {(close) => (
            <SearchList
              label="Expéditeurs"
              search="Chercher un expéditeur"
              none="Aucune newsletter de ce nom"
              choices={[
                ...(view.newsletterId ? [{ id: null, label: "Tous les expéditeurs", lead: null, className: "font-bold" }] : []),
                ...letters.filter((n) => n.id !== view.newsletterId).map((n) => ({ id: n.id, label: n.name, hint: String(n.issues), lead: <Avatar name={n.name} size={24} outline={false} /> })),
              ]}
              onPick={(id) => { close(); onSender(id); }}
            />
          )}
        </Popover>
      </div>
    </div>
  );
}

export function IssueRow({ issue: c, to, open }: { issue: MailConversation; to: string; open: boolean }) {
  return (
    <Link
      to={to}
      draggable={false}
      aria-current={open ? "true" : undefined}
      data-conversation={c.id}
      className={`flex gap-3 px-4 py-3 text-encre no-underline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune ${open ? "bg-tuile-lavande" : "hover:bg-survol-liste"}`}
    >
      <Avatar name={addressName(c.correspondent)} size={34} outline={false} />
      <span className="min-w-0 flex-1">
        <span className="flex items-center gap-2 text-secondaire text-encre-douce">
          {c.unread && <span role="img" aria-label="Non lue" className="h-2 w-2 flex-none rounded-full bg-prune" />}
          <span className="min-w-0 flex-1 truncate">{addressName(c.correspondent)}</span>
          <span className="flex-none">{listDay(c.at)}</span>
        </span>
        <span className="mt-0.5 line-clamp-2 text-courant font-black leading-[1.35] [overflow-wrap:anywhere]">{subjectOf(c.subject)}</span>
        {c.comments_count > 0 && (
          <span className="mt-1 flex items-center gap-1.5 text-libelle font-bold text-encre-douce">
            <Icon name="fil" size={14} />
            {plural(c.comments_count, "commentaire", "commentaires")}
          </span>
        )}
      </span>
    </Link>
  );
}

// ── One issue ─────────────────────────────────────────────────────────────────

/** From this width on, what the team says stands beside the issue. */
const BESIDE = 700;

function useBeside(root: React.RefObject<HTMLElement | null>) {
  const [beside, setBeside] = useState(false);
  useLayoutEffect(() => {
    const el = root.current;
    if (!el) return;
    const look = () => setBeside(el.clientWidth >= BESIDE);
    look();
    const observer = new ResizeObserver(look);
    observer.observe(el);
    return () => observer.disconnect();
  }, [root]);
  return beside;
}

export function Issue({ conversation, newsletter, messages, comments, transfers, called, overview, back, onTransfer, onForward, onLeave, onBin }: {
  conversation: MailConversation;
  newsletter: MailNewsletter;
  messages: MailMessage[];
  comments: MailComment[];
  transfers: Parameters<typeof TransferLine>[0]["transfer"][];
  /** One came for the comments. */
  called: boolean;
  overview: MailOverview;
  back: { to: string; label: string };
  onTransfer: (to: TransferTo) => void;
  onForward?: (messageId: number) => void;
  onLeave: () => void;
  onBin: (as: MailBin["as"]) => void;
}) {
  const { id } = conversation;
  const [asking, setAsking] = useState<"unfile" | "leave" | null>(null);
  const mark = useMailReadMark().mutate;
  useMailPresence(id, false);
  const latest = messages.at(-1);
  useEffect(() => {
    if (conversation.unread && latest) mark({ id, read: true });
  }, [id, conversation.unread, latest, mark]);

  const root = useRef<HTMLDivElement>(null);
  const beside = useBeside(root);
  const said = useRef<HTMLElement>(null);
  const heading = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    if (document.activeElement === document.body) heading.current?.focus({ preventScroll: true });
  }, []);
  // The issue above takes its height little by little: one stays on the comments.
  useEffect(() => {
    const el = said.current;
    if (!called || beside || !el?.parentElement) return;
    const show = () => el.scrollIntoView({ block: "start" });
    show();
    const heights = new ResizeObserver(show);
    for (const child of el.parentElement.children) heights.observe(child);
    const timer = window.setTimeout(() => heights.disconnect(), 3000);
    return () => {
      window.clearTimeout(timer);
      heights.disconnect();
    };
  }, [called, beside]);

  const canLeave = newsletter.unsubscribe.length > 0 && !newsletter.unsubscribed;
  const name = addressName(conversation.correspondent);
  const more = (compact: boolean) => (
    <Popover label="Autres actions" className={compact ? round : square} width="w-64" trigger={<Icon name="points" size={compact ? 20 : 15} />}>
      {(close) => (
        <>
          {compact && <BookmarkButton conversation={conversation} onPicked={close} />}
          <button type="button" className={popoverItem} onClick={() => { close(); mark({ id, read: false }); onLeave(); }}><Icon name="mail" size={16} />Marquer comme non lue</button>
          {onForward && latest && <button type="button" className={popoverItem} onClick={() => { close(); onForward(latest.id); }}><Icon name="forward" size={16} />Faire suivre</button>}
          <button type="button" className={popoverItem} onClick={() => { close(); setAsking("unfile"); }}><Icon name="undo" size={16} />Ce n'est pas une newsletter</button>
          {canLeave && <button type="button" className={popoverItem} onClick={() => { close(); setAsking("leave"); }}><Icon name="fermer" size={16} />Désabonner Semisto</button>}
          {onForward && <BinItems onBin={(as) => { close(); onBin(as); }} />}
        </>
      )}
    </Popover>
  );

  const ideas = (
    <section ref={said} aria-label="Ce qui nous inspire" className={beside ? "flex min-h-0 flex-1 flex-col gap-5 overflow-y-auto overscroll-contain px-[18px] py-[22px]" : "mt-1 flex flex-none scroll-mt-4 flex-col gap-4 rounded-carte bg-fond-vide p-4"}>
      <h3 className="m-0 text-h3-carte font-black text-encre">Ce qui nous inspire</h3>
      {comments.length > 0 && (
        <ul className="m-0 flex list-none flex-col gap-4 p-0">
          {comments.map((c) => <Comment key={c.id} comment={c} place={id} overview={overview} plain />)}
        </ul>
      )}
    </section>
  );
  const only = messages.length === 1 ? messages[0]! : null;

  return (
    <>
      <div className="flex flex-none items-center gap-2 pb-2.5 @min-[44rem]/mail:hidden">
        <Link to={back.to} className="inline-flex h-11 min-w-0 flex-1 items-center gap-1 rounded-ligne text-corps font-bold text-prune no-underline focus-visible:outline-2 focus-visible:outline-prune">
          <Icon name="chevronGauche" size={20} />
          <span className="truncate">{back.label}</span>
        </Link>
        {more(true)}
      </div>
      <div ref={root} className="flex min-h-0 flex-1 rounded-carte bg-white shadow-carte-douce @min-[44rem]/mail:rounded-none @min-[44rem]/mail:shadow-none">
        <article className="flex min-w-0 flex-1 flex-col">
          <header className="relative z-10 flex flex-none items-center gap-3 px-4 pt-[18px] after:pointer-events-none after:absolute after:inset-x-0 after:top-full after:h-4 after:bg-gradient-to-b after:from-white after:to-white/0 @min-[44rem]/mail:after:hidden @min-[44rem]/mail:min-h-[72px] @min-[44rem]/mail:border-b @min-[44rem]/mail:border-encre/10 @min-[44rem]/mail:px-6 @min-[44rem]/mail:py-3">
            <Avatar name={name} size={36} outline={false} />
            <div className="min-w-0 flex-1">
              <h2 ref={heading} tabIndex={-1} className="m-0 truncate text-corps font-black leading-snug text-encre focus:outline-none">{name}<span className="sr-only">, {subjectOf(conversation.subject)}</span></h2>
              <p className="m-0 text-secondaire text-texte-discret">{capital(longDate(conversation.at))} · reçue dans {listed(newsletter.received_in)}</p>
            </div>
            <div className="hidden flex-none items-center gap-2.5 @min-[44rem]/mail:flex">
              <TransferButton conversation={conversation} overview={overview} onTransfer={onTransfer} compact={false} />
              <BookmarkButton conversation={conversation} />
              <button type="button" aria-label="Ce n'est pas une newsletter" data-hint="Ce n'est pas une newsletter" onClick={() => setAsking("unfile")} className={`${square} ${FOCUS}`}><Icon name="undo" size={15} /></button>
              {more(false)}
            </div>
          </header>
          <div className="flex min-h-0 flex-1 flex-col gap-5 overflow-y-auto overscroll-contain px-4 pb-4 pt-4 @min-[44rem]/mail:px-6 @min-[44rem]/mail:pt-5">
            {only?.body ? (
              <div className="flex-none">
                <MessageBody body={only.body} title={`Newsletter de ${name}`} />
                <Attachments files={only.attachments} />
              </div>
            ) : (
              messages.map((m) => <Message key={m.id} message={m} mailbox={conversation.mailbox} />)
            )}
            {transfers.map((t) => <TransferLine key={t.id} transfer={t} />)}
            {!beside && ideas}
            {!beside && <Received newsletter={newsletter} onLeave={canLeave ? () => setAsking("leave") : undefined} />}
          </div>
          {beside ? (
            <footer className="flex min-h-[52px] flex-none items-center border-t border-encre/10 px-6"><Received newsletter={newsletter} onLeave={canLeave ? () => setAsking("leave") : undefined} /></footer>
          ) : (
            <IdeaField key={id} conversationId={id} overview={overview} className="border-t border-encre/10 px-3 pb-3 pt-2.5 @min-[44rem]/mail:px-6 @min-[44rem]/mail:pb-4" />
          )}
        </article>
        {beside && (
          <aside className="flex w-[264px] flex-none flex-col border-l border-encre/10 bg-fond-vide">
            {ideas}
            <IdeaField key={id} conversationId={id} overview={overview} className="px-3.5 pb-4 pt-2" />
          </aside>
        )}
      </div>
      {asking === "unfile" && <UnfileQuestion newsletter={newsletter} onClose={() => setAsking(null)} onUnfiled={onLeave} />}
      {asking === "leave" && <LeaveQuestion newsletter={newsletter} onClose={() => setAsking(null)} />}
    </>
  );
}

const capital = (text: string) => text.charAt(0).toUpperCase() + text.slice(1);

function Received({ newsletter: n, onLeave }: { newsletter: MailNewsletter; onLeave?: () => void }) {
  return (
    <div className="flex w-full flex-none flex-wrap items-center justify-between gap-x-4 text-secondaire text-texte-discret">
      <span>{n.issues > 1 && n.since ? `${n.issues} numéros reçus depuis ${sinceMonth(n.since)}` : "Premier numéro reçu"}</span>
      {n.unsubscribed ? (
        <span>Désabonnement demandé{n.unsubscribed.by ? ` par ${n.unsubscribed.by.short_name}` : ""} le {longDay(n.unsubscribed.at)}</span>
      ) : onLeave ? (
        <button type="button" onClick={onLeave} className={`min-h-11 rounded-ligne font-bold text-prune underline @min-[44rem]/mail:min-h-8 ${FOCUS}`}>Désabonner Semisto</button>
      ) : null}
    </div>
  );
}

function IdeaField({ conversationId, overview, className }: { conversationId: number; overview: MailOverview; className: string }) {
  const [text, setText] = useState(() => readNote(overview.me, conversationId));
  const add = useAddMailComment(conversationId);
  const keyboard = useHauteurClavier();
  useEffect(() => keepNote(overview.me, conversationId, text), [overview.me, conversationId, text]);
  const send = () => {
    if (add.isPending || !text.trim()) return;
    add.mutate(text, { onSuccess: () => setText("") });
  };
  return (
    <div className={`flex-none ${className}`} style={keyboard ? { marginBottom: keyboard } : undefined}>
      {add.error && <p role="alert" className="m-0 pb-1.5 text-secondaire font-bold text-alerte">{refusal(add.error)}</p>}
      <div className="flex min-h-11 items-end gap-2 rounded-2xl border border-filet-champ bg-white py-1 pl-3 pr-1 focus-within:border-prune focus-within:outline-1 focus-within:outline-prune">
        <div className="min-w-0 flex-1 self-center py-1"><CommentField label="Ajouter une idée" placeholder="Ajouter une idée" value={text} onChange={(t) => { add.reset(); setText(t); }} overview={overview} onSubmit={send} plain /></div>
        <button type="button" aria-label="Ajouter" data-hint="Ajouter" aria-disabled={add.isPending || !text.trim() || undefined} onClick={send} className={`inline-flex h-9 w-9 flex-none items-center justify-center rounded-full bg-encre text-bourgeon hover:bg-encre-douce aria-disabled:cursor-default @min-[44rem]/mail:h-8 @min-[44rem]/mail:w-8 ${FOCUS}`}>
          <Icon name="flecheDroite" size={15} />
        </button>
      </div>
    </div>
  );
}
