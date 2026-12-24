import { useEffect, useId, useRef, useState, type KeyboardEvent } from "react";
import { ApiError } from "../../api/client";
import { envoyerFichier } from "../../api/envoiDirect";
import { everyMailbox, useAskReview, useCopyMailFiles, useReviewGesture, useSendMail, type MailAddress, type MailConversation, type MailDelivery, type MailDraft, type MailFile, type MailMessage, type MailNovaDraft, type MailOverview, type MailPerson, type MailReview } from "../../api/mail";
import { useMe } from "../../api/me";
import { useHauteurClavier } from "../../lib/clavier";
import { Button, FOCUS } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { SearchSelect } from "../../ui/SearchSelect";
import { BodyEditor, FormatBar, NOWHERE, type BodyHandle } from "./BodyEditor";
import { draftOfKept, draftOfReview, forwardDraftKey, keepDraft, readDraft, keptDraftKey, reviewDraftKey, sameEmail, type Draft } from "./draft";
import { DraftBanner, useDraftSaving } from "./Drafts";
import { DropZones } from "./DropZones";
import { emptied, fillIn } from "./firstName";
import { addressName, everyone, fileSize, forwardSubject } from "./format";
import { Original } from "./Forward";
import { WritingTabs } from "./Comments";
import { WaitingChoices } from "./Gestures";
import { LaterButton } from "./Later";
import { withoutPictures, type Picture } from "./markup";
import { NovaRow } from "./Nova";
import { freeName, freed, isPicture, leaving, pictureFile, PICTURE_TYPES, widthOf } from "./pictures";
import { Popover } from "./Popover";
import { RecipientField } from "./RecipientField";
import { Corrections, ReviewBanner, ReviewButton } from "./ReviewParts";
import { SignatureSheet } from "./Signature";
import { TemplatesButton, TemplateSheet, type TemplateForm } from "./Templates";

// Where one writes: an answer under a conversation, a new email, or an email a
// colleague reads before it leaves. On a phone it takes the whole space. What is being written is kept (`draft.ts`) until it
// has been sent.

/** What Gmail accepts, `MailDelivery::FILES_MAX` on the server. */
const FILES_MAX = 18 * 1024 * 1024;

const PROBLEMS: Record<string, string> = {
  newer_message: "Un nouveau message vient d'arriver. Lis-le avant d'envoyer.",
  being_answered: "Une réponse est déjà en train de partir dans cette conversation.",
  already_scheduled: "Un email est déjà programmé dans cette conversation. Modifie-le, ou envoie celui-ci maintenant.",
  invalid_hour: "Choisis un moment à venir.",
  no_recipient: "Ajoute au moins une adresse.",
  invalid_address: "Une des adresses n'est pas valable.",
  too_many_recipients: "500 adresses au plus.",
  empty_body: "Écris ton message d'abord.",
  too_large: "Les fichiers dépassent 18 Mo en tout.",
  mailbox_inactive: "Google a coupé l'accès à cette boîte. Un admin du hub peut la reconnecter.",
  in_review: "Une réponse est déjà en relecture dans cette conversation.",
  not_your_turn: "Ce n'est plus à toi d'écrire dans cet email.",
  draft_changed: "Ce brouillon a changé ailleurs. Relis-le avant d'envoyer.",
  gone: "Ce brouillon est déjà parti, ou a été supprimé.",
  invalid_reviewer: "Cette personne n'a pas accès aux boîtes mail.",
  being_moved: "Cette conversation est en cours de transfert. Réessaie dans un instant.",
  impersonation_refused: "On n'envoie pas d'email au nom de quelqu'un d'autre.",
};

type Sending = { key: number; name: string; size: number; progress: number };

type Props = {
  overview: MailOverview;
  onSent: (delivery: MailDelivery) => void;
  onClose: () => void;
  onWriting?: (writing: boolean) => void;
  /** Someone else has it now: it was given to read, or read. */
  onPassed: (review: MailReview) => void;
  /** The one being read; `onComment` for a new email, `under` when comments show above it. */
  review?: MailReview | null;
  /** The draft of the server one goes on writing. */
  kept?: MailDraft | null;
  onComment?: () => void;
  under?: boolean;
  onDropped?: () => void;
  /** The email this one carries to someone else. */
  forward?: { message: MailMessage; conversation: MailConversation };
  /** An answer; without it, a new email. */
  answer?: { conversationId: number; mailbox: { id: number; email_address: string }; to: MailAddress[]; cc: MailAddress[]; latest: MailMessage | undefined; nova: MailNovaDraft | null; onShowLatest: () => void; onComment?: () => void };
};

export function Composer({ overview, answer, review = null, kept = null, forward, under = false, onSent, onClose, onWriting, onPassed, onComment, onDropped }: Props) {
  const me = overview.me;
  const openedKey = kept ? keptDraftKey(kept) : review ? reviewDraftKey(review) : forward ? forwardDraftKey(forward.message.id) : (answer?.conversationId ?? null);
  // The one who reads it corrects it in the name of its author.
  const reading = review?.status === "asked";
  const author = overview.people.find((p) => p.id === (review ? review.author?.id : me));
  const firstName = (review?.author ?? author)?.short_name ?? "";
  const signedBy = (full: string | null | undefined) => `\n\n${full || firstName}`.trimEnd();
  // Whoever wrote the draft has signed it.
  const signature = kept ? "" : signedBy(author?.signature);
  const boxes = everyMailbox(overview).filter((m) => m.status === "active");
  const blank = (): Draft => kept ? draftOfKept(kept) : review ? draftOfReview(review) : ({ to: answer?.to ?? [], cc: answer?.cc ?? [], bcc: [], body: signature, files: [], subject: forward ? forwardSubject(forward.conversation.subject) : "", mailboxId: (answer ?? forward?.conversation)?.mailbox.id ?? boxes[0]?.id });

  const [draft, setDraft] = useState<Draft>(() => readDraft(me, openedKey) ?? blank());
  const saving = useDraftSaving(kept, me, draft, setDraft);
  // It moves on each time the server has it.
  const draftKey = kept ? saving.key() : openedKey;
  const [seen, setSeen] = useState(answer?.latest?.id);
  const [people, setPeople] = useState(!answer);
  const [copy, setCopy] = useState(draft.cc.length > 0);
  const [hidden, setHidden] = useState(draft.bcc.length > 0);
  const [uploads, setUploads] = useState<Sending[]>([]);
  const [problem, setProblem] = useState<string | null>(null);
  const [template, setTemplate] = useState<TemplateForm | null>(null);
  const [signing, setSigning] = useState(false);
  const hub = useMe().data?.current_hub?.id ?? null;
  const send = useSendMail();
  const ask = useAskReview();
  const pass = useReviewGesture(review ?? { id: 0, conversation_id: null });
  const busy = send.isPending || ask.isPending || pass.isPending;
  const [corrections, setCorrections] = useState(false);
  const root = useRef<HTMLElement>(null);
  const text = useRef<BodyHandle>(null);
  const [here, setHere] = useState(NOWHERE);
  const askLink = useRef<(() => void) | null>(null);
  const picker = useRef<HTMLInputElement>(null);
  const picturePicker = useRef<HTMLInputElement>(null);
  // Those of this visit, shown before the server has them.
  const local = useRef(new Map<string, string>());
  const names = useRef(new Set<string>());
  const open = useRef(true);
  const latest = useRef(draft);
  latest.current = draft;
  const keyboard = useHauteurClavier();
  const ids = useId();
  const written = kept ? saving.isWritten(draft) : review ? !sameEmail(draft, draftOfReview(review)) : draft.body.trim() !== signature.trim() || (!forward && leaving(draft).length > 0) || (!answer && (draft.to.length > 0 || draft.bcc.length > 0 || (!forward && !!draft.subject)));
  const news = answer?.latest && answer.latest.id !== seen ? answer.latest : null;
  const change = (part: Partial<Draft>) => {
    setProblem(null);
    setDraft((d) => ({ ...d, ...part }));
  };

  useEffect(() => keepDraft(me, draftKey, written ? draft : null), [me, draftKey, draft, written]);
  // The notice says it better than a refusal from before it came.
  const newsId = news?.id;
  useEffect(() => { if (newsId) setProblem(null); }, [newsId]);
  useEffect(() => onWriting?.(written), [written, onWriting]);
  useEffect(() => {
    open.current = true;
    const shown = local.current;
    return () => {
      open.current = false;
      shown.forEach((url) => URL.revokeObjectURL(url));
      shown.clear();
    };
  }, []);

  // The files of the email it carries come along, once: one may then take some out.
  const carrying = useCopyMailFiles();
  const toCarry = forward && !draft.carried && forward.message.attachments.length > 0 ? forward.message.id : null;
  const carry = () => {
    if (toCarry === null || carrying.isPending) return;
    carrying.mutate(toCarry, { onSuccess: (files) => setDraft((d) => (d.carried ? d : { ...d, files: [...files, ...d.files], carried: true })) });
  };
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(carry, []);
  const waitingFiles = uploads.length > 0 || toCarry !== null;

  // One starts at the top, above the signature.
  useEffect(() => {
    if (!answer || review || kept) return;
    text.current?.focus(draft.body === signature ? "start" : "end");
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const message = draft.body.endsWith(signature) ? draft.body.slice(0, draft.body.length - signature.length) : draft.body;

  // `inText`: the pictures among them show in the text, the rest is attached.
  const attach = async (given: File[], inText = false) => {
    const files = given.map((file) => {
      const name = freeName(file.name, (n) => names.current.has(n) || latest.current.files.some((f) => f.filename === n));
      names.current.add(name);
      return name === file.name ? file : new File([file], name, { type: file.type });
    });
    const total = [...leaving(draft).map((f) => f.byte_size), ...uploads.map((u) => u.size), ...files.map((f) => f.size)].reduce((a, b) => a + b, 0);
    if (total > FILES_MAX) return setProblem("too_large");
    setProblem(null);
    const placed: Picture[] = [];
    for (const file of inText ? files.filter((f) => isPicture(f.type)) : []) {
      const url = URL.createObjectURL(file);
      const width = await widthOf(url);
      if (width === null || !open.current) {
        URL.revokeObjectURL(url);
        continue;
      }
      local.current.set(file.name, url);
      placed.push({ name: file.name, width });
    }
    if (placed.length) text.current?.place(placed, signature);
    await Promise.all(
      files.map(async (file) => {
        const picture = placed.some((p) => p.name === file.name);
        const key = Math.random();
        setUploads((u) => [...u, { key, name: file.name, size: file.size, progress: 0 }]);
        try {
          const signed_id = await envoyerFichier(file, { hubId: hub, progres: (progress) => setUploads((u) => u.map((x) => (x.key === key ? { ...x, progress } : x))) });
          const ready: MailFile = picture ? pictureFile(file, signed_id) : { filename: file.name, byte_size: file.size, signed_id };
          // Closed meanwhile: the file joins the draft that was kept.
          if (open.current) setDraft((d) => ({ ...d, files: [...d.files, ready] }));
          else keepDraft(me, draftKey, (latest.current = { ...latest.current, files: [...latest.current.files, ready] }));
        } catch {
          setProblem("upload");
          if (picture) setDraft((d) => ({ ...d, body: withoutPictures(d.body, (name) => name !== file.name) }));
        } finally {
          setUploads((u) => u.filter((x) => x.key !== key));
        }
      }),
    );
  };

  const leave = (then: "done" | "waiting", waiting_until: string | null = null, send_at: string | null = null) => {
    if (busy || waitingFiles) return;
    if (news) return setProblem("newer_message");
    if (!draft.to.length && !draft.bcc.length) {
      setPeople(true);
      return setProblem("no_recipient");
    }
    if (!forward && draft.body.trim() === signature.trim()) return setProblem("empty_body");
    if (saving.other) return setProblem("draft_changed");
    settled().then((from) => send.mutateAsync(
      {
        ...from,
        ...(review && { review_id: review.id }),
        ...(answer ? { conversation_id: answer.conversationId, seen_message_id: seen } : forward ? { forward_message_id: forward.message.id, subject: draft.subject } : { mailbox_id: draft.mailboxId, subject: draft.subject }),
        to: draft.to, cc: draft.cc, bcc: draft.bcc, body: fillIn(draft.body, draft.to), files: leaving(draft).flatMap((f) => f.signed_id ?? []), then, waiting_until, ...(send_at && { send_at }),
      },
    )).then(
      (delivery) => {
        keepDraft(me, draftKey, null);
        onSent(delivery);
      },
      refused,
    );
  };
  // The draft it comes out of, once the last words are in it.
  const settled = async () => (kept ? { draft_id: kept.id, draft_version: await saving.settle() } : {});
  const refused = (e: unknown) => setProblem(e instanceof ApiError ? e.code : "unknown");

  // To the colleague who reads it, or back to its author.
  const passTo = (to: { reviewer: MailPerson; note: string } | "author") => {
    if (busy || waitingFiles) return;
    if (draft.body.trim() === signature.trim()) return setProblem("empty_body");
    if (saving.other) return setProblem("draft_changed");
    const email = { to: draft.to, cc: draft.cc, bcc: draft.bcc, subject: draft.subject ?? "", body: fillIn(draft.body, draft.to), files: leaving(draft).flatMap((f) => f.signed_id ?? []) };
    const asked = to !== "author" && { ...email, reviewer_id: to.reviewer.id, note: to.note };
    const passed = !asked ? pass.mutateAsync({ gesture: "approve", email })
      : review ? pass.mutateAsync({ gesture: "ask", email: asked })
      : settled().then((from) => ask.mutateAsync({ ...asked, ...from, ...(answer ? { conversation_id: answer.conversationId } : { mailbox_id: draft.mailboxId }) }));
    passed.then((opened) => {
      keepDraft(me, draftKey, null);
      if (opened) onPassed(opened.review);
    }, refused);
  };

  const onKeyDown = (e: KeyboardEvent) => {
    if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) {
      e.preventDefault();
      if (reading) passTo("author");
      else leave("done");
    }
  };

  // On a phone the conversation is under this: closing shows it, the text is kept.
  const read = () => {
    setSeen(news?.id);
    setProblem(null);
    if (root.current && getComputedStyle(root.current).position === "absolute") onClose();
    answer?.onShowLatest();
  };

  const from = answer ? answer.mailbox.email_address : boxes.find((m) => m.id === draft.mailboxId)?.email_address;
  const who = everyone(draft);
  // They may also come with a draft that changed elsewhere.
  const showCopy = copy || draft.cc.length > 0;
  const showHidden = hidden || draft.bcc.length > 0;
  const more = `min-h-8 min-w-9 rounded px-1 text-secondaire font-bold text-prune hover:text-encre @min-[44rem]/mail:min-w-0 @min-[44rem]/mail:px-1.5 ${FOCUS}`;
  // Beside « Fermer » on a phone, at the end of the foot otherwise.
  const attachButton = (look: string) => (
    <button type="button" aria-label="Joindre un fichier" data-hint="Joindre un fichier" onClick={() => picker.current?.click()} className={`flex-none items-center justify-center text-prune ${look} ${FOCUS}`}>
      <Icon name="trombone" size={16} />
    </button>
  );
  const box = everyMailbox(overview).find((m) => m.id === (answer?.mailbox.id ?? draft.mailboxId));
  const templatesButton = (side: "top" | "bottom", look: string) =>
    box && <TemplatesButton mailboxId={box.id} side={side} written={!!message.trim()} onPick={(t) => text.current?.insert(fillIn(t.body, draft.to), signature)} onWrite={(t) => setTemplate(t ?? { body: emptied(withoutPictures(message).trim(), draft.to) })} className={`inline-flex items-center justify-center text-prune ${look}`} />;
  const laterButton = (side: "top" | "bottom", look: string) => <LaterButton side={side} onPick={(at) => leave("done", null, at)} className={`inline-flex items-center justify-center text-prune ${look}`} />;
  const docked = !!answer;
  const comment = answer?.onComment ?? onComment;
  const tab = reading ? "Relire" : review ? "Écrire" : "Répondre";
  const title = reading ? "Relire" : answer ? "Répondre" : review ? "Ton email" : forward ? "Faire suivre" : kept ? "Brouillon" : "Nouvel email";

  return (
    <section
      ref={root}
      aria-label={title}
      onKeyDown={onKeyDown}
      style={keyboard ? { bottom: keyboard } : undefined}
      className={`absolute inset-0 z-20 flex flex-col overflow-hidden rounded-carte bg-white shadow-carte-douce @min-[44rem]/mail:shadow-none ${
        docked
          ? "@min-[44rem]/mail:relative @min-[44rem]/mail:z-auto @min-[44rem]/mail:mx-6 @min-[44rem]/mail:mb-5 @min-[44rem]/mail:max-h-[62%] @min-[44rem]/mail:flex-none @min-[44rem]/mail:overflow-visible @min-[44rem]/mail:rounded-2xl @min-[44rem]/mail:border-[1.5px] @min-[44rem]/mail:border-filet-champ"
          : `@min-[44rem]/mail:relative @min-[44rem]/mail:z-auto @min-[44rem]/mail:min-h-0 @min-[44rem]/mail:flex-1 @min-[44rem]/mail:rounded-none ${under ? "@min-[44rem]/mail:border-t @min-[44rem]/mail:border-encre/10" : ""}`
      }`}
    >
      <header className={`flex flex-none items-center gap-2 px-4 pt-2 ${docked ? "@min-[44rem]/mail:px-2.5" : `@min-[44rem]/mail:px-6 @min-[44rem]/mail:pb-1 ${review ? "@min-[44rem]/mail:pt-3" : "@min-[44rem]/mail:pt-[18px]"}`}`}>
        <h2 className={`m-0 text-h2 font-black text-encre ${docked || review ? "@min-[44rem]/mail:hidden" : ""}`}>{title}</h2>
        {(docked || review) && <WritingTabs current="answer" answerLabel={tab} onSwitch={comment} />}
        <span className="min-w-0 flex-1 truncate text-right text-secondaire text-texte-discret"><span className="hidden @min-[44rem]/mail:inline">{answer ? `De ${from}` : ""}</span></span>
        <span className="-mr-2 flex-none @min-[44rem]/mail:hidden">{templatesButton("bottom", "h-11 w-11 rounded-full hover:bg-survol-liste")}</span>
        {attachButton("inline-flex h-11 w-11 rounded-full hover:bg-survol-liste @min-[44rem]/mail:hidden")}
        {!reading && <span className="-ml-2 flex-none @min-[44rem]/mail:hidden">{laterButton("bottom", "h-11 w-11 rounded-full hover:bg-survol-liste")}</span>}
        <button type="button" onClick={onClose} aria-label="Fermer" data-hint={written ? "Fermer, le brouillon reste ici" : "Fermer"} className={`-mr-2 inline-flex h-11 w-11 flex-none items-center justify-center rounded-full text-prune hover:bg-survol-liste @min-[44rem]/mail:mr-0 @min-[44rem]/mail:h-[29px] @min-[44rem]/mail:w-[29px] ${FOCUS}`}>
          <Icon name="fermer" size={16} />
        </button>
      </header>
      <div className={`flex min-h-0 flex-1 flex-col overflow-y-auto overscroll-contain px-4 ${answer ? "@min-[44rem]/mail:px-3.5" : "@min-[44rem]/mail:px-6"}`}>
        {answer && <p className="m-0 flex-none truncate text-secondaire text-texte-discret @min-[44rem]/mail:hidden">De {from}</p>}
        {review && <ReviewBanner review={review} corrections={corrections} onCorrections={setCorrections} onDropped={() => { keepDraft(me, draftKey, null); onDropped?.(); }} />}
        {kept && <DraftBanner draft={kept} me={me} saving={saving} onDrop={() => void saving.settle().then(() => onDropped?.())} />}
        {corrections && review ? <Corrections review={review} /> : <>
        {people ? (
          <div className="relative z-10 flex-none">
            {!answer && !review && (
              <div className="flex min-h-11 items-center gap-2 border-b border-encre/8 py-1">
                <span id={`${ids}-from`} className="w-10 flex-none text-secondaire text-texte-discret">De</span>
                {forward ? <span className="min-w-0 truncate text-courant text-encre">{forward.conversation.mailbox.email_address}</span> : <div className="min-w-0 flex-1 @min-[44rem]/mail:max-w-sm">
                  <SearchSelect etiquette="Boîte d'envoi" options={boxes.map((m) => ({ valeur: String(m.id), libelle: `${m.name} (${m.email_address})` }))} valeur={String(draft.mailboxId ?? "")} onChoisir={(id) => id && change({ mailboxId: Number(id) })} />
                </div>}
              </div>
            )}
            <RecipientField label="À" value={draft.to} onChange={(to) => change({ to, body: fillIn(draft.body, to) })} autoFocus={!answer && !review && !kept && !draft.to.length}>
              {(!showCopy || !showHidden) && (
                <span className="-mr-1 flex flex-none">
                  {!showCopy && <button type="button" data-hint="Mettre en copie" onClick={() => setCopy(true)} className={more}>Cc</button>}
                  {!showHidden && <button type="button" data-hint="Mettre en copie cachée : les autres ne le voient pas" onClick={() => setHidden(true)} className={more}>Cci</button>}
                </span>
              )}
            </RecipientField>
            {showCopy && <RecipientField label="Cc" value={draft.cc} onChange={(cc) => change({ cc })} autoFocus={copy && !draft.cc.length} />}
            {showHidden && <RecipientField label="Cci" value={draft.bcc} onChange={(bcc) => change({ bcc })} autoFocus={hidden && !draft.bcc.length} />}
            {!answer && (
              <div className="flex min-h-11 items-center gap-2 border-b border-encre/8 @min-[44rem]/mail:min-h-9">
                <label htmlFor={`${ids}-subject`} className="w-10 flex-none text-secondaire text-texte-discret">Objet</label>
                <input id={`${ids}-subject`} type="text" maxLength={300} value={draft.subject ?? ""} onChange={(e) => change({ subject: e.target.value })} className="h-9 min-w-0 flex-1 border-0 bg-transparent p-0 text-base font-bold text-encre focus:outline-none @min-[44rem]/mail:text-courant" />
              </div>
            )}
          </div>
        ) : (
          <button type="button" onClick={() => setPeople(true)} data-hint="Changer les destinataires" className={`mt-1.5 flex min-h-9 flex-none items-center gap-1.5 self-start rounded-ligne text-left text-secondaire text-texte-discret hover:text-encre @min-[44rem]/mail:mt-2 @min-[44rem]/mail:min-h-6 ${FOCUS} max-w-full`}>
            <span className="min-w-0 truncate">{who || "Ajouter une adresse"}</span>
            <Icon name="chevronBas" size={13} />
          </button>
        )}
        {answer && !review && !kept && overview.nova && (
          <NovaRow
            conversationId={answer.conversationId}
            prepared={answer.nova}
            body={draft.body}
            blank={draft.body.trim() === signature.trim()}
            used={draft.nova}
            onUse={(d) => {
              const body = author?.signature ? d.body + signature : `${d.body}\n${firstName}`.trimEnd();
              change({ body, files: freed(draft, body), nova: { id: d.id, sources: d.sources } });
            }}
            onErase={() => { change({ body: signature, nova: undefined }); text.current?.focus("start"); }}
          />
        )}
        <BodyEditor
          ref={text}
          label="Ton message"
          value={draft.body}
          onChange={(body) => change({ body })}
          onHere={setHere}
          onLink={() => askLink.current?.()}
          files={{ urlOf: (name) => local.current.get(name) ?? draft.files.find((f) => f.placed && f.filename === name)?.picture_url ?? undefined, onPaste: (files) => void attach(files, true) }}
          className={`w-full flex-none pb-1 pt-2 text-base leading-normal text-encre @min-[44rem]/mail:text-corps ${answer ? "min-h-40 @min-[44rem]/mail:min-h-[6.5rem]" : forward ? "min-h-28" : "min-h-52"}`}
        />
        {author?.id === me && !kept && (
          <button type="button" onClick={() => setSigning(true)} className={`mb-1.5 min-h-11 flex-none self-start rounded text-secondaire text-texte-discret underline hover:text-encre @min-[44rem]/mail:min-h-6 ${FOCUS}`}>
            {author.signature ? "Modifier ma signature" : "Compléter ma signature"}
          </button>
        )}
        {(draft.files.some((f) => !f.placed) || uploads.length > 0) && (
          <ul aria-label="Fichiers joints" className="m-0 flex flex-none list-none flex-wrap gap-2 p-0 py-2">
            {draft.files.filter((f) => !f.placed).map((f) => (
              <li key={f.signed_id} className="inline-flex h-11 max-w-full items-center gap-2 rounded-[10px] border border-encre/14 pl-3 text-secondaire font-bold @min-[44rem]/mail:h-[34px]">
                <Icon name="trombone" size={15} />
                <span className="min-w-0 truncate">{f.filename}</span>
                <span className="flex-none font-normal text-texte-discret">{fileSize(f.byte_size)}</span>
                <button type="button" aria-label={`Retirer ${f.filename}`} onClick={() => change({ files: draft.files.filter((g) => g !== f) })} className="inline-flex h-full w-9 flex-none items-center justify-center rounded-[10px] text-prune hover:text-encre focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune">
                  <Icon name="fermer" size={13} />
                </button>
              </li>
            ))}
            {uploads.map((u) => (
              <li key={u.key} className="inline-flex h-11 max-w-full items-center gap-2 rounded-[10px] border border-dashed border-encre/25 px-3 text-secondaire text-texte-discret @min-[44rem]/mail:h-[34px]">
                <span className="min-w-0 truncate">{u.name}</span>
                <span className="flex-none tabular-nums">{Math.round(u.progress * 100)} %</span>
              </li>
            ))}
          </ul>
        )}
        {toCarry !== null && (
          <p role="status" className="m-0 flex-none py-2 text-secondaire text-texte-discret">
            {carrying.isError
              ? <>Les pièces jointes n'ont pas suivi. <button type="button" onClick={carry} className={`min-h-6 rounded font-bold text-prune underline ${FOCUS}`}>Réessayer</button></>
              : forward!.message.attachments.length > 1 ? "Les pièces jointes arrivent…" : "La pièce jointe arrive…"}
          </p>
        )}
        {forward && <Original message={forward.message} />}
        </>}
      </div>
      {news && (
        <div className={`mx-4 mb-1 mt-2 flex flex-none flex-wrap items-center gap-x-3 gap-y-1 rounded-champ bg-tuile-ble px-3 py-2 text-secondaire text-ton-attention ${answer ? "@min-[44rem]/mail:mx-3.5" : ""}`}>
          <span className="min-w-0 flex-1">{news.outgoing ? `${news.author?.short_name ?? "Quelqu'un"} a répondu pendant que tu écrivais.` : `${addressName(news.from)} a écrit pendant que tu répondais.`}</span>
          <button type="button" onClick={read} className={`min-h-8 flex-none rounded font-bold underline ${FOCUS}`}>Lire</button>
        </div>
      )}
      <p role="alert" className={`m-0 flex-none text-secondaire font-bold text-alerte ${problem ? "px-4 pt-1.5 @min-[44rem]/mail:px-3.5" : ""} ${answer ? "" : "@min-[44rem]/mail:px-6"}`}>
        {problem && (problem === "upload" ? "Un fichier n'est pas passé. Réessaie." : (PROBLEMS[problem] ?? "L'email n'est pas parti. Réessaie."))}
      </p>
      {!(corrections && review) && (
        <FormatBar
          editor={text}
          here={here}
          onPicture={() => picturePicker.current?.click()}
          asking={askLink}
          className={`flex-none gap-0.5 @min-[44rem]/mail:[&>button:first-child]:-ml-1.5 border-t border-encre/8 pl-[3px] pt-1 ${answer ? "@min-[44rem]/mail:mx-3.5 @min-[44rem]/mail:pl-0 @min-[44rem]/mail:pt-1.5" : "@min-[44rem]/mail:mx-6 @min-[44rem]/mail:pl-0 @min-[44rem]/mail:pt-1.5"}`}
          look="h-11 w-11 rounded-full @min-[44rem]/mail:h-[29px] @min-[44rem]/mail:w-[29px] @min-[44rem]/mail:rounded-icone"
        />
      )}
      <footer className={`flex flex-none flex-wrap items-center gap-2 px-4 pb-3 pt-2.5 ${answer ? "@min-[44rem]/mail:pb-2.5 @min-[44rem]/mail:pl-3.5 @min-[44rem]/mail:pr-2.5" : "@min-[44rem]/mail:px-6 @min-[44rem]/mail:pb-5"}`}>
        {reading ? (
          <>
            <Button variant="primary" aria-disabled={busy || waitingFiles || undefined} onClick={() => passTo("author")}>{pass.isPending ? "Un instant…" : "C'est bon"}</Button>
            <Button aria-disabled={busy || waitingFiles || undefined} onClick={() => leave("done")}>{send.isPending ? "Envoi…" : "Envoyer"}</Button>
          </>
        ) : <>
        <Button variant="primary" aria-disabled={busy || waitingFiles || undefined} onClick={() => leave("done")}>{send.isPending ? "Envoi…" : answer ? "Envoyer et traiter" : "Envoyer"}</Button>
        <Popover label="Envoyer et attendre" side="top" align="right" className="inline-flex h-[38px] items-center whitespace-nowrap rounded-full border border-encre/15 bg-white px-[13px] text-secondaire font-bold text-encre hover:bg-canevas" trigger="Envoyer et attendre">
          {(close) => <WaitingChoices waiting={false} onPick={(c) => { close(); leave("waiting", c.waiting_until ?? null); }} />}
        </Popover>
        {box && !box.personal && !forward && <ReviewButton overview={overview} busy={busy} onAsk={(reviewer, note) => passTo({ reviewer, note })} />}
        </>}
        <span className="flex-1" />
        <span className="hidden flex-none @min-[44rem]/mail:block">{templatesButton("top", "h-[29px] w-[29px] rounded-icone border border-encre/14 bg-white hover:bg-canevas")}</span>
        {attachButton("hidden h-[29px] w-[29px] rounded-icone border border-encre/14 bg-white hover:bg-canevas @min-[44rem]/mail:inline-flex")}
        {!reading && <span className="hidden flex-none @min-[44rem]/mail:block">{laterButton("top", "h-[29px] w-[29px] rounded-icone border border-encre/14 bg-white hover:bg-canevas")}</span>}
        <input ref={picker} type="file" multiple hidden aria-hidden="true" tabIndex={-1} onChange={(e) => { const files = [...(e.target.files ?? [])]; e.target.value = ""; if (files.length) void attach(files); }} />
        <input ref={picturePicker} type="file" accept={PICTURE_TYPES.join(",")} multiple hidden aria-hidden="true" tabIndex={-1} onChange={(e) => { const files = [...(e.target.files ?? [])]; e.target.value = ""; if (files.length) void attach(files, true); }} />
      </footer>
      {!(corrections && review) && <DropZones onAttach={(files) => void attach(files)} onPlace={(files) => void attach(files, true)} />}
      {signing && <SignatureSheet firstName={firstName} onClose={() => setSigning(false)} onSaved={(full) => { if (draft.body.endsWith(signature)) change({ body: message + signedBy(full) }); }} />}
      {template && box && <TemplateSheet mailbox={box} template={template} onClose={() => setTemplate(null)} />}
    </section>
  );
}
