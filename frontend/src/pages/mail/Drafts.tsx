import { useEffect, useRef, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { everyMailbox, useDropMailDraft, useMailOverview, useSaveMailDraft, type MailDelivery, type MailDraft, type MailOverview, type MailReview } from "../../api/mail";
import { Button, classesBouton, FOCUS } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { Skeleton } from "../../ui/Retours";
import { Composer } from "./Composer";
import { MailboxPill } from "./ConversationList";
import { draftOfKept, keepDraft, keptDraftKey, sameEmail, type Draft } from "./draft";
import { everyone, fileSize, sentTo, shortDate, subjectOf } from "./format";
import { FormattedText } from "./FormattedText";
import { plain } from "./markup";
import { attachments, leaving } from "./pictures";
import { draftPath } from "./paths";

// The drafts that wait on the server: what Claude wrote when one asked for it,
// and what was left in Gmail. A person reads them, corrects them, and sends them
// or throws them away.

const isMine = (d: MailDraft, { me, personal }: MailOverview) => d.author?.id === me || d.mailbox_id === personal.mailbox?.id;

/** Where it comes from, said to whoever reads it. */
function originOf(d: MailDraft, me: number): string {
  if (d.source === "gmail") return "Brouillon laissé dans Gmail";
  return d.author?.id === me ? "Claude a préparé ce brouillon pour toi" : `Brouillon de Claude pour ${d.author?.short_name ?? "un ancien membre"}`;
}

const LEFT_TO_GMAIL = { too_large: "Ses fichiers dépassent 18 Mo : termine-le dans Gmail." };
const gmailOf = (address: string) => `https://mail.google.com/mail/?authuser=${encodeURIComponent(address)}#drafts`;

/** « Brouillons »: one's own first, then those of the shared mailboxes. */
export function DraftList({ overview, openId }: { overview: MailOverview; openId: number | null }) {
  const { drafts } = overview;
  const groups: [string, MailDraft[]][] = [["Pour toi", drafts.filter((d) => isMine(d, overview))], ["Boîtes partagées", drafts.filter((d) => !isMine(d, overview))]];
  return (
    <>
      <div className="flex-none p-3 @min-[44rem]/mail:px-4 @min-[44rem]/mail:pb-3.5 @min-[44rem]/mail:pt-[18px]">
        <h2 className="m-0 truncate text-h2 font-black leading-tight text-encre @max-[44rem]/mail:pl-1">Brouillons</h2>
      </div>
      <div className="relative min-h-0 flex-1 overflow-y-auto overscroll-contain @max-[44rem]/mail:pb-20" data-testid="mail-list">
        {drafts.length === 0 && <p className="m-0 border-t border-encre/7 px-4 py-8 text-center text-courant text-texte-discret">Aucun brouillon.</p>}
        {groups.filter(([, some]) => some.length > 0).map(([title, some]) => (
          <section key={title} aria-label={title} className="border-t border-encre/7">
            <h3 className="m-0 px-4 pb-1.5 pt-3 text-libelle font-bold text-texte-discret">{title}</h3>
            <ul className="m-0 list-none border-b border-encre/7 p-0">
              {some.map((d) => {
                const open = openId === d.id;
                const box = everyMailbox(overview).find((m) => m.id === d.mailbox_id);
                return (
                  <li key={d.id} className="border-t border-encre/7 first:border-t-0">
                    <Link to={draftPath(d.id)} aria-current={open ? "true" : undefined} className={`block px-4 py-3 text-encre no-underline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune ${open ? "bg-tuile-lavande" : "hover:bg-survol-liste"}`}>
                      <span className="flex items-center gap-2">
                        <span className="min-w-0 flex-1 truncate text-[14.5px] font-bold">{sentTo(d).names ? <><span className="font-normal">{sentTo(d).label} </span>{sentTo(d).names}</> : "Sans destinataire"}</span>
                        <span className={`flex-none text-libelle ${open ? "text-encre-douce" : "text-texte-discret"}`}>{shortDate(d.at)}</span>
                      </span>
                      <span className="mt-[3px] block truncate text-courant">{subjectOf(d.subject)}</span>
                      <span className={`mt-px block truncate text-secondaire ${open ? "text-encre-douce" : "text-texte-discret"}`}>{plain(d.body).replace(/\s+/g, " ") || "Sans texte"}</span>
                      <span className="mt-2 flex h-[22px] items-center gap-2">
                        {box && <MailboxPill mailbox={box} onTint={open} />}
                        <span className="flex-1" />
                        <span className={`text-libelle font-bold ${open ? "text-encre-douce" : "text-texte-discret"}`}>{d.source === "claude" ? "Claude" : "Gmail"}</span>
                      </span>
                    </Link>
                  </li>
                );
              })}
            </ul>
          </section>
        ))}
      </div>
    </>
  );
}

/** At the end of its conversation, until someone opens it. */
export function DraftCard({ draft: d, me, mailbox, onOpen, onDrop }: { draft: MailDraft; me: number; mailbox: { email_address: string }; /** undefined when one cannot write now. */ onOpen?: () => void; onDrop: () => void }) {
  return (
    <article aria-label={originOf(d, me)} data-draft={d.id} className="flex-none rounded-champ border border-dashed border-encre/25 px-3.5 py-3">
      <p className="m-0 flex items-center gap-1.5 text-secondaire font-bold text-texte-discret"><Icon name="brouillons" size={15} /><span className="min-w-0">{originOf(d, me)}</span></p>
      {d.gmail_only && <p className="m-0 mt-1 text-secondaire text-ton-attention">{LEFT_TO_GMAIL[d.gmail_only]}</p>}
      {d.conversation_id === null && <p className="m-0 mt-1.5 text-secondaire text-texte-discret [overflow-wrap:anywhere]">{everyone(d) || "Sans destinataire pour l'instant"}</p>}
      {d.body ? <FormattedText body={d.body} files={d.files} className="mt-1.5 line-clamp-[12] text-corps leading-normal" /> : <p className="m-0 mt-1.5 text-corps leading-normal text-texte-discret">Sans texte pour l'instant</p>}
      {attachments(d).length > 0 && (
        <ul aria-label="Fichiers joints" className="m-0 mt-2 flex list-none flex-wrap gap-x-4 gap-y-1 p-0 text-secondaire">
          {attachments(d).map((f, i) => <li key={i} className="flex min-w-0 items-center gap-1.5"><Icon name="trombone" size={14} /><span className="min-w-0 truncate font-bold">{f.filename}</span><span className="flex-none text-texte-discret">{fileSize(f.byte_size)}</span></li>)}
        </ul>
      )}
      <div className="mt-3 flex flex-wrap items-center gap-2">
        {d.gmail_only ? <a href={gmailOf(mailbox.email_address)} target="_blank" rel="noreferrer" className={classesBouton()}>Ouvrir Gmail</a> : onOpen && <Button onClick={onOpen}>Relire et modifier</Button>}
        <Button onClick={onDrop}>Supprimer</Button>
      </div>
    </article>
  );
}

/** At the top of the editor: where the text comes from, and the way out. */
export function DraftBanner({ draft: d, me, saving, onDrop }: { draft: MailDraft; me: number; saving: DraftSaving; onDrop: () => void }) {
  return (
    <>
      <div className="mb-1 mt-2 flex flex-none items-center gap-x-3 rounded-champ bg-tuile-lavande px-3 py-2 text-courant text-encre">
        <Icon name="brouillons" size={17} />
        <p className="m-0 min-w-0 flex-1 leading-snug">{originOf(d, me)}</p>
        <span role="status" className="flex-none text-secondaire text-encre-douce">{saving.state === "saving" ? "Enregistrement…" : saving.state === "saved" ? "Enregistré" : saving.state === "failed" ? "Pas encore enregistré" : ""}</span>
        <button type="button" onClick={onDrop} className={`-my-1 inline-flex min-h-11 flex-none items-center gap-1.5 rounded px-0.5 text-secondaire font-bold text-prune underline hover:text-encre @min-[44rem]/mail:min-h-7 ${FOCUS}`}>Supprimer</button>
      </div>
      {saving.other && (
        <div role="alert" className="mt-2 flex flex-none flex-wrap items-center gap-x-4 gap-y-1 rounded-champ bg-tuile-ble px-3 py-2 text-secondaire text-ton-attention">
          <span className="min-w-0 flex-[1_1_14rem]">Ce brouillon a changé ailleurs pendant que tu écrivais.</span>
          <button type="button" onClick={saving.takeOther} className={`min-h-8 flex-none rounded font-bold underline ${FOCUS}`}>Voir l'autre version</button>
          <button type="button" onClick={saving.keepMine} className={`min-h-8 flex-none rounded font-bold underline ${FOCUS}`}>Garder la mienne</button>
        </div>
      )}
    </>
  );
}

const SETTLED = 1_200;

export type DraftSaving = ReturnType<typeof useDraftSaving>;

/**
 * Saves a draft on the server while one writes in it. Someone else may change it
 * meanwhile, here, in Gmail or through Claude: without a change of one's own the
 * text follows; otherwise one chooses.
 */
export function useDraftSaving(kept: MailDraft | null, me: number, text: Draft, setText: (d: Draft) => void) {
  const { mutateAsync } = useSaveMailDraft();
  // The server's version, and what one last knew to be in it.
  const base = useRef(kept && { version: kept.version, email: draftOfKept(kept) });
  const [state, setState] = useState<"" | "saving" | "saved" | "failed">("");
  const [other, setOther] = useState<MailDraft | null>(null);
  const now = useRef(text);
  now.current = text;
  const running = useRef<Promise<void>>(Promise.resolve());
  const blocked = useRef(false);
  blocked.current = other !== null;
  const id = kept?.id;

  const save = () => {
    running.current = running.current.then(async () => {
      if (!id || !base.current || blocked.current) return;
      const wanted = now.current;
      const { version, email } = base.current;
      if (sameEmail(wanted, email)) return;
      setState("saving");
      try {
        const saved = await mutateAsync({ id, version, to: wanted.to, cc: wanted.cc, bcc: wanted.bcc, subject: wanted.subject ?? "", body: wanted.body, mailbox_id: wanted.mailboxId, files: leaving(wanted).flatMap((f) => f.signed_id ?? []) });
        keepDraft(me, keptDraftKey({ id, version }), null);
        base.current = { version: saved.version, email: wanted };
        setState("saved");
      } catch (e) {
        // What changed elsewhere comes with the refreshed list, just below.
        setState(e instanceof ApiError && e.code === "draft_changed" ? "" : "failed");
      }
    });
    return running.current;
  };
  const saveNow = useRef(save);
  saveNow.current = save;

  useEffect(() => {
    if (!id) return;
    const timer = window.setTimeout(() => void saveNow.current(), SETTLED);
    return () => window.clearTimeout(timer);
  }, [id, text]);
  // Closed: the last words leave too.
  useEffect(() => () => void saveNow.current(), []);

  const version = kept?.version;
  useEffect(() => {
    if (!kept || !base.current || kept.version <= base.current.version) return;
    void running.current.then(() => {
      if (!base.current || kept.version <= base.current.version) return;
      const theirs = draftOfKept(kept);
      if (sameEmail(now.current, base.current.email)) {
        base.current = { version: kept.version, email: theirs };
        setText(theirs);
      } else setOther(kept);
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [version]);

  return {
    state,
    other,
    /** Once what one wrote is there: the version that leaves. */
    settle: () => save().then(() => base.current?.version),
    isWritten: (d: Draft) => !!base.current && !sameEmail(d, base.current.email),
    key: () => id && base.current ? keptDraftKey({ id, version: base.current.version }) : null,
    takeOther: () => {
      if (!other) return;
      base.current = { version: other.version, email: draftOfKept(other) };
      setOther(null);
      setText(draftOfKept(other));
    },
    keepMine: () => {
      if (!other || !base.current) return;
      base.current = { version: other.version, email: draftOfKept(other) };
      blocked.current = false;
      setOther(null);
      void save();
    },
  };
}

/** The draft of a new email: it has no conversation yet. */
export function DraftScreen({ id, overview, back, onSent, onPassed, onClose, onDrop }: { id: number; overview: MailOverview; back: { to: string; label: string }; onSent: (d: MailDelivery) => void; onPassed: (review: MailReview) => void; onClose: () => void; onDrop: (d: MailDraft) => void }) {
  const looking = useMailOverview().isFetching;
  const draft = overview.drafts.find((d) => d.id === id);
  const mailbox = everyMailbox(overview).find((m) => m.id === draft?.mailbox_id);
  if (draft && !draft.gmail_only) return <Composer kept={draft} overview={overview} onSent={onSent} onPassed={onPassed} onClose={onClose} onDropped={() => onDrop(draft)} />;
  return (
    <>
      <BackLink {...back} />
      <div className="flex min-h-0 flex-1 flex-col gap-4 overflow-y-auto rounded-carte bg-white p-4 shadow-carte-douce @min-[44rem]/mail:rounded-none @min-[44rem]/mail:p-6 @min-[44rem]/mail:shadow-none">
        {draft && mailbox ? (
          <>
            <h2 className="m-0 min-w-0 flex-none text-h2 font-black leading-tight text-encre [overflow-wrap:anywhere]">{subjectOf(draft.subject)}</h2>
            <div className="flex flex-none"><MailboxPill mailbox={mailbox} /></div>
            <DraftCard draft={draft} me={overview.me} mailbox={mailbox} onDrop={() => onDrop(draft)} />
          </>
        ) : looking ? <Skeleton lignes={5} label="Chargement du brouillon" /> : <p className="m-0 text-texte-discret">Ce brouillon n'est plus là : il est parti ou a été supprimé.</p>}
      </div>
    </>
  );
}

const BackLink = ({ to, label }: { to: string; label: string }) => (
  <div className="flex flex-none items-center gap-2 pb-2.5 @min-[44rem]/mail:hidden">
    <Link to={to} className="inline-flex h-11 min-w-0 flex-1 items-center gap-1 rounded-ligne text-corps font-bold text-prune no-underline focus-visible:outline-2 focus-visible:outline-prune">
      <Icon name="chevronGauche" size={20} />
      <span className="truncate">{label}</span>
    </Link>
  </div>
);

/** Thrown away, with a few seconds to change one's mind. */
export const useDraftBin = (toast: (message: string, undo?: () => void, topic?: string) => void) => {
  const drop = useDropMailDraft();
  return (d: MailDraft) =>
    drop.mutate({ id: d.id }, {
      onSuccess: () => toast("Brouillon supprimé", () => drop.mutate({ id: d.id, restore: true }), "mail"),
      onError: () => toast("Ça n'a pas marché. Réessaie.", undefined, "mail"),
    });
};
