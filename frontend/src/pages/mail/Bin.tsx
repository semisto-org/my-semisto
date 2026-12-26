import { useEffect, useRef } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useBinMail, type MailBin, type MailComment, type MailConversation, type MailMessage, type MailOverview } from "../../api/mail";
import { FOCUS } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { Comments } from "./Comments";
import { MailboxPill } from "./ConversationList";
import { longDay, subjectOf } from "./format";
import { Message } from "./Message";

// The trash: what was deleted or reported as spam, here or in Gmail, for thirty
// days. One reads it, and puts it back.

export type Say = (text: string, undo?: () => void, icon?: "mail") => void;

const PROBLEMS: Record<string, string> = {
  being_answered: "Une réponse est en train de partir. Réessaie dans un instant.",
  being_moved: "Cette conversation change de boîte. Réessaie dans un instant.",
  email_scheduled: "Un email est programmé dans cette conversation. Envoie-le ou reprends-le d'abord.",
  in_review: "Un email de cette conversation est en relecture. Termine la relecture d'abord.",
  mailbox_inactive: "Cette boîte n'est plus connectée.",
  gone: "Cette conversation n'est plus ici.",
};
export const binProblem = (code: string | undefined) => PROBLEMS[code ?? ""] ?? "Ça n'a pas marché. Réessaie.";

/** Throws a conversation away, and says how to have it back. */
export function useBin(toast: Say) {
  const { mutate } = useBinMail();
  const refused = (e: unknown) => toast(binProblem(e instanceof ApiError ? e.code : undefined), undefined, "mail");
  const restore = (id: number, after?: () => void) => mutate({ id, as: null }, { onSuccess: after, onError: refused });
  const throwAway = (id: number, as: MailBin["as"], after: () => void) =>
    mutate({ id, as }, {
      onSuccess: () => {
        toast(as === "spam" ? "Conversation signalée comme spam" : "Conversation supprimée", () => restore(id), "mail");
        after();
      },
      onError: refused,
    });
  return { throwAway, restore };
}

const story = ({ as, by, at }: MailBin) => {
  const day = longDay(at);
  if (as === "spam") return by ? `Signalée comme spam par ${by.short_name} le ${day}.` : `Prise pour un spam par Gmail le ${day}.`;
  return by ? `Supprimée par ${by.short_name} le ${day}.` : `Supprimée dans Gmail le ${day}.`;
};

/** Read, and nothing else. */
export function BinnedConversation({ conversation, bin, messages, comments, overview, back, toast }: { conversation: MailConversation; bin: MailBin; messages: MailMessage[]; comments: MailComment[]; overview: MailOverview; back: { to: string; label: string }; toast: Say }) {
  const navigate = useNavigate();
  const { restore } = useBin(toast);
  const heading = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    if (document.activeElement === document.body) heading.current?.focus({ preventScroll: true });
  }, []);
  const spam = bin.as === "spam";
  const putBack = () =>
    restore(conversation.id, () => {
      toast(`Conversation remise dans ${conversation.mailbox.name}`, undefined, "mail");
      navigate(back.to);
    });
  return (
    <>
      <div className="flex flex-none items-center pb-2.5 @min-[44rem]/mail:hidden">
        <Link to={back.to} className="inline-flex h-11 min-w-0 flex-1 items-center gap-1 rounded-ligne text-corps font-bold text-prune no-underline focus-visible:outline-2 focus-visible:outline-prune">
          <Icon name="chevronGauche" size={20} />
          <span className="truncate">{back.label}</span>
        </Link>
      </div>
      <div className="flex min-h-0 flex-1 flex-col rounded-carte bg-white shadow-carte-douce @min-[44rem]/mail:rounded-none @min-[44rem]/mail:shadow-none">
        <header className="flex-none border-b border-encre/10 px-4 pb-4 pt-[18px] @min-[44rem]/mail:px-6">
          <h2 ref={heading} tabIndex={-1} className="m-0 text-h2 font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none">{subjectOf(conversation.subject)}</h2>
          <div className="mt-3 flex"><MailboxPill mailbox={conversation.mailbox} /></div>
          <div className="mt-3.5 flex flex-col gap-3 rounded-champ bg-tuile-lavande px-3.5 py-3 @min-[44rem]/mail:flex-row @min-[44rem]/mail:items-center">
            <p className="m-0 flex min-w-0 flex-1 gap-2.5 text-secondaire text-encre">
              <span aria-hidden="true" className="flex-none pt-px text-prune"><Icon name={spam ? "spam" : "corbeille"} size={17} /></span>
              <span className="min-w-0">
                {story(bin)} Gmail l'efface le {longDay(bin.erased_at)}.
                {spam && " Ses images, ses liens et ses pièces jointes sont coupés, par prudence."}
              </span>
            </p>
            <button type="button" onClick={putBack} className={`inline-flex h-11 flex-none items-center justify-center gap-2 whitespace-nowrap rounded-full bg-encre px-4 text-secondaire font-bold text-white hover:bg-encre-douce @min-[44rem]/mail:h-[34px] ${FOCUS}`}>
              <Icon name="inboxTray" size={16} />
              {spam ? "Ce n'est pas un spam" : "Remettre dans la boîte"}
            </button>
          </div>
        </header>
        <div className="flex min-h-0 flex-1 flex-col gap-5 overflow-y-auto overscroll-contain rounded-b-carte px-4 pb-6 pt-5 @min-[44rem]/mail:rounded-none @min-[44rem]/mail:px-6">
          {messages.map((m) => <Message key={m.id} message={m} mailbox={conversation.mailbox} wary={spam} />)}
          {comments.length > 0 && <Comments place={conversation.id} comments={comments.map((c) => ({ ...c, mine: false }))} correspondent={conversation.correspondent} overview={overview} />}
        </div>
      </div>
    </>
  );
}
